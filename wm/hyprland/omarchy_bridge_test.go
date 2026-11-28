package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func withOmarchyHost(t *testing.T, enabled bool) {
	t.Helper()
	prev := omarchyHostOverride
	v := enabled
	omarchyHostOverride = &v
	t.Cleanup(func() {
		omarchyHostOverride = prev
	})
}

func TestOmarchyEnsureHyprlandSourcedUsesRequireNotHlSource(t *testing.T) {
	withOmarchyHost(t, true)
	tmp := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", tmp)

	hyprDir := filepath.Join(tmp, "hypr")
	if err := os.MkdirAll(hyprDir, 0o755); err != nil {
		t.Fatal(err)
	}
	mainLua := filepath.Join(hyprDir, "hyprland.lua")
	if err := os.WriteFile(mainLua, []byte("require(\"default.hypr.omarchy\")\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	ensureOmarchyHyprlandSourced()

	gotBytes, err := os.ReadFile(mainLua)
	if err != nil {
		t.Fatal(err)
	}
	got := string(gotBytes)

	if strings.Contains(got, "hl.source") {
		t.Fatalf("hyprland.lua must never contain invalid hl.source call:\n%s", got)
	}
	for _, want := range []string{
		`require("hypr.settings")`,
		`require("hypr.settings_window")`,
		`require("hypr.rebinds")`,
	} {
		if !strings.Contains(got, want) {
			t.Errorf("hyprland.lua missing %s:\n%s", want, got)
		}
	}
}

func TestOmarchySettingsWindowLuaUsesPositionalVec2Size(t *testing.T) {
	withOmarchyHost(t, true)

	// Default mode on Omarchy should not emit duplicate window_rule (looknfeel.lua owns default)
	defOut := genSettingsWindowLua(SettingsWindow{Mode: "default", Width: 0.88, Height: 0.88})
	if strings.Contains(defOut, "width =") || strings.Contains(defOut, "hl.window_rule") {
		t.Fatalf("default Omarchy settings_window.lua should be comment-only, got:\n%s", defOut)
	}

	// Custom mode on Omarchy must emit positional 2-element size table, never named width=/height=
	custOut := genSettingsWindowLua(SettingsWindow{Mode: "custom", Width: 0.75, Height: 0.8})
	if strings.Contains(custOut, "width =") || strings.Contains(custOut, "height =") {
		t.Fatalf("custom Omarchy settings_window.lua must not use named width/height in vec2 size:\n%s", custOut)
	}
	wantVec := `size = { "monitor_w * 0.75", "monitor_h * 0.8" }`
	if !strings.Contains(custOut, wantVec) {
		t.Fatalf("custom Omarchy settings_window.lua missing %s:\n%s", wantVec, custOut)
	}
}

func TestOmarchyDefaultOverridesProduceZeroDiffOverlay(t *testing.T) {
	withOmarchyHost(t, true)

	def := defaultOverrides()
	got := genLua(def, true)

	if strings.Contains(got, "hl.config") {
		t.Fatalf("unchanged defaultOverrides on Omarchy must produce 0 hl.config blocks in settings.lua, got:\n%s", got)
	}
	if strings.Contains(got, "col.active_border") {
		t.Fatalf("unchanged defaultOverrides on Omarchy must never override theme border colors, got:\n%s", got)
	}
}

func TestOmarchySolidBorderBlockReadsStateThemePath(t *testing.T) {
	if !strings.Contains(solidBorderBlock, "/omarchy/current/theme/hyprland.lua") {
		t.Fatalf("solidBorderBlock missing Omarchy theme path:\n%s", solidBorderBlock)
	}
	if !strings.Contains(solidBorderBlock, "XDG_STATE_HOME") || !strings.Contains(solidBorderBlock, "/.local/state") {
		t.Fatalf("solidBorderBlock must read from XDG_STATE_HOME / ~/.local/state, got:\n%s", solidBorderBlock)
	}
}

func TestOmarchySpringAnimationEmitsSpringKeyAndCurve(t *testing.T) {
	o := defaultOverrides()
	o.Anim.Items = []AnimItem{
		{Leaf: "windowsMove", Enabled: true, Speed: 4.5, Bezier: "spring:softSpring"},
	}
	got := genAnimBlock(o)
	if strings.Contains(got, `bezier = "spring:`) {
		t.Fatalf("genAnimBlock must not emit invalid bezier = \"spring:...\":\n%s", got)
	}
	if !strings.Contains(got, `hl.curve("softSpring", { type = "spring"`) {
		t.Fatalf("genAnimBlock must define spring curve before referencing it:\n%s", got)
	}
	if !strings.Contains(got, `spring = "softSpring"`) {
		t.Fatalf("genAnimBlock must emit spring = \"softSpring\":\n%s", got)
	}
}

func TestOmarchyProbeOptBoolParsesBoolFieldAndSkipsUnchangedAnims(t *testing.T) {
	withOmarchyHost(t, true)
	oldCtl := ctl
	t.Cleanup(func() { ctl = oldCtl })
	ctl = func(args ...string) ([]byte, error) {
		return []byte(`{"option":"cursor:hide_on_key_press","bool":true,"set":true}`), nil
	}
	var hide bool
	if !probeOptBool("cursor:hide_on_key_press", &hide) || !hide {
		t.Fatalf("probeOptBool failed to parse Hyprland JSON bool field")
	}

	base := defaultOverrides()
	base.Anim.Items = []AnimItem{{Leaf: "windowsMove", Enabled: true, Speed: 4.5, Bezier: "spring:softSpring"}}
	base.Anim.Curves = []AnimCurve{{Name: "velvet", X0: 0.22, Y0: 1.0, X1: 0.36, Y1: 1.0}}
	oldBaseline := omarchyBaseline
	omarchyBaseline = &base
	t.Cleanup(func() { omarchyBaseline = oldBaseline })

	unchanged := defaultOverrides()
	if got := genAnimBlock(unchanged); got != "" {
		t.Fatalf("expected empty genAnimBlock when animations match baseline, got:\n%s", got)
	}
}


