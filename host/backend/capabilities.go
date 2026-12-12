package main

import (
	"encoding/json"
	"fmt"
)

type capability struct {
	Supported bool   `json:"supported"`
	Reason    string `json:"reason"`
}

type hostCapabilities struct {
	PackageManager PackageManager  `json:"packageManager"`
	Init           InitSystem      `json:"init"`
	Snapshots      capability      `json:"snapshots"`
	AUR            capability      `json:"aur"`
	Users          usersCapability `json:"users"`
}

// Capabilities is the one JSON document the front end reads at start: which
// package manager and init this host runs, and what each optional area of the
// UI may offer. A failure here leaves the UI degraded, so it never fails on a
// missing optional tool.
func (a *App) Capabilities() int {
	manager, err := a.PackageManager()
	if err != nil {
		return a.failf("%v", err)
	}
	init, err := a.Init()
	if err != nil {
		return a.failf("%v", err)
	}

	snapshots, snapshotReason := a.Snapshots()
	if preview := a.SnapshotPreview(); preview != "" {
		snapshots = false
		snapshotReason = fmt.Sprintf("This boot reads %s read-only; snapshots are unavailable here.", preview)
	}

	aur := capability{Supported: manager == Pacman}
	if !aur.Supported {
		aur.Reason = "The AUR is an Arch Linux service; this host installs from a different package manager."
	}

	value := hostCapabilities{
		PackageManager: manager,
		Init:           init,
		Snapshots:      capability{Supported: snapshots, Reason: snapshotReason},
		AUR:            aur,
		Users:          a.usersCapability(),
	}

	if err := json.NewEncoder(a.cfg.Stdout).Encode(value); err != nil {
		return a.failf("encode capabilities: %v", err)
	}
	return ExitOK
}
