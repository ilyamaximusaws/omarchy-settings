// Package main is the host seam for Omarchy Settings: the privileged data
// plane the QML front end shells out to for things the user session cannot do
// on its own (local accounts, host capabilities, package facts).
package main

import (
	"bytes"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"syscall"
	"time"
)

const (
	ExitOK          = 0
	ExitFailure     = 1
	ExitUsage       = 2
	ExitFalse       = 3
	ExitAbsent      = 4
	ExitNotProvided = 5
)

// Command describes one child process the host seam runs.
type Command struct {
	Name   string
	Args   []string
	Env    []string
	Stdin  io.Reader
	Stdout io.Writer
	Stderr io.Writer
}

// Result is what a finished child process leaves behind. Output carries the
// captured standard output, so callers can inspect a query's answer.
type Result struct {
	Code   int
	Output string
	PID    int
}

// Runner runs child processes, so tests can stand in for the real system.
type Runner interface {
	Run(Command) Result
	LookPath(string) bool
}

type execRunner struct{}

func (execRunner) LookPath(name string) bool {
	_, err := exec.LookPath(name)
	return err == nil
}

func (execRunner) Run(spec Command) Result {
	cmd := exec.Command(spec.Name, spec.Args...)
	if spec.Env != nil {
		cmd.Env = append(os.Environ(), spec.Env...)
	}
	if spec.Stdin != nil {
		cmd.Stdin = spec.Stdin
	} else {
		cmd.Stdin = os.Stdin
	}
	if spec.Stderr != nil {
		cmd.Stderr = spec.Stderr
	} else {
		cmd.Stderr = io.Discard
	}

	stdout := &bytes.Buffer{}
	cmd.Stdout = stdout
	err := cmd.Run()

	if spec.Stdout != nil {
		_, _ = spec.Stdout.Write(stdout.Bytes())
	}

	result := Result{Output: stdout.String()}
	if err != nil {
		if exitErr, ok := err.(*exec.ExitError); ok {
			result.Code = exitErr.ExitCode()
			if result.Code < 0 {
				result.Code = ExitFailure
			}
			return result
		}
		if _, ok := err.(*exec.Error); ok {
			return Result{Code: 127}
		}
		return Result{Code: ExitFailure}
	}
	return result
}

// Config holds the paths and seams the host logic reads. Every path can be
// overridden, so the whole program can be exercised without touching /etc.
type Config struct {
	Stdin  io.Reader
	Stdout io.Writer
	Stderr io.Writer
	Runner Runner
	UID    int
	Now    func() time.Time

	PasswdPath        string
	GroupPath         string
	HomeRoot          string
	SkeletonDir       string
	SnapperRootConfig string
	SystemdRuntimeDir string
	ProcCmdline       string

	NetworkKillMarker string
	WifiBackendConf   string
	ZoneinfoDir       string
	VconsolePath      string
}

type App struct {
	cfg Config
}

func envOr(key, fallback string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return fallback
}

func newApp() *App {
	return &App{cfg: Config{
		Stdin:             os.Stdin,
		Stdout:            os.Stdout,
		Stderr:            os.Stderr,
		Runner:            execRunner{},
		UID:               os.Getuid(),
		Now:               time.Now,
		PasswdPath:        envOr("OMARCHY_SETTINGS_HOST_PASSWD", "/etc/passwd"),
		GroupPath:         envOr("OMARCHY_SETTINGS_HOST_GROUP", "/etc/group"),
		HomeRoot:          envOr("OMARCHY_SETTINGS_HOST_HOME_ROOT", "/home"),
		SkeletonDir:       envOr("OMARCHY_SETTINGS_HOST_SKEL", "/etc/skel"),
		SnapperRootConfig: envOr("OMARCHY_SETTINGS_HOST_SNAPPER_CONFIG", "/etc/snapper/configs/root"),
		SystemdRuntimeDir: envOr("OMARCHY_SETTINGS_HOST_SYSTEMD_RUNTIME", "/run/systemd/system"),
		ProcCmdline:       envOr("OMARCHY_SETTINGS_HOST_PROC_CMDLINE", "/proc/cmdline"),

		NetworkKillMarker: envOr("OMARCHY_SETTINGS_HOST_KILL_MARKER", "/var/lib/omarchy-settings/network-kill-switch.enabled"),
		WifiBackendConf:   envOr("OMARCHY_SETTINGS_HOST_WIFI_CONF", "/etc/NetworkManager/conf.d/wifi-backend.conf"),
		ZoneinfoDir:       envOr("OMARCHY_SETTINGS_HOST_ZONEINFO", "/usr/share/zoneinfo"),
		VconsolePath:      envOr("OMARCHY_SETTINGS_HOST_VCONSOLE", "/etc/vconsole.conf"),
	}}
}

func (a *App) getenv(key string) string {
	return os.Getenv(key)
}

// fail reports a plain, human readable reason on standard error.
func (a *App) failf(format string, args ...any) int {
	fmt.Fprintf(a.cfg.Stderr, "omarchy-settings-host: "+format+"\n", args...)
	return ExitFailure
}

// run is the unfiltered helper for verbs that stream to the caller.
func (a *App) run(name string, args ...string) Result {
	return a.cfg.Runner.Run(Command{
		Name:   name,
		Args:   args,
		Stdin:  a.cfg.Stdin,
		Stdout: a.cfg.Stdout,
		Stderr: a.cfg.Stderr,
	})
}

// escalate re-runs this same binary as root through polkit. pkexec needs a
// running polkit agent in the session; without one the prompt never appears.
func (a *App) escalate(args ...string) Result {
	exe, err := os.Executable()
	if err != nil {
		exe = "omarchy-settings-host"
	}
	return a.run("pkexec", append([]string{exe}, args...)...)
}

func commandExit(result Result) int {
	return result.Code
}

// replaceFile writes content through a same-directory temporary file, so a
// reader never sees a half written config.
func replaceFile(path, content string, perm os.FileMode) error {
	info, err := os.Stat(path)
	if err != nil {
		return err
	}
	dir := filepath.Dir(path)
	tmp, err := os.CreateTemp(dir, "."+filepath.Base(path)+".*")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	if _, err := tmp.WriteString(content); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Chmod(perm); err != nil {
		tmp.Close()
		return err
	}
	if stat, ok := info.Sys().(*syscall.Stat_t); ok {
		_ = tmp.Chown(int(stat.Uid), int(stat.Gid))
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), path)
}

func atoiOrZero(value string) int {
	parsed, err := strconv.Atoi(value)
	if err != nil {
		return 0
	}
	return parsed
}
