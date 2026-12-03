package main

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"

	wm "omarchysettings.wm"
)

var (
	omarchyDetectOnce   sync.Once
	omarchyDetected     bool
	omarchyHostOverride *bool

	omarchyBaselineOnce sync.Once
	omarchyBaseline     *Overrides
)

func isOmarchyHost() bool {
	if omarchyHostOverride != nil {
		return *omarchyHostOverride
	}
	if strings.HasSuffix(os.Args[0], ".test") {
		return false
	}
	omarchyDetectOnce.Do(func() {
		_, err := os.Stat("/usr/share/omarchy/default/hypr/omarchy.lua")
		omarchyDetected = (err == nil)
	})
	return omarchyDetected
}

func omarchyBaselinePath() string {
	state := os.Getenv("XDG_STATE_HOME")
	if state == "" {
		state = filepath.Join(os.Getenv("HOME"), ".local", "state")
	}
	return filepath.Join(state, "omarchy-settings", "omarchy-baseline.json")
}

func applyOmarchyBaseline(o *Overrides) {
	if !isOmarchyHost() {
		return
	}
	omarchyBaselineOnce.Do(func() {
		p := omarchyBaselinePath()
		if b, err := os.ReadFile(p); err == nil && len(b) > 0 {
			var cached Overrides
			if json.Unmarshal(b, &cached) == nil && cached.Input.KbLayout != "" {
				omarchyBaseline = &cached
				return
			}
		}
		base := *o
		if probeLiveOmarchyBaseline(&base) {
			omarchyBaseline = &base
			_ = os.MkdirAll(filepath.Dir(p), 0o755)
			if b, err := json.MarshalIndent(base, "", "  "); err == nil {
				_ = os.WriteFile(p, b, 0o644)
			}
		}
	})
	if omarchyBaseline != nil {
		cp := *omarchyBaseline
		if omarchyBaseline.Apps != nil {
			cp.Apps = make(map[string]string, len(omarchyBaseline.Apps))
			for k, v := range omarchyBaseline.Apps {
				cp.Apps[k] = v
			}
		}
		*o = cp
	}
}

func probeOptInt(opt string, dst *int) bool {
	b, err := ctl("getoption", opt, "-j")
	if err != nil {
		return false
	}
	var v struct {
		Int    *int   `json:"int"`
		Custom string `json:"custom"`
		CSS    string `json:"css"`
	}
	if json.Unmarshal(b, &v) != nil {
		return false
	}
	if v.Int != nil {
		*dst = *v.Int
		return true
	}
	raw := v.Custom
	if raw == "" {
		raw = v.CSS
	}
	if f := strings.Fields(raw); len(f) > 0 {
		if n, err := strconv.Atoi(f[0]); err == nil {
			*dst = n
			return true
		}
	}
	return false
}

func probeOptFloat(opt string, dst *float64) bool {
	b, err := ctl("getoption", opt, "-j")
	if err != nil {
		return false
	}
	var v struct {
		Float *float64 `json:"float"`
	}
	if json.Unmarshal(b, &v) != nil || v.Float == nil {
		return false
	}
	*dst = *v.Float
	return true
}

func probeOptBool(opt string, dst *bool) bool {
	b, err := ctl("getoption", opt, "-j")
	if err != nil {
		return false
	}
	var v struct {
		Bool *bool `json:"bool"`
		Int  *int  `json:"int"`
	}
	if json.Unmarshal(b, &v) != nil {
		return false
	}
	if v.Bool != nil {
		*dst = *v.Bool
		return true
	}
	if v.Int != nil {
		*dst = (*v.Int != 0)
		return true
	}
	return false
}

func probeOptStr(opt string, dst *string) bool {
	b, err := ctl("getoption", opt, "-j")
	if err != nil {
		return false
	}
	var v struct {
		Str string `json:"str"`
	}
	if json.Unmarshal(b, &v) != nil {
		return false
	}
	s := strings.TrimSpace(v.Str)
	if s == "[[EMPTY]]" {
		s = ""
	}
	*dst = s
	return true
}

func probeLiveOmarchyBaseline(o *Overrides) bool {
	if !probeOptInt("general:border_size", &o.Appearance.BorderSize) {
		return false
	}
	probeOptInt("general:gaps_in", &o.Appearance.GapsIn)
	probeOptInt("general:gaps_out", &o.Appearance.GapsOut)
	probeOptInt("general:gaps_workspaces", &o.Appearance.GapsWorkspaces)
	probeOptStr("general:layout", &o.Appearance.Layout)
	probeOptBool("general:resize_on_border", &o.Appearance.ResizeOnBorder)
	probeOptInt("general:extend_border_grab_area", &o.Appearance.ExtendBorderGrab)
	probeOptBool("general:hover_icon_on_border", &o.Appearance.HoverIconOnBorder)
	probeOptInt("general:resize_corner", &o.Appearance.ResizeCorner)
	probeOptBool("general:no_focus_fallback", &o.Appearance.NoFocusFallback)
	probeOptBool("general:snap:enabled", &o.Appearance.SnapEnabled)

	var autoHdr int
	if probeOptInt("render:cm_auto_hdr", &autoHdr) {
		o.Render.AutoHDR = (autoHdr != 0)
	}

	probeOptInt("decoration:rounding", &o.Appearance.Rounding)
	probeOptFloat("decoration:rounding_power", &o.Appearance.RoundingPower)
	probeOptFloat("decoration:active_opacity", &o.Appearance.ActiveOpacity)
	probeOptFloat("decoration:inactive_opacity", &o.Appearance.InactiveOpacity)
	probeOptFloat("decoration:fullscreen_opacity", &o.Appearance.FullscreenOpacity)
	probeOptBool("decoration:dim_inactive", &o.Appearance.DimInactive)
	probeOptFloat("decoration:dim_strength", &o.Appearance.DimStrength)
	probeOptFloat("decoration:dim_special", &o.Appearance.DimSpecial)
	probeOptFloat("decoration:dim_around", &o.Appearance.DimAround)
	probeOptBool("decoration:dim_modal", &o.Appearance.DimModal)
	probeOptBool("decoration:border_part_of_window", &o.Appearance.BorderPartOfWindow)

	probeOptBool("decoration:blur:enabled", &o.Appearance.BlurEnabled)
	probeOptInt("decoration:blur:size", &o.Appearance.BlurSize)
	probeOptInt("decoration:blur:passes", &o.Appearance.BlurPasses)
	probeOptBool("decoration:blur:xray", &o.Appearance.BlurXray)
	probeOptFloat("decoration:blur:vibrancy", &o.Appearance.BlurVibrancy)
	probeOptFloat("decoration:blur:vibrancy_darkness", &o.Appearance.BlurVibrancyDarkness)
	probeOptFloat("decoration:blur:noise", &o.Appearance.BlurNoise)
	probeOptFloat("decoration:blur:contrast", &o.Appearance.BlurContrast)
	probeOptFloat("decoration:blur:brightness", &o.Appearance.BlurBrightness)
	probeOptBool("decoration:blur:special", &o.Appearance.BlurSpecial)
	probeOptBool("decoration:blur:popups", &o.Appearance.BlurPopups)
	probeOptBool("decoration:blur:ignore_opacity", &o.Appearance.BlurIgnoreOpacity)
	probeOptBool("decoration:blur:new_optimizations", &o.Appearance.BlurNewOptimizations)

	probeOptBool("decoration:shadow:enabled", &o.Appearance.ShadowEnabled)
	probeOptInt("decoration:shadow:range", &o.Appearance.ShadowRange)
	probeOptInt("decoration:shadow:render_power", &o.Appearance.ShadowPower)
	probeOptBool("decoration:shadow:sharp", &o.Appearance.ShadowSharp)
	probeOptFloat("decoration:shadow:scale", &o.Appearance.ShadowScale)

	probeOptBool("animations:enabled", &o.Appearance.Animations)
	o.Anim.Items, o.Anim.Curves = probeAnimations()

	probeOptBool("dwindle:preserve_split", &o.Dwindle.PreserveSplit)
	probeOptBool("dwindle:smart_split", &o.Dwindle.SmartSplit)
	probeOptBool("dwindle:smart_resizing", &o.Dwindle.SmartResizing)
	probeOptFloat("dwindle:default_split_ratio", &o.Dwindle.DefaultSplitRatio)
	probeOptBool("dwindle:use_active_for_splits", &o.Dwindle.UseActiveForSplits)
	var forceSplit int
	if probeOptInt("dwindle:force_split", &forceSplit) {
		switch forceSplit {
		case 1:
			o.Dwindle.ForceSplit = "left/top"
		case 2:
			o.Dwindle.ForceSplit = "right/bottom"
		default:
			o.Dwindle.ForceSplit = "follow"
		}
	}

	probeOptFloat("master:mfact", &o.Master.Mfact)
	probeOptStr("master:new_status", &o.Master.NewStatus)
	probeOptBool("master:new_on_top", &o.Master.NewOnTop)
	probeOptStr("master:orientation", &o.Master.Orientation)
	probeOptBool("master:smart_resizing", &o.Master.SmartResizing)

	probeOptFloat("scrolling:column_width", &o.Plugins.Hyprscrolling.ColumnWidth)
	probeOptBool("scrolling:follow_focus", &o.Plugins.Hyprscrolling.FollowFocus)

	probeOptStr("input:kb_layout", &o.Input.KbLayout)
	probeOptStr("input:kb_variant", &o.Input.KbVariant)
	probeOptStr("input:kb_options", &o.Input.KbOptions)
	probeOptBool("input:numlock_by_default", &o.Input.NumlockByDefault)
	probeOptInt("input:follow_mouse", &o.Input.FollowMouse)
	probeOptFloat("input:sensitivity", &o.Input.Sensitivity)
	probeOptStr("input:accel_profile", &o.Input.AccelProfile)
	probeOptBool("input:left_handed", &o.Input.LeftHanded)
	probeOptBool("input:natural_scroll", &o.Input.MouseNaturalScroll)
	probeOptFloat("input:scroll_factor", &o.Input.MouseScrollFactor)
	probeOptInt("input:repeat_rate", &o.Input.RepeatRate)
	probeOptInt("input:repeat_delay", &o.Input.RepeatDelay)

	probeOptBool("input:touchpad:natural_scroll", &o.Input.NaturalScroll)
	probeOptBool("input:touchpad:tap-to-click", &o.Input.TapToClick)
	probeOptBool("input:touchpad:tap-and-drag", &o.Input.TapAndDrag)
	probeOptBool("input:touchpad:clickfinger_behavior", &o.Input.Clickfinger)
	probeOptBool("input:touchpad:middle_button_emulation", &o.Input.MiddleEmulation)
	probeOptFloat("input:touchpad:scroll_factor", &o.Input.TouchScrollFactor)
	probeOptBool("input:touchpad:disable_while_typing", &o.Input.DisableWhileTyping)

	probeOptInt("cursor:inactive_timeout", &o.Cursor.InactiveTimeout)
	probeOptBool("cursor:hide_on_key_press", &o.Cursor.HideOnKeyPress)
	if ct := strings.TrimSpace(os.Getenv("HYPRCURSOR_THEME")); ct != "" {
		o.Cursor.Theme = ct
	} else if ct := strings.TrimSpace(os.Getenv("XCURSOR_THEME")); ct != "" {
		o.Cursor.Theme = ct
	}
	if cs := strings.TrimSpace(os.Getenv("HYPRCURSOR_SIZE")); cs != "" {
		if n, err := strconv.Atoi(cs); err == nil && n > 0 {
			o.Cursor.Size = n
		}
	} else if cs := strings.TrimSpace(os.Getenv("XCURSOR_SIZE")); cs != "" {
		if n, err := strconv.Atoi(cs); err == nil && n > 0 {
			o.Cursor.Size = n
		}
	}
	for _, fn := range []string{"envs.lua", "hyprland.lua"} {
		if b, err := os.ReadFile(filepath.Join(hyprConfigDir(), fn)); err == nil {
			for _, line := range strings.Split(string(b), "\n") {
				line = strings.TrimSpace(line)
				if strings.HasPrefix(line, "--") {
					continue
				}
				if strings.Contains(line, `"XCURSOR_THEME"`) || strings.Contains(line, `"HYPRCURSOR_THEME"`) {
					parts := strings.Split(line, `"`)
					if len(parts) >= 5 && strings.TrimSpace(parts[3]) != "" {
						o.Cursor.Theme = strings.TrimSpace(parts[3])
					}
				}
				if strings.Contains(line, `"XCURSOR_SIZE"`) || strings.Contains(line, `"HYPRCURSOR_SIZE"`) {
					parts := strings.Split(line, `"`)
					if len(parts) >= 5 {
						if n, err := strconv.Atoi(strings.TrimSpace(parts[3])); err == nil && n > 0 {
							o.Cursor.Size = n
						}
					}
				}
			}
		}
	}
	probeOptBool("misc:middle_click_paste", &o.Input.MiddleClickPaste)
	probeOptBool("gestures:workspace_swipe_invert", &o.Input.SwipeInvert)
	probeOptBool("gestures:workspace_swipe_create_new", &o.Input.SwipeCreateNew)
	probeOptInt("gestures:workspace_swipe_distance", &o.Input.SwipeDistance)

	if o.Apps == nil {
		o.Apps = map[string]string{}
	}
	if out, err := exec.Command("omarchy-default-terminal").Output(); err == nil {
		if t := strings.TrimSpace(string(out)); t != "" {
			o.Apps["terminal"] = t
		}
	}
	if out, err := exec.Command("omarchy-default-browser").Output(); err == nil {
		if b := strings.TrimSpace(string(out)); b != "" {
			if b == "chrome" {
				b = "google-chrome-stable"
			}
			o.Apps["browser"] = b
		}
	}
	if out, err := exec.Command("omarchy-default-editor").Output(); err == nil {
		if e := strings.TrimSpace(string(out)); e != "" {
			term := o.Apps["terminal"]
			if term == "" {
				term = "foot"
			}
			if e == "nvim" || e == "vim" || e == "helix" {
				o.Apps["editor"] = term + " -e " + e
			} else {
				o.Apps["editor"] = e
			}
		}
	}
	if o.Apps["files"] == "" {
		o.Apps["files"] = "nautilus"
	}
	return true
}

func ensureOmarchyHyprlandSourced() {
	if !isOmarchyHost() {
		return
	}
	dir := hyprConfigDir()
	for _, f := range []string{"settings.lua", "settings_window.lua", "rebinds.lua"} {
		fp := filepath.Join(dir, f)
		if _, err := os.Stat(fp); os.IsNotExist(err) {
			_ = os.WriteFile(fp, []byte("-- Generated by Omarchy Settings\n"), 0o644)
		}
	}
	mainLua := filepath.Join(dir, "hyprland.lua")
	b, err := os.ReadFile(mainLua)
	if err != nil {
		return
	}
	txt := string(b)
	var additions []string
	for _, mod := range []string{"settings.lua", "settings_window.lua", "rebinds.lua"} {
		needle := "~/.config/hypr/" + mod
		modName := "hypr." + strings.TrimSuffix(mod, ".lua")
		if !strings.Contains(txt, needle) && !strings.Contains(txt, modName) {
			additions = append(additions, fmt.Sprintf("require(%q)", modName))
		}
	}
	if len(additions) == 0 {
		return
	}
	if !strings.HasSuffix(txt, "\n") {
		txt += "\n"
	}
	txt += "\n-- Omarchy Settings overrides\n" + strings.Join(additions, "\n") + "\n"
	_ = os.WriteFile(mainLua, []byte(txt), 0o644)
}

func syncOmarchyDefaultApps(apps map[string]string) {
	if !isOmarchyHost() || len(apps) == 0 {
		return
	}
	home := os.Getenv("HOME")
	if term := strings.TrimSpace(apps["terminal"]); term != "" {
		fields := strings.Fields(term)
		bin := filepath.Base(fields[0])
		desktopMap := map[string]string{
			"foot":      "foot.desktop",
			"kitty":     "kitty.desktop",
			"alacritty": "Alacritty.desktop",
			"ghostty":   "com.mitchellh.ghostty.desktop",
		}
		if d, ok := desktopMap[bin]; ok {
			p := filepath.Join(home, ".config", "xdg-terminals.list")
			content := "# Terminal emulator preference order for xdg-terminal-exec\n" + d + "\n"
			_ = os.WriteFile(p, []byte(content), 0o644)
		}
	}
	if ed := strings.TrimSpace(apps["editor"]); ed != "" {
		fields := strings.Fields(ed)
		bin := filepath.Base(fields[len(fields)-1])
		p := filepath.Join(home, ".local", "state", "omarchy", "defaults", "editor")
		_ = os.MkdirAll(filepath.Dir(p), 0o755)
		_ = os.WriteFile(p, []byte(bin+"\n"), 0o644)
	}
	if br := strings.TrimSpace(apps["browser"]); br != "" {
		fields := strings.Fields(br)
		bin := filepath.Base(fields[0])
		desktopMap := map[string]string{
			"chromium":             "chromium.desktop",
			"google-chrome-stable": "google-chrome.desktop",
			"google-chrome":        "google-chrome.desktop",
			"chrome":               "google-chrome.desktop",
			"brave":                "brave-browser.desktop",
			"firefox":              "firefox.desktop",
			"zen":                  "zen.desktop",
			"zen-browser":          "zen.desktop",
		}
		if d, ok := desktopMap[bin]; ok {
			cmd := exec.Command("xdg-settings", "set", "default-web-browser", d)
			cmd.Env = append(os.Environ(), "BROWSER=", "XDG_CURRENT_DESKTOP=")
			_ = cmd.Run()
		}
	}
}

type omarchyParsedBind struct {
	Category string
	Chord    string
	Label    string
	Action   string
}

func collectOmarchyBindFiles() []struct {
	Category string
	Path     string
} {
	var out []struct {
		Category string
		Path     string
	}
	sysDir := "/usr/share/omarchy/default/hypr/bindings"
	order := []struct {
		File string
		Cat  string
	}{
		{"applications.lua", "Applications"},
		{"tiling.lua", "Windows & Workspaces"},
		{"utilities.lua", "Shell"},
		{"media.lua", "Media"},
		{"clipboard.lua", "Clipboard"},
		{"dictation.lua", "Utilities"},
	}
	for _, item := range order {
		p := filepath.Join(sysDir, item.File)
		if _, err := os.Stat(p); err == nil {
			out = append(out, struct {
				Category string
				Path     string
			}{item.Cat, p})
		}
	}
	userPath := filepath.Join(hyprConfigDir(), "bindings.lua")
	if _, err := os.Stat(userPath); err == nil {
		out = append(out, struct {
			Category string
			Path     string
		}{"Applications", userPath})
	}
	return out
}

func parseOmarchyLuaBinds() []omarchyParsedBind {
	var all []omarchyParsedBind
	seen := map[string]int{}

	for _, f := range collectOmarchyBindFiles() {
		b, err := os.ReadFile(f.Path)
		if err != nil {
			continue
		}
		binds := extractOBindsFromLua(string(b), f.Category)
		for _, pb := range binds {
			norm := wm.NormChord(pb.Chord)
			if norm == "" {
				continue
			}
			if idx, ok := seen[norm]; ok {
				all[idx] = pb
			} else {
				seen[norm] = len(all)
				all = append(all, pb)
			}
		}
	}
	return all
}

func extractOBindsFromLua(src, category string) []omarchyParsedBind {
	var out []omarchyParsedBind
	lines := strings.Split(src, "\n")
	// Strip single-line comments first while preserving string literals
	var clean strings.Builder
	for _, ln := range lines {
		trim := strings.TrimSpace(ln)
		if strings.HasPrefix(trim, "--") {
			continue
		}
		clean.WriteString(ln)
		clean.WriteByte('\n')
	}
	text := clean.String()
	i := 0
	for i < len(text) {
		idx := strings.Index(text[i:], "o.bind(")
		if idx < 0 {
			break
		}
		start := i + idx + len("o.bind(")
		end := findMatchingParen(text, start)
		if end < 0 {
			break
		}
		inner := text[start:end]
		args := splitTopLevelLuaArgs(inner)
		if len(args) >= 3 {
			chord := unquoteLuaStr(strings.TrimSpace(args[0]))
			label := unquoteLuaStr(strings.TrimSpace(args[1]))
			action := strings.TrimSpace(strings.Join(args[2:], ", "))
			if chord != "" && label != "" && action != "" && !strings.Contains(chord, "..") {
				out = append(out, omarchyParsedBind{
					Category: category,
					Chord:    chord,
					Label:    label,
					Action:   action,
				})
			}
		}
		i = end + 1
	}
	return out
}

func findMatchingParen(s string, pos int) int {
	depth := 1
	inStr := byte(0)
	escaped := false
	for i := pos; i < len(s); i++ {
		ch := s[i]
		if inStr != 0 {
			if escaped {
				escaped = false
				continue
			}
			if ch == '\\' {
				escaped = true
				continue
			}
			if ch == inStr {
				inStr = 0
			}
			continue
		}
		if ch == '"' || ch == '\'' {
			inStr = ch
			continue
		}
		if ch == '(' || ch == '{' || ch == '[' {
			depth++
		} else if ch == ')' || ch == '}' || ch == ']' {
			depth--
			if depth == 0 {
				return i
			}
		}
	}
	return -1
}

func splitTopLevelLuaArgs(s string) []string {
	var args []string
	depth := 0
	inStr := byte(0)
	escaped := false
	last := 0
	for i := 0; i < len(s); i++ {
		ch := s[i]
		if inStr != 0 {
			if escaped {
				escaped = false
				continue
			}
			if ch == '\\' {
				escaped = true
				continue
			}
			if ch == inStr {
				inStr = 0
			}
			continue
		}
		if ch == '"' || ch == '\'' {
			inStr = ch
			continue
		}
		switch ch {
		case '(', '{', '[':
			depth++
		case ')', '}', ']':
			depth--
		case ',':
			if depth == 0 {
				args = append(args, s[last:i])
				last = i + 1
			}
		}
	}
	args = append(args, s[last:])
	return args
}

func unquoteLuaStr(s string) string {
	if len(s) >= 2 && ((s[0] == '"' && s[len(s)-1] == '"') || (s[0] == '\'' && s[len(s)-1] == '\'')) {
		return s[1 : len(s)-1]
	}
	return ""
}

func lookupOmarchyRebind(rebinds map[string]string, def string) (string, bool) {
	if rebinds == nil {
		return "", false
	}
	if to, ok := rebinds[def]; ok {
		if t := strings.TrimSpace(to); t != "" {
			return t, true
		}
	}
	for k, v := range rebinds {
		if wm.NormChord(k) == def {
			if t := strings.TrimSpace(v); t != "" {
				return t, true
			}
		}
	}
	return "", false
}

func buildOmarchyBindRows(o Overrides) []wm.BindRow {
	parsed := parseOmarchyLuaBinds()
	off := wm.DisabledSet(o.KeybindDisabled)
	rows := make([]wm.BindRow, 0, len(parsed)+len(o.Keybinds))
	for i, p := range parsed {
		def := wm.NormChord(p.Chord)
		cur := def
		if to, ok := lookupOmarchyRebind(o.KeybindRebinds, def); ok && to != def {
			cur = to
		}
		row := wm.BindRow{
			ID:         fmt.Sprintf("omarchy.%d", i+1),
			Category:   p.Category,
			Label:      p.Label,
			Keys:       wm.DisplayKeys(cur),
			Default:    def,
			Chord:      cur,
			Kind:       "wm",
			Rebindable: rebindableCombo(def),
			Disabled:   off[def],
		}
		if row.Disabled {
			row.Keys = nil
			row.Chord = ""
		}
		rows = append(rows, row)
	}
	for i, k := range o.Keybinds {
		if row, ok := customRow(i, k); ok {
			rows = append(rows, row)
		}
	}
	return rows
}

func renderOmarchyRebinds(o Overrides) []byte {
	parsed := parseOmarchyLuaBinds()
	byChord := make(map[string]omarchyParsedBind, len(parsed))
	for _, p := range parsed {
		byChord[wm.NormChord(p.Chord)] = p
	}
	off := wm.DisabledSet(o.KeybindDisabled)

	var sb strings.Builder
	sb.WriteString("-- Generated by Omarchy Settings for Omarchy — do not edit by hand.\n")

	for _, p := range parsed {
		norm := wm.NormChord(p.Chord)
		_, isRebound := lookupOmarchyRebind(o.KeybindRebinds, norm)
		if off[norm] || isRebound {
			sb.WriteString(fmt.Sprintf("hl.unbind(%s)\n", luaStr(p.Chord)))
		}
	}
	for _, p := range parsed {
		norm := wm.NormChord(p.Chord)
		if off[norm] {
			continue
		}
		if to, ok := lookupOmarchyRebind(o.KeybindRebinds, norm); ok && to != "" && to != norm {
			sb.WriteString(fmt.Sprintf("o.bind(%s, %s, %s)\n", luaStr(to), luaStr(p.Label), p.Action))
		}
	}
	// Any unbind/rebind whose chord was not in parsed still emits hl.unbind
	for _, raw := range o.KeybindDisabled {
		norm := wm.NormChord(raw)
		if _, ok := byChord[norm]; !ok && norm != "" {
			sb.WriteString(fmt.Sprintf("hl.unbind(%s)\n", luaStr(norm)))
		}
	}
	return []byte(sb.String())
}
