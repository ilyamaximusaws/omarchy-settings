package main

import "strings"

// svcVerbs are the systemctl verbs the settings UI drives. status and the
// read-only probes work as a normal user; the rest need root for system units.
var svcVerbs = map[string]bool{
	"start": true, "stop": true, "restart": true, "reload": true,
	"enable": true, "disable": true, "kill": true, "reset-failed": true,
	"mask": true, "unmask": true, "status": true, "is-enabled": true,
	"is-active": true, "is-failed": true,
}

func svcNeedsRoot(verb string) bool {
	switch verb {
	case "status", "is-enabled", "is-active", "is-failed":
		return false
	}
	return true
}

// Svc drives systemd units: `svc [--system|--user] <verb> <unit>...`, with
// --now accepted for enable/disable. A unit that does not exist exits 4, so a
// caller can fall back instead of showing a raw systemctl error.
func (a *App) Svc(args []string) int {
	original := append([]string{}, args...)
	scope := "--system"
	userScope := false
	for len(args) > 0 && strings.HasPrefix(args[0], "--") {
		switch args[0] {
		case "--system":
		case "--user":
			scope, userScope = "--user", true
		default:
			return a.failf("unknown svc option %q", args[0])
		}
		args = args[1:]
	}
	if len(args) < 2 {
		return a.failf("use svc [--system|--user] <verb> <unit>...")
	}
	verb := args[0]
	if !svcVerbs[verb] {
		return a.failf("unknown svc verb %q", verb)
	}
	now := false
	var units []string
	for _, arg := range args[1:] {
		switch {
		case arg == "--now" && (verb == "enable" || verb == "disable"):
			now = true
		case strings.HasPrefix(arg, "--"):
			return a.failf("unknown svc option %q", arg)
		default:
			units = append(units, arg)
		}
	}
	if len(units) == 0 {
		return a.failf("svc %s needs at least one unit", verb)
	}
	if !a.cfg.Runner.LookPath("systemctl") {
		return a.failf("systemctl is not available, so unit control is unavailable")
	}
	for _, unit := range units {
		if !a.unitExists(scope, unit) {
			return ExitAbsent
		}
	}
	if !userScope && a.cfg.UID != 0 && svcNeedsRoot(verb) {
		return commandExit(a.escalate(append([]string{"svc"}, original...)...))
	}
	systemctl := []string{scope, verb}
	if now {
		systemctl = append(systemctl, "--now")
	}
	if verb == "status" {
		systemctl = append(systemctl, "--no-pager", "--lines=0")
	}
	systemctl = append(systemctl, units...)
	return commandExit(a.run("systemctl", systemctl...))
}

// unitExists asks systemd's own database rather than guessing at file paths,
// so template and alias units resolve exactly as systemctl resolves them.
func (a *App) unitExists(scope, unit string) bool {
	result := a.cfg.Runner.Run(Command{
		Name: "systemctl", Args: []string{scope, "show", "-p", "LoadState", "--value", unit},
		Stderr: nil,
	})
	if result.Code != 0 {
		return false
	}
	state := strings.TrimSpace(result.Output)
	return state != "" && state != "not-found"
}
