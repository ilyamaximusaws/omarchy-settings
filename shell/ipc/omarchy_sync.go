package main

import (
	"encoding/json"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"
)

var (
	omarchySessionOnce sync.Once
	omarchySession     bool

	omarchySyncMu      sync.Mutex
	lastAppliedOmTheme string
	lastAppliedOmFont  string
)

func isOmarchySession() bool {
	if os.Getenv("RYOKU_FULL_SHELL") == "1" {
		return false
	}
	omarchySessionOnce.Do(func() {
		_, err := os.Stat("/usr/share/omarchy/shell/shell.qml")
		omarchySession = (err == nil)
	})
	return omarchySession
}

func ensureSessionEnv() {
	home := os.Getenv("HOME")
	if home != "" {
		localBin := filepath.Join(home, ".local", "bin")
		pathEnv := os.Getenv("PATH")
		if !strings.Contains(":"+pathEnv+":", ":"+localBin+":") {
			_ = os.Setenv("PATH", localBin+":"+pathEnv)
		}
		localQml := filepath.Join(home, ".local", "lib", "qt6", "qml")
		for _, k := range []string{"QML2_IMPORT_PATH", "QML_IMPORT_PATH"} {
			cur := os.Getenv(k)
			if !strings.Contains(":"+cur+":", ":"+localQml+":") {
				if cur == "" {
					_ = os.Setenv(k, localQml)
				} else {
					_ = os.Setenv(k, localQml+":"+cur)
				}
			}
		}
	}
	rdir := os.Getenv("XDG_RUNTIME_DIR")
	if rdir == "" {
		rdir = fmt.Sprintf("/run/user/%d", os.Getuid())
		_ = os.Setenv("XDG_RUNTIME_DIR", rdir)
	}
	if os.Getenv("WAYLAND_DISPLAY") == "" {
		if matches, _ := filepath.Glob(filepath.Join(rdir, "wayland-*")); len(matches) > 0 {
			for _, m := range matches {
				if !strings.HasSuffix(m, ".lock") {
					_ = os.Setenv("WAYLAND_DISPLAY", filepath.Base(m))
					break
				}
			}
		}
	}
	if os.Getenv("QT_QPA_PLATFORM") == "" && os.Getenv("WAYLAND_DISPLAY") != "" {
		_ = os.Setenv("QT_QPA_PLATFORM", "wayland;xcb")
	}
	if os.Getenv("HYPRLAND_INSTANCE_SIGNATURE") == "" {
		if entries, err := os.ReadDir(filepath.Join(rdir, "hypr")); err == nil {
			for _, e := range entries {
				if !e.IsDir() {
					continue
				}
				sock := filepath.Join(rdir, "hypr", e.Name(), ".socket.sock")
				if c, err := net.DialTimeout("unix", sock, 100*time.Millisecond); err == nil {
					c.Close()
					_ = os.Setenv("HYPRLAND_INSTANCE_SIGNATURE", e.Name())
					break
				}
			}
		}
	}
}

func omarchyCurrentThemeName() string {
	if out, err := exec.Command("omarchy-theme-current").Output(); err == nil {
		if t := strings.TrimSpace(string(out)); t != "" {
			return t
		}
	}
	p := filepath.Join(matugenStateHome(), "omarchy", "current", "theme.name")
	if b, err := os.ReadFile(p); err == nil {
		return strings.TrimSpace(string(b))
	}
	return ""
}

func omarchyCurrentFontName() string {
	if out, err := exec.Command("omarchy-font-current").Output(); err == nil {
		if f := strings.TrimSpace(string(out)); f != "" {
			return f
		}
	}
	return ""
}

func titleWordsFromSlug(slug string) string {
	parts := strings.Split(strings.ReplaceAll(slug, "_", "-"), "-")
	for i, p := range parts {
		if len(p) > 0 {
			parts[i] = strings.ToUpper(p[:1]) + p[1:]
		}
	}
	return strings.Join(parts, " ")
}

func validHex(s string) string {
	s = strings.TrimSpace(s)
	if len(s) == 6 && !strings.HasPrefix(s, "#") {
		s = "#" + s
	}
	if len(s) != 7 || s[0] != '#' {
		return ""
	}
	for i := 1; i < 7; i++ {
		c := s[i]
		if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')) {
			return ""
		}
	}
	return strings.ToLower(s)
}

func parseOmarchyColorsToml(path string) (map[string]string, bool) {
	b, err := os.ReadFile(path)
	if err != nil {
		return nil, false
	}
	kv := map[string]string{}
	for _, ln := range strings.Split(string(b), "\n") {
		trim := strings.TrimSpace(ln)
		if trim == "" || strings.HasPrefix(trim, "#") || strings.HasPrefix(trim, "[") {
			continue
		}
		k, v, ok := strings.Cut(trim, "=")
		if !ok {
			continue
		}
		k = strings.TrimSpace(k)
		v = strings.TrimSpace(v)
		if idx := strings.Index(v, " #"); idx >= 0 {
			v = strings.TrimSpace(v[:idx])
		}
		v = strings.Trim(v, "\"'")
		if v != "" {
			kv[k] = v
		}
	}
	if kv["background"] == "" || kv["foreground"] == "" {
		return nil, false
	}
	return kv, true
}

func omarchyTomlToUserTheme(id, label string, kv map[string]string) (userTheme, bool) {
	bg := validHex(kv["background"])
	fg := validHex(kv["foreground"])
	acc := validHex(firstNonEmpty(kv["accent"], kv["color4"]))
	if bg == "" || fg == "" || acc == "" {
		return userTheme{}, false
	}
	sec := validHex(firstNonEmpty(kv["blue"], firstNonEmpty(kv["color4"], acc)))
	ter := validHex(firstNonEmpty(kv["magenta"], firstNonEmpty(kv["color5"], sec)))
	errCol := validHex(firstNonEmpty(kv["red"], firstNonEmpty(kv["color1"], "#f7768e")))
	surfVar := validHex(firstNonEmpty(kv["lighter_background"], firstNonEmpty(kv["color0"], bg)))
	outline := validHex(firstNonEmpty(kv["muted"], firstNonEmpty(kv["color8"], surfVar)))

	c := noctaliaColors{
		Primary:        acc,
		Secondary:      sec,
		Tertiary:       ter,
		Error:          errCol,
		Surface:        bg,
		OnSurface:      fg,
		SurfaceVariant: surfVar,
		Outline:        outline,
	}
	roles := noctaliaTo34(c)
	// Preserve ANSI base16 slots when present
	for i := 0; i < 16; i++ {
		key := fmt.Sprintf("color%d", i)
		if h := validHex(kv[key]); h != "" {
			roles[key] = h
		}
	}
	return userTheme{
		ID:       id,
		Label:    label,
		Provider: "Omarchy",
		Palette:  roles,
	}, true
}

func loadOmarchyThemes() []userTheme {
	if !isOmarchySession() {
		return nil
	}
	dirs := []string{
		filepath.Join(matugenConfigHome(), "omarchy", "themes"),
		"/usr/share/omarchy/themes",
	}
	seen := map[string]bool{}
	var list []userTheme
	for _, root := range dirs {
		entries, err := os.ReadDir(root)
		if err != nil {
			continue
		}
		for _, e := range entries {
			slug := e.Name()
			if strings.HasPrefix(slug, ".") {
				continue
			}
			label := titleWordsFromSlug(slug)
			if seen[strings.ToLower(label)] {
				continue
			}
			tomlPath := filepath.Join(root, slug, "colors.toml")
			kv, ok := parseOmarchyColorsToml(tomlPath)
			if !ok {
				continue
			}
			// Do not shadow built-in themePalettes IDs, or add with Label as ID if not baked
			id := label
			if _, baked := themePalettes[id]; baked {
				seen[strings.ToLower(label)] = true
				continue
			}
			ut, ok := omarchyTomlToUserTheme(id, label, kv)
			if !ok {
				continue
			}
			seen[strings.ToLower(label)] = true
			list = append(list, ut)
		}
	}
	sort.Slice(list, func(i, j int) bool { return list[i].Label < list[j].Label })
	return list
}

func resolveOmarchyThemeMatch(name string) string {
	name = strings.TrimSpace(name)
	if name == "" || name == "Default" || name == "Wallpaper" {
		return ""
	}
	aliases := map[string]string{
		"Catppuccin Mocha": "Catppuccin",
		"Catppuccin Latte": "Catppuccin Latte",
		"Tokyo Night":      "Tokyo Night",
		"Gruvbox Dark":     "Gruvbox",
		"Gruvbox":          "Gruvbox",
		"Everforest Dark":  "Everforest",
		"Everforest":       "Everforest",
		"Kanagawa":         "Kanagawa",
		"Nord Dark":        "Nord",
		"Nord":             "Nord",
		"Rosé Pine":        "Rose Pine",
		"Rose Pine":        "Rose Pine",
	}
	if mapped, ok := aliases[name]; ok {
		name = mapped
	}
	out, err := exec.Command("omarchy-theme-list").Output()
	if err != nil {
		return ""
	}
	for _, ln := range strings.Split(string(out), "\n") {
		cand := strings.TrimSpace(ln)
		if cand != "" && strings.EqualFold(cand, name) {
			return cand
		}
	}
	return ""
}

func applyOmarchyColorsOnly(name string) error {
	target := name
	if target == "" || target == "Default" || target == "Wallpaper" {
		target = omarchyCurrentThemeName()
	}
	pal, ok := lookupThemePalette(target)
	if !ok {
		// Fallback to reading current Omarchy theme's colors.toml directly
		curToml := filepath.Join(matugenStateHome(), "omarchy", "current", "theme", "colors.toml")
		if kv, tok := parseOmarchyColorsToml(curToml); tok {
			if ut, uok := omarchyTomlToUserTheme("OmarchyCurrent", "Omarchy", kv); uok {
				pal = ut.Palette
				ok = true
			}
		}
	}
	if !ok {
		return fmt.Errorf("no palette for theme %q", name)
	}
	shell := staticThemePalette(pal)
	if err := writeJSONFile(matugenColorsPath(), matugenColorsJSON(shell)); err != nil {
		return err
	}
	_ = os.Remove(matugenTonesPath())

	if omName := resolveOmarchyThemeMatch(name); omName != "" {
		cur := omarchyCurrentThemeName()
		omarchySyncMu.Lock()
		already := (lastAppliedOmTheme == omName)
		lastAppliedOmTheme = omName
		omarchySyncMu.Unlock()
		if !already && !strings.EqualFold(cur, omName) {
			go func(t string) {
				_ = exec.Command("omarchy-theme-set", t).Run()
			}(omName)
		}
	}
	return nil
}

func seedSettingsFromOmarchy(raw map[string]any, def *settings) {
	if !isOmarchySession() {
		return
	}
	raw["barStyle"] = "nomarchy"
	if curTheme := omarchyCurrentThemeName(); curTheme != "" {
		if _, ok := lookupThemePalette(curTheme); ok {
			def.Theme.Theme = curTheme
		} else if m := resolveOmarchyThemeMatch(curTheme); m != "" {
			if _, ok := lookupThemePalette(m); ok {
				def.Theme.Theme = m
			}
		}
	}
	if curFont := omarchyCurrentFontName(); curFont != "" {
		raw["terminalFontFamily"] = curFont
		def.Theme.Attributes.Font.Tertiary = curFont
	}
	omShellPath := filepath.Join(matugenConfigHome(), "omarchy", "shell.json")
	if b, err := os.ReadFile(omShellPath); err == nil {
		var om map[string]any
		if json.Unmarshal(b, &om) == nil {
			if clock, ok := om["clock"].(map[string]any); ok {
				if u24, ok := clock["use24h"].(bool); ok {
					def.General.ClockFormat24H = u24
				}
			}
			if audio, ok := om["audio"].(map[string]any); ok {
				if se, ok := audio["soundEffects"].(bool); ok {
					def.Sounds.Enabled = se
				}
			}
			if weather, ok := om["weather"].(map[string]any); ok {
				if loc, ok := weather["location"].(string); ok && loc != "" {
					def.General.WeatherLocationQuery.Type = "City"
					def.General.WeatherLocationQuery.Name = loc
				}
				if unit, ok := weather["temperatureUnit"].(string); ok {
					if strings.EqualFold(unit, "F") {
						def.General.TemperatureUnit = "Imperial"
					} else {
						def.General.TemperatureUnit = "Metric"
					}
				}
			}
		}
	}
	langPath := filepath.Join(matugenConfigHome(), "omarchy", "language")
	if b, err := os.ReadFile(langPath); err == nil {
		if l := strings.TrimSpace(string(b)); l != "" {
			raw["language"] = l
		}
	}
	writeContract(raw, def)
	resolveThemePalette(raw, def.Theme.Theme)
}

func syncSettingsToOmarchy(frame []byte) {
	if !isOmarchySession() || len(frame) == 0 {
		return
	}
	var doc map[string]any
	if json.Unmarshal(frame, &doc) != nil {
		return
	}

	// 1. Sync language -> ~/.config/omarchy/language
	if lang, ok := doc["language"].(string); ok && strings.TrimSpace(lang) != "" {
		langPath := filepath.Join(matugenConfigHome(), "omarchy", "language")
		cur, _ := os.ReadFile(langPath)
		if strings.TrimSpace(string(cur)) != strings.TrimSpace(lang) {
			_ = os.MkdirAll(filepath.Dir(langPath), 0o755)
			_ = os.WriteFile(langPath, []byte(strings.TrimSpace(lang)+"\n"), 0o644)
		}
	}

	// 2. Sync monospace font -> omarchy-font-set
	monoFont := ""
	if tf, ok := doc["terminalFontFamily"].(string); ok && strings.TrimSpace(tf) != "" {
		monoFont = strings.TrimSpace(tf)
	}
	if themeObj, ok := doc["theme"].(map[string]any); ok {
		if attr, ok := themeObj["attributes"].(map[string]any); ok {
			if fObj, ok := attr["font"].(map[string]any); ok {
				if ter, ok := fObj["tertiary"].(string); ok && strings.TrimSpace(ter) != "" {
					monoFont = strings.TrimSpace(ter)
				}
			}
		}
	}
	if monoFont != "" {
		omarchySyncMu.Lock()
		alreadyFont := (lastAppliedOmFont == monoFont)
		lastAppliedOmFont = monoFont
		omarchySyncMu.Unlock()
		if !alreadyFont {
			curFont := omarchyCurrentFontName()
			if curFont != "" && !strings.EqualFold(curFont, monoFont) {
				go func(f string) {
					_ = exec.Command("omarchy-font-set", f).Run()
				}(monoFont)
			}
		}
	}

	// 3. Sync shared shell properties -> ~/.config/omarchy/shell.json
	omShellPath := filepath.Join(matugenConfigHome(), "omarchy", "shell.json")
	var omDoc map[string]any
	if b, err := os.ReadFile(omShellPath); err == nil {
		_ = json.Unmarshal(b, &omDoc)
	}
	if omDoc == nil {
		omDoc = map[string]any{}
	}
	changed := false

	if gen, ok := doc["general"].(map[string]any); ok {
		if u24, ok := gen["clock_format_24_h"].(bool); ok {
			clock, _ := omDoc["clock"].(map[string]any)
			if clock == nil {
				clock = map[string]any{}
			}
			if clock["use24h"] != u24 {
				clock["use24h"] = u24
				omDoc["clock"] = clock
				changed = true
			}
		}
		if tu, ok := gen["temperature_unit"].(string); ok {
			weather, _ := omDoc["weather"].(map[string]any)
			if weather == nil {
				weather = map[string]any{}
			}
			wantUnit := "C"
			if strings.EqualFold(tu, "Imperial") {
				wantUnit = "F"
			}
			if weather["temperatureUnit"] != wantUnit {
				weather["temperatureUnit"] = wantUnit
				omDoc["weather"] = weather
				changed = true
			}
		}
		if wq, ok := gen["weather_location_query"].(map[string]any); ok {
			if name, ok := wq["name"].(string); ok && strings.TrimSpace(name) != "" {
				weather, _ := omDoc["weather"].(map[string]any)
				if weather == nil {
					weather = map[string]any{}
				}
				if weather["location"] != strings.TrimSpace(name) {
					weather["location"] = strings.TrimSpace(name)
					omDoc["weather"] = weather
					changed = true
				}
			}
		}
	}

	if snd, ok := doc["sounds"].(map[string]any); ok {
		if en, ok := snd["enabled"].(bool); ok {
			audio, _ := omDoc["audio"].(map[string]any)
			if audio == nil {
				audio = map[string]any{}
			}
			if audio["soundEffects"] != en {
				audio["soundEffects"] = en
				omDoc["audio"] = audio
				changed = true
			}
		}
	}

	if changed {
		if b, err := json.MarshalIndent(omDoc, "", "  "); err == nil {
			_ = os.MkdirAll(filepath.Dir(omShellPath), 0o755)
			tmp := omShellPath + ".ryoku.tmp"
			if os.WriteFile(tmp, append(b, '\n'), 0o644) == nil {
				_ = os.Rename(tmp, omShellPath)
			}
		}
	}
}

func autoStartDaemonIfNeeded() {
	if c, err := net.DialTimeout("unix", sockPath(), 200*time.Millisecond); err == nil {
		c.Close()
		return
	}
	exe, err := os.Executable()
	if err != nil {
		exe = "ryoku-shell"
	}
	cmd := exec.Command(exe, "daemon")
	devNull, err := os.OpenFile(os.DevNull, os.O_RDWR, 0)
	if err == nil {
		cmd.Stdin = devNull
		cmd.Stdout = devNull
		cmd.Stderr = devNull
	}
	if err := cmd.Start(); err != nil {
		if devNull != nil {
			devNull.Close()
		}
		return
	}
	go func() {
		_ = cmd.Wait()
		if devNull != nil {
			devNull.Close()
		}
	}()
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		if c, err := net.DialTimeout("unix", sockPath(), 100*time.Millisecond); err == nil {
			c.Close()
			return
		}
		time.Sleep(80 * time.Millisecond)
	}
}
