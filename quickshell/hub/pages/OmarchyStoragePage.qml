pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import OmarchySettings.Ui
import OmarchySettings.Ui.Singletons
import "../Singletons"

// Native Omarchy Storage, Mounts, Btrfs Snapshots, SSD TRIM & Process Monitor page.
// Combines DiskSection and ProcessesSection from oma-control.
Item {
    id: pg
    property var hub
    readonly property bool fullBleed: true
    readonly property string ctl: (Quickshell.env("XDG_BIN_HOME") || Quickshell.env("HOME") + "/.local/bin") + "/omarchy-control-ctl"

    property string activeTab: "storage" // "storage" | "processes"
    property string procView: "cpu" // "cpu" | "memory" | "tree"

    property var diskData: ({
        mounts: [],
        drives: [],
        snapshots: [],
        swap: [],
        root: ({})
    })
    property var breakdownList: []
    property bool scanningBreakdown: false

    property var procData: ({
        cores: [],
        memory: ({}),
        load: ({}),
        busiest: [],
        heaviest: [],
        tree: []
    })

    function formatBytes(b) {
        var n = Number(b || 0);
        if (isNaN(n) || n <= 0) return "0 B";
        if (n < 1024 * 1024) return Math.round(n / 1024) + " KB";
        if (n < 1024 * 1024 * 1024) return (n / (1024 * 1024)).toFixed(1) + " MB";
        return (n / (1024 * 1024 * 1024)).toFixed(2) + " GB";
    }

    function reload() {
        if (!diskProc.running) diskProc.running = true;
        if (!procPoll.running) procPoll.running = true;
    }

    function runCmd(args) {
        if (actProc.running) return;
        actProc.command = [pg.ctl].concat(args);
        actProc.running = true;
    }

    function scanBreakdown() {
        if (pg.scanningBreakdown) return;
        pg.scanningBreakdown = true;
        bdProc.running = true;
    }

    onVisibleChanged: {
        if (pg.visible) pg.reload();
    }
    Component.onCompleted: pg.reload()

    Timer {
        interval: 2500
        running: pg.visible && pg.activeTab === "processes"
        repeat: true
        onTriggered: {
            if (!procPoll.running) procPoll.running = true;
        }
    }

    Process {
        id: diskProc
        command: [pg.ctl, "disk", "poll"]
        environment: Spawn.env
        stdout: StdioCollector { id: diskOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.diskData = JSON.parse(diskOut.text || "{}"); } catch (e) {}
        }
    }

    Process {
        id: bdProc
        command: [pg.ctl, "disk", "breakdown"]
        environment: Spawn.env
        stdout: StdioCollector { id: bdOut }
        onExited: code => {
            pg.scanningBreakdown = false;
            if (code !== 0) return;
            try {
                var d = JSON.parse(bdOut.text || "[]");
                pg.breakdownList = Array.isArray(d) ? d : (d.items || []);
            } catch (e) {}
        }
    }

    Process {
        id: procPoll
        command: [pg.ctl, "processes", "poll"]
        environment: Spawn.env
        stdout: StdioCollector { id: procOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.procData = JSON.parse(procOut.text || "{}"); } catch (e) {}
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
                text: UiPreferences.brandMark("盤"); color: Tokens.ink; font.family: Tokens.jp
                font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: I18n.tr("OMARCHY STORAGE, SNAPSHOTS & PROCESSES"); color: Tokens.inkMuted; font.family: Tokens.ui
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
                text: I18n.tr("Storage, Snapshots & Processes")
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
                    text: I18n.tr("RUN SSD TRIM")
                    onAct: pg.runCmd(["disk", "trim"])
                }
                Btn {
                    primary: true
                    text: "+ " + I18n.tr("CREATE BTRFS SNAPSHOT")
                    onAct: pg.runCmd(["disk", "snapshot"])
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
                        { k: "storage", label: I18n.tr("Drives, Mounts & Snapshots") },
                        { k: "processes", label: I18n.tr("Live Processes") }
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

            Row {
                visible: pg.activeTab === "processes"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Repeater {
                    model: [
                        { k: "cpu", label: I18n.tr("Top CPU") },
                        { k: "memory", label: I18n.tr("Top Memory") },
                        { k: "tree", label: I18n.tr("Process Tree") }
                    ]
                    delegate: Btn {
                        required property var modelData
                        compact: true
                        primary: pg.procView === modelData.k
                        text: modelData.label
                        onAct: pg.procView = modelData.k
                    }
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

            // ── TAB 1: STORAGE & SNAPSHOTS ────────────────────────────────────
            Column {
                width: parent.width
                visible: pg.activeTab === "storage"
                spacing: Tokens.s4

                SettingCard {
                    width: parent.width
                    title: I18n.tr("PARTITIONS & MOUNT POINTS")
                    kana: "区"

                    Repeater {
                        model: pg.diskData.mounts || []
                        delegate: SettingRow {
                            required property var modelData
                            required property int index
                            anchors.left: parent.left; anchors.right: parent.right
                            divider: index > 0
                            controlWidth: 260
                            label: (modelData.label ? (modelData.label + "  ") : "")
                                + (modelData.mount || modelData.path || modelData.device || "")
                                + "  [" + (modelData.fstype || "") + "]"
                            desc: modelData.used !== null && modelData.used !== undefined
                                ? (pg.formatBytes(modelData.used) + " / " + pg.formatBytes(modelData.size)
                                   + " (" + (modelData.percent || 0) + "%) · Free: " + pg.formatBytes(modelData.free))
                                : (pg.formatBytes(modelData.size) + " · " + I18n.tr("Not mounted"))
                            source: modelData.device || "disk"

                            Row {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                spacing: 6

                                Btn {
                                    visible: (modelData.mount || "") !== ""
                                    compact: true
                                    text: I18n.tr("OPEN")
                                    onAct: pg.runCmd(["disk", "open", modelData.mount])
                                }
                                Btn {
                                    visible: (modelData.mount || "") === ""
                                    compact: true
                                    text: I18n.tr("MOUNT")
                                    onAct: pg.runCmd(["disk", "mount", modelData.device])
                                }
                                Btn {
                                    visible: (modelData.mount || "") !== "" && modelData.mount !== "/" && modelData.mount !== "/boot"
                                    compact: true
                                    text: I18n.tr("UNMOUNT")
                                    onAct: pg.runCmd(["disk", "unmount", modelData.device])
                                }
                            }
                        }
                    }
                }

                SettingCard {
                    width: parent.width
                    title: I18n.tr("PHYSICAL DRIVES & SWAP")
                    kana: "器"

                    Repeater {
                        model: pg.diskData.drives || []
                        delegate: SettingRow {
                            required property var modelData
                            required property int index
                            anchors.left: parent.left; anchors.right: parent.right
                            divider: index > 0
                            controlWidth: 260
                            label: (modelData.model || modelData.device || "") + "  (" + (modelData.path || "") + ")"
                            desc: (modelData.transport ? (String(modelData.transport).toUpperCase() + " · ") : "")
                                + (modelData.rotational ? "HDD" : "SSD")
                                + (modelData.encrypted ? " · LUKS Encrypted" : "")
                                + " · Read: " + pg.formatBytes(modelData.readTotal)
                                + " / Write: " + pg.formatBytes(modelData.writeTotal)
                            source: modelData.system ? "system" : "drive"

                            Text {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                text: pg.formatBytes(modelData.size)
                                color: Tokens.ink; font.family: Tokens.mono; font.pixelSize: Tokens.fSmall
                            }
                        }
                    }

                    Repeater {
                        model: pg.diskData.swap || []
                        delegate: SettingRow {
                            required property var modelData
                            anchors.left: parent.left; anchors.right: parent.right
                            controlWidth: 260
                            label: "Swap: " + (modelData.name || "") + (modelData.zram ? " [ZRAM]" : "")
                            desc: I18n.tr("Used: %1 of %2").arg(pg.formatBytes(modelData.used)).arg(pg.formatBytes(modelData.size))
                            source: "swap"
                            Text {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                text: pg.formatBytes(modelData.size)
                                color: Tokens.inkMuted; font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                            }
                        }
                    }
                }

                SettingCard {
                    width: parent.width
                    title: I18n.tr("DIRECTORY USAGE BREAKDOWN & BTRFS SNAPSHOTS")
                    kana: "析"

                    SettingRow {
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: false; controlWidth: 220
                        label: I18n.tr("Disk Usage Breakdown")
                        desc: I18n.tr("Measure top directories in /home and /var")
                        source: "du"
                        Btn {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            compact: true
                            armed: !pg.scanningBreakdown
                            text: pg.scanningBreakdown ? I18n.tr("SCANNING…") : I18n.tr("SCAN FOLDERS")
                            onAct: pg.scanBreakdown()
                        }
                    }

                    Repeater {
                        model: pg.breakdownList
                        delegate: SettingRow {
                            required property var modelData
                            anchors.left: parent.left; anchors.right: parent.right
                            controlWidth: 200
                            label: modelData.label || modelData.path || ""
                            desc: modelData.path || ""
                            source: "dir"
                            Text {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                text: pg.formatBytes(modelData.bytes || modelData.size)
                                color: Tokens.ink; font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                            }
                        }
                    }

                    Repeater {
                        model: pg.diskData.snapshots || []
                        delegate: SettingRow {
                            required property var modelData
                            anchors.left: parent.left; anchors.right: parent.right
                            controlWidth: 200
                            label: "Snapshot #" + (modelData.id || modelData.number || "") + " · " + (modelData.description || "")
                            desc: modelData.date || ""
                            source: "snapper"
                        }
                    }
                }
            }

            // ── TAB 2: LIVE PROCESSES ─────────────────────────────────────────
            Column {
                width: parent.width
                visible: pg.activeTab === "processes"
                spacing: Tokens.s4

                Row {
                    width: parent.width
                    spacing: Tokens.s3

                    Repeater {
                        model: [
                            {
                                k: I18n.tr("CPU LOAD & TEMPERATURE"),
                                v: ((pg.procData.load && pg.procData.load.percent !== undefined) ? pg.procData.load.percent : 0) + "%",
                                sub: ((pg.procData.load && pg.procData.load.temp) ? (pg.procData.load.temp + "°C · ") : "")
                                    + "Load avg: " + ((pg.procData.load && pg.procData.load.avg1) || "0.00")
                            },
                            {
                                k: I18n.tr("MEMORY USED"),
                                v: pg.formatBytes(pg.procData.memory && pg.procData.memory.used),
                                sub: I18n.tr("of %1 total (%2 available)").arg(pg.formatBytes(pg.procData.memory && pg.procData.memory.total)).arg(pg.formatBytes(pg.procData.memory && pg.procData.memory.available))
                            },
                            {
                                k: I18n.tr("SWAP / ZRAM USED"),
                                v: pg.formatBytes(pg.procData.memory && pg.procData.memory.swapUsed),
                                sub: I18n.tr("of %1 swap total").arg(pg.formatBytes(pg.procData.memory && pg.procData.memory.swapTotal))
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

                SettingCard {
                    width: parent.width
                    title: pg.procView === "cpu" ? I18n.tr("HEAVIEST PROGRAMS BY CPU")
                         : pg.procView === "memory" ? I18n.tr("HEAVIEST PROGRAMS BY MEMORY")
                         : I18n.tr("ACTIVE PROCESS TREE")
                    kana: "程"

                    Repeater {
                        model: pg.procView === "cpu" ? (pg.procData.busiest || [])
                             : pg.procView === "memory" ? (pg.procData.heaviest || [])
                             : (pg.procData.tree || []).slice(0, 80)
                        delegate: SettingRow {
                            required property var modelData
                            required property int index
                            anchors.left: parent.left; anchors.right: parent.right
                            divider: index > 0
                            controlWidth: 280
                            label: (modelData.depth ? ("  ".repeat(Math.min(6, modelData.depth))) : "")
                                + (modelData.name || "")
                                + (modelData.pid ? ("  [PID " + modelData.pid + "]") : "")
                                + (modelData.count > 1 ? ("  (×" + modelData.count + ")") : "")
                            desc: "CPU: " + Number(modelData.cpu || 0).toFixed(1) + "%  ·  RAM: " + pg.formatBytes(modelData.memory || modelData.rss || 0)
                            source: modelData.container || "proc"

                            Row {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                Btn {
                                    compact: true
                                    text: I18n.tr("END")
                                    onAct: {
                                        var pids = modelData.pids ? modelData.pids.map(String) : [String(modelData.pid)];
                                        pg.runCmd(["processes", "end"].concat(pids));
                                    }
                                }
                                Btn {
                                    compact: true
                                    text: I18n.tr("KILL")
                                    onAct: {
                                        var pids = modelData.pids ? modelData.pids.map(String) : [String(modelData.pid)];
                                        pg.runCmd(["processes", "kill"].concat(pids));
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
