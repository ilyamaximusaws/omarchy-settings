pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import OmarchySettings.Ui
import OmarchySettings.Ui.Singletons
import "../Singletons"

// Native Omarchy Suite Page:
// 1. Workspaces & Per-Workspace Layouts (1..10: Default / Scrolling / Dwindle / Floating)
// 2. XCompose (~/.XCompose multi-key sequences)
// 3. Tmux & Neovim live configuration
// 4. Security audit & PAM / Firewall controls (UFW, LUKS, FIDO2, Fingerprint, SSH)
// 5. AI Agents & Token Usage
Item {
    id: pg
    property var hub
    readonly property bool fullBleed: true

    readonly property string ctl: (Quickshell.env("XDG_BIN_HOME") || Quickshell.env("HOME") + "/.local/bin") + "/omarchy-control-ctl"
    property string activeTab: "workspaces" // "workspaces" | "compose" | "editors" | "security" | "ai"

    property var wsModes: ({ defaultMode: "scrolling", items: [] })
    property var composeEntries: []
    property string newComposeKeys: "<Multi_key> <space> "
    property string newComposeText: ""

    property var tmuxState: ({ installed: false, running: false, path: "", values: {} })
    property var nvimState: ({ installed: false, path: "", values: {} })
    property var secState: ({})
    property var usageState: ({})
    property var agentsList: []
    property bool busy: false

    function reload() {
        if (!wsProc.running) wsProc.running = true;
        if (!compProc.running) compProc.running = true;
        if (!tmuxProc.running) tmuxProc.running = true;
        if (!nvimProc.running) nvimProc.running = true;
        if (!secProc.running) secProc.running = true;
        if (!usageProc.running) usageProc.running = true;
        if (!agentsProc.running) agentsProc.running = true;
    }

    function runCmd(args) {
        if (actProc.running)
            return;
        pg.busy = true;
        actProc.command = [pg.ctl].concat(args);
        actProc.running = true;
    }

    onVisibleChanged: {
        if (pg.visible)
            pg.reload();
    }
    Component.onCompleted: pg.reload()

    Process {
        id: wsProc
        command: [pg.ctl, "workspaces", "modes"]
        environment: Spawn.env
        stdout: StdioCollector { id: wsOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.wsModes = JSON.parse(wsOut.text || "{}"); } catch (e) {}
        }
    }

    Process {
        id: compProc
        command: [pg.ctl, "compose", "list"]
        environment: Spawn.env
        stdout: StdioCollector { id: compOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.composeEntries = JSON.parse(compOut.text || "[]"); } catch (e) {}
        }
    }

    Process {
        id: tmuxProc
        command: [pg.ctl, "tmux", "state"]
        environment: Spawn.env
        stdout: StdioCollector { id: tmuxOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.tmuxState = JSON.parse(tmuxOut.text || "{}"); } catch (e) {}
        }
    }

    Process {
        id: nvimProc
        command: [pg.ctl, "nvim", "state"]
        environment: Spawn.env
        stdout: StdioCollector { id: nvimOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.nvimState = JSON.parse(nvimOut.text || "{}"); } catch (e) {}
        }
    }

    Process {
        id: secProc
        command: [pg.ctl, "security", "poll"]
        environment: Spawn.env
        stdout: StdioCollector { id: secOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.secState = JSON.parse(secOut.text || "{}"); } catch (e) {}
        }
    }

    Process {
        id: usageProc
        command: [pg.ctl, "usage", "poll"]
        environment: Spawn.env
        stdout: StdioCollector { id: usageOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.usageState = JSON.parse(usageOut.text || "{}"); } catch (e) {}
        }
    }

    Process {
        id: agentsProc
        command: [pg.ctl, "state", "agents"]
        environment: Spawn.env
        stdout: StdioCollector { id: agentsOut }
        onExited: code => {
            if (code !== 0) return;
            try {
                var d = JSON.parse(agentsOut.text || "{}");
                pg.agentsList = d.agents || [];
            } catch (e) {}
        }
    }

    Process {
        id: actProc
        environment: Spawn.env
        onExited: {
            pg.busy = false;
            pg.reload();
        }
    }

    // ── Header ────────────────────────────────────────────────────────────────
    Column {
        id: head
        anchors.top: parent.top
        anchors.topMargin: Tokens.s6
        x: Tokens.s6
        width: Math.max(320, pg.width - Tokens.s6 * 2)
        spacing: Tokens.s3

        Row {
            height: Tokens.s5
            spacing: Tokens.s2
            Rectangle { width: 16; height: 1; color: Tokens.ink; anchors.verticalCenter: parent.verticalCenter }
            Text {
                text: UiPreferences.brandMark("枢"); color: Tokens.ink; font.family: Tokens.jp
                font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: I18n.tr("OMARCHY ENVIRONMENT"); color: Tokens.inkMuted; font.family: Tokens.ui
                font.pixelSize: 9; font.weight: Font.Medium; font.letterSpacing: Tokens.trackMark
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Text {
            text: I18n.tr("Omarchy Environment")
            color: Tokens.ink
            font.family: Tokens.display
            font.pixelSize: Tokens.fTitle
        }

        Row {
            spacing: Tokens.s2
            Repeater {
                model: [
                    { k: "workspaces", label: I18n.tr("Workspace Layouts") },
                    { k: "compose", label: I18n.tr("XCompose") + " (" + pg.composeEntries.length + ")" },
                    { k: "editors", label: I18n.tr("Tmux & Neovim") },
                    { k: "security", label: I18n.tr("Security") },
                    { k: "ai", label: I18n.tr("AI & Usage") }
                ]
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool active: pg.activeTab === modelData.k
                    width: tText.implicitWidth + 24
                    height: 30
                    radius: Tokens.radius
                    color: active ? Tokens.bone : (tHov.hovered ? Tokens.tint10 : "transparent")
                    border.width: Tokens.border
                    border.color: active ? Tokens.bone : (tHov.hovered ? Tokens.lineStrong : Tokens.line)
                    Text {
                        id: tText
                        anchors.centerIn: parent
                        text: modelData.label
                        color: parent.active ? Tokens.inkOnBone : Tokens.inkDim
                        font.family: Tokens.ui; font.pixelSize: Tokens.fSmall; font.weight: Font.Medium
                    }
                    HoverHandler { id: tHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: pg.activeTab = modelData.k }
                }
            }
        }
    }

    // ── Body ──────────────────────────────────────────────────────────────────
    Flickable {
        id: flick
        anchors {
            left: parent.left; right: parent.right
            top: head.bottom; bottom: parent.bottom
            leftMargin: Tokens.s6; rightMargin: Tokens.s6
            topMargin: Tokens.s4; bottomMargin: Tokens.s6
        }
        contentWidth: width
        contentHeight: bodyCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollRail { policy: ScrollBar.AsNeeded }
        WheelScroll { }

        Column {
            id: bodyCol
            width: flick.width - 14
            spacing: Tokens.s4

            // ── TAB 1: WORKSPACE LAYOUTS (1..10) ─────────────────────────────
            SettingCard {
                width: parent.width
                visible: pg.activeTab === "workspaces"
                title: I18n.tr("PER-WORKSPACE LAYOUT MODES")
                kana: "間"

                Repeater {
                    model: pg.wsModes.items || []
                    delegate: SettingRow {
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        controlWidth: 340
                        label: I18n.tr("Workspace %1").arg(modelData.ws)
                        desc: modelData.mode === "default"
                            ? I18n.tr("Follows default layout (%1)").arg(pg.wsModes.defaultMode || "scrolling")
                            : I18n.tr("Pinned to %1 layout").arg(modelData.mode)
                        source: "workspace-layouts"

                        Seg {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            options: ["DEFAULT", "SCROLLING", "DWINDLE", "FLOATING"]
                            current: String(modelData.mode || "default").toUpperCase()
                            onChose: key => pg.runCmd(["workspaces", "mode", String(modelData.ws), key.toLowerCase()])
                        }
                    }
                }
            }

            // ── TAB 2: XCOMPOSE (~/.XCompose) ────────────────────────────────
            SettingCard {
                width: parent.width
                visible: pg.activeTab === "compose"
                title: I18n.tr("ADD COMPOSE SEQUENCE (~/.XCompose)")
                kana: "綴"

                Item {
                    width: parent.width
                    height: 62
                    Row {
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Tokens.s4 }
                        spacing: Tokens.s2
                        Field {
                            width: (parent.width - addCompBtn.width - Tokens.s2 * 2) * 0.45
                            tabular: true
                            placeholder: "<Multi_key> <space> <k>"
                            text: pg.newComposeKeys
                            onEdited: v => pg.newComposeKeys = v
                        }
                        Field {
                            width: (parent.width - addCompBtn.width - Tokens.s2 * 2) * 0.55
                            placeholder: I18n.tr("Expanded text or emoji…")
                            text: pg.newComposeText
                            onEdited: v => pg.newComposeText = v
                        }
                        Btn {
                            id: addCompBtn
                            primary: true
                            armed: pg.newComposeKeys.trim() !== "" && pg.newComposeText.trim() !== ""
                            text: I18n.tr("ADD")
                            onAct: {
                                pg.runCmd(["compose", "add", pg.newComposeKeys.trim(), pg.newComposeText]);
                                pg.newComposeText = "";
                            }
                        }
                    }
                }
            }

            SettingCard {
                width: parent.width
                visible: pg.activeTab === "compose"
                title: I18n.tr("ACTIVE COMPOSE SEQUENCES") + " (" + pg.composeEntries.length + ")"
                kana: "鍵"

                Repeater {
                    model: pg.composeEntries
                    delegate: SettingRow {
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        controlWidth: 110
                        label: modelData.text || ""
                        desc: modelData.keys || ""
                        source: ".XCompose"

                        Btn {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            compact: true
                            text: I18n.tr("REMOVE")
                            onAct: pg.runCmd(["compose", "remove", modelData.keys])
                        }
                    }
                }
            }

            // ── TAB 3: TMUX & NEOVIM ─────────────────────────────────────────
            SettingCard {
                width: parent.width
                visible: pg.activeTab === "editors"
                title: I18n.tr("TMUX (~/.config/tmux/tmux.conf)")
                kana: "窓"

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 240
                    label: I18n.tr("Prefix key")
                    desc: I18n.tr("Leader chord for tmux commands.")
                    source: "tmux.conf"
                    Seg {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        options: ["C-b", "C-a", "C-Space"]
                        current: String((pg.tmuxState.values || {})["prefix"] || "C-b")
                        onChose: key => pg.runCmd(["tmux", "set", "prefix", key])
                    }
                }
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true; controlWidth: 54
                    label: I18n.tr("Mouse support")
                    desc: I18n.tr("Click panes, resize splits, and scroll history with the wheel.")
                    source: "tmux.conf"
                    Sw {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        on: (pg.tmuxState.values || {})["mouse"] === true
                        onToggled: v => pg.runCmd(["tmux", "set", "mouse", v ? "on" : "off"])
                    }
                }
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true; controlWidth: 180
                    label: I18n.tr("Status bar position")
                    desc: I18n.tr("Top or bottom edge of the terminal.")
                    source: "tmux.conf"
                    Seg {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        options: ["TOP", "BOTTOM"]
                        current: String((pg.tmuxState.values || {})["status-position"] || "bottom").toUpperCase()
                        onChose: key => pg.runCmd(["tmux", "set", "status-position", key.toLowerCase()])
                    }
                }
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true; controlWidth: 180
                    label: I18n.tr("Copy-mode keys")
                    desc: I18n.tr("Keybindings inside scrollback copy mode.")
                    source: "tmux.conf"
                    Seg {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        options: ["VI", "EMACS"]
                        current: String((pg.tmuxState.values || {})["mode-keys"] || "vi").toUpperCase()
                        onChose: key => pg.runCmd(["tmux", "set", "mode-keys", key.toLowerCase()])
                    }
                }
                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true; controlWidth: 54
                    label: I18n.tr("Renumber windows automatically")
                    desc: I18n.tr("Close gaps in window numbers when a tab exits.")
                    source: "tmux.conf"
                    Sw {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        on: (pg.tmuxState.values || {})["renumber-windows"] === true
                        onToggled: v => pg.runCmd(["tmux", "set", "renumber-windows", v ? "on" : "off"])
                    }
                }
            }

            SettingCard {
                width: parent.width
                visible: pg.activeTab === "editors"
                title: I18n.tr("NEOVIM (~/.config/nvim/lua/config/options.lua)")
                kana: "編"

                Repeater {
                    model: [
                        { k: "number", label: I18n.tr("Line numbers"), desc: "vim.opt.number" },
                        { k: "relativenumber", label: I18n.tr("Relative line numbers"), desc: "vim.opt.relativenumber" },
                        { k: "wrap", label: I18n.tr("Soft line wrap"), desc: "vim.opt.wrap" },
                        { k: "cursorline", label: I18n.tr("Highlight current line"), desc: "vim.opt.cursorline" },
                        { k: "expandtab", label: I18n.tr("Spaces instead of tabs"), desc: "vim.opt.expandtab" },
                        { k: "spell", label: I18n.tr("Spellcheck"), desc: "vim.opt.spell" }
                    ]
                    delegate: SettingRow {
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        controlWidth: 54
                        label: modelData.label
                        desc: modelData.desc
                        source: "options.lua"
                        Sw {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            on: (pg.nvimState.values || {})[modelData.k] === true
                            onToggled: v => pg.runCmd(["nvim", "set", modelData.k, v ? "true" : "false"])
                        }
                    }
                }
            }

            // ── TAB 4: SECURITY ──────────────────────────────────────────────
            SettingCard {
                width: parent.width
                visible: pg.activeTab === "security"
                title: I18n.tr("OMARCHY SECURITY STATUS")
                kana: "守"

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 160
                    label: I18n.tr("Firewall (UFW)")
                    desc: pg.secState.enabled
                        ? I18n.tr("Active — default incoming policy: %1 (%2 rules)").arg(pg.secState.incoming || "DROP").arg((pg.secState.rules || []).length)
                        : I18n.tr("Inactive or managed by external firewall (%1)").arg(pg.secState.otherFirewall || "none")
                    source: "ufw"
                    Text {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: pg.secState.enabled ? I18n.tr("ENABLED") : I18n.tr("CUSTOM / OFF")
                        color: Tokens.ink; font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true; controlWidth: 220
                    label: I18n.tr("FIDO2 Hardware Key (pam_u2f)")
                    desc: (pg.secState.signIn && pg.secState.signIn.fido2 && pg.secState.signIn.fido2.active)
                        ? I18n.tr("Hardware security key enrolled for authentication")
                        : I18n.tr("Enrol a YubiKey / FIDO2 key for sudo and unlock")
                    source: "pam"
                    Btn {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        text: (pg.secState.signIn && pg.secState.signIn.fido2 && pg.secState.signIn.fido2.active) ? I18n.tr("REMOVE FIDO2") : I18n.tr("SETUP FIDO2")
                        onAct: pg.runCmd(["menu", "run", (pg.secState.signIn && pg.secState.signIn.fido2 && pg.secState.signIn.fido2.active) ? "remove.security.fido2" : "setup.security.fido2"])
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true; controlWidth: 220
                    label: I18n.tr("Fingerprint Reader (fprintd)")
                    desc: (pg.secState.signIn && pg.secState.signIn.fingerprint && pg.secState.signIn.fingerprint.active)
                        ? I18n.tr("Fingerprint enrolled for sudo and unlock")
                        : I18n.tr("Enrol a fingerprint reader if hardware is present")
                    source: "pam"
                    Btn {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        text: (pg.secState.signIn && pg.secState.signIn.fingerprint && pg.secState.signIn.fingerprint.active) ? I18n.tr("REMOVE") : I18n.tr("SETUP")
                        onAct: pg.runCmd(["menu", "run", (pg.secState.signIn && pg.secState.signIn.fingerprint && pg.secState.signIn.fingerprint.active) ? "remove.security.fingerprint" : "setup.security.fingerprint"])
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true; controlWidth: 220
                    label: I18n.tr("Local HostnameOverrides (/etc/hosts)")
                    desc: I18n.tr("Inspect or edit local DNS host mappings")
                    source: "hosts"
                    Btn {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        text: I18n.tr("EDIT /ETC/HOSTS")
                        onAct: pg.runCmd(["hosts", "edit"])
                    }
                }
            }

            // ── TAB 5: AI AGENTS & TOKEN USAGE ───────────────────────────────
            SettingCard {
                width: parent.width
                visible: pg.activeTab === "ai"
                title: I18n.tr("DEFAULT OMARCHY AI AGENT")
                kana: "智"

                Repeater {
                    model: pg.agentsList
                    delegate: SettingRow {
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        controlWidth: 140
                        label: modelData.label || modelData.id
                        desc: modelData.current ? I18n.tr("Current default agent for Omarchy shortcuts") : I18n.tr("Available AI CLI agent")
                        source: "omarchy"
                        Btn {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            compact: true
                            primary: modelData.current === true
                            text: modelData.current ? I18n.tr("ACTIVE") : I18n.tr("SET DEFAULT")
                            onAct: {
                                if (!modelData.current)
                                    pg.runCmd(["menu", "run", "setup.default.agent." + modelData.id]);
                            }
                        }
                    }
                }
            }

            SettingCard {
                width: parent.width
                visible: pg.activeTab === "ai"
                title: I18n.tr("LOCAL AI CLI USAGE (30 DAYS)")
                kana: "量"

                Repeater {
                    model: ["claude", "codex", "opencode"]
                    delegate: SettingRow {
                        required property string modelData
                        required property int index
                        readonly property var toolData: (pg.usageState && pg.usageState[modelData]) || ({})
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        controlWidth: 220
                        label: modelData.toUpperCase()
                        desc: toolData.present
                            ? I18n.tr("Sessions: %1 · Messages: %2").arg(toolData.sessions || 0).arg(toolData.messages || 0)
                            : I18n.tr("No local session logs found")
                        source: "usage"
                        Text {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            text: toolData.tokens ? (Math.round(Number(toolData.tokens) / 1000) + "k tok") : "—"
                            color: Tokens.ink; font.family: Tokens.mono; font.pixelSize: Tokens.fSmall
                        }
                    }
                }
            }
        }
    }
}
