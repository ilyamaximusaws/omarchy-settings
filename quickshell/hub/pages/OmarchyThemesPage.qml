pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import OmarchySettings.Ui
import OmarchySettings.Ui.Singletons
import "../Singletons"

// Native Omarchy Themes, Wallpapers, Omagen Theme Generator, Online Wallpapers Search,
// Plymouth Unlock Screens & ASCII Branding page.
Item {
    id: pg
    property var hub
    readonly property bool fullBleed: true

    readonly property string ctl: (Quickshell.env("XDG_BIN_HOME") || Quickshell.env("HOME") + "/.local/bin") + "/omarchy-control-ctl"
    property string activeTab: "themes" // "themes" | "wallpapers" | "online" | "branding"

    property var themes: []
    property var backgrounds: []
    property var unlocks: []
    property string screensaverAscii: ""
    property string aboutAscii: ""
    property string bgScope: "local" // "local" | "all"

    property bool installOpen: false
    property string installUrl: ""
    // "New theme" forks the theme in use into the user's own library, where it
    // outlives a theme update: the shipped copy is never edited in place.
    property bool createOpen: false
    property string createName: ""
    property bool busy: false
    property string statusMsg: ""

    // Omagen wallpaper theme generator state
    property string omagenVariant: "balanced"
    property string omagenMode: "dark"
    property string omagenHarmony: "auto"
    property string omagenThemeName: "omagen-wallpaper"
    property var omagenVariants: []
    property string omagenImage: ""
    property bool omagenLoading: false

    // Online wallpaper search state (Wallhaven)
    property string onlineQuery: ""
    property string onlineSorting: "toplist"
    property string onlineAtleast: "1920x1080"
    property int onlinePage: 1
    property int onlineLastPage: 1
    property int onlineTotal: 0
    property var onlineItems: []
    property bool onlineSearching: false
    property string downloadingId: ""

    readonly property string currentThemeName: {
        for (var i = 0; i < (pg.themes || []).length; i++)
            if (pg.themes[i].current)
                return pg.themes[i].name;
        return "";
    }

    property string lastOmagenKey: ""

    function reload() {
        if (!themesProc.running) themesProc.running = true;
        if (!bgsProc.running) {
            bgsProc.command = [pg.ctl, "theme", "backgrounds", pg.bgScope];
            bgsProc.running = true;
        }
        if (!unlocksProc.running) unlocksProc.running = true;
        if (!brandProc.running) brandProc.running = true;
        var key = pg.omagenMode + "|" + pg.omagenHarmony;
        if (pg.omagenVariants.length === 0 || pg.lastOmagenKey !== key)
            pg.refreshOmagenPreview("");
    }

    function refreshOmagenPreview(imgPath) {
        if (omagenPreviewProc.running)
            return;
        pg.lastOmagenKey = pg.omagenMode + "|" + pg.omagenHarmony + "|" + (imgPath || "");
        pg.omagenLoading = true;
        var cmd = [pg.ctl, "theme", "generate", "--preview-json", "--mode", pg.omagenMode, "--harmony", pg.omagenHarmony];
        if (imgPath && imgPath !== "")
            cmd.push("--image", imgPath);
        omagenPreviewProc.command = cmd;
        omagenPreviewProc.running = true;
    }

    function generateThemeFromWallpaper(imgPath) {
        if (pg.busy || omagenApplyProc.running)
            return;
        pg.busy = true;
        pg.statusMsg = I18n.tr("Generating Omarchy theme (") + pg.omagenVariant + " / " + pg.omagenMode + ")…";
        var tName = (pg.omagenThemeName || "").trim();
        if (tName === "")
            tName = "omagen-wallpaper";
        var cmd = [
            pg.ctl, "theme", "generate",
            "--variant", pg.omagenVariant,
            "--mode", pg.omagenMode,
            "--harmony", pg.omagenHarmony,
            "--name", tName
        ];
        if (imgPath && imgPath !== "")
            cmd.push("--image", imgPath);
        omagenApplyProc.command = cmd;
        omagenApplyProc.running = true;
    }

    function searchOnline(resetPage) {
        if (onlineSearchProc.running)
            return;
        if (resetPage)
            pg.onlinePage = 1;
        pg.onlineSearching = true;
        var cmd = [
            pg.ctl, "theme", "online-search",
            "--query", (pg.onlineQuery || "").trim(),
            "--sorting", pg.onlineSorting,
            "--atleast", pg.onlineAtleast,
            "--page", String(pg.onlinePage)
        ];
        if (pg.onlineSorting !== "toplist")
            cmd.push("--explicit-sorting");
        onlineSearchProc.command = cmd;
        onlineSearchProc.running = true;
    }

    function downloadOnlineWallpaper(item, applyNow, genThemeNow) {
        if (onlineDownloadProc.running)
            return;
        pg.downloadingId = item.id || "";
        pg.busy = true;
        pg.statusMsg = genThemeNow
            ? (I18n.tr("Downloading ") + item.id + I18n.tr(" & generating Omarchy theme…"))
            : (applyNow
                ? (I18n.tr("Downloading & applying ") + item.id + "…")
                : (I18n.tr("Saving ") + item.id + I18n.tr(" to ~/Pictures/Wallpapers…")));
        var cmd = [
            pg.ctl, "theme", "online-download",
            "--url", item.url || "",
            "--id", item.id || "",
            "--variant", pg.omagenVariant,
            "--mode", pg.omagenMode
        ];
        if (applyNow) cmd.push("--apply");
        if (genThemeNow) cmd.push("--generate-theme");
        onlineDownloadProc.command = cmd;
        onlineDownloadProc.running = true;
    }

    function openFolder(target) {
        pg.runAction(["open-folder", target || "wallpapers"], I18n.tr("Opening folder…"));
    }

    function runAction(args, msg) {
        if (actProc.running)
            return;
        pg.busy = true;
        pg.statusMsg = msg || "";
        actProc.command = [pg.ctl, "theme"].concat(args);
        actProc.running = true;
    }

    onVisibleChanged: {
        if (pg.visible)
            pg.reload();
    }
    Component.onCompleted: pg.reload()

    Process {
        id: themesProc
        command: [pg.ctl, "theme", "list"]
        environment: Spawn.env
        stdout: StdioCollector { id: themesOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.themes = JSON.parse(themesOut.text || "[]"); } catch (e) {}
        }
    }

    Process {
        id: bgsProc
        command: [pg.ctl, "theme", "backgrounds", pg.bgScope]
        environment: Spawn.env
        stdout: StdioCollector { id: bgsOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.backgrounds = JSON.parse(bgsOut.text || "[]"); } catch (e) {}
        }
    }

    Process {
        id: unlocksProc
        command: [pg.ctl, "theme", "unlock-list"]
        environment: Spawn.env
        stdout: StdioCollector { id: unlocksOut }
        onExited: code => {
            if (code !== 0) return;
            try { pg.unlocks = JSON.parse(unlocksOut.text || "[]"); } catch (e) {}
        }
    }

    Process {
        id: brandProc
        command: [pg.ctl, "theme", "branding-get"]
        environment: Spawn.env
        stdout: StdioCollector { id: brandOut }
        onExited: code => {
            if (code !== 0) return;
            try {
                var d = JSON.parse(brandOut.text || "{}");
                pg.screensaverAscii = d.screensaver || "";
                pg.aboutAscii = d.about || "";
            } catch (e) {}
        }
    }

    Process {
        id: omagenPreviewProc
        environment: Spawn.env
        stdout: StdioCollector { id: omagenPrevOut }
        onExited: code => {
            pg.omagenLoading = false;
            if (code !== 0) return;
            try {
                var d = JSON.parse(omagenPrevOut.text || "{}");
                if (d.ok) {
                    pg.omagenVariants = d.variants || [];
                    pg.omagenImage = d.image || "";
                }
            } catch (e) {}
        }
    }

    Process {
        id: omagenApplyProc
        environment: Spawn.env
        stdout: StdioCollector { id: omagenAppOut }
        stderr: StdioCollector { id: omagenAppErr }
        onExited: code => {
            pg.busy = false;
            try {
                var d = JSON.parse(omagenAppOut.text || "{}");
                if (d.ok) {
                    pg.statusMsg = I18n.tr("Applied generated theme '") + d.theme + "' (" + d.variant + " / " + d.mode + ")";
                } else {
                    pg.statusMsg = d.error || (omagenAppErr.text || "").trim() || I18n.tr("Generation failed.");
                }
            } catch (e) {
                pg.statusMsg = code === 0 ? I18n.tr("Generated theme applied.") : I18n.tr("Generation failed.");
            }
            pg.reload();
        }
    }

    Process {
        id: onlineSearchProc
        environment: Spawn.env
        stdout: StdioCollector { id: onlineSearchOut }
        onExited: code => {
            pg.onlineSearching = false;
            try {
                var d = JSON.parse(onlineSearchOut.text || "{}");
                if (d.ok) {
                    pg.onlineItems = d.items || [];
                    pg.onlinePage = d.current_page || 1;
                    pg.onlineLastPage = d.last_page || 1;
                    pg.onlineTotal = d.total || pg.onlineItems.length;
                    pg.statusMsg = "";
                } else {
                    pg.statusMsg = d.error || I18n.tr("Online search failed.");
                }
            } catch (e) {}
        }
    }

    Process {
        id: onlineDownloadProc
        environment: Spawn.env
        stdout: StdioCollector { id: onlineDlOut }
        onExited: code => {
            pg.busy = false;
            pg.downloadingId = "";
            try {
                var d = JSON.parse(onlineDlOut.text || "{}");
                if (d.ok) {
                    pg.statusMsg = d.generated_theme
                        ? (I18n.tr("Downloaded & generated theme '") + (d.generated_theme.theme || "omagen-wallpaper") + "'")
                        : (d.applied
                            ? (I18n.tr("Applied wallpaper: ") + d.local_path)
                            : (I18n.tr("Saved to: ") + d.local_path));
                    var next = [];
                    for (var i = 0; i < (pg.onlineItems || []).length; i++) {
                        var it = Object.assign({}, pg.onlineItems[i]);
                        if (it.id === d.id) {
                            it.downloaded = true;
                            it.local_path = d.local_path;
                            if (d.applied) it.current = true;
                        } else if (d.applied) {
                            it.current = false;
                        }
                        next.push(it);
                    }
                    pg.onlineItems = next;
                } else {
                    pg.statusMsg = d.error || I18n.tr("Download failed.");
                }
            } catch (e) {}
            pg.reload();
        }
    }

    Process {
        id: actProc
        environment: Spawn.env
        stderr: StdioCollector { id: actErr }
        onExited: code => {
            pg.busy = false;
            if (code !== 0) {
                pg.statusMsg = (actErr.text || "").trim() || I18n.tr("Action failed.");
            } else {
                pg.statusMsg = "";
                pg.installOpen = false;
                pg.installUrl = "";
                pg.createOpen = false;
                pg.createName = "";
            }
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
                text: UiPreferences.brandMark("彩"); color: Tokens.ink; font.family: Tokens.jp
                font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: I18n.tr("OMARCHY THEMES & WALLPAPERS"); color: Tokens.inkMuted; font.family: Tokens.ui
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
                text: I18n.tr("Themes & Wallpapers")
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
                    text: I18n.tr("OPEN WALLPAPERS FOLDER")
                    onAct: pg.openFolder("wallpapers")
                }
                Btn {
                    primary: true
                    armed: !pg.busy
                    text: pg.busy ? I18n.tr("WORKING…") : I18n.tr("GENERATE THEME")
                    onAct: pg.generateThemeFromWallpaper("")
                }
                Btn {
                    visible: pg.activeTab === "themes"
                    text: pg.createOpen ? I18n.tr("CANCEL") : I18n.tr("+ NEW THEME")
                    onAct: {
                        pg.createOpen = !pg.createOpen;
                        if (pg.createOpen)
                            pg.installOpen = false;
                    }
                }
                Btn {
                    visible: pg.activeTab === "themes"
                    text: pg.installOpen ? I18n.tr("CANCEL") : I18n.tr("+ INSTALL THEME")
                    onAct: {
                        pg.installOpen = !pg.installOpen;
                        if (pg.installOpen)
                            pg.createOpen = false;
                    }
                }
                Btn {
                    visible: pg.activeTab === "wallpapers"
                    armed: !pg.busy
                    text: I18n.tr("NEXT WALLPAPER")
                    onAct: pg.runAction(["bg-next"], I18n.tr("Cycling wallpaper…"))
                }
                Btn {
                    visible: pg.activeTab === "branding"
                    text: I18n.tr("PREVIEW SCREENSAVER")
                    onAct: pg.runAction(["screensaver-preview"], "")
                }
            }
        }

        // Sub-tab selector
        Row {
            spacing: Tokens.s2
            Repeater {
                model: [
                    { k: "themes", label: I18n.tr("Themes") + " (" + pg.themes.length + ")" },
                    { k: "wallpapers", label: I18n.tr("Wallpapers") + " (" + pg.backgrounds.length + ")" },
                    { k: "online", label: I18n.tr("Online Search (Wallhaven)") },
                    { k: "branding", label: I18n.tr("Plymouth & ASCII Branding") }
                ]
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool active: pg.activeTab === modelData.k
                    width: tabLbl.implicitWidth + 24
                    height: 30
                    radius: Tokens.radius
                    color: active ? Tokens.bone : (tHov.hovered ? Tokens.tint10 : "transparent")
                    border.width: Tokens.border
                    border.color: active ? Tokens.bone : (tHov.hovered ? Tokens.lineStrong : Tokens.line)
                    Text {
                        id: tabLbl
                        anchors.centerIn: parent
                        text: modelData.label
                        color: parent.active ? Tokens.inkOnBone : Tokens.inkDim
                        font.family: Tokens.ui; font.pixelSize: Tokens.fSmall; font.weight: Font.Medium
                    }
                    HoverHandler { id: tHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        onTapped: {
                            pg.activeTab = modelData.k;
                            if (modelData.k === "online" && pg.onlineItems.length === 0 && !pg.onlineSearching)
                                pg.searchOnline(true);
                        }
                    }
                }
            }
        }

        // Install theme drawer
        Rectangle {
            width: parent.width
            visible: pg.installOpen && pg.activeTab === "themes"
            height: visible ? instCol.implicitHeight + Tokens.s4 * 2 : 0
            radius: Tokens.radius
            color: Tokens.tint5
            border.width: Tokens.border
            border.color: Tokens.lineStrong

            Column {
                id: instCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.s4 }
                spacing: Tokens.s2
                Text {
                    text: I18n.tr("Install an Omarchy theme from Git")
                    color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fBody; font.weight: Font.Medium
                }
                Row {
                    width: parent.width
                    spacing: Tokens.s2
                    Field {
                        width: parent.width - instGo.width - Tokens.s2
                        tabular: true
                        placeholder: "https://github.com/author/omarchy-theme-name"
                        text: pg.installUrl
                        onEdited: v => pg.installUrl = v
                        onAccepted: {
                            if (pg.installUrl.trim() !== "")
                                pg.runAction(["install", pg.installUrl.trim()], I18n.tr("Installing theme…"));
                        }
                    }
                    Btn {
                        id: instGo
                        primary: true
                        armed: pg.installUrl.trim() !== "" && !pg.busy
                        text: pg.busy ? I18n.tr("INSTALLING…") : I18n.tr("INSTALL")
                        onAct: pg.runAction(["install", pg.installUrl.trim()], I18n.tr("Installing theme…"))
                    }
                }
            }
        }

        // New theme drawer: a name is all a fork needs.
        Rectangle {
            width: parent.width
            visible: pg.createOpen && pg.activeTab === "themes"
            height: visible ? newCol.implicitHeight + Tokens.s4 * 2 : 0
            radius: Tokens.radius
            color: Tokens.tint5
            border.width: Tokens.border
            border.color: Tokens.lineStrong

            Column {
                id: newCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.s4 }
                spacing: Tokens.s2
                Text {
                    text: I18n.tr("Create a theme of your own")
                    color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fBody; font.weight: Font.Medium
                }
                Text {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: I18n.tr("Copies this theme's colours, wallpapers and previews into ~/.config/omarchy/themes, where you own them: edit the copy and an Omarchy update will never overwrite it.")
                    color: Tokens.inkDim; font.family: Tokens.ui; font.pixelSize: Tokens.fTiny
                }
                Row {
                    width: parent.width
                    spacing: Tokens.s2
                    Field {
                        width: parent.width - newGo.width - Tokens.s2
                        tabular: true
                        placeholder: I18n.tr("Theme name")
                        text: pg.createName
                        onEdited: v => pg.createName = v
                        onAccepted: {
                            if (pg.createName.trim() !== "")
                                pg.runAction(["create", pg.createName.trim()], I18n.tr("Creating theme…"));
                        }
                    }
                    Btn {
                        id: newGo
                        primary: true
                        armed: pg.createName.trim() !== "" && !pg.busy
                        text: pg.busy ? I18n.tr("CREATING…") : I18n.tr("CREATE")
                        onAct: pg.runAction(["create", pg.createName.trim()], I18n.tr("Creating theme…"))
                    }
                }
            }
        }

        Text {
            visible: pg.statusMsg !== ""
            text: pg.statusMsg
            color: Tokens.inkMuted; font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
        }
    }

    // ── Body Scroll ───────────────────────────────────────────────────────────
    Flickable {
        id: bodyFlick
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
            width: bodyFlick.width
            spacing: Tokens.s4

            // ── OMAGEN STUDIO PANEL (visible on Themes & Wallpapers tabs) ─────
            Rectangle {
                visible: pg.activeTab === "themes" || pg.activeTab === "wallpapers"
                width: parent.width
                height: omagenCol.implicitHeight + Tokens.s4 * 2
                radius: Tokens.radius
                color: Tokens.tint5
                border.width: Tokens.border
                border.color: Tokens.lineStrong

                Column {
                    id: omagenCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.s4 }
                    spacing: Tokens.s3

                    Item {
                        width: parent.width
                        height: omagenTitleCol.implicitHeight

                        Column {
                            id: omagenTitleCol
                            anchors.left: parent.left
                            width: parent.width - omagenApplyBtn.width - Tokens.s3
                            spacing: 2
                            Text {
                                text: I18n.tr("OMAGEN — GENERATE OMARCHY THEME FROM CURRENT WALLPAPER")
                                color: Tokens.ink; font.family: Tokens.mono
                                font.pixelSize: 10; font.weight: Font.Bold; font.letterSpacing: Tokens.trackLabel
                            }
                            Text {
                                width: parent.width
                                elide: Text.ElideMiddle
                                text: pg.omagenImage !== ""
                                    ? (I18n.tr("Source wallpaper: ") + pg.omagenImage.split("/").pop())
                                    : I18n.tr("Extracts OKLab palette with WCAG contrast checks (prettyletto/omagen)")
                                color: Tokens.inkDim; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                            }
                        }

                        Btn {
                            id: omagenApplyBtn
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            primary: true
                            armed: !pg.busy
                            text: pg.busy ? I18n.tr("GENERATING…") : I18n.tr("GENERATE & APPLY THEME")
                            onAct: pg.generateThemeFromWallpaper("")
                        }
                    }

                    // Mode & Harmony selector chips
                    Flow {
                        width: parent.width
                        spacing: Tokens.s2

                        Repeater {
                            model: ["dark", "light", "auto"]
                            delegate: Rectangle {
                                required property string modelData
                                readonly property bool sel: pg.omagenMode === modelData
                                width: mTxt.implicitWidth + 18
                                height: 26
                                radius: Tokens.radius
                                color: sel ? Tokens.bone : "transparent"
                                border.width: Tokens.border
                                border.color: sel ? Tokens.bone : Tokens.line
                                Text {
                                    id: mTxt
                                    anchors.centerIn: parent
                                    text: "MODE: " + modelData.toUpperCase()
                                    color: parent.sel ? Tokens.inkOnBone : Tokens.inkDim
                                    font.family: Tokens.mono; font.pixelSize: 10
                                }
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: {
                                        pg.omagenMode = modelData;
                                        pg.refreshOmagenPreview("");
                                    }
                                }
                            }
                        }

                        Repeater {
                            model: ["auto", "analogous", "complementary", "triadic", "monochromatic"]
                            delegate: Rectangle {
                                required property string modelData
                                readonly property bool sel: pg.omagenHarmony === modelData
                                width: hTxt.implicitWidth + 18
                                height: 26
                                radius: Tokens.radius
                                color: sel ? Tokens.bone : "transparent"
                                border.width: Tokens.border
                                border.color: sel ? Tokens.bone : Tokens.line
                                Text {
                                    id: hTxt
                                    anchors.centerIn: parent
                                    text: "HARMONY: " + modelData.toUpperCase()
                                    color: parent.sel ? Tokens.inkOnBone : Tokens.inkDim
                                    font.family: Tokens.mono; font.pixelSize: 10
                                }
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: {
                                        pg.omagenHarmony = modelData;
                                        pg.refreshOmagenPreview("");
                                    }
                                }
                            }
                        }
                    }

                    // 6 Variant Palette Cards
                    Flow {
                        id: varFlow
                        width: parent.width
                        spacing: Tokens.s2

                        Repeater {
                            model: pg.omagenVariants
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool sel: pg.omagenVariant === modelData.variant
                                readonly property int cols: Math.max(3, Math.min(6, Math.floor((varFlow.width + Tokens.s2) / 145)))
                                width: Math.floor((varFlow.width - Tokens.s2 * (cols - 1)) / cols)
                                height: 74
                                radius: Tokens.radius
                                color: modelData.background || Tokens.tint10
                                border.width: sel ? 2 : Tokens.border
                                border.color: sel ? Tokens.bone : Tokens.line

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 5

                                    Text {
                                        text: (modelData.variant || "").toUpperCase()
                                        color: modelData.foreground || Tokens.ink
                                        font.family: Tokens.mono; font.pixelSize: 10
                                        font.weight: sel ? Font.Bold : Font.Normal
                                    }

                                    Row {
                                        spacing: 4
                                        Repeater {
                                            model: [
                                                modelData.accent || "#888888",
                                                modelData.selection || "#666666",
                                                modelData.red || "#cc5555",
                                                modelData.green || "#55cc55",
                                                modelData.blue || "#5555cc",
                                                modelData.yellow || "#cccc55"
                                            ]
                                            delegate: Rectangle {
                                                required property string modelData
                                                width: 13; height: 13; radius: 3
                                                color: modelData
                                                border.color: "#44ffffff"
                                                border.width: 1
                                            }
                                        }
                                    }

                                    Text {
                                        text: sel ? I18n.tr("● CLICK TO APPLY") : I18n.tr("SELECT VARIANT")
                                        color: modelData.accent || Tokens.inkDim
                                        font.family: Tokens.mono; font.pixelSize: 9
                                    }
                                }

                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: {
                                        if (pg.omagenVariant === modelData.variant) {
                                            pg.generateThemeFromWallpaper("");
                                        } else {
                                            pg.omagenVariant = modelData.variant;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── TAB 1: THEMES GALLERY ─────────────────────────────────────────
            Flow {
                id: themesFlow
                width: parent.width
                spacing: Tokens.s3
                visible: pg.activeTab === "themes"

                Repeater {
                    model: pg.themes
                    delegate: Rectangle {
                        id: tCard
                        required property var modelData
                        readonly property int cols: Math.max(2, Math.floor((themesFlow.width + Tokens.s3) / 260))
                        width: Math.floor((themesFlow.width - Tokens.s3 * (cols - 1)) / cols)
                        height: 176
                        radius: Tokens.radius
                        color: modelData.current ? Tokens.tint10 : (thHov.hovered ? Tokens.tint5 : "transparent")
                        border.width: modelData.current ? 2 : Tokens.border
                        border.color: modelData.current ? Tokens.bone : (thHov.hovered ? Tokens.lineStrong : Tokens.line)
                        clip: true

                        Image {
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 }
                            height: 122
                            source: modelData.preview ? ("file://" + modelData.preview) : ""
                            asynchronous: true
                            sourceSize.width: 480
                            fillMode: Image.PreserveAspectCrop
                        }

                        Item {
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Tokens.s3 }
                            height: 36

                            Column {
                                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                Text {
                                    text: modelData.name
                                    color: Tokens.ink; font.family: Tokens.ui
                                    font.pixelSize: Tokens.fBody; font.weight: Font.Medium
                                }
                                Text {
                                    text: modelData.current
                                        ? ("● " + I18n.tr("ACTIVE THEME"))
                                        : (modelData.userInstalled ? I18n.tr("User theme") : I18n.tr("Built-in"))
                                    color: modelData.current ? Tokens.ink : Tokens.inkFaint
                                    font.family: Tokens.mono; font.pixelSize: 10
                                }
                            }

                            Row {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                spacing: Tokens.s1
                                Btn {
                                    visible: modelData.userInstalled === true && !modelData.current
                                    compact: true
                                    text: I18n.tr("REMOVE")
                                    onAct: pg.runAction(["remove", modelData.name], I18n.tr("Removing theme…"))
                                }
                                Btn {
                                    visible: !modelData.current
                                    compact: true
                                    primary: true
                                    armed: !pg.busy
                                    text: I18n.tr("APPLY")
                                    onAct: pg.runAction(["set", modelData.name], I18n.tr("Applying theme ") + modelData.name + "…")
                                }
                            }
                        }

                        HoverHandler { id: thHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            onTapped: {
                                if (!modelData.current && !pg.busy)
                                    pg.runAction(["set", modelData.name], I18n.tr("Applying theme ") + modelData.name + "…");
                            }
                        }
                    }
                }
            }

            // ── TAB 2: WALLPAPERS ─────────────────────────────────────────────
            Column {
                width: parent.width
                spacing: Tokens.s3
                visible: pg.activeTab === "wallpapers"

                Row {
                    width: parent.width
                    spacing: Tokens.s2

                    Repeater {
                        model: [
                            { k: "local", label: I18n.tr("My & Current Theme Wallpapers") },
                            { k: "all", label: I18n.tr("All Omarchy Themes Wallpapers") }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool sel: pg.bgScope === modelData.k
                            width: scTxt.implicitWidth + 20
                            height: 28
                            radius: Tokens.radius
                            color: sel ? Tokens.bone : "transparent"
                            border.width: Tokens.border
                            border.color: sel ? Tokens.bone : Tokens.line
                            Text {
                                id: scTxt
                                anchors.centerIn: parent
                                text: modelData.label
                                color: parent.sel ? Tokens.inkOnBone : Tokens.inkDim
                                font.family: Tokens.ui; font.pixelSize: Tokens.fSmall; font.weight: Font.Medium
                            }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                onTapped: {
                                    pg.bgScope = modelData.k;
                                    bgsProc.command = [pg.ctl, "theme", "backgrounds", pg.bgScope];
                                    bgsProc.running = true;
                                }
                            }
                        }
                    }

                    Btn {
                        compact: true
                        text: I18n.tr("OPEN ~/Pictures/Wallpapers")
                        onAct: pg.openFolder("wallpapers")
                    }
                    Btn {
                        compact: true
                        text: I18n.tr("OPEN THEME FOLDER")
                        onAct: pg.openFolder("theme")
                    }
                    Btn {
                        compact: true
                        primary: true
                        text: I18n.tr("SEARCH ONLINE")
                        onAct: {
                            pg.activeTab = "online";
                            if (pg.onlineItems.length === 0 && !pg.onlineSearching)
                                pg.searchOnline(true);
                        }
                    }
                }

                Flow {
                    id: bgsFlow
                    width: parent.width
                    spacing: Tokens.s3

                    Repeater {
                        model: pg.backgrounds
                        delegate: Rectangle {
                            required property var modelData
                            readonly property int cols: Math.max(2, Math.floor((bgsFlow.width + Tokens.s3) / 260))
                            width: Math.floor((bgsFlow.width - Tokens.s3 * (cols - 1)) / cols)
                            height: 176
                            radius: Tokens.radius
                            color: modelData.current ? Tokens.tint10 : (bgHov.hovered ? Tokens.tint5 : "transparent")
                            border.width: modelData.current ? 2 : Tokens.border
                            border.color: modelData.current ? Tokens.bone : (bgHov.hovered ? Tokens.lineStrong : Tokens.line)
                            clip: true

                            Image {
                                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 }
                                height: 122
                                source: modelData.path ? ("file://" + modelData.path) : ""
                                asynchronous: true
                                sourceSize.width: 480
                                fillMode: Image.PreserveAspectCrop

                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: {
                                        if (!pg.busy) {
                                            pg.runAction(["bg", modelData.path], I18n.tr("Setting wallpaper…"));
                                            pg.refreshOmagenPreview(modelData.path);
                                        }
                                    }
                                }
                            }

                            Item {
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Tokens.s2 }
                                height: 38

                                Column {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - genWallBtn.width - Tokens.s2
                                    Text {
                                        width: parent.width
                                        text: (modelData.current ? "● " : "") + (modelData.title || "")
                                        color: modelData.current ? Tokens.ink : Tokens.inkDim
                                        font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                                        font.weight: modelData.current ? Font.Medium : Font.Normal
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        visible: (modelData.folder || "") !== ""
                                        text: modelData.folder || ""
                                        color: Tokens.inkFaint
                                        font.family: Tokens.mono; font.pixelSize: 9
                                    }
                                }

                                Btn {
                                    id: genWallBtn
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    compact: true
                                    armed: !pg.busy
                                    text: I18n.tr("GEN THEME")
                                    onAct: {
                                        pg.generateThemeFromWallpaper(modelData.path);
                                    }
                                }
                            }

                            HoverHandler { id: bgHov }
                        }
                    }
                }
            }

            // ── TAB 3: ONLINE WALLPAPERS SEARCH (WALLHAVEN) ───────────────────
            Column {
                width: parent.width
                spacing: Tokens.s3
                visible: pg.activeTab === "online"

                Rectangle {
                    width: parent.width
                    height: onlineFilterCol.implicitHeight + Tokens.s4 * 2
                    radius: Tokens.radius
                    color: Tokens.tint5
                    border.width: Tokens.border
                    border.color: Tokens.lineStrong

                    Column {
                        id: onlineFilterCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.s4 }
                        spacing: Tokens.s3

                        Row {
                            width: parent.width
                            spacing: Tokens.s2

                            Field {
                                id: onlineQueryField
                                width: parent.width - onlineSearchBtn.width - onlineFolderBtn.width - Tokens.s2 * 2
                                tabular: true
                                placeholder: I18n.tr("Search online wallpapers on Wallhaven (e.g. cyberpunk, anime, minimal, nature, pixel art)…")
                                text: pg.onlineQuery
                                onEdited: v => pg.onlineQuery = v
                                onAccepted: pg.searchOnline(true)
                            }

                            Btn {
                                id: onlineSearchBtn
                                primary: true
                                armed: !pg.onlineSearching
                                text: pg.onlineSearching ? I18n.tr("SEARCHING…") : I18n.tr("SEARCH")
                                onAct: pg.searchOnline(true)
                            }

                            Btn {
                                id: onlineFolderBtn
                                text: I18n.tr("OPEN FOLDER")
                                onAct: pg.openFolder("wallpapers")
                            }
                        }

                        // Quick tags
                        Flow {
                            width: parent.width
                            spacing: Tokens.s1

                            Repeater {
                                model: ["cyberpunk", "anime", "minimal", "nature", "pixel art", "city", "space", "abstract", "retro", "fantasy"]
                                delegate: Rectangle {
                                    required property string modelData
                                    readonly property bool sel: pg.onlineQuery === modelData
                                    width: tagLbl.implicitWidth + 16
                                    height: 24
                                    radius: Tokens.radius
                                    color: sel ? Tokens.bone : "transparent"
                                    border.width: Tokens.border
                                    border.color: sel ? Tokens.bone : Tokens.line
                                    Text {
                                        id: tagLbl
                                        anchors.centerIn: parent
                                        text: "#" + modelData
                                        color: parent.sel ? Tokens.inkOnBone : Tokens.inkDim
                                        font.family: Tokens.mono; font.pixelSize: 10
                                    }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    TapHandler {
                                        onTapped: {
                                            pg.onlineQuery = modelData;
                                            pg.searchOnline(true);
                                        }
                                    }
                                }
                            }
                        }

                        // Sorting & Minimum Resolution
                        Flow {
                            width: parent.width
                            spacing: Tokens.s2

                            Repeater {
                                model: [
                                    { k: "toplist", label: "TOPLIST" },
                                    { k: "hot", label: "HOT" },
                                    { k: "date_added", label: "LATEST" },
                                    { k: "relevance", label: "RELEVANCE" },
                                    { k: "random", label: "RANDOM" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool sel: pg.onlineSorting === modelData.k
                                    width: srtLbl.implicitWidth + 16
                                    height: 26
                                    radius: Tokens.radius
                                    color: sel ? Tokens.bone : "transparent"
                                    border.width: Tokens.border
                                    border.color: sel ? Tokens.bone : Tokens.line
                                    Text {
                                        id: srtLbl
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: parent.sel ? Tokens.inkOnBone : Tokens.inkDim
                                        font.family: Tokens.mono; font.pixelSize: 10
                                    }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    TapHandler {
                                        onTapped: {
                                            pg.onlineSorting = modelData.k;
                                            pg.searchOnline(true);
                                        }
                                    }
                                }
                            }

                            Repeater {
                                model: [
                                    { k: "1920x1080", label: "1080P+" },
                                    { k: "2560x1440", label: "1440P+" },
                                    { k: "3840x2160", label: "4K" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool sel: pg.onlineAtleast === modelData.k
                                    width: resLbl.implicitWidth + 16
                                    height: 26
                                    radius: Tokens.radius
                                    color: sel ? Tokens.bone : "transparent"
                                    border.width: Tokens.border
                                    border.color: sel ? Tokens.bone : Tokens.line
                                    Text {
                                        id: resLbl
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: parent.sel ? Tokens.inkOnBone : Tokens.inkDim
                                        font.family: Tokens.mono; font.pixelSize: 10
                                    }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    TapHandler {
                                        onTapped: {
                                            pg.onlineAtleast = modelData.k;
                                            pg.searchOnline(true);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Pagination Bar
                Row {
                    width: parent.width
                    spacing: Tokens.s2

                    Btn {
                        compact: true
                        armed: pg.onlinePage > 1 && !pg.onlineSearching
                        text: I18n.tr("← PREV PAGE")
                        onAct: {
                            if (pg.onlinePage > 1) {
                                pg.onlinePage -= 1;
                                pg.searchOnline(false);
                            }
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: pg.onlineSearching
                            ? I18n.tr("Searching Wallhaven & caching thumbnails…")
                            : ("PAGE " + pg.onlinePage + " OF " + pg.onlineLastPage + " (" + pg.onlineTotal + " WALLPAPERS)")
                        color: Tokens.inkMuted
                        font.family: Tokens.mono; font.pixelSize: Tokens.fTiny
                    }

                    Btn {
                        compact: true
                        armed: pg.onlinePage < pg.onlineLastPage && !pg.onlineSearching
                        text: I18n.tr("NEXT PAGE →")
                        onAct: {
                            if (pg.onlinePage < pg.onlineLastPage) {
                                pg.onlinePage += 1;
                                pg.searchOnline(false);
                            }
                        }
                    }
                }

                // Online Results Grid
                Flow {
                    id: onlineFlow
                    width: parent.width
                    spacing: Tokens.s3

                    Repeater {
                        model: pg.onlineItems
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool isDownloading: pg.downloadingId === modelData.id
                            readonly property int cols: Math.max(2, Math.floor((onlineFlow.width + Tokens.s3) / 260))
                            width: Math.floor((onlineFlow.width - Tokens.s3 * (cols - 1)) / cols)
                            height: 192
                            radius: Tokens.radius
                            color: modelData.current ? Tokens.tint10 : "transparent"
                            border.width: modelData.current ? 2 : Tokens.border
                            border.color: modelData.current ? Tokens.bone : (modelData.downloaded ? Tokens.lineStrong : Tokens.line)
                            clip: true

                            Image {
                                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 }
                                height: 122
                                source: (modelData.thumb && modelData.thumb !== "")
                                    ? ("file://" + modelData.thumb)
                                    : (modelData.remote_thumb || "")
                                asynchronous: true
                                fillMode: Image.PreserveAspectCrop
                            }

                            Item {
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Tokens.s2 }
                                height: 56

                                Column {
                                    anchors.fill: parent
                                    spacing: 4

                                    Row {
                                        width: parent.width
                                        spacing: 6
                                        Text {
                                            text: (modelData.id || "") + " • " + (modelData.resolution || "") + (modelData.downloaded ? " • SAVED" : "")
                                            color: modelData.downloaded ? Tokens.ink : Tokens.inkDim
                                            font.family: Tokens.mono; font.pixelSize: 10
                                        }
                                        Row {
                                            spacing: 3
                                            anchors.verticalCenter: parent.verticalCenter
                                            Repeater {
                                                model: modelData.colors || []
                                                delegate: Rectangle {
                                                    required property string modelData
                                                    width: 10; height: 10; radius: 2
                                                    color: modelData
                                                    border.color: "#44ffffff"; border.width: 1
                                                }
                                            }
                                        }
                                    }

                                    Row {
                                        spacing: Tokens.s1
                                        Btn {
                                            compact: true
                                            primary: true
                                            armed: !pg.busy
                                            text: isDownloading ? I18n.tr("WAIT…") : I18n.tr("APPLY")
                                            onAct: pg.downloadOnlineWallpaper(modelData, true, false)
                                        }
                                        Btn {
                                            compact: true
                                            armed: !pg.busy
                                            text: I18n.tr("APPLY + THEME")
                                            onAct: pg.downloadOnlineWallpaper(modelData, true, true)
                                        }
                                        Btn {
                                            compact: true
                                            armed: !pg.busy && !modelData.downloaded
                                            text: modelData.downloaded ? I18n.tr("SAVED") : I18n.tr("SAVE")
                                            onAct: pg.downloadOnlineWallpaper(modelData, false, false)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── TAB 4: PLYMOUTH UNLOCK & ASCII BRANDING ───────────────────────
            Column {
                width: parent.width
                spacing: Tokens.s4
                visible: pg.activeTab === "branding"

                Text {
                    text: I18n.tr("PLYMOUTH BOOT / UNLOCK SCREEN")
                    color: Tokens.inkMuted; font.family: Tokens.ui
                    font.pixelSize: Tokens.fTiny; font.letterSpacing: Tokens.trackLabel
                }

                Flow {
                    id: unlFlow
                    width: parent.width
                    spacing: Tokens.s3

                    Repeater {
                        model: pg.unlocks
                        delegate: Rectangle {
                            required property var modelData
                            readonly property int cols: Math.max(2, Math.floor((unlFlow.width + Tokens.s3) / 240))
                            width: Math.floor((unlFlow.width - Tokens.s3 * (cols - 1)) / cols)
                            height: 156
                            radius: Tokens.radius
                            color: modelData.current ? Tokens.tint10 : "transparent"
                            border.width: modelData.current ? 2 : Tokens.border
                            border.color: modelData.current ? Tokens.bone : Tokens.line
                            clip: true

                            Image {
                                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 }
                                height: 110
                                source: modelData.preview ? ("file://" + modelData.preview) : ""
                                asynchronous: true
                                sourceSize.width: 400
                                fillMode: Image.PreserveAspectCrop
                            }

                            Item {
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Tokens.s2 }
                                height: 30
                                Text {
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                    text: (modelData.current ? "● " : "") + (modelData.title || modelData.name)
                                    color: Tokens.ink; font.family: Tokens.ui; font.pixelSize: Tokens.fSmall
                                }
                                Btn {
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    visible: !modelData.current
                                    compact: true
                                    text: I18n.tr("USE")
                                    onAct: pg.runAction(["unlock", modelData.name], "")
                                }
                            }
                        }
                    }
                }

                // ASCII Branding display
                Rectangle {
                    width: parent.width
                    height: asciiCol.implicitHeight + Tokens.s4 * 2
                    radius: Tokens.radius
                    color: "transparent"
                    border.width: Tokens.border
                    border.color: Tokens.line

                    Column {
                        id: asciiCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.s4 }
                        spacing: Tokens.s3

                        Row {
                            width: parent.width
                            spacing: Tokens.s2
                            Text {
                                text: I18n.tr("SCREENSAVER ASCII ART (~/.config/omarchy/branding/screensaver.txt)")
                                color: Tokens.inkMuted; font.family: Tokens.ui
                                font.pixelSize: Tokens.fTiny; font.letterSpacing: Tokens.trackLabel
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Btn {
                                compact: true
                                text: I18n.tr("EDIT IN TERMINAL")
                                onAct: Quickshell.execDetached(["omarchy-launch-tui", "nvim", Quickshell.env("HOME") + "/.config/omarchy/branding/screensaver.txt"])
                            }
                            Btn {
                                compact: true
                                text: I18n.tr("EDIT ABOUT.TXT")
                                onAct: Quickshell.execDetached(["omarchy-launch-tui", "nvim", Quickshell.env("HOME") + "/.config/omarchy/branding/about.txt"])
                            }
                        }

                        Text {
                            width: parent.width
                            text: pg.screensaverAscii
                            color: Tokens.ink
                            font.family: Tokens.mono
                            font.pixelSize: 10
                        }
                    }
                }
            }
        }
    }
}
