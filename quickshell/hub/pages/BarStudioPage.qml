pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import OmarchySettings.Ui
import OmarchySettings.Ui.Singletons
import "../Singletons"

// Native Omarchy Bar & Shell Studio:
// Manages ~/.config/omarchy/shell.json directly via omarchy-control-ctl:
// - Active bar style (.bar.id: Built-in Omarchy Bar or any installed bar plugin like custom.island-bar)
// - Bar placement (top/bottom/left/right), transparency, auto-hide, centered widget
// - Live Left / Center / Right slot builder (reorder up/down, move across slots, spacers with px width, enable/hide widgets)
// - Omarchy Dock (enabled, auto-hide) and Idle timers (screensaver & lock).
Item {
    id: page
    property var hub
    property bool subshellsOnly: false

    readonly property string ctl: (Quickshell.env("XDG_BIN_HOME") || Quickshell.env("HOME") + "/.local/bin") + "/omarchy-control-ctl"
    readonly property string spacerId: "omarchy.spacer"

    property bool loaded: false
    property var barState: ({
        id: "",
        position: "top",
        background: "opaque",
        transparent: false,
        autoHide: false,
        centerAnchor: "",
        dockEnabled: false,
        dockAutoHide: false,
        gear: { activeSwitchCount: true, networkWarning: true, batteryWarnings: true },
        layout: { left: [], center: [], right: [] },
        sizes: { left: [], center: [], right: [] }
    })
    property var idleState: ({ screensaver: 600, lock: 900 })
    property var plugins: []
    property bool busy: false

    readonly property var barStylePlugins: {
        var out = [
            { id: "", name: I18n.tr("Omarchy Default Bar"), author: "Omarchy", description: I18n.tr("Built-in Omarchy shell bar") }
        ];
        var list = page.plugins || [];
        for (var i = 0; i < list.length; i++) {
            var p = list[i];
            if (p && (p.kinds || []).indexOf("bar") !== -1)
                out.push(p);
        }
        return out;
    }

    readonly property var barWidgetPlugins: {
        var out = [];
        var list = page.plugins || [];
        for (var i = 0; i < list.length; i++) {
            var p = list[i];
            if (p && (p.kinds || []).indexOf("bar-widget") !== -1)
                out.push(p);
        }
        return out;
    }

    readonly property var offWidgets: {
        return page.barWidgetPlugins.filter(w => {
            return w.id !== page.spacerId && !page.inBar(w.id);
        }).sort((a, b) => String(a.name || a.id).localeCompare(String(b.name || b.id)));
    }

    function widgets(section) {
        var lay = (page.barState && page.barState.layout) || {};
        var list = lay[section];
        return Array.isArray(list) ? list : [];
    }

    function sizeAt(section, index) {
        var sz = (page.barState && page.barState.sizes) || {};
        var list = sz[section];
        var v = Array.isArray(list) ? list[index] : null;
        return (v === undefined || v === null) ? 12 : Number(v);
    }

    function inBar(id) {
        var secs = ["left", "center", "right"];
        for (var s = 0; s < secs.length; s++) {
            var list = page.widgets(secs[s]);
            for (var i = 0; i < list.length; i++)
                if (String(list[i]) === String(id))
                    return true;
        }
        return false;
    }

    function widgetName(id) {
        if (id === page.spacerId)
            return I18n.tr("Spacer");
        var list = page.plugins || [];
        for (var i = 0; i < list.length; i++)
            if (list[i].id === id)
                return list[i].name || id;
        return id;
    }

    function reload() {
        if (!stateProc.running)
            stateProc.running = true;
    }

    function runCmd(args) {
        if (actProc.running)
            return;
        page.busy = true;
        actProc.command = [page.ctl].concat(args);
        actProc.running = true;
    }

    onVisibleChanged: {
        if (page.visible)
            page.reload();
    }
    Component.onCompleted: page.reload()

    FileView {
        id: omarchyShellWatcher
        path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/omarchy/shell.json"
        watchChanges: true
        printErrors: false
        onFileChanged: {
            reload();
            page.reload();
        }
    }

    Process {
        id: stateProc
        command: [page.ctl, "bar", "state"]
        environment: Spawn.env
        stdout: StdioCollector { id: stateOut }
        onExited: code => {
            if (code !== 0)
                return;
            try {
                var d = JSON.parse(stateOut.text || "{}");
                if (d.bar) page.barState = d.bar;
                if (d.idle) page.idleState = d.idle;
                if (d.plugins) page.plugins = d.plugins;
                page.loaded = true;
            } catch (e) {}
        }
    }

    Process {
        id: actProc
        environment: Spawn.env
        onExited: {
            page.busy = false;
            page.reload();
        }
    }

    // ── Header ────────────────────────────────────────────────────────────────
    Column {
        id: head
        anchors.top: parent.top
        x: 0
        width: page.width - 14
        spacing: Tokens.s3

        Item {
            width: parent.width
            height: 14
            Row {
                id: ebrow
                height: Tokens.s5
                spacing: Tokens.s2
                anchors.verticalCenter: parent.verticalCenter
                Rectangle { width: 16; height: 1; color: Tokens.ink; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    text: UiPreferences.brandMark("力"); color: Tokens.ink; font.family: Tokens.jp
                    font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: I18n.tr("OMARCHY SHELL"); color: Tokens.inkMuted; font.family: Tokens.ui
                    font.pixelSize: 9; font.weight: Font.Medium; font.letterSpacing: Tokens.trackMark
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            Rectangle {
                anchors { left: ebrow.right; right: parent.right; verticalCenter: parent.verticalCenter }
                anchors.leftMargin: Tokens.s3
                height: 1; color: Tokens.lineSoft
            }
        }
        Text {
            text: page.subshellsOnly ? I18n.tr("Shell & Bar Styles") : I18n.tr("Bar Studio")
            color: Tokens.ink
            font.family: Tokens.display
            font.pixelSize: Tokens.fTitle
        }
        Text {
            width: parent.width
            text: page.subshellsOnly
                ? I18n.tr("Choose which Omarchy bar plugin draws your panel, configure the dock, and set session idle timers.")
                : I18n.tr("Arrange Left, Center and Right bar slots, toggle transparency and position, and enable or hide bar widgets in ~/.config/omarchy/shell.json.")
            color: Tokens.inkMuted
            font.family: Tokens.ui
            font.pixelSize: Tokens.fBody
            wrapMode: Text.WordWrap
        }
    }

    // ── Body ──────────────────────────────────────────────────────────────────
    Flickable {
        id: flick
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; topMargin: Tokens.s5 }
        contentWidth: width
        contentHeight: Math.max(col.height, flick.height)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollRail { policy: ScrollBar.AsNeeded }
        WheelScroll { }

        CardColumns {
            id: col
            width: flick.width - 14
            spacing: Tokens.s5
            fillTo: flick.height

            // ── 1. ACTIVE BAR STYLE (.bar.id) ────────────────────────────────
            SettingCard {
                property bool fullWidth: true
                width: col.colWidth
                title: I18n.tr("ACTIVE BAR STYLE")
                kana: "帯"

                Item {
                    width: parent.width
                    height: styleFlow.implicitHeight + Tokens.s4 * 2

                    Flow {
                        id: styleFlow
                        anchors { left: parent.left; right: parent.right; top: parent.top }
                        anchors.margins: Tokens.s4
                        spacing: Tokens.s3

                        Repeater {
                            model: page.barStylePlugins
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool active: String(page.barState.id || "") === String(modelData.id || "")
                                width: Math.max(220, Math.floor((styleFlow.width - Tokens.s3 * 2) / 3))
                                height: 74
                                radius: Tokens.radius
                                color: active ? Tokens.bone : (stHov.hovered ? Tokens.tint5 : "transparent")
                                border.width: Tokens.border
                                border.color: active ? Tokens.bone : (stHov.hovered ? Tokens.lineStrong : Tokens.line)
                                Behavior on color { ColorAnimation { duration: Tokens.snap } }

                                Column {
                                    anchors.left: parent.left; anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: Tokens.s3
                                    spacing: 3
                                    Row {
                                        width: parent.width
                                        spacing: 6
                                        Text {
                                            text: modelData.name || modelData.id
                                            color: parent.parent.parent.active ? Tokens.inkOnBone : Tokens.ink
                                            font.family: Tokens.ui; font.pixelSize: Tokens.fBody; font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            visible: parent.parent.parent.active
                                            text: "● " + I18n.tr("ACTIVE")
                                            color: Tokens.inkOnBoneDim
                                            font.family: Tokens.mono; font.pixelSize: 10
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }
                                    Text {
                                        width: parent.width
                                        text: modelData.id ? (modelData.id + (modelData.author ? (" · " + modelData.author) : "")) : I18n.tr("Built-in Omarchy Bar")
                                        color: parent.parent.active ? Tokens.inkOnBoneDim : Tokens.inkFaint
                                        font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                                        elide: Text.ElideRight
                                    }
                                }
                                HoverHandler { id: stHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: page.runCmd(["set", "bar-id", String(modelData.id || "")])
                                }
                            }
                        }
                    }
                }
            }

            // ── 2. PLACEMENT & APPEARANCE ────────────────────────────────────
            SettingCard {
                width: col.colWidth
                title: I18n.tr("PLACEMENT & APPEARANCE")
                kana: "位"

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 260
                    label: I18n.tr("Position")
                    desc: I18n.tr("Screen edge where the bar sits.")
                    source: "shell.json"
                    Seg {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        options: ["TOP", "BOTTOM", "LEFT", "RIGHT"]
                        current: String(page.barState.position || "top").toUpperCase()
                        onChose: key => page.runCmd(["set", "bar-position", key.toLowerCase()])
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    controlWidth: 250
                    label: I18n.tr("Bar background")
                    desc: I18n.tr("Opaque solid surface, glassy blur, or fully transparent.")
                    source: "shell.json"
                    Seg {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        options: ["OPAQUE", "GLASSY", "NONE"]
                        current: String(page.barState.background || (page.barState.transparent ? "none" : "opaque")).toUpperCase()
                        onChose: key => page.runCmd(["set", "bar-background", key.toLowerCase()])
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    controlWidth: 54
                    label: I18n.tr("Auto-hide bar")
                    desc: I18n.tr("Hide the bar until the pointer approaches its screen edge.")
                    source: "shell.json"
                    Sw {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        on: page.barState.autoHide === true
                        onToggled: v => page.runCmd(["set", "bar-autohide", v ? "true" : "false"])
                    }
                }
            }

            // ── 3. DOCK & IDLE TIMERS ────────────────────────────────────────
            SettingCard {
                width: col.colWidth
                title: I18n.tr("DOCK & IDLE TIMERS")
                kana: "台"

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    controlWidth: 54
                    label: I18n.tr("Enable Omarchy Dock")
                    desc: I18n.tr("Show the application dock from omarchy-shell.")
                    source: "shell.json"
                    Sw {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        on: page.barState.dockEnabled === true
                        onToggled: v => page.runCmd(["set", "dock-enabled", v ? "true" : "false"])
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    controlWidth: 54
                    label: I18n.tr("Auto-hide Dock")
                    desc: I18n.tr("Reveal the dock only when hovering the bottom edge.")
                    source: "shell.json"
                    Sw {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        on: page.barState.dockAutoHide === true
                        onToggled: v => page.runCmd(["set", "dock-autohide", v ? "true" : "false"])
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    controlWidth: 220
                    label: I18n.tr("Screensaver timeout")
                    desc: I18n.tr("Idle time before launching the Omarchy screensaver.")
                    source: "shell.json"
                    Seg {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        options: ["2M", "5M", "10M", "15M", "30M"]
                        current: Math.max(1, Math.round(Number(page.idleState.screensaver || 600) / 60)) + "M"
                        onChose: key => page.runCmd(["set", "idle-screensaver", String( parseInt(key) * 60 )])
                    }
                }

                SettingRow {
                    anchors.left: parent.left; anchors.right: parent.right
                    divider: true
                    controlWidth: 220
                    label: I18n.tr("Auto-lock timeout")
                    desc: I18n.tr("Idle time before locking the session.")
                    source: "shell.json"
                    Seg {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        options: ["5M", "10M", "15M", "30M", "60M"]
                        current: Math.max(1, Math.round(Number(page.idleState.lock || 900) / 60)) + "M"
                        onChose: key => page.runCmd(["set", "idle-lock", String( parseInt(key) * 60 )])
                    }
                }
            }

            // ── 4. BAR LAYOUT SLOTS: LEFT, CENTER, RIGHT ─────────────────────
            Repeater {
                model: page.subshellsOnly ? [] : [
                    { key: "left", title: I18n.tr("LEFT SLOT"), kana: "左" },
                    { key: "center", title: I18n.tr("CENTER SLOT"), kana: "中" },
                    { key: "right", title: I18n.tr("RIGHT SLOT"), kana: "右" }
                ]
                delegate: SettingCard {
                    id: slotCard
                    required property var modelData
                    readonly property string secKey: modelData.key
                    readonly property var slotItems: page.widgets(secKey)
                    property bool fullWidth: true
                    width: col.colWidth
                    title: modelData.title + " (" + slotItems.length + ")"
                    kana: modelData.kana

                    Repeater {
                        model: slotCard.slotItems
                        delegate: SettingRow {
                            id: wRow
                            required property var modelData
                            required property int index
                            readonly property string wid: String(modelData)
                            readonly property bool isSpacer: wid === page.spacerId
                            readonly property int spSize: page.sizeAt(slotCard.secKey, index)

                            anchors.left: parent.left; anchors.right: parent.right
                            divider: index > 0
                            controlWidth: 340
                            label: isSpacer ? (I18n.tr("Spacer") + " (" + spSize + " px)") : page.widgetName(wid)
                            desc: isSpacer ? I18n.tr("Blank gap in the bar") : wid
                            source: slotCard.secKey

                            Row {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Tokens.s1

                                // Up / Down within slot
                                Btn {
                                    compact: true
                                    armed: wRow.index > 0
                                    text: "↑"
                                    onAct: page.runCmd(["bar", "shift-at", slotCard.secKey, String(wRow.index), "up", wRow.wid])
                                }
                                Btn {
                                    compact: true
                                    armed: wRow.index + 1 < slotCard.slotItems.length
                                    text: "↓"
                                    onAct: page.runCmd(["bar", "shift-at", slotCard.secKey, String(wRow.index), "down", wRow.wid])
                                }

                                // Spacer width controls
                                Btn {
                                    visible: wRow.isSpacer
                                    compact: true
                                    text: "-4px"
                                    onAct: page.runCmd(["bar", "spacer", "size", slotCard.secKey, String(wRow.index), String(Math.max(0, wRow.spSize - 4))])
                                }
                                Btn {
                                    visible: wRow.isSpacer
                                    compact: true
                                    text: "+4px"
                                    onAct: page.runCmd(["bar", "spacer", "size", slotCard.secKey, String(wRow.index), String(Math.min(400, wRow.spSize + 4))])
                                }

                                // Move to another slot
                                Repeater {
                                    model: ["left", "center", "right"]
                                    delegate: Btn {
                                        required property string modelData
                                        visible: modelData !== slotCard.secKey
                                        compact: true
                                        text: "→ " + modelData.toUpperCase()
                                        onAct: page.runCmd(["bar", "move-at", slotCard.secKey, String(wRow.index), modelData, wRow.wid])
                                    }
                                }

                                // Remove spacer or hide widget
                                Btn {
                                    compact: true
                                    text: wRow.isSpacer ? I18n.tr("REMOVE") : I18n.tr("HIDE")
                                    onAct: {
                                        if (wRow.isSpacer)
                                            page.runCmd(["bar", "spacer", "remove", slotCard.secKey, String(wRow.index)]);
                                        else
                                            page.runCmd(["bar", "disable", wRow.wid]);
                                    }
                                }
                            }
                        }
                    }

                    Item {
                        width: parent.width
                        height: 48
                        Btn {
                            anchors.left: parent.left; anchors.leftMargin: Tokens.s4
                            anchors.verticalCenter: parent.verticalCenter
                            compact: true
                            text: "+ " + I18n.tr("ADD SPACER")
                            onAct: page.runCmd(["bar", "spacer", "add", slotCard.secKey, "12"])
                        }
                    }
                }
            }

            // ── 5. AVAILABLE / HIDDEN BAR WIDGETS ────────────────────────────
            SettingCard {
                property bool fullWidth: true
                width: col.colWidth
                visible: !page.subshellsOnly
                title: I18n.tr("AVAILABLE BAR WIDGETS") + " (" + page.offWidgets.length + ")"
                kana: "蔵"

                Repeater {
                    model: page.offWidgets
                    delegate: SettingRow {
                        required property var modelData
                        required property int index
                        anchors.left: parent.left; anchors.right: parent.right
                        divider: index > 0
                        controlWidth: 150
                        label: modelData.name || modelData.id
                        desc: (modelData.id || "") + (modelData.description ? (" — " + modelData.description) : "")
                        source: modelData.firstParty ? "built-in" : "plugin"

                        Btn {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            compact: true
                            primary: true
                            text: "+ " + I18n.tr("ADD TO BAR")
                            onAct: page.runCmd(["bar", "enable", modelData.id])
                        }
                    }
                }
            }
        }
    }
}
