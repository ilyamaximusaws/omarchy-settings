pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import OmarchySettings.Ui
import OmarchySettings.Ui.Singletons
import "../Singletons"

// Native Omarchy Overview, Quick Toggles, About System, Date/Time & News page.
// Combines OverviewSection, AboutSection and DateTimeSection from oma-control.
Item {
    id: pg
    property var hub
    readonly property bool fullBleed: true
    readonly property string ctl: (Quickshell.env("XDG_BIN_HOME") || Quickshell.env("HOME") + "/.local/bin") + "/omarchy-control-ctl"

    property var overviewData: ({
        toggles: [],
        attention: [],
        uptime: 0,
        updates: ({}),
        news: ({ items: [] })
    })
    property var aboutData: ({
        model: "",
        sku: "",
        version: "3.6.3",
        channel: "stable",
        channels: ["stable", "rc", "dev"],
        cpu: "",
        cpuCores: 0,
        cpuThreads: 0,
        cpuFrequency: 0,
        gpus: [],
        memoryBytes: 0,
        disk: ({}),
        kernel: "",
        compositor: "",
        shell: "",
        packages: 0,
        migrations: 0,
        uptimeSeconds: 0,
        osAgeDays: 0,
        lastUpdate: ""
    })
    property var datetimeData: ({
        timezone: "Europe/Moscow",
        now: "",
        ntp: true,
        synchronized: true
    })

    function formatBytes(b) {
        var n = Number(b || 0);
        if (isNaN(n) || n <= 0) return "—";
        if (n < 1024 * 1024 * 1024) return (n / (1024 * 1024)).toFixed(0) + " MB";
        return (n / (1024 * 1024 * 1024)).toFixed(1) + " GB";
    }

    function formatDuration(sec) {
        var s = Math.max(0, Number(sec || 0));
        var d = Math.floor(s / 86400);
        var h = Math.floor((s % 86400) / 3600);
        var m = Math.floor((s % 3600) / 60);
        var out = [];
        if (d > 0) out.push(d + "d");
        if (h > 0) out.push(h + "h");
        if (m > 0 || out.length === 0) out.push(m + "m");
        return out.join(" ");
    }

    function reload() {
        if (!overviewProc.running) overviewProc.running = true;
        if (!aboutProc.running) aboutProc.running = true;
        if (!dtProc.running) dtProc.running = true;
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

    Timer {
        interval: 6000
        running: pg.visible
        repeat: true
        onTriggered: {
            if (!overviewProc.running) overviewProc.running = true;
        }
    }

    Process {
        id: overviewProc
        command: [pg.ctl, "overview", "poll"]
        environment: Spawn.env
        stdout: StdioCollector { id: ovOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.overviewData = JSON.parse(ovOut.text || "{}"); } catch (e) {}
        }
    }

    Process {
        id: aboutProc
        command: [pg.ctl, "about", "poll"]
        environment: Spawn.env
        stdout: StdioCollector { id: abOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.aboutData = JSON.parse(abOut.text || "{}"); } catch (e) {}
        }
    }

    Process {
        id: dtProc
        command: [pg.ctl, "state", "datetime"]
        environment: Spawn.env
        stdout: StdioCollector { id: dtOut }
        onExited: code => {
            if (code !== 0) return;
            try {
                var d = JSON.parse(dtOut.text || "{}");
                if (d.datetime) pg.datetimeData = d.datetime;
            } catch (e) {}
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
                text: UiPreferences.brandMark("概"); color: Tokens.ink; font.family: Tokens.jp
                font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: I18n.tr("OMARCHY OVERVIEW & SYSTEM DOSSIER"); color: Tokens.inkMuted; font.family: Tokens.ui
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
                text: (pg.aboutData.model || "Omarchy Workstation") + " · Omarchy " + (pg.aboutData.version || "")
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
                    text: I18n.tr("COPY SYSTEM REPORT")
                    onAct: pg.runCmd(["about", "copy"])
                }
                Btn {
                    text: I18n.tr("REFRESH")
                    onAct: pg.reload()
                }
            }
        }

        // Quick Toggles row (Night light, Do not disturb, Stay awake, Dictation)
        Row {
            width: parent.width
            spacing: Tokens.s3

            Repeater {
                model: pg.overviewData.toggles || []
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool isOn: modelData.on === true
                    readonly property int cols: Math.max(1, (pg.overviewData.toggles || []).length)
                    width: Math.floor((parent.width - Tokens.s3 * (cols - 1)) / cols)
                    height: 68
                    radius: Tokens.radius
                    color: isOn ? Tokens.tint15 : (tHov.hovered ? Tokens.tint10 : "transparent")
                    border.width: Tokens.border
                    border.color: isOn ? Tokens.bone : (tHov.hovered ? Tokens.lineStrong : Tokens.line)

                    Column {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: Tokens.s3
                        spacing: 3

                        Row {
                            width: parent.width
                            spacing: Tokens.s2
                            Rectangle {
                                width: 8; height: 8; radius: 4
                                anchors.verticalCenter: parent.verticalCenter
                                color: parent.parent.parent.isOn ? "#3ec97a" : Tokens.inkFaint
                            }
                            Text {
                                text: I18n.tr(modelData.label || modelData.id || "")
                                color: Tokens.ink; font.family: Tokens.ui
                                font.pixelSize: Tokens.fSmall; font.weight: Font.DemiBold
                            }
                        }
                        Text {
                            width: parent.width
                            text: I18n.tr(modelData.note || (parent.parent.isOn ? "On" : "Off"))
                            color: Tokens.inkMuted; font.family: Tokens.ui
                            font.pixelSize: Tokens.fTiny; elide: Text.ElideRight
                        }
                    }

                    HoverHandler { id: tHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: pg.runCmd(["overview", "toggle", modelData.id]) }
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

            // Needs Attention notices
            SettingCard {
                width: parent.width
                visible: ((pg.overviewData.attention || []).length) > 0
                title: I18n.tr("NEEDS ATTENTION")
                kana: "警"

                Repeater {
                    model: pg.overviewData.attention || []
                    delegate: SettingRow {
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        controlWidth: 160
                        label: modelData.title || ""
                        desc: modelData.note || ""
                        source: "notice"

                        Btn {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            visible: (modelData.id || "") !== ""
                            compact: true
                            text: I18n.tr("DISMISS")
                            onAct: pg.runCmd(["overview", "dismiss", modelData.id])
                        }
                    }
                }
            }

            // Hardware & Software summary
            SettingCard {
                width: parent.width
                title: I18n.tr("HARDWARE & SOFTWARE SPECIFICATIONS")
                kana: "機"

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: false; controlWidth: 320
                    label: I18n.tr("Processor (CPU)")
                    desc: (pg.aboutData.cpuCores || 0) + " cores / " + (pg.aboutData.cpuThreads || 0) + " threads"
                        + (pg.aboutData.cpuFrequency ? (" · " + (Number(pg.aboutData.cpuFrequency) / 1000).toFixed(2) + " GHz") : "")
                    source: "hw"
                    Text {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: pg.aboutData.cpu || "—"
                        color: Tokens.ink; font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 340
                    label: I18n.tr("Graphics (GPU)")
                    desc: I18n.tr("Active display adapter")
                    source: "hw"
                    Text {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: ((pg.aboutData.gpus || []).join(" · ")) || "—"
                        color: Tokens.ink; font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 340
                    label: I18n.tr("Memory & System Drive")
                    desc: (pg.aboutData.disk && pg.aboutData.disk.model)
                        ? (pg.aboutData.disk.model + " (" + pg.formatBytes(pg.aboutData.disk.size) + ")") : ""
                    source: "hw"
                    Text {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: pg.formatBytes(pg.aboutData.memoryBytes) + " RAM"
                        color: Tokens.ink; font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 340
                    label: I18n.tr("Kernel & Compositor")
                    desc: (pg.aboutData.compositor || "Hyprland") + " · " + (pg.aboutData.shell || "Quickshell")
                    source: "os"
                    Text {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: pg.aboutData.kernel || "—"
                        color: Tokens.ink; font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 340
                    label: I18n.tr("System Uptime & OS Age")
                    desc: I18n.tr("Last updated: %1").arg(pg.aboutData.lastUpdate || "—")
                    source: "os"
                    Text {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: I18n.tr("Up %1 · %2 days old").arg(pg.formatDuration(pg.aboutData.uptimeSeconds)).arg(pg.aboutData.osAgeDays || 0)
                        color: Tokens.ink; font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 260
                    label: I18n.tr("Omarchy Release Channel")
                    desc: I18n.tr("Omarchy %1 · %2 migrations applied").arg(pg.aboutData.version || "").arg(pg.aboutData.migrations || 0)
                    source: "omarchy"
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Repeater {
                            model: ["stable", "rc", "dev"]
                            delegate: Btn {
                                required property string modelData
                                compact: true
                                primary: (pg.aboutData.channel || "stable") === modelData
                                text: modelData.toUpperCase()
                                onAct: {
                                    if (modelData !== pg.aboutData.channel)
                                        pg.runCmd(["about", "channel", modelData]);
                                }
                            }
                        }
                    }
                }
            }

            // Date & Time
            SettingCard {
                width: parent.width
                title: I18n.tr("DATE, TIME & TIMEZONE")
                kana: "時"

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: false; controlWidth: 220
                    label: I18n.tr("Timezone")
                    desc: pg.datetimeData.timezone || "UTC"
                    source: "timedatectl"
                    Btn {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        text: I18n.tr("CHANGE TIMEZONE…")
                        onAct: pg.runCmd(["menu", "run", "update.timezone"])
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 220
                    label: I18n.tr("System Clock & NTP Sync")
                    desc: (pg.datetimeData.now || "")
                        + (pg.datetimeData.ntp ? (pg.datetimeData.synchronized ? " · NTP synchronized" : " · NTP syncing") : " · NTP off")
                    source: "timedatectl"
                    Btn {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        text: I18n.tr("RESYNC TIME…")
                        onAct: pg.runCmd(["menu", "run", "update.time"])
                    }
                }
            }

            // Omarchy News feed
            SettingCard {
                width: parent.width
                visible: (((pg.overviewData.news && pg.overviewData.news.items) || []).length) > 0
                title: I18n.tr("OMARCHY NEWS (OMARCHY.ORG)")
                kana: "報"

                Repeater {
                    model: (pg.overviewData.news && pg.overviewData.news.items) || []
                    delegate: SettingRow {
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        controlWidth: 160
                        label: (modelData.shown ? ("[" + modelData.shown + "]  ") : "") + (modelData.title || "")
                        desc: modelData.summary || ""
                        source: modelData.read ? "read" : "new"

                        Btn {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            compact: true
                            text: I18n.tr("READ")
                            onAct: pg.runCmd(["news", "open", modelData.url || ""])
                        }
                    }
                }
            }
        }
    }
}
