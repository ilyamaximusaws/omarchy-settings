package main

import (
	"fmt"
	"os"
	"strings"
)

type InitSystem string

const (
	Systemd InitSystem = "systemd"
	Runit   InitSystem = "runit"
)

type PackageManager string

const (
	Pacman PackageManager = "pacman"
)

// Init names the init system this boot runs. The QML only needs a stable name;
// empty means it could not be determined and the UI stays degraded.
func (a *App) Init() (InitSystem, error) {
	if override := a.getenv("OMARCHY_SETTINGS_HOST_INIT"); override != "" {
		switch InitSystem(override) {
		case Systemd, Runit:
			return InitSystem(override), nil
		default:
			return "", fmt.Errorf("invalid OMARCHY_SETTINGS_HOST_INIT %q", override)
		}
	}
	if info, err := os.Stat(a.cfg.SystemdRuntimeDir); err == nil && info.IsDir() {
		return Systemd, nil
	}
	return Runit, nil
}

// PackageManager names the package manager drives installs on this host.
func (a *App) PackageManager() (PackageManager, error) {
	if override := a.getenv("OMARCHY_SETTINGS_HOST_PKGMGR"); override != "" {
		if PackageManager(override) != Pacman {
			return "", fmt.Errorf("invalid OMARCHY_SETTINGS_HOST_PKGMGR %q", override)
		}
		return Pacman, nil
	}
	if a.cfg.Runner.LookPath("pacman") {
		return Pacman, nil
	}
	return "", fmt.Errorf("no supported package manager found")
}

// Snapshots reports whether this host can roll updates back with snapper.
func (a *App) Snapshots() (bool, string) {
	if !a.cfg.Runner.LookPath("snapper") {
		return false, "Snapshots need snapper, which is not installed."
	}
	if info, err := os.Stat(a.cfg.SnapperRootConfig); err != nil || info.IsDir() {
		return false, "Snapshots need a snapper configuration for /, which is not set up."
	}
	return true, ""
}

// SnapshotPreview names the subvolume this boot looks at, set by a snapshot
// boot menu, or "" for an ordinary boot.
func (a *App) SnapshotPreview() string {
	data, err := os.ReadFile(a.cfg.ProcCmdline)
	if err != nil {
		return ""
	}
	for _, field := range strings.Fields(string(data)) {
		for _, key := range []string{"rd.omarchy-settings.preview=", "rd.ryoku.preview="} {
			if value, ok := strings.CutPrefix(field, key); ok {
				return value
			}
		}
	}
	return ""
}
