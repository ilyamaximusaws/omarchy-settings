package main

import (
	"bytes"
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// fakeRunner stands in for the system: it answers which commands exist and
// scripts the output of queries, so the account logic is tested without
// touching real accounts.
type fakeRunner struct {
	paths   map[string]bool
	outputs map[string]Result
}

func (f fakeRunner) LookPath(name string) bool { return f.paths[name] }

func (f fakeRunner) Run(spec Command) Result {
	key := strings.Join(append([]string{spec.Name}, spec.Args...), " ")
	result := Result{Code: 0}
	if scripted, ok := f.outputs[key]; ok {
		result = scripted
	}
	// execRunner copies captured output to the caller's writer; the fake does
	// the same so verbs that stream (time zone, systemctl status) are testable.
	if spec.Stdout != nil && result.Output != "" {
		_, _ = spec.Stdout.Write([]byte(result.Output))
	}
	return result
}

func testFixture(t *testing.T, passwd, group string) (Config, *bytes.Buffer) {
	t.Helper()
	dir := t.TempDir()
	passwdPath := filepath.Join(dir, "passwd")
	groupPath := filepath.Join(dir, "group")
	if err := os.WriteFile(passwdPath, []byte(passwd), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(groupPath, []byte(group), 0o644); err != nil {
		t.Fatal(err)
	}
	systemdDir := filepath.Join(dir, "systemd")
	if err := os.Mkdir(systemdDir, 0o755); err != nil {
		t.Fatal(err)
	}
	homeRoot := filepath.Join(dir, "home")
	if err := os.Mkdir(homeRoot, 0o755); err != nil {
		t.Fatal(err)
	}
	stdout := &bytes.Buffer{}
	cfg := Config{
		Stdin:             strings.NewReader(""),
		Stdout:            stdout,
		Stderr:            io.Discard,
		UID:               1000,
		Now:               func() time.Time { return time.Unix(0, 0) },
		PasswdPath:        passwdPath,
		GroupPath:         groupPath,
		HomeRoot:          homeRoot,
		SkeletonDir:       filepath.Join(dir, "skel"),
		SnapperRootConfig: filepath.Join(dir, "snapper-root"),
		SystemdRuntimeDir: systemdDir,
		ProcCmdline:       filepath.Join(dir, "cmdline"),
	}
	return cfg, stdout
}

const fixturePasswd = `root:x:0:0:root:/root:/bin/bash
admin:x:1000:1000:Ilya:/home/admin:/bin/bash
sam:x:1001:1001:Sam Rivera:/home/sam:/bin/bash
greeter:x:1002:1002::/home/greeter:/usr/bin/nologin
`

const fixtureGroup = `root:x:0:
wheel:x:998:admin
input:x:996:admin
video:x:995:admin
audio:x:993:admin
kvm:x:992:
docker:x:991:
admin:x:1000:
sam:x:1001:
`

func TestUsersListReportsRolesAndPermissions(t *testing.T) {
	cfg, stdout := testFixture(t, fixturePasswd, fixtureGroup)
	cfg.Runner = fakeRunner{
		paths: map[string]bool{"btrfs": false},
		outputs: map[string]Result{
			"loginctl list-users --no-legend --no-pager": {Code: 0, Output: " 1000 admin seat0 tty2\n"},
		},
	}
	a := &App{cfg: cfg}

	if code := a.Users([]string{"list"}); code != ExitOK {
		t.Fatalf("users list exited %d, want %d", code, ExitOK)
	}

	var value usersList
	if err := json.Unmarshal(stdout.Bytes(), &value); err != nil {
		t.Fatalf("decode list: %v (%s)", err, stdout.String())
	}
	if value.Self != "admin" {
		t.Errorf("self = %q, want admin", value.Self)
	}
	// greeter logs in through nologin, so only admin and sam are human accounts.
	if len(value.Users) != 2 {
		t.Fatalf("listed %d users, want 2: %+v", len(value.Users), value.Users)
	}
	admin := value.Users[0]
	if admin.Name != "admin" || admin.Role != "admin" {
		t.Errorf("admin listed as %+v", admin)
	}
	sam := value.Users[1]
	if sam.Name != "sam" || sam.Role != "standard" || sam.FullName != "Sam Rivera" {
		t.Errorf("sam listed as %+v", sam)
	}
	if !admin.LoggedIn || sam.LoggedIn {
		t.Errorf("signed-in flags = admin %v, sam %v", admin.LoggedIn, sam.LoggedIn)
	}
	if strings.Join(admin.Permissions, ",") != "admin,devices,audio" {
		t.Errorf("admin permissions = %v", admin.Permissions)
	}
	if len(sam.Permissions) != 0 {
		t.Errorf("sam permissions = %v, want none", sam.Permissions)
	}
	if admin.Storage.Supported {
		t.Errorf("storage reported as supported without Btrfs")
	}
}

func TestUsersCapabilityNamesTheMissingTool(t *testing.T) {
	cfg, stdout := testFixture(t, fixturePasswd, fixtureGroup)
	cfg.Runner = fakeRunner{paths: map[string]bool{}}
	a := &App{cfg: cfg}

	if code := a.Users([]string{"caps"}); code != ExitOK {
		t.Fatalf("users caps exited %d", code)
	}
	var value usersCapability
	if err := json.Unmarshal(stdout.Bytes(), &value); err != nil {
		t.Fatalf("decode caps: %v", err)
	}
	if value.Supported {
		t.Errorf("account editing reported as supported without useradd")
	}
	if !strings.Contains(value.Reason, "chpasswd") {
		t.Errorf("reason = %q, want the missing tool named", value.Reason)
	}
}

func TestUsersCapabilityReportsSupportedTools(t *testing.T) {
	cfg, stdout := testFixture(t, fixturePasswd, fixtureGroup)
	cfg.Runner = fakeRunner{paths: map[string]bool{
		"chpasswd": true, "gpasswd": true, "useradd": true, "userdel": true, "usermod": true,
	}}
	a := &App{cfg: cfg}

	if code := a.Users([]string{"caps"}); code != ExitOK {
		t.Fatalf("users caps exited %d", code)
	}
	var value usersCapability
	if err := json.Unmarshal(stdout.Bytes(), &value); err != nil {
		t.Fatalf("decode caps: %v", err)
	}
	if !value.Supported {
		t.Fatalf("unsupported: %s", value.Reason)
	}
	if len(value.Permissions) != 5 {
		t.Fatalf("permisssions = %+v, want the five known specs", value.Permissions)
	}
	if value.Permissions[1].ID != "devices" || len(value.Permissions[1].Groups) != 2 {
		t.Errorf("devices permission = %+v, want the two groups the fixture defines", value.Permissions[1])
	}
}

func TestMutationVerbsNeedRoot(t *testing.T) {
	cfg, stdout := testFixture(t, fixturePasswd, fixtureGroup)
	cfg.UID = 1000
	cfg.Runner = fakeRunner{paths: map[string]bool{}}
	a := &App{cfg: cfg}

	code := a.Users([]string{"set-role", "sam", "admin"})
	if code != ExitFailure {
		t.Fatalf("set-role as a user exited %d, want %d", code, ExitFailure)
	}
	var value map[string]string
	if err := json.Unmarshal(stdout.Bytes(), &value); err != nil {
		t.Fatalf("decode error document: %v", err)
	}
	if !strings.Contains(value["error"], "Administrator authentication is required") {
		t.Errorf("error = %q", value["error"])
	}
}

func TestParseUsersAdd(t *testing.T) {
	name, fullName, role, permissions, limit, err := parseUsersAdd([]string{
		"sam", "--full-name", "Sam Rivera", "--role", "standard",
		"--perm", "audio", "--limit", "1073741824",
	})
	if err != nil {
		t.Fatalf("parse: %v", err)
	}
	if name != "sam" || fullName != "Sam Rivera" || role != "standard" {
		t.Errorf("parsed %q %q %q", name, fullName, role)
	}
	if len(permissions) != 1 || permissions[0] != "audio" {
		t.Errorf("permissions = %v", permissions)
	}
	if limit != 1073741824 {
		t.Errorf("limit = %d", limit)
	}

	if _, _, _, _, _, err := parseUsersAdd([]string{"sam", "--role", "standard"}); err == nil {
		t.Errorf("a missing --full-name was accepted")
	}
	if _, _, _, _, _, err := parseUsersAdd([]string{"sam", "--full-name", "Sam", "--role", "root"}); err == nil {
		t.Errorf("an unknown role was accepted")
	}
	if _, _, _, _, _, err := parseUsersAdd([]string{"sam", "--full-name", "Sam, the a", "--role", "standard"}); err == nil {
		t.Errorf("a comma in the full name was accepted")
	}
}

func TestValidateNewUsername(t *testing.T) {
	users, _, err := loadAccountDB(writeTemp(t, "passwd", fixturePasswd), writeTemp(t, "group", fixtureGroup))
	if err != nil {
		t.Fatalf("load fixture: %v", err)
	}
	for _, name := range []string{"Sam", "1sam", "sam:", "root", "admin", strings.Repeat("a", 33)} {
		if err := validateNewUsername(name, users); err == nil {
			t.Errorf("%q was accepted", name)
		}
	}
	if err := validateNewUsername("sam.rivera-2", users); err == nil {
		// a dot is not in the accepted alphabet, so this must be rejected too
		t.Errorf("a dot was accepted")
	}
	if err := validateNewUsername("sam_rivera-2", users); err != nil {
		t.Errorf("a plain name was rejected: %v", err)
	}
}

func writeTemp(t *testing.T, name, content string) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), name)
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
	return path
}
