package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
)

// fontRunCalls records the owner commands a patch would run, so the routing is
// asserted without touching the real desktop.
type fontRunCalls struct {
	calls []string
	out   map[string]string
	err   map[string]error
}

func (f *fontRunCalls) run(name string, args ...string) (string, error) {
	call := name
	for _, a := range args {
		call += " " + a
	}
	f.calls = append(f.calls, call)
	if f.err != nil {
		if err, ok := f.err[call]; ok {
			return "", err
		}
	}
	if f.out != nil {
		return f.out[call], nil
	}
	return "", nil
}

func withFontRun(t *testing.T, fake *fontRunCalls) {
	t.Helper()
	previous := omarchyFontRun
	omarchyFontRun = fake.run
	t.Cleanup(func() { omarchyFontRun = previous })
}

func withShellToml(t *testing.T, content string) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "shell.toml")
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
	t.Setenv("OMARCHY_SETTINGS_SHELL_TOML", path)
	return path
}

func TestTextSizeReadsTheFontSectionOnly(t *testing.T) {
	withShellToml(t, `# user overrides
[bar]
size-horizontal = 30
base-size = 99

[font]
base-size = 14

[other]
base-size = 3
`)
	px, ok := omarchyTextSizePx()
	if !ok || px != 14 {
		t.Fatalf("px = %d ok = %v, want 14", px, ok)
	}
}

func TestTextSizeClampsIntoOmmarchyRange(t *testing.T) {
	withShellToml(t, "[font]\nbase-size = 30\n")
	if px, ok := omarchyTextSizePx(); !ok || px != textSizeMaxPx {
		t.Fatalf("px = %d ok = %v, want the 20px ceiling", px, ok)
	}
	withShellToml(t, "[font]\nbase-size = 2\n")
	if px, ok := omarchyTextSizePx(); !ok || px != textSizeMinPx {
		t.Fatalf("px = %d ok = %v, want the 9px floor", px, ok)
	}
}

func TestTextSizeMissingSectionIsNotAnAnswer(t *testing.T) {
	withShellToml(t, "[bar]\nsize-horizontal = 30\n")
	if _, ok := omarchyTextSizePx(); ok {
		t.Fatalf("an absent [font] base-size was read as a value")
	}
}

func TestOverlayServesLiveTypography(t *testing.T) {
	withShellToml(t, "[font]\nbase-size = 16\n")
	fake := &fontRunCalls{out: map[string]string{"omarchy-font-current": "Maple Mono NF"}}
	withFontRun(t, fake)

	raw := map[string]any{}
	omarchyOverlayFontSettings(raw)

	if raw["terminalFontFamily"] != "Maple Mono NF" {
		t.Errorf("family = %v", raw["terminalFontFamily"])
	}
	if raw["fontScale"] != 1.333 {
		t.Errorf("fontScale = %v, want 16/12", raw["fontScale"])
	}
	if raw["fontSize"] != 16.0 {
		t.Errorf("fontSize = %v, want the 16px base size", raw["fontSize"])
	}
}

func TestFontPatchRoutesWritesToOmarchy(t *testing.T) {
	withShellToml(t, "[font]\nbase-size = 12\n")
	fake := &fontRunCalls{}
	withFontRun(t, fake)

	cases := []struct {
		path  string
		value string
		want  string
	}{
		{"terminalFontFamily", `"JetBrainsMono Nerd Font"`, "omarchy-font-set JetBrainsMono Nerd Font"},
		{"fontSize", `9`, "omarchy-display-text-size 9"},
		{"fontSize", `15`, "omarchy-display-text-size 15"},
		{"fontSize", `16`, "omarchy-display-text-size 16"},
		{"fontScale", `1.5`, "omarchy-display-text-size 18"},
		{"fontScale", `0.5`, "omarchy-display-text-size 9"},
	}
	for _, c := range cases {
		fake.calls = nil
		handled, err := omarchyFontPatch(c.path, json.RawMessage(c.value))
		if !handled {
			t.Fatalf("%s was not handled", c.path)
		}
		if err != nil {
			t.Fatalf("%s: %v", c.path, err)
		}
		if len(fake.calls) != 1 || fake.calls[0] != c.want {
			t.Errorf("%s %s ran %v, want %q", c.path, c.value, fake.calls, c.want)
		}
	}
}

func TestFontPatchRefusesWhatOmarchyCannotStore(t *testing.T) {
	withShellToml(t, "[font]\nbase-size = 12\n")
	withFontRun(t, &fontRunCalls{})

	if handled, err := omarchyFontPatch("fontFamily", json.RawMessage(`"Liberation Sans"`)); !handled || err == nil {
		t.Fatalf("a proportional family was accepted (handled %v, err %v)", handled, err)
	}
	if handled, err := omarchyFontPatch("terminalFontFamily", json.RawMessage(`""`)); !handled || err == nil {
		t.Fatalf("an empty family was accepted (handled %v, err %v)", handled, err)
	}
	if handled, err := omarchyFontPatch("barStyle", json.RawMessage(`"nomarchy"`)); handled || err != nil {
		t.Fatalf("barStyle was claimed by the font owner")
	}
}

func TestFontPatchReportsOwnerFailure(t *testing.T) {
	withShellToml(t, "[font]\nbase-size = 12\n")
	fake := &fontRunCalls{err: map[string]error{
		"omarchy-font-set Nope Font": os.ErrNotExist,
	}}
	withFontRun(t, fake)

	if handled, err := omarchyFontPatch("terminalFontFamily", json.RawMessage(`"Nope Font"`)); !handled || err == nil {
		t.Fatalf("a failing owner command was reported as success (handled %v, err %v)", handled, err)
	}
}
