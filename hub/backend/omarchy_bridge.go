package main

import (
	"os"
	"os/exec"
	"strings"
)

func isOmarchyHost() bool {
	_, err := os.Stat("/usr/share/omarchy/shell/shell.qml")
	return err == nil
}

func omarchyCurrentApps() map[string]string {
	out := map[string]string{}
	if !isOmarchyHost() {
		return out
	}
	termBin := "foot"
	if b, err := exec.Command("omarchy-default-terminal").Output(); err == nil {
		switch strings.TrimSpace(string(b)) {
		case "alacritty":
			termBin = "alacritty"
		case "foot":
			termBin = "foot"
		case "ghostty":
			termBin = "ghostty"
		case "kitty":
			termBin = "kitty"
		}
		out["terminal"] = termBin
	}
	if b, err := exec.Command("omarchy-default-browser").Output(); err == nil {
		switch strings.TrimSpace(string(b)) {
		case "chrome":
			out["browser"] = "google-chrome-stable"
		case "chromium":
			out["browser"] = "chromium"
		case "brave":
			out["browser"] = "brave"
		case "firefox":
			out["browser"] = "firefox"
		case "zen":
			out["browser"] = "zen-browser"
		}
	}
	if b, err := exec.Command("omarchy-default-editor").Output(); err == nil {
		ed := strings.TrimSpace(string(b))
		switch ed {
		case "code", "codium", "zed", "zeditor", "subl", "cursor":
			if ed == "zeditor" {
				ed = "zed"
			}
			out["editor"] = ed
		case "nvim", "vim", "hx", "helix":
			if ed == "helix" {
				ed = "hx"
			}
			out["editor"] = termBin + " -e " + ed
		}
	}
	if b, err := exec.Command("xdg-mime", "query", "default", "inode/directory").Output(); err == nil {
		d := strings.TrimSpace(string(b))
		switch {
		case strings.Contains(d, "nautilus"):
			out["files"] = "nautilus"
		case strings.Contains(d, "thunar"):
			out["files"] = "thunar"
		case strings.Contains(d, "dolphin"):
			out["files"] = "dolphin"
		case strings.Contains(d, "nemo"):
			out["files"] = "nemo"
		case strings.Contains(d, "pcmanfm"):
			out["files"] = "pcmanfm-qt"
		}
	}
	if _, err := exec.LookPath("obsidian"); err == nil {
		out["notes"] = "obsidian"
	}
	return out
}

func overlayOmarchyDefaults(merged map[string]any, stored map[string]any) {
	if !isOmarchyHost() {
		return
	}
	dMerged := childMap(merged, "desktop")
	appsMerged := childMap(dMerged, "apps")

	var storedApps map[string]any
	if dStored, ok := stored["desktop"].(map[string]any); ok {
		storedApps, _ = dStored["apps"].(map[string]any)
	}

	for role, cmd := range omarchyCurrentApps() {
		if cmd == "" {
			continue
		}
		if storedApps != nil {
			if s, ok := storedApps[role].(string); ok && strings.TrimSpace(s) != "" {
				continue
			}
		}
		appsMerged[role] = cmd
	}
	dMerged["apps"] = appsMerged
	merged["desktop"] = dMerged
}

func syncOmarchyDefaultApps(m map[string]any) {
	if !isOmarchyHost() {
		return
	}
	d, ok := m["desktop"].(map[string]any)
	if !ok {
		return
	}
	apps, ok := d["apps"].(map[string]any)
	if !ok {
		return
	}

	cur := omarchyCurrentApps()

	if br, ok := apps["browser"].(string); ok && strings.TrimSpace(br) != "" && br != cur["browser"] {
		var omBr string
		switch binOf(br) {
		case "google-chrome-stable", "google-chrome", "chrome":
			omBr = "chrome"
		case "chromium":
			omBr = "chromium"
		case "brave", "brave-browser":
			omBr = "brave"
		case "firefox":
			omBr = "firefox"
		case "zen", "zen-browser":
			omBr = "zen"
		}
		if omBr != "" {
			if _, err := exec.LookPath(binOf(br)); err == nil {
				go func(target string) {
					_ = exec.Command("omarchy-default-browser", target).Run()
				}(omBr)
			}
		}
	}

	if tm, ok := apps["terminal"].(string); ok && strings.TrimSpace(tm) != "" && tm != cur["terminal"] {
		var omTm string
		switch binOf(tm) {
		case "alacritty":
			omTm = "alacritty"
		case "foot":
			omTm = "foot"
		case "ghostty":
			omTm = "ghostty"
		case "kitty":
			omTm = "kitty"
		}
		if omTm != "" {
			if _, err := exec.LookPath(binOf(tm)); err == nil {
				go func(target string) {
					_ = exec.Command("omarchy-default-terminal", target).Run()
				}(omTm)
			}
		}
	}

	if ed, ok := apps["editor"].(string); ok && strings.TrimSpace(ed) != "" && ed != cur["editor"] {
		var omEd string
		switch binOf(ed) {
		case "nvim":
			omEd = "nvim"
		case "vim":
			omEd = "vim"
		case "hx", "helix":
			omEd = "helix"
		case "code":
			omEd = "code"
		case "zed", "zeditor":
			omEd = "zed"
		case "subl", "sublime_text":
			omEd = "subl"
		case "cursor":
			omEd = "cursor"
		}
		if omEd != "" {
			if _, err := exec.LookPath(binOf(ed)); err == nil {
				go func(target string) {
					_ = exec.Command("omarchy-default-editor", target).Run()
				}(omEd)
			}
		}
	}

	if fm, ok := apps["files"].(string); ok && strings.TrimSpace(fm) != "" && fm != cur["files"] {
		var desktopID string
		switch binOf(fm) {
		case "nautilus":
			desktopID = "org.gnome.Nautilus.desktop"
		case "thunar":
			desktopID = "thunar.desktop"
		case "dolphin":
			desktopID = "org.kde.dolphin.desktop"
		case "nemo":
			desktopID = "nemo.desktop"
		case "pcmanfm-qt":
			desktopID = "pcmanfm-qt.desktop"
		}
		if desktopID != "" {
			go func(id string) {
				_ = exec.Command("xdg-mime", "default", id, "inode/directory").Run()
			}(desktopID)
		}
	}
}
