package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

const (
	killSwitchTable = "omarchy_kill_switch"
	wifiBackendIWD  = "iwd"
	wifiBackendWPA  = "wpa_supplicant"
	wifiBackendFile = "# Managed by omarchy-settings-host (Settings -> Connections).\n" +
		"# iwd is the leaner supplicant; wpa_supplicant handles the WPA3-SAE\n" +
		"# networks (phone hotspots) that iwd cannot associate with.\n" +
		"[device]\n" +
		"wifi.backend=%s\n"
)

// Network is the Connections page seam: the kill switch and the
// NetworkManager Wi-Fi backend.
func (a *App) Network(args []string) int {
	if len(args) < 2 {
		return a.failf("use network kill <status|on|off> or network wifi-backend <get|set>")
	}
	switch args[0] {
	case "kill":
		return a.NetworkKill(args[1:])
	case "wifi-backend":
		return a.WifiBackend(args[1:])
	default:
		return a.failf("unknown network action %q", args[0])
	}
}

// NetworkKill turns the whole network off except loopback, or reports whether
// it is off. The state marker is the source of truth across boots; the table
// itself is what actually drops packets.
func (a *App) NetworkKill(args []string) int {
	if len(args) != 1 {
		return a.failf("use network kill <status|on|off>")
	}
	switch args[0] {
	case "status":
		return a.killStatus()
	case "on":
		if a.cfg.UID != 0 {
			return commandExit(a.escalate("network", "kill", "on"))
		}
		return a.killOn()
	case "off":
		if a.cfg.UID != 0 {
			return commandExit(a.escalate("network", "kill", "off"))
		}
		return a.killOff()
	default:
		return a.failf("use network kill <status|on|off>")
	}
}

// killStatus answers without escalating when the switch is plainly off, which
// is the common case: nft needs root to be asked, and a polkit prompt for a
// read that returns "off" would be noise.
func (a *App) killStatus() int {
	armed := a.killMarkerExists()
	if a.cfg.UID != 0 {
		if !armed {
			fmt.Fprintln(a.cfg.Stdout, "off")
			return ExitOK
		}
		return commandExit(a.escalate("network", "kill", "status"))
	}
	table := a.killTablePresent()
	switch {
	case armed && table:
		fmt.Fprintln(a.cfg.Stdout, "on")
	case !armed && !table:
		fmt.Fprintln(a.cfg.Stdout, "off")
	case armed:
		fmt.Fprintln(a.cfg.Stdout, "armed")
	default:
		fmt.Fprintln(a.cfg.Stdout, "blocked")
	}
	return ExitOK
}

func (a *App) killOn() int {
	if !a.cfg.Runner.LookPath("nft") {
		return a.failf("nftables is not installed, so the network kill switch is unavailable")
	}
	if !a.cfg.Runner.LookPath("nmcli") {
		return a.failf("nmcli is not installed, so NetworkManager cannot be taken offline")
	}
	// The marker goes down first: a power loss mid-transition then leaves the
	// table armed at the next boot rather than NetworkManager running loose.
	if err := os.MkdirAll(filepath.Dir(a.cfg.NetworkKillMarker), 0o755); err != nil {
		return a.failf("prepare the kill switch state: %v", err)
	}
	if err := os.WriteFile(a.cfg.NetworkKillMarker, nil, 0o600); err != nil {
		return a.failf("record the kill switch state: %v", err)
	}
	rules := a.killRules()
	check := a.cfg.Runner.Run(Command{
		Name: "nft", Args: []string{"--check", "-f", "-"},
		Stdin: strings.NewReader(rules), Stderr: a.cfg.Stderr,
	})
	if check.Code != 0 {
		_ = os.Remove(a.cfg.NetworkKillMarker)
		return a.failf("the kill switch rules were rejected by nftables")
	}
	apply := a.cfg.Runner.Run(Command{
		Name: "nft", Args: []string{"-f", "-"},
		Stdin: strings.NewReader(rules), Stderr: a.cfg.Stderr,
	})
	if apply.Code != 0 {
		_ = os.Remove(a.cfg.NetworkKillMarker)
		return a.failf("arm the kill switch: nft exited with status %d", apply.Code)
	}
	if result := a.run("nmcli", "networking", "off"); result.Code != 0 {
		return a.failf("take NetworkManager offline: nmcli exited with status %d", result.Code)
	}
	return ExitOK
}

// killOff is the recovery path: drop the marker first so a failure part way
// through can never leave the machine isolated across a reboot, then undo
// what can still be undone without aborting.
func (a *App) killOff() int {
	_ = os.Remove(a.cfg.NetworkKillMarker)
	if a.cfg.Runner.LookPath("nft") && a.killTablePresent() {
		a.cfg.Runner.Run(Command{Name: "nft", Args: []string{"delete", "table", "inet", killSwitchTable}, Stderr: a.cfg.Stderr})
	}
	if a.cfg.Runner.LookPath("nmcli") {
		if result := a.run("nmcli", "networking", "on"); result.Code != 0 {
			return a.failf("bring NetworkManager back: nmcli exited with status %d", result.Code)
		}
	}
	return ExitOK
}

func (a *App) killRules() string {
	// Flushing when the table already exists keeps a second "on" idempotent.
	if a.killTablePresent() {
		return "flush table inet " + killSwitchTable + `
add chain inet omarchy_kill_switch input { type filter hook input priority -300; policy accept; }
add rule inet omarchy_kill_switch input iifname "lo" accept
add rule inet omarchy_kill_switch input counter drop
add chain inet omarchy_kill_switch output { type filter hook output priority -300; policy accept; }
add rule inet omarchy_kill_switch output oifname "lo" accept
add rule inet omarchy_kill_switch output counter drop
add chain inet omarchy_kill_switch forward { type filter hook forward priority -300; policy accept; }
add rule inet omarchy_kill_switch forward counter drop
`
	}
	return "table inet " + killSwitchTable + ` {
    chain input {
        type filter hook input priority -300; policy accept;
        iifname "lo" accept
        counter drop
    }
    chain output {
        type filter hook output priority -300; policy accept;
        oifname "lo" accept
        counter drop
    }
    chain forward {
        type filter hook forward priority -300; policy accept;
        counter drop
    }
}
`
}

func (a *App) killTablePresent() bool {
	result := a.cfg.Runner.Run(Command{
		Name: "nft", Args: []string{"list", "table", "inet", killSwitchTable}, Stderr: nil,
	})
	return result.Code == 0
}

func (a *App) killMarkerExists() bool {
	_, err := os.Stat(a.cfg.NetworkKillMarker)
	return err == nil
}

// WifiBackend reports or flips NetworkManager's Wi-Fi supplicant. A backend
// whose supplicant is not installed is refused, since NetworkManager would
// then have nothing to associate the radio with.
func (a *App) WifiBackend(args []string) int {
	if len(args) == 1 && args[0] == "get" {
		fmt.Fprintln(a.cfg.Stdout, a.wifiBackend())
		return ExitOK
	}
	if len(args) != 2 || args[0] != "set" {
		return a.failf("use network wifi-backend <get|set> [iwd|wpa_supplicant]")
	}
	choice := args[1]
	if choice != wifiBackendIWD && choice != wifiBackendWPA {
		return a.failf("unknown Wi-Fi backend %q", choice)
	}
	if !a.cfg.Runner.LookPath(choice) {
		return a.failf("%s is not installed, so NetworkManager cannot use it as its Wi-Fi backend", choice)
	}
	if a.cfg.UID != 0 {
		return commandExit(a.escalate("network", "wifi-backend", "set", choice))
	}
	if err := os.MkdirAll(filepath.Dir(a.cfg.WifiBackendConf), 0o755); err != nil {
		return a.failf("prepare the NetworkManager drop-in folder: %v", err)
	}
	if err := os.WriteFile(a.cfg.WifiBackendConf, []byte(fmt.Sprintf(wifiBackendFile, choice)), 0o644); err != nil {
		return a.failf("write the NetworkManager drop-in: %v", err)
	}
	// Only one supplicant may own the radio; NetworkManager activates the one
	// that stays when it restarts below.
	leaving := wifiBackendWPA
	if choice == wifiBackendWPA {
		leaving = wifiBackendIWD
	}
	a.cfg.Runner.Run(Command{Name: "systemctl", Args: []string{"stop", leaving}, Stderr: nil})
	if result := a.run("systemctl", "restart", "NetworkManager"); result.Code != 0 {
		return a.failf("restart NetworkManager: systemctl exited with status %d", result.Code)
	}
	return ExitOK
}

func (a *App) wifiBackend() string {
	data, err := os.ReadFile(a.cfg.WifiBackendConf)
	if err != nil {
		// No drop-in: NetworkManager falls back to wpa_supplicant.
		return wifiBackendWPA
	}
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		value, ok := strings.CutPrefix(line, "wifi.backend")
		if !ok {
			continue
		}
		_, value, _ = strings.Cut(value, "=")
		switch strings.TrimSpace(value) {
		case wifiBackendIWD:
			return wifiBackendIWD
		case wifiBackendWPA:
			return wifiBackendWPA
		}
	}
	return wifiBackendWPA
}
