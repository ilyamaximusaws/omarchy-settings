pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import OmarchySettings.Ui
import OmarchySettings.Ui.Singletons
import "../Singletons"

// Connections > Speedtest: native integration of `omarchy-network-speedtest`
// (`omarchy-speedtest` / `/usr/lib/omarchy/speedtest`) inside Omarchy Settings.
// Streams live download and upload throughput in Mbps (with MB/s and peak
// readouts), measures RTT latency & jitter against speed.omarchy.org, persists
// recent runs to ~/.cache/omarchy-settings/speedtest-history.json, and can also
// summon the fullscreen `omarchy.speedtest` shell overlay on demand.
Item {
    id: tab

    property bool running: false
    property bool expectedStop: false
    property bool pendingRun: false
    property string pendingMode: "both" // "both" | "down" | "up"
    property string runMode: "both"     // "both" | "down" | "up"
    property string phase: ""           // "down" | "up" | ""
    property string stderrText: ""
    property string error: ""
    property bool hasRun: false

    property real downloadValue: 0
    property real uploadValue: 0
    property real downloadPeak: 0
    property real uploadPeak: 0

    property string routeKind: ""
    property string routeName: ""
    property string routeIface: ""
    property string routeIp: ""
    property string routeGateway: ""
    property string pingMs: "—"
    property string jitterMs: "—"
    property bool probingRoute: false

    property var scaleStops: [100, 250, 500, 1000, 2500, 5000, 10000]
    property real fullScale: 100

    property var historyList: []
    readonly property string historyPath: Quickshell.env("HOME") + "/.cache/omarchy-settings/speedtest-history.json"

    function formatMbps(val) {
        var n = Number(val || 0);
        if (!isFinite(n) || n <= 0)
            return "0";
        return n < 10 ? n.toFixed(1) : Math.round(n).toString();
    }

    function formatMBps(val) {
        var n = Number(val || 0) / 8.0;
        if (!isFinite(n) || n <= 0)
            return "0.0 MB/s";
        return (n < 10 ? n.toFixed(2) : n.toFixed(1)) + " MB/s";
    }

    function resetScale() {
        tab.fullScale = tab.scaleStops[0];
    }

    function expandScale(value) {
        for (var i = 0; i < tab.scaleStops.length; i++) {
            if (value <= tab.scaleStops[i] * 0.92) {
                if (tab.scaleStops[i] > tab.fullScale)
                    tab.fullScale = tab.scaleStops[i];
                return;
            }
        }
        tab.fullScale = tab.scaleStops[tab.scaleStops.length - 1];
    }

    onDownloadValueChanged: expandScale(downloadValue)
    onUploadValueChanged: expandScale(uploadValue)

    Behavior on fullScale {
        enabled: !Tokens.reduceMotion
        NumberAnimation { duration: Tokens.durNormal; easing.type: Easing.OutCubic }
    }

    function refreshRouteAndPing() {
        if (!routeProc.running) {
            tab.probingRoute = true;
            routeProc.running = true;
        }
    }

    function loadHistory() {
        if (!historyReadProc.running)
            historyReadProc.running = true;
    }

    function saveHistoryEntry() {
        if (tab.downloadValue <= 0 && tab.uploadValue <= 0)
            return;
        var now = new Date();
        var pad = function(n) { return n < 10 ? "0" + n : "" + n; };
        var stamp = pad(now.getHours()) + ":" + pad(now.getMinutes()) + ":" + pad(now.getSeconds());
        var entry = {
            time: stamp,
            route: (tab.routeName || tab.routeIface || "Network") + (tab.routeIface && tab.routeName !== tab.routeIface ? " (" + tab.routeIface + ")" : ""),
            ping: tab.pingMs !== "—" ? (tab.pingMs + " ms") : "—",
            downMbps: Number(tab.downloadValue.toFixed(1)),
            upMbps: Number(tab.uploadValue.toFixed(1)),
            downPeak: Number(tab.downloadPeak.toFixed(1)),
            upPeak: Number(tab.uploadPeak.toFixed(1))
        };
        var next = [entry].concat(tab.historyList || []).slice(0, 10);
        tab.historyList = next;
        historyWriteProc.payload = JSON.stringify(next);
        historyWriteProc.running = true;
    }

    function clearHistory() {
        tab.historyList = [];
        historyWriteProc.payload = "[]";
        historyWriteProc.running = true;
    }

    function updateSpeedTestLine(line) {
        var value = parseFloat(String(line || "").trim());
        if (!isFinite(value) || value < 0)
            return;
        if (tab.phase === "down") {
            tab.downloadValue = value;
            if (value > tab.downloadPeak)
                tab.downloadPeak = value;
        } else if (tab.phase === "up") {
            tab.uploadValue = value;
            if (value > tab.uploadPeak)
                tab.uploadPeak = value;
        }
    }

    function startSpeedTest(mode) {
        var targetMode = mode || "both";
        if (speedTestProc.running) {
            if (tab.expectedStop) {
                tab.pendingRun = true;
                tab.pendingMode = targetMode;
            }
            return;
        }
        tab.runMode = targetMode;
        tab.error = "";
        tab.stderrText = "";
        tab.hasRun = true;
        if (targetMode === "both" || targetMode === "down") {
            tab.downloadValue = 0;
            tab.downloadPeak = 0;
        }
        if (targetMode === "both" || targetMode === "up") {
            tab.uploadValue = 0;
            tab.uploadPeak = 0;
        }
        tab.resetScale();
        tab.running = true;
        tab.refreshRouteAndPing();
        if (targetMode === "both" || targetMode === "down")
            downDial.ignite();
        if (targetMode === "both" || targetMode === "up")
            upDial.ignite();
        tab.startPhase(targetMode === "up" ? "up" : "down");
    }

    function startPhase(nextPhase) {
        tab.expectedStop = false;
        tab.phase = nextPhase;
        tab.stderrText = "";
        speedTestProc.command = ["omarchy-network-speedtest", nextPhase];
        speedTestProc.running = true;
        phaseWatchdog.restart();
    }

    function stopSpeedTest(userCancelled) {
        phaseWatchdog.stop();
        tab.pendingRun = false;
        if (!userCancelled && tab.running)
            tab.error = I18n.tr("Speed test timed out.");
        tab.phase = "";
        tab.running = false;
        if (speedTestProc.running) {
            tab.expectedStop = true;
            speedTestProc.running = false;
        }
    }

    function finishPhase() {
        if (tab.phase === "down" && tab.runMode === "both") {
            tab.startPhase("up");
            return;
        }
        tab.phase = "";
        tab.running = false;
        tab.expectedStop = false;
        tab.saveHistoryEntry();
    }

    function summonFullscreenOverlay() {
        if (tab.running)
            tab.stopSpeedTest(true);
        var payload = tab.routeName ? JSON.stringify({ connection: tab.routeName }) : "{}";
        Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omarchy.speedtest", payload]);
    }

    Component.onCompleted: {
        tab.refreshRouteAndPing();
        tab.loadHistory();
    }

    Component.onDestruction: {
        if (speedTestProc.running) {
            tab.expectedStop = true;
            speedTestProc.running = false;
        }
    }

    Process {
        id: speedTestProc
        stdout: SplitParser {
            onRead: function(line) { tab.updateSpeedTestLine(line); }
        }
        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                tab.stderrText = String(this.text || "").trim();
                if (tab.error !== "" && tab.stderrText !== "")
                    tab.error = tab.stderrText;
            }
        }
        onExited: function(exitCode) {
            phaseWatchdog.stop();
            if (tab.pendingRun) {
                var nextM = tab.pendingMode;
                tab.pendingRun = false;
                tab.expectedStop = false;
                Qt.callLater(function() { tab.startSpeedTest(nextM); });
                return;
            }
            if (!tab.expectedStop && exitCode !== 0) {
                tab.error = tab.stderrText || I18n.tr("Speed test failed. Check that omarchy-speedtest is installed and internet is reachable.");
                tab.phase = "";
                tab.running = false;
                return;
            }
            if (tab.expectedStop) {
                tab.expectedStop = false;
                return;
            }
            tab.finishPhase();
        }
    }

    Timer {
        id: phaseWatchdog
        interval: 22000
        repeat: false
        onTriggered: tab.stopSpeedTest(false)
    }

    Process {
        id: routeProc
        command: [
            "bash", "-c",
            "st=$(omarchy-network-status 2>/dev/null || true); " +
            "kind=$(printf '%s' \"$st\" | cut -f1); " +
            "name=$(printf '%s' \"$st\" | cut -f2); " +
            "rt=$(ip -4 route get 1.1.1.1 2>/dev/null | head -n1); " +
            "iface=$(printf '%s' \"$rt\" | awk '{for(i=1;i<=NF;i++) if($i==\"dev\") {print $(i+1); exit}}'); " +
            "src=$(printf '%s' \"$rt\" | awk '{for(i=1;i<=NF;i++) if($i==\"src\") {print $(i+1); exit}}'); " +
            "gw=$(printf '%s' \"$rt\" | awk '{for(i=1;i<=NF;i++) if($i==\"via\") {print $(i+1); exit}}'); " +
            "p=$(ping -c 3 -i 0.2 -W 1 speed.omarchy.org 2>/dev/null || ping -c 3 -i 0.2 -W 1 1.1.1.1 2>/dev/null || true); " +
            "rtt=$(printf '%s\\n' \"$p\" | awk -F'/' '/rtt|round-trip/ {printf \"%.1f|%.1f\", $5, $7}'); " +
            "printf '%s\\t%s\\t%s\\t%s\\t%s\\t%s\\n' \"$kind\" \"$name\" \"$iface\" \"$src\" \"$gw\" \"$rtt\""
        ]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                tab.probingRoute = false;
                var line = String(this.text || "").trim();
                if (!line)
                    return;
                var parts = line.split("\t");
                tab.routeKind = parts[0] || "";
                tab.routeName = parts[1] || parts[2] || "Ethernet";
                tab.routeIface = parts[2] || "";
                tab.routeIp = parts[3] || "—";
                tab.routeGateway = parts[4] || "Direct / Tunnel";
                var rttParts = String(parts[5] || "").split("|");
                if (rttParts.length >= 2 && rttParts[0] !== "") {
                    tab.pingMs = rttParts[0];
                    tab.jitterMs = rttParts[1];
                }
            }
        }
        onExited: function() { tab.probingRoute = false; }
    }

    Process {
        id: historyReadProc
        command: ["bash", "-c", "cat " + JSON.stringify(tab.historyPath) + " 2>/dev/null || printf '[]'"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                try {
                    var parsed = JSON.parse(String(this.text || "[]").trim() || "[]");
                    if (Array.isArray(parsed))
                        tab.historyList = parsed;
                } catch (e) {
                    tab.historyList = [];
                }
            }
        }
    }

    Process {
        id: historyWriteProc
        property string payload: "[]"
        command: [
            "bash", "-c",
            "mkdir -p \"$(dirname " + JSON.stringify(tab.historyPath) + ")\" && printf '%s\\n' " + JSON.stringify(historyWriteProc.payload) + " > " + JSON.stringify(tab.historyPath)
        ]
    }

    // ── Embedded 270° instrument gauge (ported from Omarchy SpeedTestOverlay) ──
    component SpeedDial: Item {
        id: dial

        required property string label
        required property real value
        required property real peakValue
        required property bool live

        readonly property real diameter: Tokens.px(208)
        readonly property real dialStart: 135
        readonly property real dialSweep: 270
        readonly property int tickCount: 46
        readonly property real arcWidth: Tokens.px(4)
        readonly property real arcRadius: diameter / 2 - arcWidth - 2
        readonly property bool engaged: live || value > 0

        property real shown: 0
        readonly property real reading: ignition.running ? value : shown
        readonly property real fullScale: tab.fullScale
        readonly property real fraction: fullScale > 0 ? Math.max(0, Math.min(1, shown / fullScale)) : 0
        readonly property bool arcVisible: fraction > 0.004

        width: diameter
        height: diameter
        opacity: engaged ? 1.0 : 0.65

        Behavior on opacity {
            enabled: !Tokens.reduceMotion
            NumberAnimation { duration: Tokens.durSmall; easing.type: Easing.OutCubic }
        }

        Behavior on shown {
            enabled: !ignition.running && !Tokens.reduceMotion
            NumberAnimation { duration: 480; easing.type: Easing.OutCubic }
        }

        onValueChanged: {
            if (!ignition.running)
                shown = value;
        }

        function ignite() {
            if (Tokens.reduceMotion) {
                dial.shown = dial.value;
                return;
            }
            ignition.restart();
        }

        SequentialAnimation {
            id: ignition
            NumberAnimation {
                target: dial
                property: "shown"
                to: dial.fullScale
                duration: 420
                easing.type: Easing.InOutCubic
            }
            NumberAnimation {
                target: dial
                property: "shown"
                to: 0
                duration: 500
                easing.type: Easing.OutCubic
            }
            onFinished: dial.shown = dial.value
        }

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            // Full 270° background track
            ShapePath {
                strokeWidth: dial.arcWidth
                strokeColor: Tokens.lineSoft
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap

                PathAngleArc {
                    centerX: dial.width / 2
                    centerY: dial.height / 2
                    radiusX: dial.arcRadius
                    radiusY: dial.arcRadius
                    startAngle: dial.dialStart
                    sweepAngle: dial.dialSweep
                }
            }

            // Soft backlit glow under the active arc
            ShapePath {
                strokeWidth: dial.arcWidth * 3
                strokeColor: dial.arcVisible ? Qt.rgba(Tokens.sun.r, Tokens.sun.g, Tokens.sun.b, 0.18) : "transparent"
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap

                PathAngleArc {
                    centerX: dial.width / 2
                    centerY: dial.height / 2
                    radiusX: dial.arcRadius
                    radiusY: dial.arcRadius
                    startAngle: dial.dialStart
                    sweepAngle: dial.dialSweep * dial.fraction
                }
            }

            // Live value arc
            ShapePath {
                strokeWidth: dial.arcWidth
                strokeColor: dial.arcVisible ? Tokens.sun : "transparent"
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap

                PathAngleArc {
                    centerX: dial.width / 2
                    centerY: dial.height / 2
                    radiusX: dial.arcRadius
                    radiusY: dial.arcRadius
                    startAngle: dial.dialStart
                    sweepAngle: dial.dialSweep * dial.fraction
                }
            }
        }

        // Precision 46-tick ring inside the arc (every 5th tick is a major mark)
        Repeater {
            model: dial.tickCount

            Item {
                required property int index
                readonly property bool major: index % 5 === 0

                anchors.fill: parent
                rotation: dial.dialStart + (index / (dial.tickCount - 1)) * dial.dialSweep - 270

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: dial.arcWidth * 2 + (parent.major ? 2 : 4)
                    width: parent.major ? 2 : 1
                    height: parent.major ? Tokens.px(10) : Tokens.px(6)
                    radius: width / 2
                    color: parent.major ? Tokens.lineStrong : Tokens.lineSoft
                }
            }
        }

        // Hubless needle fading toward the center pivot
        Item {
            anchors.fill: parent
            rotation: dial.dialStart + dial.fraction * dial.dialSweep - 270

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: dial.arcWidth * 2 + Tokens.px(10)
                width: Tokens.px(3)
                height: dial.diameter * 0.31
                radius: width / 2

                gradient: Gradient {
                    GradientStop { position: 0.0; color: Tokens.sun }
                    GradientStop { position: 0.58; color: Tokens.sun }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }
        }

        // Digital tabular readout in the center-bottom of the dial
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.verticalCenter
            anchors.topMargin: Tokens.px(8)
            spacing: 2

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: tab.formatMbps(dial.reading)
                color: Tokens.ink
                font.family: Tokens.mono
                font.pixelSize: Tokens.px(30)
                font.weight: Font.Bold
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Mbps · " + tab.formatMBps(dial.reading)
                color: Tokens.inkMuted
                font.family: Tokens.mono
                font.pixelSize: Tokens.fTiny
            }
        }

        // Direction badge in the 90° bottom opening of the scale
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            spacing: 6

            Rectangle {
                width: 6
                height: 6
                radius: 3
                color: dial.live ? Tokens.sun : (dial.value > 0 ? Tokens.ink : Tokens.line)
                anchors.verticalCenter: parent.verticalCenter
            }

            Text {
                text: dial.label
                color: dial.live ? Tokens.ink : Tokens.inkDim
                font.family: Tokens.ui
                font.pixelSize: Tokens.fMicro
                font.weight: Font.DemiBold
                font.letterSpacing: Tokens.trackMark
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    Flickable {
        id: flick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: content.implicitHeight + Tokens.s5
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollRail { policy: ScrollBar.AsNeeded }
        WheelScroll { }

        Column {
            id: content
            width: flick.width - Tokens.s4
            spacing: Tokens.s4

            SettingCard {
                width: parent.width
                title: I18n.tr("OMARCHY SPEEDTEST")
                kana: "速度"
                collapsible: false

                // Top control bar: active connection route & action buttons
                SettingRow {
                    width: parent.width
                    label: tab.running
                        ? (tab.phase === "down" ? I18n.tr("Measuring download throughput…") : I18n.tr("Measuring upload throughput…"))
                        : (tab.routeName !== ""
                            ? I18n.tr("Active link: %1").arg(tab.routeName + (tab.routeIface && tab.routeName !== tab.routeIface ? " (" + tab.routeIface + ")" : ""))
                            : I18n.tr("Live bandwidth & latency benchmark"))
                    desc: I18n.tr("Streams multi-connection transfers via speed.omarchy.org (omarchy-network-speedtest). Scale: 0–%1 Mbps.").arg(Math.round(tab.fullScale))
                    controlWidth: actionRow.implicitWidth

                    Row {
                        id: actionRow
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.s2

                        Btn {
                            compact: true
                            armed: !tab.running
                            text: I18n.tr("DOWN ONLY")
                            onAct: tab.startSpeedTest("down")
                        }

                        Btn {
                            compact: true
                            armed: !tab.running
                            text: I18n.tr("UP ONLY")
                            onAct: tab.startSpeedTest("up")
                        }

                        Btn {
                            compact: true
                            text: I18n.tr("OVERLAY")
                            onAct: tab.summonFullscreenOverlay()
                        }

                        Btn {
                            primary: !tab.running
                            text: tab.running
                                ? I18n.tr("STOP")
                                : (tab.hasRun ? I18n.tr("RUN AGAIN") : I18n.tr("RUN SPEEDTEST"))
                            onAct: {
                                if (tab.running)
                                    tab.stopSpeedTest(true);
                                else
                                    tab.startSpeedTest("both");
                            }
                        }
                    }
                }

                // Dual gauge cluster + 4 telemetry cells
                Item {
                    width: parent.width
                    implicitHeight: clusterCol.implicitHeight + Tokens.s5 * 2

                    Column {
                        id: clusterCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.margins: Tokens.s4
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Tokens.s5

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: Math.min(Tokens.px(64), Math.max(Tokens.s4, (clusterCol.width - Tokens.px(440)) / 2))

                            SpeedDial {
                                id: downDial
                                label: I18n.tr("DOWNLOAD")
                                value: tab.downloadValue
                                peakValue: tab.downloadPeak
                                live: tab.running && tab.phase === "down"
                            }

                            SpeedDial {
                                id: upDial
                                label: I18n.tr("UPLOAD")
                                value: tab.uploadValue
                                peakValue: tab.uploadPeak
                                live: tab.running && tab.phase === "up"
                            }
                        }

                        // Error banner if the speedtest helper exits non-zero
                        Rectangle {
                            visible: tab.error !== ""
                            width: parent.width
                            implicitHeight: errLabel.implicitHeight + Tokens.s3 * 2
                            radius: Tokens.radius
                            color: Tokens.tint5
                            border.width: Tokens.border
                            border.color: Tokens.alert

                            Text {
                                id: errLabel
                                anchors.fill: parent
                                anchors.margins: Tokens.s3
                                text: tab.error
                                color: Tokens.ink
                                font.family: Tokens.ui
                                font.pixelSize: Tokens.fSmall
                                wrapMode: Text.WordWrap
                            }
                        }

                        // 4 structured metric cells (tabular-nums)
                        Grid {
                            id: metricsGrid
                            width: parent.width
                            columns: width >= 680 ? 4 : 2
                            columnSpacing: Tokens.s3
                            rowSpacing: Tokens.s3

                            readonly property real cellW: (width - columnSpacing * (columns - 1)) / columns

                            // 1. Ping & Jitter
                            Rectangle {
                                width: metricsGrid.cellW
                                height: 78
                                radius: Tokens.radius
                                color: Tokens.tint5
                                border.width: Tokens.border
                                border.color: Tokens.lineSoft

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: Tokens.s3
                                    spacing: 4

                                    Text {
                                        text: I18n.tr("PING / JITTER")
                                        color: Tokens.inkFaint
                                        font.family: Tokens.ui
                                        font.pixelSize: Tokens.fTiny
                                        font.weight: Font.Medium
                                        font.letterSpacing: Tokens.trackMark
                                    }
                                    Text {
                                        text: tab.pingMs !== "—" ? (tab.pingMs + " ms") : (tab.probingRoute ? "…" : "—")
                                        color: Tokens.ink
                                        font.family: Tokens.mono
                                        font.pixelSize: Tokens.fRow
                                        font.weight: Font.DemiBold
                                    }
                                    Text {
                                        text: I18n.tr("Jitter: %1").arg(tab.jitterMs !== "—" ? (tab.jitterMs + " ms") : "—")
                                        color: Tokens.inkMuted
                                        font.family: Tokens.mono
                                        font.pixelSize: Tokens.fTiny
                                    }
                                }
                            }

                            // 2. Download summary
                            Rectangle {
                                width: metricsGrid.cellW
                                height: 78
                                radius: Tokens.radius
                                color: Tokens.tint5
                                border.width: Tokens.border
                                border.color: (tab.running && tab.phase === "down") ? Tokens.sun : Tokens.lineSoft

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: Tokens.s3
                                    spacing: 4

                                    Text {
                                        text: I18n.tr("DOWNLOAD")
                                        color: Tokens.inkFaint
                                        font.family: Tokens.ui
                                        font.pixelSize: Tokens.fTiny
                                        font.weight: Font.Medium
                                        font.letterSpacing: Tokens.trackMark
                                    }
                                    Text {
                                        text: tab.downloadValue > 0 ? (tab.formatMbps(tab.downloadValue) + " Mbps") : "—"
                                        color: Tokens.ink
                                        font.family: Tokens.mono
                                        font.pixelSize: Tokens.fRow
                                        font.weight: Font.DemiBold
                                    }
                                    Text {
                                        text: tab.downloadValue > 0
                                            ? (tab.formatMBps(tab.downloadValue) + " · Peak " + tab.formatMbps(tab.downloadPeak))
                                            : I18n.tr("Not measured yet")
                                        color: Tokens.inkMuted
                                        font.family: Tokens.mono
                                        font.pixelSize: Tokens.fTiny
                                        elide: Text.ElideRight
                                        width: parent.width
                                    }
                                }
                            }

                            // 3. Upload summary
                            Rectangle {
                                width: metricsGrid.cellW
                                height: 78
                                radius: Tokens.radius
                                color: Tokens.tint5
                                border.width: Tokens.border
                                border.color: (tab.running && tab.phase === "up") ? Tokens.sun : Tokens.lineSoft

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: Tokens.s3
                                    spacing: 4

                                    Text {
                                        text: I18n.tr("UPLOAD")
                                        color: Tokens.inkFaint
                                        font.family: Tokens.ui
                                        font.pixelSize: Tokens.fTiny
                                        font.weight: Font.Medium
                                        font.letterSpacing: Tokens.trackMark
                                    }
                                    Text {
                                        text: tab.uploadValue > 0 ? (tab.formatMbps(tab.uploadValue) + " Mbps") : "—"
                                        color: Tokens.ink
                                        font.family: Tokens.mono
                                        font.pixelSize: Tokens.fRow
                                        font.weight: Font.DemiBold
                                    }
                                    Text {
                                        text: tab.uploadValue > 0
                                            ? (tab.formatMBps(tab.uploadValue) + " · Peak " + tab.formatMbps(tab.uploadPeak))
                                            : I18n.tr("Not measured yet")
                                        color: Tokens.inkMuted
                                        font.family: Tokens.mono
                                        font.pixelSize: Tokens.fTiny
                                        elide: Text.ElideRight
                                        width: parent.width
                                    }
                                }
                            }

                            // 4. Route & Interface
                            Rectangle {
                                width: metricsGrid.cellW
                                height: 78
                                radius: Tokens.radius
                                color: Tokens.tint5
                                border.width: Tokens.border
                                border.color: Tokens.lineSoft

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: Tokens.s3
                                    spacing: 4

                                    Text {
                                        text: I18n.tr("ACTIVE ROUTE")
                                        color: Tokens.inkFaint
                                        font.family: Tokens.ui
                                        font.pixelSize: Tokens.fTiny
                                        font.weight: Font.Medium
                                        font.letterSpacing: Tokens.trackMark
                                    }
                                    Text {
                                        text: (tab.routeIface || "—") + (tab.routeIp !== "—" && tab.routeIp !== "" ? (" · " + tab.routeIp) : "")
                                        color: Tokens.ink
                                        font.family: Tokens.mono
                                        font.pixelSize: Tokens.fSmall
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                        width: parent.width
                                    }
                                    Text {
                                        text: I18n.tr("GW: %1 · DNS: %2")
                                            .arg(tab.routeGateway || "—")
                                            .arg((NetworkTopic.dnsProvider || "dhcp").toUpperCase())
                                        color: Tokens.inkMuted
                                        font.family: Tokens.mono
                                        font.pixelSize: Tokens.fTiny
                                        elide: Text.ElideRight
                                        width: parent.width
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Recent speedtest runs card
            SettingCard {
                width: parent.width
                title: I18n.tr("RECENT MEASUREMENTS")
                kana: "履歴"
                collapsible: true
                summary: tab.historyList.length > 0 ? I18n.tr("%1 runs").arg(tab.historyList.length) : I18n.tr("Empty")

                SettingRow {
                    width: parent.width
                    label: I18n.tr("Saved benchmark history")
                    desc: tab.historyList.length > 0
                        ? I18n.tr("Last %1 speedtest runs recorded on this machine.").arg(tab.historyList.length)
                        : I18n.tr("Run a speedtest above to record download, upload and latency results.")
                    controlWidth: clearHistoryBtn.implicitWidth

                    Btn {
                        id: clearHistoryBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        armed: tab.historyList.length > 0
                        text: I18n.tr("CLEAR")
                        onAct: tab.clearHistory()
                    }
                }

                Repeater {
                    model: tab.historyList

                    delegate: SettingRow {
                        required property var modelData
                        width: parent.width
                        label: (modelData.time || "—") + "  ·  " + (modelData.route || "Network")
                        desc: I18n.tr("Ping: %1   ·   Peak Down: %2 Mbps   ·   Peak Up: %3 Mbps")
                            .arg(modelData.ping || "—")
                            .arg(tab.formatMbps(modelData.downPeak || modelData.downMbps || 0))
                            .arg(tab.formatMbps(modelData.upPeak || modelData.upMbps || 0))
                        controlWidth: histReadout.implicitWidth

                        Row {
                            id: histReadout
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Tokens.s4

                            Text {
                                text: "↓ " + tab.formatMbps(modelData.downMbps) + " Mbps (" + tab.formatMBps(modelData.downMbps) + ")"
                                color: Tokens.ink
                                font.family: Tokens.mono
                                font.pixelSize: Tokens.fSmall
                                font.weight: Font.DemiBold
                            }

                            Text {
                                text: "↑ " + tab.formatMbps(modelData.upMbps) + " Mbps (" + tab.formatMBps(modelData.upMbps) + ")"
                                color: Tokens.inkDim
                                font.family: Tokens.mono
                                font.pixelSize: Tokens.fSmall
                                font.weight: Font.Medium
                            }
                        }
                    }
                }
            }
        }
    }
}
