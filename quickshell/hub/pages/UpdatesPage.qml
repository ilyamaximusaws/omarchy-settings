pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import OmarchySettings.Ui
import OmarchySettings.Ui.Singletons
import "../Singletons"

// Native Omarchy Updates, Channel, Migrations & Package Manager page.
// Drives omarchy-update, omarchy-channel-set, pacman/AUR package inspection,
// cache cleaning, orphan removal and transaction history via omarchy-control-ctl.
Item {
    id: pg
    property var hub
    readonly property bool fullBleed: true

    readonly property string ctl: (Quickshell.env("XDG_BIN_HOME") || Quickshell.env("HOME") + "/.local/bin") + "/omarchy-control-ctl"
    property string activeTab: "pending" // "pending" | "history" | "installed" | "pacnew"
    property string searchQuery: ""

    property var aboutData: ({
        version: "3.6.3",
        channel: "stable",
        channels: ["stable", "edge", "dev"],
        migrations: 0,
        kernel: ""
    })
    property var pkgData: ({
        installed: 0,
        diskBytes: 0,
        cacheBytes: 0,
        pending: [],
        history: [],
        orphans: 0,
        pacnew: 0,
        checkedAt: 0
    })
    property var installedPackages: []
    property bool checking: false

    readonly property var filteredPackages: {
        var list = pg.installedPackages || [];
        var q = pg.searchQuery.trim().toLowerCase();
        if (q === "")
            return list.slice(0, 120);
        return list.filter(p => {
            var h = ((p.name || "") + " " + (p.desc || "") + " " + (p.repo || "")).toLowerCase();
            return h.indexOf(q) !== -1;
        }).slice(0, 120);
    }

    function formatBytes(b) {
        var n = Number(b || 0);
        if (isNaN(n) || n <= 0) return "0 B";
        if (n < 1024 * 1024) return Math.round(n / 1024) + " KB";
        if (n < 1024 * 1024 * 1024) return (n / (1024 * 1024)).toFixed(1) + " MB";
        return (n / (1024 * 1024 * 1024)).toFixed(2) + " GB";
    }

    function reload() {
        if (!aboutProc.running) aboutProc.running = true;
        if (!pkgProc.running) pkgProc.running = true;
        if (!pkgListProc.running) pkgListProc.running = true;
    }

    function refreshUpdates() {
        if (pg.checking) return;
        pg.checking = true;
        refreshProc.running = true;
    }

    function runCmd(args) {
        if (actProc.running) return;
        actProc.command = [pg.ctl].concat(args);
        actProc.running = true;
    }

    onVisibleChanged: {
        if (pg.visible)
            pg.reload();
    }
    Component.onCompleted: pg.reload()

    Process {
        id: aboutProc
        command: [pg.ctl, "about", "poll"]
        environment: Spawn.env
        stdout: StdioCollector { id: aboutOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.aboutData = JSON.parse(aboutOut.text || "{}"); } catch (e) {}
        }
    }

    Process {
        id: pkgProc
        command: [pg.ctl, "packages", "poll"]
        environment: Spawn.env
        stdout: StdioCollector { id: pkgOut }
        onExited: code => {
            if (code !== 0) return;
            try {
                pg.pkgData = JSON.parse(pkgOut.text || "{}");
                if ((pg.pkgData.pending || []).length === 0 && pg.activeTab === "pending")
                    pg.activeTab = "history";
            } catch (e) {}
        }
    }

    Process {
        id: pkgListProc
        command: [pg.ctl, "packages", "list"]
        environment: Spawn.env
        stdout: StdioCollector { id: pkgListOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.installedPackages = JSON.parse(pkgListOut.text || "[]"); } catch (e) {}
        }
    }

    Process {
        id: refreshProc
        command: [pg.ctl, "packages", "refresh"]
        environment: Spawn.env
        stdout: StdioCollector { id: refreshOut }
        onExited: code => {
            pg.checking = false;
            if (code === 0) {
                try { pg.pkgData = JSON.parse(refreshOut.text || "{}"); } catch (e) {}
            } else {
                pg.reload();
            }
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
                text: UiPreferences.brandMark("新"); color: Tokens.ink; font.family: Tokens.jp
                font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: I18n.tr("OMARCHY SYSTEM UPDATES & PACKAGES"); color: Tokens.inkMuted; font.family: Tokens.ui
                font.pixelSize: 9; font.weight: Font.Medium; font.letterSpacing: Tokens.trackMark
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        // The title shares its line with the page actions: at the Hub's 1120px
        // window the action row (four buttons here) used to sit on top of it.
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
                text: "Omarchy " + (pg.aboutData.version || "")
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
                    text: "+ " + I18n.tr("INSTALL PKG")
                    onAct: Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", "omarchy-pkg-install"])
                }
                Btn {
                    text: "+ " + I18n.tr("INSTALL AUR")
                    onAct: Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", "omarchy-pkg-aur-install"])
                }
                Btn {
                    armed: !pg.checking
                    text: pg.checking ? I18n.tr("CHECKING…") : I18n.tr("CHECK FOR UPDATES")
                    onAct: pg.refreshUpdates()
                }
                Btn {
                    primary: true
                    text: I18n.tr("RUN OMARCHY UPDATE")
                    onAct: pg.runCmd(["packages", "update"])
                }
            }
        }

        // Summary KPI strip
        Row {
            width: parent.width
            spacing: Tokens.s3

            Repeater {
                model: [
                    {
                        k: I18n.tr("PENDING UPDATES"),
                        v: "" + ((pg.pkgData.pending || []).length),
                        sub: I18n.tr("Channel: %1 · %2 migrations applied").arg(pg.aboutData.channel || "stable").arg(pg.aboutData.migrations || 0)
                    },
                    {
                        k: I18n.tr("INSTALLED PACKAGES"),
                        v: "" + (pg.pkgData.installed || 0),
                        sub: pg.formatBytes(pg.pkgData.diskBytes) + " · " + (pg.aboutData.kernel || "linux-omarchy")
                    },
                    {
                        k: I18n.tr("PACMAN CACHE & ORPHANS"),
                        v: pg.formatBytes(pg.pkgData.cacheBytes),
                        sub: I18n.tr("%1 orphans · %2 .pacnew files").arg(Number(pg.pkgData.orphans || 0)).arg(Number(pg.pkgData.pacnew || 0))
                    }
                ]
                delegate: Rectangle {
                    required property var modelData
                    width: Math.floor((parent.width - Tokens.s3 * 2) / 3)
                    height: 76
                    radius: Tokens.radius
                    color: "transparent"
                    border.width: Tokens.border
                    border.color: Tokens.line

                    Column {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: Tokens.s3
                        spacing: 2
                        Text {
                            text: modelData.k
                            color: Tokens.inkMuted; font.family: Tokens.ui
                            font.pixelSize: Tokens.fTiny; font.letterSpacing: Tokens.trackLabel
                        }
                        Text {
                            text: modelData.v
                            color: Tokens.ink; font.family: Tokens.display
                            font.pixelSize: Tokens.fValue
                        }
                        Text {
                            width: parent.width
                            text: modelData.sub
                            color: Tokens.inkFaint; font.family: Tokens.ui
                            font.pixelSize: Tokens.fTiny; elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        // Channel + maintenance row
        Item {
            width: parent.width
            height: 34

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.s2

                Repeater {
                    model: [
                        { k: "pending", label: I18n.tr("Pending Updates") + " (" + ((pg.pkgData.pending || []).length) + ")" },
                        { k: "history", label: I18n.tr("Recent History") + " (" + ((pg.pkgData.history || []).length) + ")" },
                        { k: "installed", label: I18n.tr("Installed") + " (" + (pg.pkgData.installed || 0) + ")" },
                        { k: "pacnew", label: I18n.tr("Config Conflicts (.pacnew)") + " (" + Number(pg.pkgData.pacnew || 0) + ")" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: pg.activeTab === modelData.k
                        width: tabT.implicitWidth + 20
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

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.s2

                Field {
                    visible: pg.activeTab === "installed"
                    width: 200
                    placeholder: I18n.tr("Search packages…")
                    text: pg.searchQuery
                    onEdited: v => pg.searchQuery = v
                }
                Btn {
                    compact: true
                    text: I18n.tr("CLEAN CACHE")
                    onAct: pg.runCmd(["packages", "clean"])
                }
                Btn {
                    visible: Number(pg.pkgData.orphans || 0) > 0
                    compact: true
                    text: I18n.tr("REMOVE ORPHANS")
                    onAct: pg.runCmd(["packages", "orphans"])
                }
            }
        }
    }

    // ── Body list ─────────────────────────────────────────────────────────────
    Flickable {
        id: flick
        anchors {
            left: parent.left; right: parent.right
            top: head.bottom; bottom: parent.bottom
            leftMargin: Tokens.s6; rightMargin: Tokens.s6
            topMargin: Tokens.s4; bottomMargin: Tokens.s6
        }
        contentWidth: width
        contentHeight: listCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollRail { policy: ScrollBar.AsNeeded }
        WheelScroll { }

        Column {
            id: listCol
            width: flick.width - 14
            spacing: Tokens.s2

            // TAB 1: PENDING UPDATES
            SettingCard {
                width: parent.width
                visible: pg.activeTab === "pending"
                title: I18n.tr("PACKAGES WAITING TO UPGRADE")
                kana: "待"

                Repeater {
                    model: pg.pkgData.pending || []
                    delegate: SettingRow {
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        controlWidth: 260
                        label: modelData.name || ""
                        desc: modelData.repo || "pacman"
                        source: "update"
                        Text {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            text: (modelData.from || "") + " → " + (modelData.to || "")
                            color: Tokens.ink; font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                        }
                    }
                }

                Item {
                    width: parent.width
                    visible: ((pg.pkgData.pending || []).length) === 0
                    height: visible ? 52 : 0
                    Text {
                        anchors.left: parent.left; anchors.leftMargin: Tokens.s4
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.tr("All Omarchy and Arch packages are up to date.")
                        color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                    }
                }
            }

            // TAB 2: RECENT PACMAN HISTORY
            SettingCard {
                width: parent.width
                visible: pg.activeTab === "history"
                title: I18n.tr("RECENT PACMAN TRANSACTIONS")
                kana: "歴"

                Repeater {
                    model: pg.pkgData.history || []
                    delegate: SettingRow {
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        controlWidth: 180
                        label: (modelData.verb || "").toUpperCase() + ": " + (modelData.name || "")
                            + ((modelData.count || 1) > 1 ? (" (+" + (modelData.count - 1) + " more)") : "")
                        desc: modelData.at || ""
                        source: "pacman.log"
                        Text {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            text: (modelData.count || 1) + " pkg"
                            color: Tokens.inkFaint; font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                        }
                    }
                }
            }

            // TAB 3: INSTALLED PACKAGES
            SettingCard {
                width: parent.width
                visible: pg.activeTab === "installed"
                title: I18n.tr("INSTALLED PACKAGES")
                kana: "庫"

                Repeater {
                    model: pg.filteredPackages
                    delegate: SettingRow {
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        controlWidth: 220
                        label: (modelData.name || "") + "  " + (modelData.version || "")
                        desc: modelData.desc || ""
                        source: modelData.foreign ? "AUR" : "repo"

                        Row {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s2
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: pg.formatBytes(modelData.bytes)
                                color: Tokens.inkMuted; font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                            }
                            Btn {
                                compact: true
                                text: I18n.tr("REMOVE")
                                onAct: pg.runCmd(["packages", "remove", modelData.name])
                            }
                        }
                    }
                }
            }

            // TAB 4: .PACNEW CONFLICTS
            SettingCard {
                width: parent.width
                visible: pg.activeTab === "pacnew"
                title: I18n.tr("CONFIGURATION CONFLICTS (.PACNEW / .PACSAVE)")
                kana: "突"

                SettingRow {
                    visible: Number(pg.pkgData.pacnew || 0) > 0
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: false
                    controlWidth: 160
                    label: I18n.tr("%1 unmerged .pacnew / .pacsave files").arg(Number(pg.pkgData.pacnew || 0))
                    desc: I18n.tr("Launch pacdiff with nvim -d to inspect and merge")
                    source: "pacnew"
                    Btn {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        text: I18n.tr("INSPECT")
                        onAct: pg.runCmd(["packages", "pacnew"])
                    }
                }

                Item {
                    width: parent.width
                    visible: Number(pg.pkgData.pacnew || 0) === 0
                    height: visible ? 52 : 0
                    Text {
                        anchors.left: parent.left; anchors.leftMargin: Tokens.s4
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.tr("No unmerged .pacnew or .pacsave files on disk.")
                        color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                    }
                }
            }
        }
    }
}
