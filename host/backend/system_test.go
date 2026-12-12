package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestSvcReportsMissingUnitWithExitFour(t *testing.T) {
	cfg, stdout := testFixture(t, fixturePasswd, fixtureGroup)
	cfg.UID = 0
	cfg.Runner = fakeRunner{
		paths: map[string]bool{"systemctl": true},
		outputs: map[string]Result{
			"systemctl --system show -p LoadState --value omarchy-settings-shell": {Code: 0, Output: "not-found\n"},
		},
	}
	a := &App{cfg: cfg}

	if code := a.Svc([]string{"restart", "omarchy-settings-shell"}); code != ExitAbsent {
		t.Fatalf("missing unit exited %d, want %d", code, ExitAbsent)
	}
	if stdout.Len() != 0 {
		t.Errorf("a missing unit wrote %q, want nothing", stdout.String())
	}
}

func TestSvcRunsSystemctlForLoadedUnit(t *testing.T) {
	cfg, _ := testFixture(t, fixturePasswd, fixtureGroup)
	cfg.UID = 0
	runner := &recordingRunner{
		inner: fakeRunner{
			paths: map[string]bool{"systemctl": true},
			outputs: map[string]Result{
				"systemctl --system show -p LoadState --value bluetooth": {Code: 0, Output: "loaded\n"},
			},
		},
	}
	cfg.Runner = runner
	a := &App{cfg: cfg}

	if code := a.Svc([]string{"--system", "enable", "--now", "bluetooth"}); code != ExitOK {
		t.Fatalf("enable exited %d", code)
	}
	if runner.last != "systemctl --system enable --now bluetooth" {
		t.Errorf("ran %q, want enable --now in that order", runner.last)
	}
}

func TestSvcEscalatesPrivilegedVerbWhenNotRoot(t *testing.T) {
	cfg, _ := testFixture(t, fixturePasswd, fixtureGroup)
	cfg.UID = 1000
	runner := &recordingRunner{
		inner: fakeRunner{
			paths: map[string]bool{"systemctl": true},
			outputs: map[string]Result{
				"systemctl --system show -p LoadState --value bluetooth": {Code: 0, Output: "loaded\n"},
			},
		},
	}
	cfg.Runner = runner
	a := &App{cfg: cfg}

	if code := a.Svc([]string{"restart", "bluetooth"}); code != ExitOK {
		t.Fatalf("restart exited %d", code)
	}
	if !strings.HasPrefix(runner.last, "pkexec ") || !strings.HasSuffix(runner.last, " svc restart bluetooth") {
		t.Errorf("ran %q, want a pkexec escalation of the same verb", runner.last)
	}
}

func TestTimeZoneIsReadFromTimedatectl(t *testing.T) {
	cfg, stdout := testFixture(t, fixturePasswd, fixtureGroup)
	cfg.Runner = fakeRunner{
		paths: map[string]bool{"timedatectl": true},
		outputs: map[string]Result{
			"timedatectl show -p Timezone --value": {Code: 0, Output: "Europe/Moscow\n"},
		},
	}
	a := &App{cfg: cfg}

	if code := a.Time([]string{"zone"}); code != ExitOK {
		t.Fatalf("time zone exited %d", code)
	}
	if strings.TrimSpace(stdout.String()) != "Europe/Moscow" {
		t.Errorf("printed %q", stdout.String())
	}
}

func TestTimeSetZoneValidatesName(t *testing.T) {
	cfg, _ := testFixture(t, fixturePasswd, fixtureGroup)
	zoneinfo := t.TempDir()
	if err := os.MkdirAll(filepath.Join(zoneinfo, "Europe"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(zoneinfo, "Europe", "Moscow"), []byte("TZif"), 0o644); err != nil {
		t.Fatal(err)
	}
	cfg.ZoneinfoDir = zoneinfo
	cfg.UID = 1000
	cfg.Runner = fakeRunner{}
	a := &App{cfg: cfg}

	if code := a.Time([]string{"set-zone", "Europe/Moscow"}); code != ExitOK {
		t.Fatalf("valid zone exited %d", code)
	}
	for _, zone := range []string{"Europe/Nowhere", "../etc/passwd", "/etc/passwd", "Europe"} {
		if code := a.Time([]string{"set-zone", zone}); code == ExitOK {
			t.Errorf("%q was accepted", zone)
		}
	}
}

func TestWifiBackendDefaultsAndReadsDropIn(t *testing.T) {
	cfg, stdout := testFixture(t, fixturePasswd, fixtureGroup)
	cfg.WifiBackendConf = filepath.Join(t.TempDir(), "wifi-backend.conf")
	cfg.Runner = fakeRunner{}
	a := &App{cfg: cfg}

	if code := a.WifiBackend([]string{"get"}); code != ExitOK {
		t.Fatalf("get exited %d", code)
	}
	if strings.TrimSpace(stdout.String()) != "wpa_supplicant" {
		t.Errorf("default backend = %q, want wpa_supplicant", stdout.String())
	}

	if err := os.WriteFile(cfg.WifiBackendConf, []byte("[device]\nwifi.backend=iwd\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	stdout.Reset()
	if code := a.WifiBackend([]string{"get"}); code != ExitOK {
		t.Fatalf("get exited %d", code)
	}
	if strings.TrimSpace(stdout.String()) != "iwd" {
		t.Errorf("backend = %q, want iwd", stdout.String())
	}
}

func TestWifiBackendRefusesUninstalledSupplicant(t *testing.T) {
	cfg, _ := testFixture(t, fixturePasswd, fixtureGroup)
	cfg.WifiBackendConf = filepath.Join(t.TempDir(), "wifi-backend.conf")
	cfg.Runner = fakeRunner{paths: map[string]bool{"wpa_supplicant": true}}
	a := &App{cfg: cfg}

	if code := a.WifiBackend([]string{"set", "iwd"}); code != ExitFailure {
		t.Fatalf("set iwd without iwd installed exited %d, want failure", code)
	}
	if _, err := os.Stat(cfg.WifiBackendConf); err == nil {
		t.Errorf("the drop-in was written even though the switch was refused")
	}
}

func TestKillStatusIsOffWithoutMarkerOrTable(t *testing.T) {
	cfg, stdout := testFixture(t, fixturePasswd, fixtureGroup)
	cfg.UID = 1000
	cfg.NetworkKillMarker = filepath.Join(t.TempDir(), "kill.enabled")
	// the marker is what a non root caller can read: no marker means no prompt
	cfg.Runner = fakeRunner{}
	a := &App{cfg: cfg}

	if code := a.NetworkKill([]string{"status"}); code != ExitOK {
		t.Fatalf("status exited %d", code)
	}
	if strings.TrimSpace(stdout.String()) != "off" {
		t.Errorf("status = %q, want off", stdout.String())
	}
}

func TestWriteConsoleKeymapKeepsOtherKeys(t *testing.T) {
	path := filepath.Join(t.TempDir(), "vconsole.conf")
	original := "KEYMAP=us\nFONT=default8x16\nXKBLAYOUT=us,ru\n"
	if err := os.WriteFile(path, []byte(original), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := writeConsoleKeymap(path, "ru"); err != nil {
		t.Fatalf("write: %v", err)
	}
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	content := string(data)
	for _, want := range []string{"KEYMAP=ru", "FONT=default8x16", "XKBLAYOUT=us,ru"} {
		if !strings.Contains(content, want) {
			t.Errorf("vconsole.conf lost %q: %s", want, content)
		}
	}
	if strings.Count(content, "KEYMAP=") != 1 {
		t.Errorf("KEYMAP was written more than once: %s", content)
	}
}

func TestWriteConsoleKeymapAppendsWhenMissing(t *testing.T) {
	path := filepath.Join(t.TempDir(), "vconsole.conf")
	if err := writeConsoleKeymap(path, "ru"); err != nil {
		t.Fatalf("write: %v", err)
	}
	data, _ := os.ReadFile(path)
	if string(data) != "KEYMAP=ru\n" {
		t.Errorf("content = %q", data)
	}
}

// recordingRunner remembers the last command line, so a test can assert which
// process actually ran (systemctl, or the pkexec escalation of it).
type recordingRunner struct {
	inner fakeRunner
	last  string
}

func (r *recordingRunner) LookPath(name string) bool { return r.inner.LookPath(name) }

func (r *recordingRunner) Run(spec Command) Result {
	r.last = strings.Join(append([]string{spec.Name}, spec.Args...), " ")
	return r.inner.Run(spec)
}
