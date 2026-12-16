pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import OmarchySettings.Ui
import OmarchySettings.Ui.Singletons
import "../Singletons"

// Full Omarchy shell plugin manager (ported from OmaControl's PluginsSection):
// - Installed plugins summary (updates waiting, switched on, disk usage)
// - Filter tabs (Installed by you / Built into Omarchy / Ready to update / All) + search
// - Add plugin by git URL (with "switch on after add" toggle & security notice)
// - Parallel git update checks & single-click update
// - Full detail view: version, author, license, disk size & .git size, kinds,
//   plugins.omarchy.org marketplace status (verified/stars/hearts/views/copies),
//   enable/disable switch, update, open repository, two-step confirm remove.
Item {
    id: pg

    property var hub
    readonly property bool fullBleed: true

    property bool loaded: false
    property var items: []
    property real diskBytes: 0
    property int installedCount: 0
    property int onCount: 0
    property real directoryAt: 0

    property var updates: ({ checkedAt: 0, results: {}, changes: {}, versions: {}, running: {}, last: {}, adding: null, lastAdd: null })
    property bool checkingUpdates: false
    property bool checkingDirectory: false

    property string selectedId: ""
    property string filterKind: "user"   // "user" | "builtin" | "updates" | "all"
    property string searchText: ""
    property string activeBarId: ""

    property bool addOpen: false
    property string addUrl: ""
    property bool addEnable: true
    property string addBusyError: ""
    property bool confirmRemoveArmed: false
    property string busyPluginId: ""
    property string busyAction: ""
    property string bannerError: ""

    readonly property string ctl: "/home/admin/.local/bin/omarchy-plugins-ctl"
    readonly property string query: {
        var s = pg.searchText.trim().toLowerCase();
        if (s !== "")
            return s;
        return (pg.hub && pg.hub.query) ? ("" + pg.hub.query).trim().toLowerCase() : "";
    }

    readonly property var userItems: {
        return (pg.items || []).filter(p => p && p.firstParty !== true);
    }
    readonly property var updateCount: {
        var res = (pg.updates && pg.updates.results) || {};
        var n = 0;
        for (var i = 0; i < pg.userItems.length; i++) {
            var c = Number(res[pg.userItems[i].id]);
            if (!isNaN(c) && c > 0)
                n++;
        }
        return n;
    }
    readonly property var filteredItems: {
        var base = pg.items || [];
        var res = (pg.updates && pg.updates.results) || {};
        if (pg.filterKind === "user") {
            base = base.filter(p => p && p.firstParty !== true);
        } else if (pg.filterKind === "builtin") {
            base = base.filter(p => p && p.firstParty === true);
        } else if (pg.filterKind === "updates") {
            base = base.filter(p => {
                if (!p || p.firstParty === true)
                    return false;
                var c = Number(res[p.id]);
                return !isNaN(c) && c > 0;
            });
        }
        var q = pg.query;
        if (q === "")
            return base;
        return base.filter(p => {
            var hay = [
                p.id || "",
                p.name || "",
                p.author || "",
                p.description || "",
                p.category || "",
                (p.kinds || []).join(" ")
            ].join(" ").toLowerCase();
            return hay.indexOf(q) !== -1;
        });
    }
    readonly property var selectedPlugin: {
        if (!pg.selectedId)
            return null;
        for (var i = 0; i < (pg.items || []).length; i++)
            if (pg.items[i].id === pg.selectedId)
                return pg.items[i];
        return null;
    }
    readonly property bool isAdding: !!(pg.updates && pg.updates.adding)

    function formatBytes(b) {
        var n = Number(b || 0);
        if (isNaN(n) || n <= 0)
            return "—";
        if (n < 1024)
            return n + " B";
        if (n < 1024 * 1024)
            return Math.round(n / 1024) + " KB";
        if (n < 1024 * 1024 * 1024)
            return (n / (1024 * 1024)).toFixed(1) + " MB";
        return (n / (1024 * 1024 * 1024)).toFixed(2) + " GB";
    }

    function formatKinds(kinds) {
        var ks = kinds || [];
        if (ks.length === 0)
            return I18n.tr("Shell plugin");
        return ks.map(k => {
            if (k === "bar-widget") return I18n.tr("Bar widget");
            if (k === "bar") return I18n.tr("Bar style");
            if (k === "panel") return I18n.tr("Panel");
            if (k === "overlay") return I18n.tr("Overlay");
            if (k === "menu") return I18n.tr("Menu");
            if (k === "service") return I18n.tr("Service");
            return k;
        }).join(" · ");
    }

    function formatAgo(ts) {
        var t = Number(ts || 0);
        if (!t)
            return "";
        var diff = Math.max(0, Math.floor(Date.now() / 1000) - t);
        if (diff < 60)
            return I18n.tr("just now");
        if (diff < 3600)
            return Math.floor(diff / 60) + "m";
        if (diff < 86400)
            return Math.floor(diff / 3600) + "h";
        return Math.floor(diff / 86400) + "d";
    }

    function updateStatusFor(p) {
        if (!p || p.firstParty === true)
            return { state: "builtin", text: I18n.tr("Built in"), count: 0 };
        var id = p.id;
        var running = (pg.updates && pg.updates.running) || {};
        if (running[id] || (pg.busyPluginId === id && pg.busyAction === "update"))
            return { state: "updating", text: I18n.tr("updating…"), count: 0 };
        var res = (pg.updates && pg.updates.results) || {};
        if (res[id] === undefined) {
            return pg.checkingUpdates
                ? { state: "checking", text: I18n.tr("checking…"), count: 0 }
                : { state: "unchecked", text: I18n.tr("Not checked"), count: 0 };
        }
        var c = Number(res[id]);
        if (c > 0) {
            var ver = ((pg.updates && pg.updates.versions) || {})[id] || "";
            return { state: "available", text: ver ? ("v" + ver + " (+" + c + ")") : ("+" + c), count: c };
        }
        if (c === 0)
            return { state: "current", text: I18n.tr("Up to date"), count: 0 };
        if (c === -1)
            return { state: "nongit", text: I18n.tr("not from git"), count: 0 };
        if (c === -3)
            return { state: "auth", text: I18n.tr("needs sign-in"), count: 0 };
        return { state: "unreachable", text: I18n.tr("unreachable"), count: 0 };
    }

    function marketplaceStatusText(p) {
        if (!p)
            return "";
        if (!p.looked)
            return I18n.tr("Not checked yet");
        if (p.verified)
            return I18n.tr("Verified");
        if (p.listed && p.reviewed && p.pristine === false)
            return I18n.tr("Listed, changed on this machine");
        if (p.listed)
            return I18n.tr("Listed, not verified");
        return I18n.tr("Not listed");
    }

    function pollAll(fetchDirectory) {
        if (!pollProc.running)
            pollProc.running = true;
        if (!updatesCacheProc.running)
            updatesCacheProc.running = true;
        if (!barIdProc.running)
            barIdProc.running = true;
        if (fetchDirectory && !dirFetchProc.running) {
            pg.checkingDirectory = true;
            dirFetchProc.running = true;
        }
    }

    function checkUpdates() {
        if (pg.checkingUpdates)
            return;
        pg.checkingUpdates = true;
        pg.bannerError = "";
        updatesCheckProc.running = true;
    }

    function refreshDirectory() {
        if (pg.checkingDirectory)
            return;
        pg.checkingDirectory = true;
        dirRefreshProc.running = true;
    }

    function togglePlugin(id, enable) {
        if (!id || pg.busyPluginId !== "")
            return;
        pg.busyPluginId = id;
        pg.busyAction = enable ? "enable" : "disable";
        pg.bannerError = "";
        mutProc.command = [pg.ctl, enable ? "enable" : "disable", id];
        mutProc.running = true;
    }

    function updatePlugin(id) {
        if (!id || pg.busyPluginId !== "")
            return;
        pg.busyPluginId = id;
        pg.busyAction = "update";
        pg.bannerError = "";
        mutProc.command = [pg.ctl, "update", id];
        mutProc.running = true;
    }

    function removePlugin(id) {
        if (!id || pg.busyPluginId !== "")
            return;
        pg.confirmRemoveArmed = false;
        pg.busyPluginId = id;
        pg.busyAction = "remove";
        pg.bannerError = "";
        mutProc.command = [pg.ctl, "remove", id];
        mutProc.running = true;
    }

    function openPluginRepo(id) {
        if (!id)
            return;
        siteProc.command = [pg.ctl, "site", id];
        siteProc.running = true;
    }

    function addPlugin() {
        var url = pg.addUrl.trim();
        if (!url || pg.isAdding || addProc.running)
            return;
        if (/^https?:\/\/[^\/]*@/i.test(url)) {
            pg.addBusyError = I18n.tr("Remove credentials from the URL first.");
            return;
        }
        pg.addBusyError = "";
        pg.bannerError = "";
        addProc.command = [pg.ctl, "add", url, pg.addEnable ? "enable" : "leave"];
        addProc.running = true;
    }

    function dismissAddStatus() {
        clearAddProc.running = true;
    }

    onVisibleChanged: {
        if (pg.visible)
            pg.pollAll(false);
    }
    Component.onCompleted: pg.pollAll(true)

    Process {
        id: pollProc
        command: [pg.ctl, "poll"]
        environment: Spawn.env
        stdout: StdioCollector { id: pollOut }
        stderr: StdioCollector { id: pollErr }
        onExited: code => {
            if (code !== 0) {
                pg.bannerError = (pollErr.text || "").trim() || I18n.tr("Couldn't read shell plugins.");
                return;
            }
            try {
                var data = JSON.parse(pollOut.text || "{}");
                pg.items = data.items || [];
                pg.diskBytes = Number(data.diskBytes || 0);
                pg.installedCount = Number(data.installed || 0);
                pg.onCount = Number(data.on || 0);
                pg.directoryAt = Number(data.directoryAt || 0);
                pg.loaded = true;
                if (pg.selectedId !== "" && !pg.selectedPlugin)
                    pg.selectedId = "";
            } catch (e) {
                pg.bannerError = I18n.tr("Invalid plugin report.");
            }
        }
    }

    Process {
        id: updatesCacheProc
        command: [pg.ctl, "updates-cached"]
        environment: Spawn.env
        stdout: StdioCollector { id: updatesCacheOut }
        onExited: code => {
            if (code !== 0)
                return;
            try {
                pg.updates = JSON.parse(updatesCacheOut.text || "{}");
            } catch (e) {}
        }
    }

    Process {
        id: updatesCheckProc
        command: [pg.ctl, "updates"]
        environment: Spawn.env
        stderr: StdioCollector { id: updatesCheckErr }
        onExited: code => {
            pg.checkingUpdates = false;
            if (code !== 0)
                pg.bannerError = (updatesCheckErr.text || "").trim() || I18n.tr("Update check failed.");
            updatesCacheProc.running = true;
            pollProc.running = true;
        }
    }

    Process {
        id: dirFetchProc
        command: [pg.ctl, "directory-fetch"]
        environment: Spawn.env
        onExited: {
            pg.checkingDirectory = false;
            pollProc.running = true;
        }
    }

    Process {
        id: dirRefreshProc
        command: [pg.ctl, "directory-refresh"]
        environment: Spawn.env
        onExited: {
            pg.checkingDirectory = false;
            pollProc.running = true;
        }
    }

    Process {
        id: barIdProc
        command: ["sh", "-c", "jq -r '.bar.id // \"\"' \"$HOME/.config/omarchy/shell.json\" 2>/dev/null || true"]
        environment: Spawn.env
        stdout: StdioCollector { id: barIdOut }
        onExited: pg.activeBarId = (barIdOut.text || "").trim()
    }

    Process {
        id: mutProc
        environment: Spawn.env
        stderr: StdioCollector { id: mutErr }
        onExited: code => {
            var act = pg.busyAction;
            var bid = pg.busyPluginId;
            pg.busyPluginId = "";
            pg.busyAction = "";
            if (code !== 0) {
                pg.bannerError = (mutErr.text || "").trim() || I18n.tr("Action failed.");
            } else {
                pg.bannerError = "";
                if (act === "remove" && pg.selectedId === bid)
                    pg.selectedId = "";
            }
            pg.pollAll(false);
        }
    }

    Process {
        id: addProc
        environment: Spawn.env
        stdout: StdioCollector { id: addOut }
        stderr: StdioCollector { id: addErr }
        onExited: code => {
            if (code === 0) {
                pg.addUrl = "";
                pg.addOpen = false;
            } else {
                pg.addBusyError = (addErr.text || "").trim() || I18n.tr("Failed to add plugin.");
            }
            try {
                if (addOut.text && addOut.text.trim().startsWith("{"))
                    pg.updates = JSON.parse(addOut.text);
            } catch (e) {}
            pg.pollAll(true);
        }
    }

    Process {
        id: clearAddProc
        command: [pg.ctl, "add-clear"]
        environment: Spawn.env
        stdout: StdioCollector { id: clearAddOut }
        onExited: {
            try { pg.updates = JSON.parse(clearAddOut.text || "{}"); } catch (e) {}
        }
    }

    Process {
        id: siteProc
        environment: Spawn.env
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
                text: UiPreferences.brandMark("力"); color: Tokens.ink; font.family: Tokens.jp
                font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: I18n.tr("SHELL PLUGINS"); color: Tokens.inkMuted; font.family: Tokens.ui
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
                text: I18n.tr("Shell Plugins")
                color: Tokens.ink
                font.family: Tokens.display
                font.pixelSize: Tokens.fTitle
            }
            Row {
                id: titleActions
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.s2
                visible: pg.selectedId === ""

                Btn {
                    text: pg.addOpen ? I18n.tr("CANCEL") : I18n.tr("+ ADD A PLUGIN")
                    onAct: {
                        pg.addOpen = !pg.addOpen;
                        pg.addBusyError = "";
                    }
                }
                Btn {
                    primary: pg.updateCount > 0
                    text: pg.checkingUpdates ? I18n.tr("CHECKING…") : I18n.tr("CHECK FOR UPDATES")
                    armed: !pg.checkingUpdates
                    onAct: pg.checkUpdates()
                }
            }
        }

        Text {
            width: Math.min(parent.width, 720)
            text: I18n.tr("Every plugin the shell knows about, what it provides, and whether a newer commit is waiting.")
            color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fBody
            wrapMode: Text.WordWrap
        }

        // Summary KPI strip (like OmaControl)
        Row {
            width: parent.width
            spacing: Tokens.s3
            visible: pg.selectedId === ""

            Repeater {
                model: [
                    {
                        k: I18n.tr("UPDATES WAITING"),
                        v: "" + pg.updateCount,
                        sub: pg.checkingUpdates
                            ? I18n.tr("Checking repositories…")
                            : (pg.updates && pg.updates.checkedAt
                                ? (I18n.tr("Checked ") + pg.formatAgo(pg.updates.checkedAt))
                                : I18n.tr("Not checked yet"))
                    },
                    {
                        k: I18n.tr("SWITCHED ON"),
                        v: "" + pg.onCount,
                        sub: I18n.tr("of %1 the shell has").arg(pg.installedCount)
                    },
                    {
                        k: I18n.tr("ON DISK"),
                        v: pg.formatBytes(pg.diskBytes),
                        sub: I18n.tr("across %1 you installed").arg(pg.userItems.length)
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
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: Tokens.s3
                        spacing: 2
                        Text {
                            text: modelData.k
                            color: Tokens.inkMuted; font.family: Tokens.ui
                            font.pixelSize: Tokens.fTiny; font.weight: Font.Medium
                            font.letterSpacing: Tokens.trackLabel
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
    }

    // ── Body ──────────────────────────────────────────────────────────────────
    Item {
        anchors {
            left: parent.left; right: parent.right
            top: head.bottom; bottom: parent.bottom
            leftMargin: Tokens.s6; rightMargin: Tokens.s6
            topMargin: Tokens.s4; bottomMargin: Tokens.s6
        }

        // Master list view
        Column {
            anchors.fill: parent
            spacing: Tokens.s3
            visible: pg.selectedId === ""

            // Error / lastAdd status banner
            Rectangle {
                width: parent.width
                visible: pg.bannerError !== "" || !!(pg.updates && pg.updates.lastAdd)
                height: visible ? 40 : 0
                radius: Tokens.radius
                color: Tokens.tint5
                border.width: Tokens.border
                border.color: Tokens.lineStrong

                Text {
                    anchors.left: parent.left; anchors.leftMargin: Tokens.s3
                    anchors.right: bannerDismiss.left; anchors.rightMargin: Tokens.s2
                    anchors.verticalCenter: parent.verticalCenter
                    text: pg.bannerError !== ""
                        ? pg.bannerError
                        : (pg.updates && pg.updates.lastAdd ? pg.updates.lastAdd.message : "")
                    color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                    elide: Text.ElideRight
                }
                Btn {
                    id: bannerDismiss
                    anchors.right: parent.right; anchors.rightMargin: Tokens.s2
                    anchors.verticalCenter: parent.verticalCenter
                    compact: true
                    text: I18n.tr("DISMISS")
                    onAct: {
                        pg.bannerError = "";
                        if (pg.updates && pg.updates.lastAdd)
                            pg.dismissAddStatus();
                    }
                }
            }

            // Add plugin drawer
            Rectangle {
                width: parent.width
                visible: pg.addOpen
                height: visible ? addCol.implicitHeight + Tokens.s4 * 2 : 0
                radius: Tokens.radius
                color: Tokens.tint5
                border.width: Tokens.border
                border.color: Tokens.lineStrong

                Column {
                    id: addCol
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.top: parent.top; anchors.margins: Tokens.s4
                    spacing: Tokens.s3

                    Column {
                        width: parent.width
                        spacing: 2
                        Text {
                            text: I18n.tr("Add a plugin")
                            color: Tokens.ink; font.family: Tokens.ui
                            font.pixelSize: Tokens.fBody; font.weight: Font.Medium
                        }
                        Text {
                            width: parent.width
                            text: I18n.tr("Clones the repository into ~/.config/omarchy/plugins and validates its manifest.")
                            color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            wrapMode: Text.WordWrap
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: Tokens.s2
                        Field {
                            id: urlField
                            width: parent.width - addGoBtn.width - Tokens.s2
                            tabular: true
                            placeholder: "https://github.com/author/omarchy-plugin"
                            text: pg.addUrl
                            onEdited: v => pg.addUrl = v
                            onAccepted: pg.addPlugin()
                        }
                        Btn {
                            id: addGoBtn
                            primary: true
                            armed: pg.addUrl.trim().length > 0 && !pg.isAdding && !addProc.running
                            text: (pg.isAdding || addProc.running) ? I18n.tr("CLONING…") : I18n.tr("ADD PLUGIN")
                            onAct: pg.addPlugin()
                        }
                    }

                    Item {
                        width: parent.width
                        height: 30
                        Column {
                            anchors.left: parent.left; anchors.right: addEnableSw.left; anchors.rightMargin: Tokens.s3
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                text: I18n.tr("Switch it on once it is added")
                                color: Tokens.inkDim; font.family: Tokens.ui; font.pixelSize: Tokens.fBody
                            }
                            Text {
                                text: I18n.tr("Leaves it installed and off when unchecked")
                                color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny
                            }
                        }
                        Sw {
                            id: addEnableSw
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            on: pg.addEnable
                            onToggled: v => pg.addEnable = v
                        }
                    }

                    Text {
                        width: parent.width
                        text: pg.addBusyError !== ""
                            ? pg.addBusyError
                            : I18n.tr("A plugin runs with your full session access. Add only repositories you trust.")
                        color: pg.addBusyError !== "" ? Tokens.ink : Tokens.inkFaint
                        font.family: Tokens.ui; font.pixelSize: Tokens.fTiny
                        wrapMode: Text.WordWrap
                    }
                }
            }

            // Filter tabs + search + marketplace refresh
            Item {
                width: parent.width
                height: 34

                Row {
                    id: filterTabs
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.s2

                    Repeater {
                        model: [
                            { k: "user", label: I18n.tr("Installed by you") + " (" + pg.userItems.length + ")" },
                            { k: "builtin", label: I18n.tr("Built into Omarchy") + " (" + Math.max(0, pg.installedCount - pg.userItems.length) + ")" },
                            { k: "updates", label: I18n.tr("Ready to update") + " (" + pg.updateCount + ")" },
                            { k: "all", label: I18n.tr("All plugins") + " (" + pg.installedCount + ")" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool active: pg.filterKind === modelData.k
                            width: ftText.implicitWidth + 20
                            height: 28
                            radius: Tokens.radius
                            color: active ? Tokens.bone : (fHov.hovered ? Tokens.tint10 : "transparent")
                            border.width: Tokens.border
                            border.color: active ? Tokens.bone : (fHov.hovered ? Tokens.lineStrong : Tokens.line)
                            Behavior on color { ColorAnimation { duration: Tokens.snap } }

                            Text {
                                id: ftText
                                anchors.centerIn: parent
                                text: modelData.label
                                color: parent.active ? Tokens.inkOnBone : Tokens.inkDim
                                font.family: Tokens.ui; font.pixelSize: Tokens.fTiny; font.weight: Font.Medium
                            }
                            HoverHandler { id: fHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: pg.filterKind = modelData.k }
                        }
                    }
                }

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Tokens.s2
                    Field {
                        width: 210
                        placeholder: I18n.tr("Search plugins…")
                        text: pg.searchText
                        onEdited: v => pg.searchText = v
                    }
                    Btn {
                        compact: true
                        armed: !pg.checkingDirectory
                        text: pg.checkingDirectory ? I18n.tr("CHECKING…") : I18n.tr("MARKETPLACE")
                        onAct: pg.refreshDirectory()
                    }
                }
            }

            // Table header
            Rectangle {
                width: parent.width
                height: 28
                color: "transparent"
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Tokens.line }

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: Tokens.s3
                    anchors.rightMargin: Tokens.s3
                    spacing: Tokens.s2

                    Text { width: parent.width * 0.34; anchors.verticalCenter: parent.verticalCenter; text: I18n.tr("PLUGIN"); color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny; font.letterSpacing: Tokens.trackLabel }
                    Text { width: parent.width * 0.16; anchors.verticalCenter: parent.verticalCenter; text: I18n.tr("AUTHOR"); color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny; font.letterSpacing: Tokens.trackLabel }
                    Text { width: parent.width * 0.10; anchors.verticalCenter: parent.verticalCenter; text: I18n.tr("INSTALLED"); color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny; font.letterSpacing: Tokens.trackLabel }
                    Text { width: parent.width * 0.14; anchors.verticalCenter: parent.verticalCenter; text: I18n.tr("AVAILABLE"); color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny; font.letterSpacing: Tokens.trackLabel }
                    Text { width: parent.width * 0.08; anchors.verticalCenter: parent.verticalCenter; text: I18n.tr("SIZE"); color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny; font.letterSpacing: Tokens.trackLabel }
                    Text { width: parent.width * 0.14; anchors.verticalCenter: parent.verticalCenter; text: I18n.tr("STATE"); horizontalAlignment: Text.AlignRight; color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny; font.letterSpacing: Tokens.trackLabel }
                }
            }

            // Plugin list
            Flickable {
                id: listFlick
                width: parent.width
                height: Math.max(120, parent.height - y)
                contentWidth: width
                contentHeight: rowsCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollRail { policy: ScrollBar.AsNeeded }
                WheelScroll { }

                Column {
                    id: rowsCol
                    width: listFlick.width
                    spacing: Tokens.s1

                    Repeater {
                        model: pg.filteredItems
                        delegate: Rectangle {
                            id: pRow
                            required property var modelData
                            readonly property var upd: pg.updateStatusFor(modelData)
                            readonly property bool busy: pg.busyPluginId === modelData.id

                            width: rowsCol.width
                            height: 54
                            radius: Tokens.radius
                            color: rowHov.hovered ? Tokens.tint5 : "transparent"
                            border.width: Tokens.border
                            border.color: rowHov.hovered ? Tokens.lineStrong : Tokens.lineSoft
                            Behavior on color { ColorAnimation { duration: Tokens.snap } }

                            HoverHandler { id: rowHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                onTapped: {
                                    pg.confirmRemoveArmed = false;
                                    pg.selectedId = modelData.id;
                                }
                            }

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: Tokens.s3
                                anchors.rightMargin: Tokens.s3
                                spacing: Tokens.s2

                                // Name + kinds + verified mark
                                Column {
                                    width: parent.width * 0.34
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 1
                                    Row {
                                        width: parent.width
                                        spacing: 6
                                        Text {
                                            text: modelData.name || modelData.id
                                            color: Tokens.ink; font.family: Tokens.ui
                                            font.pixelSize: Tokens.fBody; font.weight: Font.Medium
                                            elide: Text.ElideRight
                                            width: Math.min(implicitWidth, parent.width - (verBadge.visible ? 18 : 0))
                                        }
                                        Text {
                                            id: verBadge
                                            visible: modelData.verified === true
                                            text: "verified"
                                            color: Tokens.ink
                                            font.family: "Material Symbols Rounded"
                                            font.pixelSize: 14
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }
                                    Text {
                                        width: parent.width
                                        text: pg.formatKinds(modelData.kinds) + (modelData.id ? (" · " + modelData.id) : "")
                                        color: Tokens.inkFaint; font.family: Tokens.mono
                                        font.pixelSize: Tokens.fTiny; elide: Text.ElideRight
                                    }
                                }

                                // Author
                                Text {
                                    width: parent.width * 0.16
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.author || "—"
                                    color: Tokens.inkDim; font.family: Tokens.ui
                                    font.pixelSize: Tokens.fSmall; elide: Text.ElideRight
                                }

                                // Installed version
                                Text {
                                    width: parent.width * 0.10
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.version ? ("v" + modelData.version) : "—"
                                    color: Tokens.inkDim; font.family: Tokens.mono
                                    font.pixelSize: Tokens.fTiny; elide: Text.ElideRight
                                }

                                // Available update / button
                                Item {
                                    width: parent.width * 0.14
                                    height: parent.height
                                    Btn {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: pRow.upd.state === "available"
                                        primary: true
                                        compact: true
                                        armed: !pRow.busy && pg.busyPluginId === ""
                                        text: pRow.busy ? I18n.tr("UPDATING…") : I18n.tr("UPDATE")
                                        onAct: pg.updatePlugin(modelData.id)
                                    }
                                    Text {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: pRow.upd.state !== "available"
                                        text: pRow.upd.text
                                        color: Tokens.inkFaint; font.family: Tokens.mono
                                        font.pixelSize: Tokens.fTiny; elide: Text.ElideRight
                                    }
                                }

                                // Size
                                Text {
                                    width: parent.width * 0.08
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.firstParty === true ? "—" : pg.formatBytes(modelData.bytes)
                                    color: Tokens.inkMuted; font.family: Tokens.mono
                                    font.pixelSize: Tokens.fTiny
                                }

                                // State switch
                                Item {
                                    width: parent.width * 0.14
                                    height: parent.height
                                    Sw {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: modelData.canDisable !== false && modelData.id !== pg.activeBarId
                                        on: modelData.enabled === true
                                        onToggled: v => pg.togglePlugin(modelData.id, v)
                                    }
                                    Text {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: modelData.canDisable === false || modelData.id === pg.activeBarId
                                        text: modelData.id === pg.activeBarId ? I18n.tr("Active bar") : I18n.tr("Always on")
                                        color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        visible: pg.loaded && pg.filteredItems.length === 0
                        text: I18n.tr("No plugins match your filter.")
                        color: Tokens.inkMuted; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                        topPadding: Tokens.s4
                    }
                }
            }
        }

        // ── Detail view (OmaControl style) ────────────────────────────────────
        Loader {
            anchors.fill: parent
            active: pg.selectedId !== "" && pg.selectedPlugin !== null
            sourceComponent: Component {
                Flickable {
                    id: detailFlick
                    contentWidth: width
                    contentHeight: detailCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollRail { policy: ScrollBar.AsNeeded }
                    WheelScroll { }

                    readonly property var p: pg.selectedPlugin || ({})
                    readonly property var upd: pg.updateStatusFor(p)
                    readonly property bool isActiveBar: p.id === pg.activeBarId
                    readonly property bool isBusy: pg.busyPluginId === p.id

                    Column {
                        id: detailCol
                        width: detailFlick.width - Tokens.s2
                        spacing: Tokens.s4

                        // Back + Title + Update badge
                        Row {
                            width: parent.width
                            spacing: Tokens.s3
                            Btn {
                                compact: true
                                text: "← " + I18n.tr("ALL PLUGINS")
                                onAct: {
                                    pg.confirmRemoveArmed = false;
                                    pg.selectedId = "";
                                }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: p.name || p.id || ""
                                color: Tokens.ink; font.family: Tokens.display
                                font.pixelSize: Tokens.fValue
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: p.id || ""
                                color: Tokens.inkFaint; font.family: Tokens.mono
                                font.pixelSize: Tokens.fTiny
                            }
                        }

                        Text {
                            width: Math.min(parent.width, 760)
                            visible: !!(p.description && p.description.length > 0)
                            text: p.description || ""
                            color: Tokens.inkDim; font.family: Tokens.ui
                            font.pixelSize: Tokens.fBody; wrapMode: Text.WordWrap
                        }

                        // Metadata grid
                        Flow {
                            width: parent.width
                            spacing: Tokens.s2

                            Repeater {
                                model: [
                                    { k: I18n.tr("VERSION"), v: p.version ? ("v" + p.version) : "—" },
                                    { k: I18n.tr("AUTHOR"), v: p.author || "—" },
                                    { k: I18n.tr("LICENCE"), v: p.license || "—" },
                                    { k: I18n.tr("PROVIDES"), v: pg.formatKinds(p.kinds) },
                                    { k: I18n.tr("SIZE ON DISK"), v: p.firstParty ? "—" : pg.formatBytes(p.bytes) },
                                    { k: I18n.tr("OF THAT, HISTORY"), v: p.firstParty ? "—" : pg.formatBytes(p.gitBytes) },
                                    { k: I18n.tr("CATEGORY"), v: p.category || "—" },
                                    { k: I18n.tr("MARKETPLACE STATUS"), v: pg.marketplaceStatusText(p) },
                                    { k: I18n.tr("HEARTS"), v: p.hearts !== null && p.hearts !== undefined ? ("" + p.hearts) : "—" },
                                    { k: I18n.tr("GITHUB STARS"), v: p.stars !== null && p.stars !== undefined ? ("" + p.stars) : "—" },
                                    { k: I18n.tr("VIEWS"), v: p.views !== null && p.views !== undefined ? ("" + p.views) : "—" },
                                    { k: I18n.tr("INSTALLS COPIED"), v: p.copies !== null && p.copies !== undefined ? ("" + p.copies) : "—" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    width: Math.floor((parent.width - Tokens.s2 * 2) / 3)
                                    height: 54
                                    radius: Tokens.radius
                                    color: "transparent"
                                    border.width: Tokens.border
                                    border.color: Tokens.lineSoft

                                    Column {
                                        anchors.left: parent.left; anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.margins: Tokens.s3
                                        spacing: 2
                                        Text {
                                            text: modelData.k
                                            color: Tokens.inkFaint; font.family: Tokens.ui
                                            font.pixelSize: Tokens.fTiny; font.letterSpacing: Tokens.trackLabel
                                        }
                                        Text {
                                            width: parent.width
                                            text: modelData.v
                                            color: Tokens.ink; font.family: Tokens.mono
                                            font.pixelSize: Tokens.fSmall; elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                        }

                        // Action rows
                        Rectangle {
                            width: parent.width
                            height: actCol.implicitHeight + Tokens.s4 * 2
                            radius: Tokens.radius
                            color: "transparent"
                            border.width: Tokens.border
                            border.color: Tokens.line

                            Column {
                                id: actCol
                                anchors.left: parent.left; anchors.right: parent.right
                                anchors.top: parent.top; anchors.margins: Tokens.s4
                                spacing: Tokens.s3

                                // Enable / Disable
                                Item {
                                    width: parent.width
                                    height: 36
                                    Column {
                                        anchors.left: parent.left; anchors.right: enSw.left; anchors.rightMargin: Tokens.s3
                                        anchors.verticalCenter: parent.verticalCenter
                                        Text {
                                            text: I18n.tr("Enabled")
                                            color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fBody
                                        }
                                        Text {
                                            width: parent.width
                                            text: detailFlick.isActiveBar
                                                ? I18n.tr("Active right now — switch to another bar before disabling or removing this one.")
                                                : (p.canDisable === false
                                                    ? I18n.tr("Required by the shell; cannot be disabled")
                                                    : I18n.tr("Loaded by the Omarchy shell"))
                                            color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny
                                            elide: Text.ElideRight
                                        }
                                    }
                                    Sw {
                                        id: enSw
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        visible: p.canDisable !== false && !detailFlick.isActiveBar
                                        on: p.enabled === true
                                        onToggled: v => pg.togglePlugin(p.id, v)
                                    }
                                }

                                // Update (for user plugins with git)
                                Item {
                                    width: parent.width
                                    height: 36
                                    visible: p.firstParty !== true
                                    Column {
                                        anchors.left: parent.left; anchors.right: updBtn.left; anchors.rightMargin: Tokens.s3
                                        anchors.verticalCenter: parent.verticalCenter
                                        Text {
                                            text: I18n.tr("Update")
                                            color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fBody
                                        }
                                        Text {
                                            width: parent.width
                                            text: ((pg.updates && pg.updates.changes) || {})[p.id]
                                                ? ((pg.updates.changes[p.id]).split("|").join(" · "))
                                                : (detailFlick.upd.state === "available"
                                                    ? I18n.tr("Pull the latest commit from origin")
                                                    : detailFlick.upd.text)
                                            color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny
                                            elide: Text.ElideRight
                                        }
                                    }
                                    Btn {
                                        id: updBtn
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        primary: detailFlick.upd.state === "available"
                                        armed: !detailFlick.isBusy && detailFlick.upd.state !== "nongit"
                                        text: detailFlick.isBusy && pg.busyAction === "update"
                                            ? I18n.tr("UPDATING…")
                                            : I18n.tr("UPDATE")
                                        onAct: pg.updatePlugin(p.id)
                                    }
                                }

                                // Open repository
                                Item {
                                    width: parent.width
                                    height: 36
                                    visible: !!(p.repo && p.repo.length > 0)
                                    Column {
                                        anchors.left: parent.left; anchors.right: openRepoBtn.left; anchors.rightMargin: Tokens.s3
                                        anchors.verticalCenter: parent.verticalCenter
                                        Text {
                                            text: I18n.tr("Repository")
                                            color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fBody
                                        }
                                        Text {
                                            width: parent.width
                                            text: p.repo || ""
                                            color: Tokens.inkFaint; font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                                            elide: Text.ElideRight
                                        }
                                    }
                                    Btn {
                                        id: openRepoBtn
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        text: I18n.tr("OPEN")
                                        onAct: pg.openPluginRepo(p.id)
                                    }
                                }

                                // Remove (two-step confirm)
                                Item {
                                    width: parent.width
                                    height: 36
                                    visible: p.firstParty !== true && !detailFlick.isActiveBar
                                    Column {
                                        anchors.left: parent.left; anchors.right: rmRow.left; anchors.rightMargin: Tokens.s3
                                        anchors.verticalCenter: parent.verticalCenter
                                        Text {
                                            text: I18n.tr("Remove")
                                            color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fBody
                                        }
                                        Text {
                                            width: parent.width
                                            text: I18n.tr("Delete from ~/.config/omarchy/plugins")
                                            color: Tokens.inkFaint; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny
                                        }
                                    }
                                    Row {
                                        id: rmRow
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        spacing: Tokens.s2
                                        Btn {
                                            visible: pg.confirmRemoveArmed
                                            compact: true
                                            text: I18n.tr("CANCEL")
                                            onAct: pg.confirmRemoveArmed = false
                                        }
                                        Btn {
                                            primary: pg.confirmRemoveArmed
                                            armed: !detailFlick.isBusy
                                            text: detailFlick.isBusy && pg.busyAction === "remove"
                                                ? I18n.tr("REMOVING")
                                                : (pg.confirmRemoveArmed ? I18n.tr("CONFIRM REMOVE") : I18n.tr("REMOVE"))
                                            onAct: {
                                                if (!pg.confirmRemoveArmed)
                                                    pg.confirmRemoveArmed = true;
                                                else
                                                    pg.removePlugin(p.id);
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
    }
}
