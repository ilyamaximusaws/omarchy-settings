package main

import (
	"encoding/json"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

// In an Omarchy session the desktop owns typography, and it owns it somewhere
// else than shell.json:
//
//	text size  one px knob (9..20) that drives shell.toml [font] base-size, the
//	           GTK text-scaling-factor, and the terminal point size together
//	           (omarchy-display-text-size)
//	family     the monospace family, resolved through fontconfig and written
//	           into every terminal config (omarchy-font-current / -font-set)
//	           Omarchy ships no knob for the proportional face.
//
// shell.json belongs to omarchy-shell and this app refuses to write it, so a
// font key patched here would be dropped and the UI would snap back. These keys
// are therefore served from their owner and written through it instead.
const (
	textSizeMinPx    = 9
	textSizeMaxPx    = 20
	textSizeAnchorPx = 12 // 12px shell base == 1.0 interface scale
)

// omarchyFontRun runs one owner command; a test swaps it to record the call.
var omarchyFontRun = func(name string, args ...string) (string, error) {
	out, err := exec.Command(name, args...).Output()
	return strings.TrimSpace(string(out)), err
}

func omarchyShellTomlPath() string {
	if path := os.Getenv("OMARCHY_SETTINGS_SHELL_TOML"); path != "" {
		return path
	}
	return filepath.Join(matugenConfigHome(), "omarchy", "shell.toml")
}

// omarchyTextSizePx reads the shell base size the desktop is set to, the same
// value omarchy-display-text-size keeps under [font] in the user's shell.toml.
func omarchyTextSizePx() (int, bool) {
	data, err := os.ReadFile(omarchyShellTomlPath())
	if err != nil {
		return 0, false
	}
	inFont := false
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, "[") {
			inFont = line == "[font]"
			continue
		}
		if !inFont || !strings.HasPrefix(line, "base-size") {
			continue
		}
		_, value, ok := strings.Cut(line, "=")
		if !ok {
			continue
		}
		value, _, _ = strings.Cut(value, "#")
		px, err := parseWholeNumber(strings.TrimSpace(value))
		if err != nil {
			return 0, false
		}
		return clampTextSize(px), true
	}
	return 0, false
}

func parseWholeNumber(value string) (int, error) {
	var px int
	if _, err := fmt.Sscanf(value, "%d", &px); err != nil {
		return 0, err
	}
	return px, nil
}

func clampTextSize(px int) int {
	if px < textSizeMinPx {
		return textSizeMinPx
	}
	if px > textSizeMaxPx {
		return textSizeMaxPx
	}
	return px
}

func omarchySetTextSizePx(px int) error {
	px = clampTextSize(px)
	if _, err := omarchyFontRun("omarchy-display-text-size", fmt.Sprint(px)); err != nil {
		return fmt.Errorf("omarchy-display-text-size %d: %v", px, err)
	}
	return nil
}

// omarchyMonoFamily is the family resolved for "monospace" right now, which is
// what every terminal and code surface is actually drawing with.
func omarchyMonoFamily() string {
	if out, err := omarchyFontRun("omarchy-font-current"); err == nil && out != "" {
		return out
	}
	if out, err := omarchyFontRun("fc-match", "monospace", "-f", "%{family}"); err == nil {
		first, _, _ := strings.Cut(out, ",")
		return strings.TrimSpace(first)
	}
	return ""
}

func omarchySetMonoFamily(name string) error {
	if _, err := omarchyFontRun("omarchy-font-set", name); err != nil {
		return fmt.Errorf("omarchy-font-set %q: %v", name, err)
	}
	return nil
}

// roundTo keeps the frame's numbers stable, so a value that survived one round
// trip compares equal on the next one.
func roundTo(value float64, places int) float64 {
	scale := math.Pow(10, float64(places))
	return math.Round(value*scale) / scale
}

// omarchyOverlayFontSettings serves the font keys from Omarchy itself, so the
// UI shows what the desktop is doing rather than what shell.json once said.
func omarchyOverlayFontSettings(raw map[string]any) {
	if raw == nil || !isOmarchySession() {
		return
	}
	if family := omarchyMonoFamily(); family != "" {
		raw["terminalFontFamily"] = family
	}
	if px, ok := omarchyTextSizePx(); ok {
		raw["fontScale"] = roundTo(float64(px)/textSizeAnchorPx, 3)
		raw["fontSize"] = float64(px)
	}
}

// omarchyFontPatch routes one font key to its owner. handled is true for every
// key this owns, including the refusals: a key that cannot be stored here must
// report why instead of failing silently.
func omarchyFontPatch(path string, value json.RawMessage) (handled bool, err error) {
	switch path {
	case "terminalFontFamily":
		var name string
		if err := json.Unmarshal(value, &name); err != nil {
			return true, fmt.Errorf("the terminal font must be a family name")
		}
		name = strings.TrimSpace(name)
		if name == "" || strings.ContainsAny(name, "\r\n") {
			return true, fmt.Errorf("the terminal font must be a family name")
		}
		return true, omarchySetMonoFamily(name)
	case "fontSize":
		var px float64
		if err := json.Unmarshal(value, &px); err != nil || px <= 0 {
			return true, fmt.Errorf("the font size must be a positive number of pixels")
		}
		return true, omarchySetTextSizePx(int(math.Round(px)))
	case "fontScale":
		var scale float64
		if err := json.Unmarshal(value, &scale); err != nil || scale <= 0 {
			return true, fmt.Errorf("the interface scale must be a positive number")
		}
		return true, omarchySetTextSizePx(int(math.Round(scale * textSizeAnchorPx)))
	case "fontFamily":
		return true, fmt.Errorf("Omarchy sets the proportional face from the theme; only the monospace family is configurable")
	}
	return false, nil
}
