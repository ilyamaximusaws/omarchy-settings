package main

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
)

// an X11 layout may be a list ("ru,us"); the console keymap is only its first
var layoutListPattern = regexp.MustCompile(`^[A-Za-z0-9_+.-]+(,[A-Za-z0-9_+.-]+)*$`)

// console keymap names, as /etc/vconsole.conf holds them
var keymapPattern = regexp.MustCompile(`^[A-Za-z0-9_+.-]+$`)

// variants and xkb options are positional, comma separated tokens
var x11OptionPattern = regexp.MustCompile(`^[A-Za-z0-9_+.,:()-]*$`)

// Time reads and writes the system time zone. `zone` and `zones` are read
// only; `set-zone` needs root and escalates through polkit.
func (a *App) Time(args []string) int {
	if len(args) == 0 {
		return a.failf("use time <zone|zones|set-zone>")
	}
	init, err := a.Init()
	if err != nil {
		return a.failf("%v", err)
	}
	if init != Systemd {
		return a.failf("time zone changes need systemd's timedatectl on this host")
	}
	switch args[0] {
	case "zone":
		if len(args) != 1 {
			return a.failf("use time zone")
		}
		return commandExit(a.run("timedatectl", "show", "-p", "Timezone", "--value"))
	case "zones":
		if len(args) != 1 {
			return a.failf("use time zones")
		}
		return commandExit(a.run("timedatectl", "list-timezones"))
	case "set-zone":
		if len(args) != 2 {
			return a.failf("use time set-zone <area/location>")
		}
		zone := args[1]
		if !a.validZone(zone) {
			return a.failf("%q is not a known time zone", zone)
		}
		if a.cfg.UID != 0 {
			return commandExit(a.escalate("time", "set-zone", zone))
		}
		return commandExit(a.run("timedatectl", "set-timezone", zone))
	default:
		return a.failf("use time <zone|zones|set-zone>")
	}
}

func (a *App) validZone(zone string) bool {
	if zone == "" || filepath.IsAbs(zone) || strings.Contains(zone, "..") || strings.ContainsRune(zone, 0) {
		return false
	}
	info, err := os.Stat(filepath.Join(a.cfg.ZoneinfoDir, filepath.FromSlash(zone)))
	return err == nil && !info.IsDir()
}

// Keymap writes the system-wide keyboard layout: the console (and therefore the
// boot prompt and TTYs) and the X11 layout the greeter reads.
func (a *App) Keymap(args []string) int {
	if len(args) < 2 || (args[0] != "set" && args[0] != "apply") {
		return a.failf("use keymap set|apply <layout> [variant] [options]")
	}
	action, layout := args[0], args[1]
	variant, options := "", ""
	if len(args) > 2 {
		variant = args[2]
	}
	if len(args) > 3 {
		options = args[3]
	}
	if len(args) > 4 {
		return a.failf("use keymap set|apply <layout> [variant] [options]")
	}
	if !layoutListPattern.MatchString(layout) || !x11OptionPattern.MatchString(variant) || !x11OptionPattern.MatchString(options) {
		return a.failf("the layout, variant, and options contain unsupported characters")
	}
	if a.cfg.UID != 0 {
		return commandExit(a.escalate(append([]string{"keymap"}, args...)...))
	}
	if code := a.setKeymap(layout, variant, options); code != ExitOK {
		return code
	}
	if action == "apply" {
		return a.rebuildInitramfs()
	}
	return ExitOK
}

func (a *App) setKeymap(layout, variant, options string) int {
	if !a.cfg.Runner.LookPath("localectl") {
		return a.failf("localectl is not available, so the system keymap cannot be written")
	}
	// an empty model lets localectl keep whatever it already recorded
	if result := a.run("localectl", "set-x11-keymap", layout, "", variant, options); result.Code != 0 {
		return a.failf("write the X11 keymap: localectl exited with status %d", result.Code)
	}
	console, _, _ := strings.Cut(layout, ",")
	if !keymapPattern.MatchString(console) {
		return a.failf("the console keymap %q is not a valid keymap name", console)
	}
	if err := writeConsoleKeymap(a.cfg.VconsolePath, console); err != nil {
		return a.failf("write the console keymap: %v", err)
	}
	return ExitOK
}

// writeConsoleKeymap sets KEYMAP in vconsole.conf and leaves every other key
// (XKBLAYOUT, FONT, ...) exactly as systemd-localed wrote it.
func writeConsoleKeymap(path, keymap string) error {
	data, err := os.ReadFile(path)
	if err != nil && !os.IsNotExist(err) {
		return err
	}
	lines := strings.Split(string(data), "\n")
	entry := fmt.Sprintf("KEYMAP=%s", keymap)
	found := false
	for index, line := range lines {
		if strings.HasPrefix(strings.TrimSpace(line), "KEYMAP=") {
			lines[index], found = entry, true
			continue
		}
	}
	content := strings.Join(lines, "\n")
	if !found {
		if content != "" && !strings.HasSuffix(content, "\n") {
			content += "\n"
		}
		content += entry + "\n"
	}
	return replaceFileOrCreate(path, content, 0o644)
}

// replaceFileOrCreate writes through a temporary file, so a reader never sees a
// half written config; a file that does not exist yet is simply created.
func replaceFileOrCreate(path, content string, perm os.FileMode) error {
	if _, err := os.Stat(path); err != nil {
		if os.IsNotExist(err) {
			return os.WriteFile(path, []byte(content), perm)
		}
		return err
	}
	return replaceFile(path, content, perm)
}

// rebuildInitramfs bakes the new console keymap into the image the boot prompt
// reads, so the disk unlock screen follows the layout that was just applied.
func (a *App) rebuildInitramfs() int {
	if a.cfg.Runner.LookPath("limine-mkinitcpio") {
		return commandExit(a.run("limine-mkinitcpio"))
	}
	if a.cfg.Runner.LookPath("mkinitcpio") {
		return commandExit(a.run("mkinitcpio", "-P"))
	}
	return a.failf("no initramfs generator was found, so the boot prompt keeps the old keymap")
}
