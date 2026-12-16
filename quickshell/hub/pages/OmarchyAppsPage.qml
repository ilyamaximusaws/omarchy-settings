pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import OmarchySettings.Ui
import OmarchySettings.Ui.Singletons
import "../Singletons"

// Native Omarchy Default Applications, Application Directory, Window/Autostart Rules & Web/TUI App Creator.
// Combines DefaultsSection and AppsSection from oma-control.
Item {
    id: pg
    property var hub
    readonly property bool fullBleed: true
    readonly property string ctl: (Quickshell.env("XDG_BIN_HOME") || Quickshell.env("HOME") + "/.local/bin") + "/omarchy-control-ctl"

    property string activeTab: "defaults" // "defaults" | "apps" | "create"
    property string searchQuery: ""

    property var groupsData: ({
        browser: ({ current: "", items: [] }),
        terminal: ({ current: "", items: [] }),
        editor: ({ current: "", items: [] }),
        dns: ({ current: "", items: [] })
    })
    property var agentsData: ({ current: "", items: [] })
    property var appsList: []

    // WebApp / TUI creator form state
    property string createKind: "webapp" // "webapp" | "tui"
    property string newName: ""
    property string newUrlOrCmd: ""
    property string newIcon: ""
    property string newStyle: "float"

    readonly property var filteredApps: {
        var list = pg.appsList || [];
        var q = pg.searchQuery.trim().toLowerCase();
        if (q === "") return list;
        return list.filter(a => {
            var h = ((a.name || "") + " " + (a.class || "") + " " + (a.package || "") + " " + (a.id || "")).toLowerCase();
            return h.indexOf(q) !== -1;
        });
    }

    function reload() {
        if (!groupsProc.running) groupsProc.running = true;
        if (!appsProc.running) appsProc.running = true;
    }

    function runCmd(args) {
        if (actProc.running) return;
        actProc.command = [pg.ctl].concat(args);
        actProc.running = true;
    }

    onVisibleChanged: {
        if (pg.visible) pg.reload();
    }
    Component.onCompleted: pg.reload()

    Process {
        id: groupsProc
        command: [pg.ctl, "state", "groups", "agents"]
        environment: Spawn.env
        stdout: StdioCollector { id: grpOut }
        onExited: code => {
            if (code !== 0) return;
            try {
                var d = JSON.parse(grpOut.text || "{}");
                if (d.groups) pg.groupsData = d.groups;
                if (d.agents) pg.agentsData = d.agents;
            } catch (e) {}
        }
    }

    Process {
        id: appsProc
        command: [pg.ctl, "apps", "poll"]
        environment: Spawn.env
        stdout: StdioCollector { id: appsOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.appsList = JSON.parse(appsOut.text || "[]"); } catch (e) {}
        }
    }

    Process {
        id: actProc
        environment: Spawn.env
        onExited: pg.reload()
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
                text: UiPreferences.brandMark("応"); color: Tokens.ink; font.family: Tokens.jp
                font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: I18n.tr("OMARCHY APPLICATIONS & DEFAULTS"); color: Tokens.inkMuted; font.family: Tokens.ui
                font.pixelSize: 9; font.weight: Font.Medium; font.letterSpacing: Tokens.trackMark
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        // The title shares its line with the page actions: at the Hub's
        // 1120px window (~788px of page) the action row used to sit on top
        // of the title, so the actions now own the right edge and the title
        // wraps in what is left.
        Item {
            width: parent.width
            height: Math.max(titleText.implicitHeight, titleActions.implicitHeight)
            Text {
                id: titleText
                anchors.left: parent.left
                anchors.right: titleActions.left
                anchors.rightMargin: Tokens.s4
                anchors.verticalCenter: parent.verticalCenter
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                text: I18n.tr("Applications & Default Roles")
                color: Tokens.ink
                font.family: Tokens.display
                font.pixelSize: Tokens.fTitle
            }
            Row {
                id: titleActions
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.s2
                Btn {
                    text: "+ " + I18n.tr("NEW WEB APP")
                    onAct: {
                        pg.createKind = "webapp";
                        pg.activeTab = "create";
                    }
                }
                Btn {
                    text: "+ " + I18n.tr("NEW TUI APP")
                    onAct: {
                        pg.createKind = "tui";
                        pg.activeTab = "create";
                    }
                }
                Btn {
                    text: I18n.tr("REFRESH")
                    onAct: pg.reload()
                }
            }
        }

        Item {
            width: parent.width
            height: 34

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.s2

                Repeater {
                    model: [
                        { k: "defaults", label: I18n.tr("Default Apps & DNS") },
                        { k: "apps", label: I18n.tr("All Applications") + " (" + (pg.appsList.length) + ")" },
                        { k: "create", label: I18n.tr("Create Web / TUI App") }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: pg.activeTab === modelData.k
                        width: tabT.implicitWidth + 22
                        height: 28
                        radius: Tokens.radius
                        color: active ? Tokens.bone : (tHov.hovered ? Tokens.tint10 : "transparent")
                        border.width: Tokens.border
                        border.color: active ? Tokens.bone : (tHov.hovered ? Tokens.lineStrong : Tokens.line)
                        Text {
                            id: tabT
                            anchors.centerIn: parent
                            text: modelData.label
                            color: parent.active ? Tokens.inkOnBone : Tokens.inkDim
                            font.family: Tokens.ui; font.pixelSize: Tokens.fTiny; font.weight: Font.Medium
                        }
                        HoverHandler { id: tHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: pg.activeTab = modelData.k }
                    }
                }
            }

            Field {
                visible: pg.activeTab === "apps"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 240
                placeholder: I18n.tr("Search apps…")
                text: pg.searchQuery
                onEdited: v => pg.searchQuery = v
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

            // ── TAB 1: DEFAULT APPS & DNS ─────────────────────────────────────
            Column {
                width: parent.width
                visible: pg.activeTab === "defaults"
                spacing: Tokens.s4

                SettingCard {
                    width: parent.width
                    title: I18n.tr("DEFAULT BROWSER")
                    kana: "網"

                    Flow {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.margins: Tokens.s4
                        spacing: Tokens.s2
                        Repeater {
                            model: (pg.groupsData.browser && pg.groupsData.browser.items) || []
                            delegate: Btn {
                                required property var modelData
                                primary: modelData.checked === true || (pg.groupsData.browser && pg.groupsData.browser.current === modelData.id)
                                text: modelData.label || modelData.id
                                onAct: pg.runCmd(["menu", "run", modelData.entry])
                            }
                        }
                    }
                }

                SettingCard {
                    width: parent.width
                    title: I18n.tr("DEFAULT TERMINAL EMULATOR")
                    kana: "端"

                    Flow {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.margins: Tokens.s4
                        spacing: Tokens.s2
                        Repeater {
                            model: (pg.groupsData.terminal && pg.groupsData.terminal.items) || []
                            delegate: Btn {
                                required property var modelData
                                primary: modelData.checked === true || (pg.groupsData.terminal && pg.groupsData.terminal.current === modelData.id)
                                text: modelData.label || modelData.id
                                onAct: pg.runCmd(["menu", "run", modelData.entry])
                            }
                        }
                    }
                }

                SettingCard {
                    width: parent.width
                    title: I18n.tr("DEFAULT CODE / TEXT EDITOR")
                    kana: "筆"

                    Flow {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.margins: Tokens.s4
                        spacing: Tokens.s2
                        Repeater {
                            model: (pg.groupsData.editor && pg.groupsData.editor.items) || []
                            delegate: Btn {
                                required property var modelData
                                primary: modelData.checked === true || (pg.groupsData.editor && pg.groupsData.editor.current === modelData.id)
                                text: modelData.label || modelData.id
                                onAct: pg.runCmd(["menu", "run", modelData.entry])
                            }
                        }
                    }
                }

                SettingCard {
                    width: parent.width
                    title: I18n.tr("NETWORK DNS RESOLVER")
                    kana: "名"

                    Flow {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.margins: Tokens.s4
                        spacing: Tokens.s2
                        Repeater {
                            model: (pg.groupsData.dns && pg.groupsData.dns.items) || []
                            delegate: Btn {
                                required property var modelData
                                primary: modelData.checked === true || (pg.groupsData.dns && pg.groupsData.dns.current === modelData.id)
                                text: modelData.label || modelData.id
                                onAct: pg.runCmd(["menu", "run", modelData.entry])
                            }
                        }
                    }
                }

                SettingCard {
                    width: parent.width
                    title: I18n.tr("DEFAULT CODING AI AGENT")
                    kana: "智"

                    Flow {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.margins: Tokens.s4
                        spacing: Tokens.s2
                        Repeater {
                            model: pg.agentsData.items || []
                            delegate: Btn {
                                required property var modelData
                                compact: true
                                primary: modelData.checked === true || pg.agentsData.current === modelData.id
                                text: modelData.label || modelData.id
                                onAct: pg.runCmd(["agents", "run", modelData.id])
                            }
                        }
                    }
                }
            }

            // ── TAB 2: ALL APPLICATIONS ───────────────────────────────────────
            SettingCard {
                width: parent.width
                visible: pg.activeTab === "apps"
                title: I18n.tr("INSTALLED DESKTOP, WEB & TUI APPLICATIONS")
                kana: "覧"

                Repeater {
                    model: pg.filteredApps
                    delegate: SettingRow {
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        controlWidth: 420
                        label: (modelData.name || modelData.id || "")
                            + (modelData.running ? "  [RUNNING]" : "")
                            + (modelData.kind ? ("  [" + String(modelData.kind).toUpperCase() + "]") : "")
                        desc: (modelData.class || "")
                            + (modelData.package ? (" · pkg: " + modelData.package + " " + (modelData.version || "")) : "")
                            + (modelData.workspace ? (" · WS " + modelData.workspace) : "")
                            + (modelData.autostart ? " · Autostart" : "")
                        source: modelData.kind || "app"

                        Row {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            Btn {
                                compact: true
                                text: I18n.tr("LAUNCH")
                                onAct: pg.runCmd(["apps", "launch", modelData.id])
                            }
                            Btn {
                                compact: true
                                primary: modelData.autostart === true
                                text: modelData.autostart ? I18n.tr("AUTO: ON") : I18n.tr("AUTO: OFF")
                                onAct: pg.runCmd(["workspaces", "set", modelData.class, "autostart", modelData.autostart ? "false" : "true"])
                            }
                            Btn {
                                compact: true
                                text: modelData.workspace ? ("WS " + modelData.workspace) : I18n.tr("PIN WS")
                                onAct: {
                                    var cur = Number(modelData.workspace || 0);
                                    var next = cur >= 10 ? "" : String(cur + 1);
                                    pg.runCmd(["workspaces", "set", modelData.class, "workspace", next]);
                                }
                            }
                            Btn {
                                compact: true
                                text: I18n.tr("REMOVE")
                                onAct: pg.runCmd(["apps", "remove", modelData.id])
                            }
                        }
                    }
                }
            }

            // ── TAB 3: CREATE WEB APP / TUI APP ───────────────────────────────
            SettingCard {
                width: parent.width
                visible: pg.activeTab === "create"
                title: I18n.tr("CREATE OMARCHY WEB APP OR TUI LAUNCHER")
                kana: "創"

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: false; controlWidth: 240
                    label: I18n.tr("Launcher Type")
                    desc: I18n.tr("Web App opens in isolated browser window; TUI runs in floating/tiled terminal")
                    source: "omarchy"
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Btn {
                            compact: true; primary: pg.createKind === "webapp"
                            text: I18n.tr("WEB APP")
                            onAct: pg.createKind = "webapp"
                        }
                        Btn {
                            compact: true; primary: pg.createKind === "tui"
                            text: I18n.tr("TUI APP")
                            onAct: pg.createKind = "tui"
                        }
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 280
                    label: I18n.tr("Application Name")
                    desc: I18n.tr("Shown in Walker launcher (Super + Space)")
                    source: "name"
                    Field {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        width: 260
                        placeholder: pg.createKind === "webapp" ? "YouTube / Linear" : "Lazygit / Btop"
                        text: pg.newName
                        onEdited: v => pg.newName = v
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 320
                    label: pg.createKind === "webapp" ? I18n.tr("Web Address (URL)") : I18n.tr("Terminal Command")
                    desc: pg.createKind === "webapp" ? "https://..." : "lazygit / htop / yazi"
                    source: pg.createKind
                    Field {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        width: 300
                        placeholder: pg.createKind === "webapp" ? "https://linear.app" : "lazygit"
                        text: pg.newUrlOrCmd
                        onEdited: v => pg.newUrlOrCmd = v
                    }
                }

                SettingRow {
                    visible: pg.createKind === "tui"
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 200
                    label: I18n.tr("Window Style")
                    desc: I18n.tr("Floating centered window or tiled window")
                    source: "tui"
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Btn {
                            compact: true; primary: pg.newStyle === "float"
                            text: "FLOAT"
                            onAct: pg.newStyle = "float"
                        }
                        Btn {
                            compact: true; primary: pg.newStyle === "tile"
                            text: "TILE"
                            onAct: pg.newStyle = "tile"
                        }
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 340
                    label: I18n.tr("Icon URL or Icon Name")
                    desc: pg.createKind === "webapp"
                        ? I18n.tr("Leave empty to auto-fetch site favicon, or paste PNG URL from dashboardicons.com")
                        : I18n.tr("Icon name or PNG URL from dashboardicons.com")
                    source: "icon"
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Field {
                            width: 210
                            placeholder: "https://... or icon-name"
                            text: pg.newIcon
                            onEdited: v => pg.newIcon = v
                        }
                        Btn {
                            compact: true
                            text: I18n.tr("ICONS")
                            onAct: pg.runCmd(["apps", "icons"])
                        }
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 360
                    label: I18n.tr("Create Launcher")
                    desc: I18n.tr("Installs .desktop entry into ~/.local/share/applications/")
                    source: "install"
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Btn {
                            compact: true
                            text: I18n.tr("TERMINAL WIZARD…")
                            onAct: pg.runCmd(["apps", "install", pg.createKind])
                        }
                        Btn {
                            compact: true; primary: true
                            armed: pg.newName.trim() !== "" && pg.newUrlOrCmd.trim() !== ""
                            text: I18n.tr("CREATE NOW")
                            onAct: {
                                var n = pg.newName.trim();
                                var u = pg.newUrlOrCmd.trim();
                                var ic = pg.newIcon.trim();
                                if (!n || !u) return;
                                if (pg.createKind === "webapp") {
                                    var args = ["apps", "create", "webapp", n, u];
                                    if (ic !== "") args.push(ic);
                                    pg.runCmd(args);
                                } else {
                                    pg.runCmd(["apps", "create", "tui", n, u, pg.newStyle, ic !== "" ? ic : "utilities-terminal"]);
                                }
                                pg.newName = "";
                                pg.newUrlOrCmd = "";
                                pg.newIcon = "";
                                pg.activeTab = "apps";
                            }
                        }
                    }
                }
            }
        }
    }
}
