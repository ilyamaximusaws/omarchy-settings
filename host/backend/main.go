package main

import (
	"fmt"
	"os"
	"regexp"
	"strings"
	"time"
)

// package names as pacman accepts them: repo/name, name, and version pins
var pkgNamePattern = regexp.MustCompile(`^[A-Za-z0-9@._+-]+(/[A-Za-z0-9@._+-]+)?$`)

const usage = `Usage: omarchy-settings-host <verb> [arguments]
       omarchy-settings-host --help

Host detection:
  init                 Print the init system (systemd, runit)
  pkgmgr               Print the package manager
  capabilities         Print the host capability document as JSON

Local accounts:
  users list                                   List human accounts as JSON
  users caps                                   List what account editing needs
  users add <name> --full-name <n> --role admin|standard [--perm id]... [--limit bytes]
  users set-role <name> admin|standard
  users set-perms <name> <id,id,...>
  users set-password <name>                    Password arrives on standard input
  users set-limit <name> <bytes|0>
  users delete <name> --keep-files|--erase-files

Network:
  network kill status|on|off               Whole-network isolation (root)
  network wifi-backend get                 Read NetworkManager's Wi-Fi backend
  network wifi-backend set iwd|wpa_supplicant

Services:
  svc [--system|--user] <verb> <unit>...   systemctl verbs, --now for enable/disable
                                           (exits 4 when the unit does not exist)

Time and keymap:
  time zone | time zones | time set-zone <area/location>
  keymap set|apply <layout> [variant] [options]

Packages (pacman hosts):
  pkg count [--foreign]
  pkg install <name>                           Needs sudo; pacman output streams
  pkg installed <name>
  pkg installed-at <name>

The account verbs that change the system need root, so the front end runs them
through pkexec, which needs a running polkit authentication agent.
`

func main() {
	a := newApp()
	os.Exit(a.Run(os.Args[1:]))
}

// Run dispatches one verb. Every verb writes machine readable output on stdout
// and a human readable reason on stderr, so callers never parse prose.
func (a *App) Run(args []string) int {
	if len(args) == 0 {
		fmt.Fprint(a.cfg.Stderr, usage)
		return ExitUsage
	}
	switch args[0] {
	case "capabilities":
		return a.Capabilities()
	case "users":
		return a.Users(args[1:])
	case "init":
		init, err := a.Init()
		if err != nil {
			return a.failf("%v", err)
		}
		fmt.Fprintln(a.cfg.Stdout, init)
		return ExitOK
	case "pkgmgr":
		manager, err := a.PackageManager()
		if err != nil {
			return a.failf("%v", err)
		}
		fmt.Fprintln(a.cfg.Stdout, manager)
		return ExitOK
	case "pkg":
		return a.Pkg(args[1:])
	case "network":
		return a.Network(args[1:])
	case "svc":
		return a.Svc(args[1:])
	case "time":
		return a.Time(args[1:])
	case "keymap":
		return a.Keymap(args[1:])
	case "help", "--help", "-h":
		fmt.Fprint(a.cfg.Stdout, usage)
		return ExitOK
	default:
		fmt.Fprintf(a.cfg.Stderr, "omarchy-settings-host: unknown command %q\n\n%s", args[0], usage)
		return ExitUsage
	}
}

// Pkg answers the package facts the profile page prints: how many packages are
// installed, whether one is, and when it landed.
func (a *App) Pkg(args []string) int {
	if len(args) == 0 {
		return a.failf("choose a pkg action: count, installed, installed-at")
	}
	manager, err := a.PackageManager()
	if err != nil {
		return a.failf("%v", err)
	}
	if manager != Pacman {
		return a.failf("pkg facts are only implemented for pacman")
	}
	switch args[0] {
	case "count":
		foreign := len(args) == 2 && args[1] == "--foreign"
		if len(args) > 2 || (len(args) == 2 && !foreign) {
			return a.failf("use pkg count [--foreign]")
		}
		flag := "-Qq"
		if foreign {
			flag = "-Qmq"
		}
		result := a.cfg.Runner.Run(Command{Name: "pacman", Args: []string{flag}, Stdin: nil})
		if result.Code != 0 {
			return a.failf("pacman %s failed", flag)
		}
		count := 0
		for _, line := range strings.Split(result.Output, "\n") {
			if strings.TrimSpace(line) != "" {
				count++
			}
		}
		fmt.Fprintln(a.cfg.Stdout, count)
		return ExitOK
	case "installed":
		if len(args) != 2 {
			return a.failf("use pkg installed <name>")
		}
		result := a.cfg.Runner.Run(Command{Name: "pacman", Args: []string{"-Qq", args[1]}})
		if result.Code != 0 {
			return ExitAbsent
		}
		fmt.Fprintln(a.cfg.Stdout, args[1])
		return ExitOK
	case "install":
		if len(args) != 2 || !pkgNamePattern.MatchString(args[1]) {
			return a.failf("use pkg install <name>")
		}
		// Runs from a terminal through sudo, so pacman's own progress is the UI.
		result := a.cfg.Runner.Run(Command{
			Name: "pacman", Args: []string{"-S", "--needed", "--noconfirm", args[1]},
			Stdin: nil, Stdout: a.cfg.Stdout, Stderr: a.cfg.Stderr,
		})
		return commandExit(result)
	case "installed-at":
		if len(args) != 2 {
			return a.failf("use pkg installed-at <name>")
		}
		result := a.cfg.Runner.Run(Command{Name: "pacman", Args: []string{"-Qi", args[1]}})
		if result.Code != 0 {
			return ExitAbsent
		}
		for _, line := range strings.Split(result.Output, "\n") {
			value, ok := strings.CutPrefix(line, "Install Date")
			if !ok {
				continue
			}
			_, value, _ = strings.Cut(value, ":")
			value = strings.TrimSpace(value)
			for _, layout := range []string{"Mon 02 Jan 2006 03:04:05 PM MST", "Mon 02 Jan 2006 15:04:05 MST"} {
				if parsed, err := time.Parse(layout, value); err == nil {
					fmt.Fprintln(a.cfg.Stdout, parsed.Format("20060102"))
					return ExitOK
				}
			}
			fmt.Fprintln(a.cfg.Stdout, value)
			return ExitOK
		}
		return ExitAbsent
	default:
		return a.failf("unknown pkg action %q", args[0])
	}
}
