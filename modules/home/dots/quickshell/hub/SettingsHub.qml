import QtQuick
import Quickshell
import Quickshell.Io
import ".."
import "../ui"
import "../services"
import "../widgets"

// Rich Lucid-style Settings Hub (native FloatingWindow):
// Categorized sidebar with live search, visual preview cards, segmented controls,
// pill toggles, and wide sliders with individual per-option reset buttons.
FloatingWindow {
    id: win

    property bool open: false
    property string page: "appearance"   // "appearance" | "bar" | "launcher" | "widgets" | "weather" | "hardware" | "shot" | "keybinds"
    property string searchQuery: ""
    property string keybindFilter: ""
    property var parsedKeybinds: []

    readonly property var barLogoPresets: [
        { glyph: "", label: "NixOS" },
        { glyph: "󰣇", label: "Arch" },
        { glyph: "", label: "Linux" },
        { glyph: "", label: "Term" },
        { glyph: "✦", label: "Star" },
        { glyph: "◆", label: "Diamond" },
        { glyph: "󰊠", label: "Ghost" },
        { glyph: "󰌽", label: "Spark" },
        { glyph: "󰀻", label: "Grid" },
        { glyph: "󰣆", label: "Swirl" }
    ]

    function pickBarLogoImage() {
        if (logoPickerProc.running)
            return;
        logoPickerProc.running = true;
    }

    function reloadKeybinds() {
        hyprConfFile.reload();
        if (hyprConfFile.text() === "")
            hyprFallbackFile.reload();
    }

    function friendlyKeyToken(tok) {
        const t = String(tok || "").trim();
        if (t === "$mod" || t === "SUPER") return "SUPER";
        if (t === "SHIFT") return "SHIFT";
        if (t === "CTRL" || t === "CONTROL") return "CTRL";
        if (t === "ALT") return "ALT";
        if (t === "code:49") return "'";
        if (t === "code:34") return "´";
        if (t === "code:48") return "~";
        if (t === "bracketleft") return "[";
        if (t === "bracketright") return "]";
        if (t === "space") return "SPACE";
        if (t === "Return") return "ENTER";
        if (t === "Escape") return "ESC";
        if (t === "mouse:272") return "LMB";
        if (t === "mouse:273") return "RMB";
        if (t === "XF86AudioRaiseVolume") return "VOL+";
        if (t === "XF86AudioLowerVolume") return "VOL-";
        if (t === "XF86AudioMute") return "MUTE";
        if (t === "XF86AudioMicMute") return "MIC MUTE";
        if (t === "XF86MonBrightnessUp") return "BRI+";
        if (t === "XF86MonBrightnessDown") return "BRI-";
        if (t === "XF86AudioPlay") return "PLAY";
        if (t === "XF86AudioNext") return "NEXT";
        if (t === "XF86AudioPrev") return "PREV";
        return t.toUpperCase();
    }

    function describeBind(dispatcher, arg, sectionHint) {
        const d = String(dispatcher || "").trim();
        const a = String(arg || "").trim();
        const low = a.toLowerCase();

        if (d === "exec") {
            if (low.indexOf("shellipc launcher") !== -1) return { cat: "Quickshell & UI", desc: "Open App Launcher" };
            if (low.indexOf("shellipc wallpaper") !== -1) return { cat: "Quickshell & UI", desc: "Toggle Wallpaper Picker" };
            if (low.indexOf("shellipc settings") !== -1) return { cat: "Quickshell & UI", desc: "Toggle Arzon Settings Hub" };
            if (low.indexOf("shellipc control") !== -1) return { cat: "Quickshell & UI", desc: "Toggle Control Center" };
            if (low.indexOf("shellipc bluetooth") !== -1) return { cat: "Quickshell & UI", desc: "Open Bluetooth Panel" };
            if (low.indexOf("shellipc themes") !== -1) return { cat: "Quickshell & UI", desc: "Open Theme Settings" };
            if (low.indexOf("shellipc power") !== -1) return { cat: "Lock & System", desc: "Toggle Power & Session Menu" };
            if (low.indexOf("shellipc lock") !== -1) return { cat: "Lock & System", desc: "Lock Screen (Quickshell PAM)" };
            if (low.indexOf("shellipc overview") !== -1) return { cat: "Quickshell & UI", desc: "Toggle Workspace Overview" };
            if (low.indexOf("shellipc edit") !== -1) return { cat: "Quickshell & UI", desc: "Toggle Desktop Widget Editor" };
            if (low.indexOf("shellipc close") !== -1) return { cat: "Quickshell & UI", desc: "Close Active Shell Popup" };
            if (low.indexOf("shellipc reload") !== -1) return { cat: "Lock & System", desc: "Restart Shell Daemon" };
            if (low.indexOf("shellipc kdeconnect") !== -1) return { cat: "KDE Connect & Huion", desc: "Open KDE Connect / Send Files" };
            if (low.indexOf("kdeconnect-share") !== -1) return { cat: "KDE Connect & Huion", desc: "Quick Share File(s) to Phone" };
            if (low.indexOf("huion") !== -1) return { cat: "KDE Connect & Huion", desc: "Toggle Huion Stylus Output" };
            if (low.indexOf("screenshot-smart") !== -1) return { cat: "Screenshots & Recording", desc: "Frozen Area Screenshot & Annotate" };
            if (low.indexOf("screenshot-instant") !== -1) return { cat: "Screenshots & Recording", desc: "Instant Fullscreen Screenshot" };
            if (low.indexOf("screenshot-menu") !== -1) return { cat: "Screenshots & Recording", desc: "Open Screenshot Overlay" };
            if (low.indexOf("active-window") !== -1) return { cat: "Screenshots & Recording", desc: "Capture Active Window" };
            if (low.indexOf("pick-window") !== -1) return { cat: "Screenshots & Recording", desc: "Pick Window to Capture" };
            if (low.indexOf("annotate") !== -1) return { cat: "Screenshots & Recording", desc: "Area Capture into Annotator" };
            if (low.indexOf("delay") !== -1) return { cat: "Screenshots & Recording", desc: "3s Delayed Fullscreen Capture" };
            if (low.indexOf("ewwshot all") !== -1) return { cat: "Screenshots & Recording", desc: "Capture All Monitors Combined" };
            if (low.indexOf("replay") !== -1) return { cat: "Screenshots & Recording", desc: "Toggle Screen Recording (60fps)" };
            if (low.indexOf("alacritty") !== -1) return { cat: "Applications", desc: "Open Terminal (Alacritty)" };
            if (low.indexOf("scratch") !== -1) return { cat: "Applications", desc: "Toggle Terminal Scratchpad" };
            if (low.indexOf("ewwclip") !== -1) return { cat: "Applications", desc: "Open Clipboard History" };
            if (low.indexOf("firefox") !== -1) return { cat: "Applications", desc: "Launch Firefox Browser" };
            if (low.indexOf("nautilus") !== -1) return { cat: "Applications", desc: "Launch Files (Nautilus)" };
            if (low.indexOf("whatsapp") !== -1) return { cat: "Applications", desc: "Open WhatsApp Web" };
            if (low.indexOf("steam") !== -1) return { cat: "Applications", desc: "Launch Steam" };
            if (low.indexOf("notify-send") !== -1 && low.indexOf("passthrough") === -1) return { cat: "Quickshell & UI", desc: "Send Test Notification" };
            if (low.indexOf("passthrough") !== -1) return { cat: "Lock & System", desc: "Toggle VM Keybind Passthrough" };
            if (low.indexOf("hyprctl reload") !== -1) return { cat: "Lock & System", desc: "Reload Hyprland Config" };
            if (low.indexOf("vol-up") !== -1) return { cat: "Media & Audio", desc: "Volume Up" };
            if (low.indexOf("vol-down") !== -1) return { cat: "Media & Audio", desc: "Volume Down" };
            if (low.indexOf("vol-mute") !== -1) return { cat: "Media & Audio", desc: "Toggle Audio Mute" };
            if (low.indexOf("mic-mute") !== -1) return { cat: "Media & Audio", desc: "Toggle Microphone Mute" };
            if (low.indexOf("bright-up") !== -1) return { cat: "Media & Audio", desc: "Brightness Up" };
            if (low.indexOf("bright-down") !== -1) return { cat: "Media & Audio", desc: "Brightness Down" };
            if (low.indexOf("play-pause") !== -1) return { cat: "Media & Audio", desc: "Media Play / Pause" };
            if (low.indexOf("playerctl next") !== -1) return { cat: "Media & Audio", desc: "Next Media Track" };
            if (low.indexOf("playerctl previous") !== -1) return { cat: "Media & Audio", desc: "Previous Media Track" };
            return { cat: sectionHint || "Applications", desc: a };
        }
        if (d === "killactive") return { cat: "Windows & Layout", desc: "Close Active Window" };
        if (d === "forcekillactive") return { cat: "Windows & Layout", desc: "Force Kill Active Window" };
        if (d === "fullscreen") return { cat: "Windows & Layout", desc: a === "1" ? "Maximize Window (Keep Bar)" : "Toggle True Fullscreen" };
        if (d === "togglefloating") return { cat: "Windows & Layout", desc: "Toggle Floating Window" };
        if (d === "settiled") return { cat: "Windows & Layout", desc: "Tile Active Window" };
        if (d === "pseudo") return { cat: "Windows & Layout", desc: "Toggle Pseudo-Tiling" };
        if (d === "pin") return { cat: "Windows & Layout", desc: "Pin Floating Window Across Workspaces" };
        if (d === "layoutmsg") {
            if (a === "swapsplit") return { cat: "Windows & Layout", desc: "Swap Split Panes" };
            if (a === "togglesplit") return { cat: "Windows & Layout", desc: "Toggle Split Orientation" };
            if (a.indexOf("preselect") === 0) return { cat: "Windows & Layout", desc: "Preselect Split Direction (" + a.replace("preselect ", "").toUpperCase() + ")" };
            return { cat: "Windows & Layout", desc: "Layout: " + a };
        }
        if (d === "movefocus") return { cat: "Windows & Layout", desc: "Move Focus (" + a.toUpperCase() + ")" };
        if (d === "swapwindow") return { cat: "Windows & Layout", desc: "Swap Window (" + a.toUpperCase() + ")" };
        if (d === "cyclenext") return { cat: "Windows & Layout", desc: a === "prev" ? "Focus Previous Window" : "Focus Next Window" };
        if (d === "focuscurrentorlast") return { cat: "Windows & Layout", desc: "Switch to Last Focused Window" };
        if (d === "resizeactive") return { cat: "Windows & Layout", desc: "Resize Active Window (" + a + ")" };
        if (d === "moveactive") return { cat: "Windows & Layout", desc: "Move Floating Window (" + a + ")" };
        if (d === "movewindow") return { cat: "Windows & Layout", desc: "Drag to Move Window" };
        if (d === "resizewindow") return { cat: "Windows & Layout", desc: "Drag to Resize Window" };
        if (d === "workspace") {
            if (a === "m-1") return { cat: "Workspaces", desc: "Previous Workspace on Monitor" };
            if (a === "m+1") return { cat: "Workspaces", desc: "Next Workspace on Monitor" };
            if (a === "previous") return { cat: "Workspaces", desc: "Return to Previous Workspace" };
            return { cat: "Workspaces", desc: "Switch to Workspace " + a };
        }
        if (d === "movetoworkspace") return { cat: "Workspaces", desc: "Move Window to Workspace " + a };
        if (d === "exit") return { cat: "Lock & System", desc: "Exit Hyprland Session" };
        if (d === "submap") return { cat: "Lock & System", desc: "Submap: " + a };
        return { cat: sectionHint || "Lock & System", desc: d + (a ? (" " + a) : "") };
    }

    function parseHyprlandConf(rawText) {
        if (!rawText) {
            win.parsedKeybinds = [];
            return;
        }
        const lines = rawText.split(/\r?\n/);
        const items = [];
        const seen = {};
        let sectionHint = "Quickshell & UI";

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim();
            if (!line) continue;
            if (line.indexOf("# ---") === 0) {
                if (line.indexOf("Workspace") !== -1) sectionHint = "Workspaces";
                else if (line.indexOf("Screenshot") !== -1 || line.indexOf("Recording") !== -1) sectionHint = "Screenshots & Recording";
                else if (line.indexOf("Audio") !== -1 || line.indexOf("Media") !== -1) sectionHint = "Media & Audio";
                else if (line.indexOf("Window") !== -1 || line.indexOf("Focus") !== -1 || line.indexOf("Resize") !== -1 || line.indexOf("Preselection") !== -1) sectionHint = "Windows & Layout";
                else if (line.indexOf("Application") !== -1) sectionHint = "Applications";
                else if (line.indexOf("Session") !== -1) sectionHint = "Lock & System";
                else sectionHint = "Quickshell & UI";
                continue;
            }
            if (line.indexOf("#") === 0) continue;
            const m = /^bind[elm]*\s*=\s*(.+)$/.exec(line);
            if (!m) continue;
            const parts = m[1].split(",");
            if (parts.length < 3) continue;

            const modsRaw = parts[0].trim();
            const keyRaw = parts[1].trim();
            const dispatcher = parts[2].trim();
            const arg = parts.slice(3).join(",").trim();

            // Skip internal submap reset duplicates so passthrough lists cleanly once
            if (dispatcher === "submap")
                continue;

            const keys = [];
            if (modsRaw !== "") {
                const mToks = modsRaw.split(/\s+/);
                for (let j = 0; j < mToks.length; j++) {
                    if (mToks[j]) keys.push(win.friendlyKeyToken(mToks[j]));
                }
            }
            if (keyRaw !== "")
                keys.push(win.friendlyKeyToken(keyRaw));

            const info = win.describeBind(dispatcher, arg, sectionHint);
            const sig = keys.join("+") + "|" + info.desc;
            if (seen[sig]) continue;
            seen[sig] = true;

            items.push({
                category: info.cat,
                keys: keys,
                keysText: keys.join(" + "),
                desc: info.desc
            });
        }

        const order = [
            "Quickshell & UI",
            "KDE Connect & Huion",
            "Lock & System",
            "Screenshots & Recording",
            "Applications",
            "Media & Audio",
            "Windows & Layout",
            "Workspaces"
        ];
        items.sort((a, b) => {
            const ia = order.indexOf(a.category);
            const ib = order.indexOf(b.category);
            if (ia !== ib) return (ia === -1 ? 99 : ia) - (ib === -1 ? 99 : ib);
            return 0;
        });
        win.parsedKeybinds = items;
    }

    readonly property var filteredKeybinds: {
        const q = win.keybindFilter.trim().toLowerCase();
        if (!q)
            return win.parsedKeybinds;
        return win.parsedKeybinds.filter((it) => {
            return it.keysText.toLowerCase().indexOf(q) !== -1
                || it.desc.toLowerCase().indexOf(q) !== -1
                || it.category.toLowerCase().indexOf(q) !== -1;
        });
    }

    Process {
        id: logoPickerProc
        command: [
            "sh", "-c",
            "command -v zenity >/dev/null 2>&1 || exit 0; " +
            "zenity --file-selection --title='Select Top Bar Logo Image' --file-filter='Images | *.png *.svg *.webp *.jpg *.jpeg' 2>/dev/null || true"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const picked = text.trim();
                if (picked !== "") {
                    Prefs.set("barLogoImagePath", picked);
                    Prefs.set("barLogoMode", "image");
                }
            }
        }
    }

    FileView {
        id: hyprConfFile
        path: Quickshell.env("HOME") + "/.config/hypr/hyprland.conf"
        watchChanges: false
        printErrors: false
        onLoaded: win.parseHyprlandConf(hyprConfFile.text())
        onLoadFailed: hyprFallbackFile.reload()
    }

    FileView {
        id: hyprFallbackFile
        path: Quickshell.env("HOME") + "/arzon130/modules/home/dots/hypr/hyprland.conf"
        watchChanges: false
        printErrors: false
        onLoaded: {
            if (win.parsedKeybinds.length === 0)
                win.parseHyprlandConf(hyprFallbackFile.text());
        }
    }

    signal openDrawer(string mode)
    signal openOverview()
    signal openEditMode()
    signal openShotOverlay()
    signal runInstantShot()
    signal openAudioMixer()
    signal openMediaPlayer()

    visible: win.open
    title: "Arzon Settings"
    color: "transparent"
    implicitWidth: 940
    implicitHeight: 640
    minimumSize.width: 780
    minimumSize.height: 540

    onVisibleChanged: {
        if (!visible && win.open)
            win.open = false;
    }

    onOpenChanged: {
        if (win.open && win.page === "hardware") {
            HardwareService.refreshControl();
            AudioService.refresh();
        }
        if (win.open && win.page === "keybinds")
            win.reloadKeybinds();
    }

    onPageChanged: {
        if (win.open && win.page === "hardware") {
            HardwareService.refreshControl();
            AudioService.refresh();
        }
        if (win.open && win.page === "keybinds")
            win.reloadKeybinds();
    }

    readonly property var navItems: [
        { id: "appearance", group: "LOOK & FEEL", icon: "󰏘", label: "Appearance & Theme",    keywords: "color palette wallpaper glass blur radius nautilus folders matugen" },
        { id: "bar",        group: "LOOK & FEEL", icon: "󰕮", label: "Top Bar",               keywords: "bar islands capsule full top bottom height margin clock logo icon image workspaces" },
        { id: "launcher",   group: "WORKFLOW",    icon: "󰀻", label: "Launcher & Drawer",     keywords: "launcher rofi classic dock drawer wallpaper carousel grid list" },
        { id: "widgets",    group: "WORKFLOW",    icon: "󰐰", label: "Widgets & Cava",        keywords: "desktop widgets cava visualizer edit mode clock analog media calendar system notes resize" },
        { id: "weather",    group: "WORKFLOW",    icon: "󰖕", label: "Clock & Weather",       keywords: "clock 24h seconds weather sao luis open meteo city coordinates" },
        { id: "hardware",   group: "SYSTEM",      icon: "󰕾", label: "Audio, Sounds & Huion", keywords: "audio boost 150 mixer media sounds notifications rec recording huion drawing tablet rotation" },
        { id: "shot",       group: "SYSTEM",      icon: "󰹑", label: "Screenshots",           keywords: "screenshot capture freeze annotate instant print copy save" },
        { id: "keybinds",   group: "SYSTEM",      icon: "󰌌", label: "Keybinds",              keywords: "keybinds shortcuts hotkeys super hyprland keys lock kdeconnect" }
    ]

    readonly property var filteredNav: {
        const q = win.searchQuery.trim().toLowerCase();
        if (!q)
            return win.navItems;
        return win.navItems.filter((it) => {
            return it.label.toLowerCase().indexOf(q) !== -1 || it.keywords.indexOf(q) !== -1;
        });
    }

    // Helper: Setting row with toggle switch + optional individual reset
    component ToggleRow: Row {
        id: trow
        property string title: ""
        property string desc: ""
        property string prefKey: ""
        property bool checked: false
        signal toggled()

        width: parent.width
        spacing: 10

        Column {
            width: parent.width - (trow.prefKey !== "" && !Prefs.isDefault(trow.prefKey) ? 84 : 48)
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Text {
                text: trow.title
                font.family: Theme.fontFamily
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: Theme.text
            }

            Text {
                visible: trow.desc !== ""
                width: parent.width
                text: trow.desc
                font.family: Theme.fontFamily
                font.pixelSize: 11
                color: Theme.subtext
                wrapMode: Text.WordWrap
            }
        }

        Chip {
            visible: trow.prefKey !== "" && !Prefs.isDefault(trow.prefKey)
            anchors.verticalCenter: parent.verticalCenter
            icon: "󰑐"
            chipHeight: 24
            padX: 7
            onClicked: Prefs.resetKey(trow.prefKey)
        }

        Switch {
            anchors.verticalCenter: parent.verticalCenter
            checked: trow.checked
            onToggled: trow.toggled()
        }
    }

    // Helper: Wide slider setting row with live value badge + individual reset button
    component SliderRow: Column {
        id: srow
        property string title: ""
        property string desc: ""
        property string prefKey: ""
        property real from: 0
        property real to: 100
        property real stepSize: 1
        property real value: 0
        property string valueText: ""
        signal moved(real v)

        width: parent.width
        spacing: 6

        Row {
            width: parent.width
            spacing: 8

            Column {
                width: parent.width - 108
                spacing: 1

                Text {
                    text: srow.title
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: Theme.text
                }

                Text {
                    visible: srow.desc !== ""
                    text: srow.desc
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.subtext
                }
            }

            Chip {
                visible: srow.prefKey !== "" && !Prefs.isDefault(srow.prefKey)
                anchors.verticalCenter: parent.verticalCenter
                icon: "󰑐"
                chipHeight: 24
                padX: 7
                onClicked: Prefs.resetKey(srow.prefKey)
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 56
                horizontalAlignment: Text.AlignRight
                text: srow.valueText !== "" ? srow.valueText : String(Math.round(srow.value))
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.weight: Font.Bold
                color: Theme.accent
            }
        }

        Slider {
            width: parent.width
            from: srow.from
            to: srow.to
            stepSize: srow.stepSize
            value: srow.value
            onMoved: (v) => srow.moved(v)
            onCommitted: (v) => srow.moved(v)
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.radius + 2
        color: Theme.bgSolid
        border.width: 1
        border.color: Theme.pillBorder
        clip: true

        Row {
            anchors.fill: parent

            // === LEFT CATEGORIZED SIDEBAR ===
            Rectangle {
                width: 248
                height: parent.height
                color: Theme.surfaceLow

                Column {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    // Title
                    Row {
                        width: parent.width
                        spacing: 9

                        Rectangle {
                            width: 32
                            height: 32
                            radius: 10
                            color: Theme.accentTint
                            border.width: 1
                            border.color: Theme.accentBorder

                            Icon {
                                anchors.centerIn: parent
                                text: ""
                                size: 17
                                color: Theme.accent
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 0

                            Text {
                                text: "Arzon Hub"
                                font.family: Theme.fontFamily
                                font.pixelSize: 15
                                font.weight: Font.Bold
                                color: Theme.text
                            }

                            Text {
                                text: "Quickshell Settings"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                color: Theme.subtext
                            }
                        }
                    }

                    // Search box
                    Rectangle {
                        width: parent.width
                        height: 32
                        radius: Theme.radiusPill
                        color: Theme.surfaceContainer
                        border.width: 1
                        border.color: hubSearch.activeFocus ? Theme.accent : Theme.borderSoft

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 6

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "󰍉"
                                size: 13
                                color: Theme.subtext
                            }

                            TextInput {
                                id: hubSearch
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 24
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.text
                                selectionColor: Theme.accent
                                selectedTextColor: Theme.fgAccent
                                clip: true
                                text: win.searchQuery
                                onTextChanged: {
                                    win.searchQuery = text;
                                    if (win.filteredNav.length > 0 && win.filteredNav.every((x) => x.id !== win.page))
                                        win.page = win.filteredNav[0].id;
                                }

                                Text {
                                    visible: hubSearch.text === ""
                                    text: "Search settings..."
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.subtext
                                }
                            }
                        }
                    }

                    // Categorized nav items
                    Flickable {
                        width: parent.width
                        height: parent.height - 122
                        contentWidth: width
                        contentHeight: navCol.implicitHeight
                        clip: true

                        Column {
                            id: navCol
                            width: parent.width
                            spacing: 4

                            Repeater {
                                model: win.filteredNav

                                Column {
                                    required property var modelData
                                    required property int index
                                    width: navCol.width
                                    spacing: 4

                                    readonly property bool showGroup: index === 0 || win.filteredNav[index - 1].group !== modelData.group
                                    readonly property bool isActive: win.page === modelData.id

                                    Text {
                                        visible: showGroup
                                        topPadding: index === 0 ? 4 : 10
                                        leftPadding: 8
                                        text: modelData.group
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: Theme.subtext
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 36
                                        radius: Theme.radiusSm
                                        color: isActive ? Theme.accentTint : (navMa.containsMouse ? Theme.bgHover : "transparent")
                                        border.width: isActive ? 1 : 0
                                        border.color: Theme.accentBorder

                                        Row {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            spacing: 10

                                            Icon {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: modelData.icon
                                                size: 14
                                                color: isActive ? Theme.accent : Theme.subtext
                                            }

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: modelData.label
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: isActive ? Font.Bold : Font.Medium
                                                color: isActive ? Theme.accent : Theme.text
                                            }
                                        }

                                        MouseArea {
                                            id: navMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: win.page = modelData.id
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Bottom close button
                    Chip {
                        width: parent.width
                        icon: "󰅖"
                        label: "Close Hub"
                        chipHeight: 30
                        onClicked: win.open = false
                    }
                }
            }

            // Divider
            Rectangle {
                width: 1
                height: parent.height
                color: Theme.borderSoft
            }

            // === RIGHT CONTENT PANE ===
            Flickable {
                width: parent.width - 249
                height: parent.height
                contentWidth: width
                contentHeight: contentWrap.implicitHeight + 36
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: contentWrap
                    x: 20
                    y: 18
                    width: parent.width - 40
                    spacing: 14

                    // ==========================================
                    // PAGE 1: APPEARANCE & THEME
                    // ==========================================
                    Column {
                        visible: win.page === "appearance"
                        width: parent.width
                        spacing: 12

                        Text {
                            text: "Appearance & Theme"
                            font.family: Theme.fontFamily
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            color: Theme.text
                        }

                        // Live Wallpaper & Material 3 Palette Preview Card
                        Card {
                            width: parent.width
                            padX: 14
                            padY: 14

                            Row {
                                width: parent.width
                                spacing: 14

                                Rectangle {
                                    width: 176
                                    height: 104
                                    radius: Theme.radiusSm
                                    color: Theme.surfaceLow
                                    border.width: 1
                                    border.color: Theme.accentBorder
                                    clip: true

                                    Image {
                                        anchors.fill: parent
                                        source: (win.open && WallpaperService.activePath !== "") ? ("file://" + WallpaperService.activePath) : ""
                                        sourceSize.width: 320
                                        sourceSize.height: 180
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                    }
                                }

                                Column {
                                    width: parent.width - 194
                                    spacing: 8

                                    Text {
                                        text: "Active Wallpaper & Material 3 Palette"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: Theme.text
                                    }

                                    // Live color swatches row
                                    Row {
                                        spacing: 8
                                        Repeater {
                                            model: [
                                                { c: Theme.surface,   lbl: "Bg" },
                                                { c: Theme.primary,   lbl: "Pri" },
                                                { c: Theme.secondary, lbl: "Sec" },
                                                { c: Theme.tertiary,  lbl: "Ter" },
                                                { c: Theme.error,     lbl: "Err" }
                                            ]
                                            Column {
                                                required property var modelData
                                                spacing: 2
                                                Rectangle {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    width: 26
                                                    height: 26
                                                    radius: 13
                                                    color: modelData.c
                                                    border.width: 1
                                                    border.color: Theme.borderSoft
                                                }
                                                Text {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    text: modelData.lbl
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 9
                                                    color: Theme.subtext
                                                }
                                            }
                                        }
                                    }

                                    Row {
                                        spacing: 8

                                        Chip {
                                            icon: "󰸉"
                                            label: "Wallpaper Carousel"
                                            active: true
                                            onClicked: win.openDrawer("wallpapers")
                                        }

                                        Chip {
                                            icon: "󰑐"
                                            label: ThemeBridge.busy ? "Syncing..." : "Re-sync Palette"
                                            onClicked: ThemeBridge.syncCurrent()
                                        }
                                    }
                                }
                            }
                        }

                        Card {
                            width: parent.width
                            padX: 14
                            padY: 14

                            Column {
                                width: parent.width
                                spacing: 14

                                SliderRow {
                                    title: "Glass Transparency & Blur"
                                    desc: "Controls surface translucency and Wayland blur intensity"
                                    prefKey: "blurAmount"
                                    from: 0
                                    to: 100
                                    stepSize: 1
                                    value: Math.round(Prefs.blurAmount * 100)
                                    valueText: Math.round(Prefs.blurAmount * 100) + "%"
                                    onMoved: (v) => Prefs.set("blurAmount", Math.round(v) / 100.0)
                                }

                                SliderRow {
                                    title: "Corner Radius"
                                    desc: "Applied live to Quickshell pills, popups, GTK4 and Hyprland"
                                    prefKey: "cornerRadius"
                                    from: 0
                                    to: 22
                                    stepSize: 1
                                    value: Prefs.cornerRadius
                                    valueText: Prefs.cornerRadius + "px"
                                    onMoved: (v) => {
                                        const r = Math.round(v);
                                        Prefs.set("cornerRadius", r);
                                        Quickshell.execDetached(["hyprctl", "keyword", "decoration:rounding", String(r)]);
                                    }
                                }

                                ToggleRow {
                                    title: "Dynamic Nautilus Folder Icons"
                                    desc: "Recolors Papirus-Dark folder SVGs into arzon-dynamic matching wallpaper accent"
                                    prefKey: "dynamicFolders"
                                    checked: Prefs.dynamicFolders
                                    onToggled: {
                                        Prefs.set("dynamicFolders", !Prefs.dynamicFolders);
                                        ThemeBridge.syncCurrent();
                                    }
                                }
                            }
                        }
                    }

                    // ==========================================
                    // PAGE 2: TOP BAR (WITH LIVE VISUAL PREVIEW)
                    // ==========================================
                    Column {
                        visible: win.page === "bar"
                        width: parent.width
                        spacing: 12

                        Text {
                            text: "Top Bar"
                            font.family: Theme.fontFamily
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            color: Theme.text
                        }

                        // Live Visual Bar Preview Card
                        Card {
                            width: parent.width
                            padX: 14
                            padY: 14

                            Column {
                                width: parent.width
                                spacing: 10

                                Text {
                                    text: "LIVE PREVIEW (" + Prefs.barStyle.toUpperCase() + " · " + Prefs.barPosition.toUpperCase() + ")"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Theme.accent
                                }

                                Rectangle {
                                    width: parent.width
                                    height: 92
                                    radius: Theme.radiusSm
                                    color: Theme.surfaceLow
                                    border.width: 1
                                    border.color: Theme.borderSoft
                                    clip: true

                                    // Simulated bar inside preview monitor
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: Prefs.barBottom ? undefined : parent.top
                                        anchors.bottom: Prefs.barBottom ? parent.bottom : undefined
                                        anchors.margins: Prefs.barFull ? 0 : (Prefs.barCapsule ? 0 : 8)
                                        anchors.leftMargin: Prefs.barFull ? 0 : 12
                                        anchors.rightMargin: Prefs.barFull ? 0 : 12
                                        height: 28
                                        color: Prefs.barFull ? Theme.pillBg : "transparent"

                                        // Left island
                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 118
                                            height: 22
                                            radius: Prefs.barFull ? 0 : (Prefs.barCapsule ? 8 : 11)
                                            color: Prefs.barFull ? "transparent" : Theme.pillBg
                                            border.width: Prefs.barFull ? 0 : 1
                                            border.color: Theme.pillBorder

                                            Row {
                                                anchors.centerIn: parent
                                                spacing: 6
                                                Rectangle { width: 10; height: 10; radius: 5; color: Theme.accent }
                                                Rectangle { width: 22; height: 10; radius: 5; color: Theme.accent }
                                                Rectangle { width: 10; height: 10; radius: 5; color: Theme.secondary }
                                                Rectangle { width: 34; height: 8; radius: 4; color: Theme.alpha(Theme.text, 0.45) }
                                            }
                                        }

                                        // Center clock island
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 96
                                            height: 22
                                            radius: Prefs.barFull ? 0 : (Prefs.barCapsule ? 8 : 11)
                                            color: Prefs.barFull ? "transparent" : Theme.pillBg
                                            border.width: Prefs.barFull ? 0 : 1
                                            border.color: Theme.pillBorder

                                            Row {
                                                anchors.centerIn: parent
                                                spacing: 5
                                                Rectangle { width: 8; height: 8; radius: 4; color: Theme.accent }
                                                Rectangle { width: 42; height: 8; radius: 4; color: Theme.text }
                                                Rectangle { width: 18; height: 8; radius: 4; color: Theme.secondary }
                                            }
                                        }

                                        // Right status island
                                        Rectangle {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 112
                                            height: 22
                                            radius: Prefs.barFull ? 0 : (Prefs.barCapsule ? 8 : 11)
                                            color: Prefs.barFull ? "transparent" : Theme.pillBg
                                            border.width: Prefs.barFull ? 0 : 1
                                            border.color: Theme.pillBorder

                                            Row {
                                                anchors.centerIn: parent
                                                spacing: 7
                                                Rectangle { width: 10; height: 10; radius: 5; color: Theme.tertiary }
                                                Rectangle { width: 10; height: 10; radius: 5; color: Theme.secondary }
                                                Rectangle { width: 10; height: 10; radius: 5; color: Theme.accent }
                                                Rectangle { width: 10; height: 10; radius: 5; color: Theme.error }
                                            }
                                        }
                                    }
                                }

                                // Segmented Bar Style picker
                                Tabs {
                                    width: parent.width
                                    currentId: Prefs.barStyle
                                    tabs: [
                                        { id: "islands", label: "Islands",  icon: "󰖯" },
                                        { id: "capsule", label: "Capsule",  icon: "󰘔" },
                                        { id: "full",    label: "Full Bar", icon: "󰕮" }
                                    ]
                                    onSelected: (st) => Prefs.set("barStyle", st)
                                }

                                // Segmented Bar Position picker
                                Tabs {
                                    width: 240
                                    currentId: Prefs.barPosition
                                    tabs: [
                                        { id: "top",    label: "Top",    icon: "󰁝" },
                                        { id: "bottom", label: "Bottom", icon: "󰁅" }
                                    ]
                                    onSelected: (pos) => Prefs.set("barPosition", pos)
                                }
                            }
                        }

                        Card {
                            width: parent.width
                            padX: 14
                            padY: 14

                            Column {
                                width: parent.width
                                spacing: 14

                                SliderRow {
                                    title: "Bar Height"
                                    prefKey: "barHeight"
                                    from: 28
                                    to: 48
                                    stepSize: 1
                                    value: Prefs.barHeight
                                    valueText: Prefs.barHeight + "px"
                                    onMoved: (v) => Prefs.set("barHeight", Math.round(v))
                                }

                                SliderRow {
                                    title: "Edge Margin (Islands)"
                                    prefKey: "barTopMargin"
                                    from: 0
                                    to: 20
                                    stepSize: 1
                                    value: Prefs.barTopMargin
                                    valueText: Prefs.barTopMargin + "px"
                                    onMoved: (v) => Prefs.set("barTopMargin", Math.round(v))
                                }

                                SliderRow {
                                    title: "Side Margin"
                                    prefKey: "barSideMargin"
                                    from: 0
                                    to: 32
                                    stepSize: 1
                                    value: Prefs.barSideMargin
                                    valueText: Prefs.barSideMargin + "px"
                                    onMoved: (v) => Prefs.set("barSideMargin", Math.round(v))
                                }
                            }
                        }

                        // Fixed Workspace Numbers Card (1..10)
                        Card {
                            width: parent.width
                            padX: 14
                            padY: 14

                            Column {
                                width: parent.width
                                spacing: 10

                                Item {
                                    width: parent.width
                                    height: 24

                                    Column {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 1

                                        Text {
                                            text: "Fixed Workspaces Shown (1.." + Prefs.workspaceCount + ")"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            font.weight: Font.Bold
                                            color: Theme.text
                                        }
                                    }

                                    Chip {
                                        visible: !Prefs.isDefault("workspaceCount")
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        icon: "󰑐"
                                        chipHeight: 24
                                        padX: 7
                                        onClicked: Prefs.resetKey("workspaceCount")
                                    }
                                }

                                Text {
                                    width: parent.width
                                    text: "Workspaces above this limit still appear automatically whenever active or occupied."
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.subtext
                                    wrapMode: Text.WordWrap
                                }

                                Row {
                                    width: parent.width
                                    spacing: 6

                                    Repeater {
                                        model: 10

                                        Chip {
                                            required property int index
                                            readonly property int num: index + 1
                                            width: Math.floor((parent.width - 54) / 10)
                                            label: String(num)
                                            active: Prefs.workspaceCount === num
                                            chipHeight: 28
                                            padX: 4
                                            fontSize: 12
                                            onClicked: Prefs.set("workspaceCount", num)
                                        }
                                    }
                                }
                            }
                        }

                        // Custom Bar Logo Card (Icon/Glyph Presets + Custom Image)
                        Card {
                            width: parent.width
                            padX: 14
                            padY: 14

                            Column {
                                width: parent.width
                                spacing: 11

                                Item {
                                    width: parent.width
                                    height: 26

                                    Text {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Bar Launcher Logo"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: Theme.text
                                    }

                                    Chip {
                                        visible: !Prefs.isDefault("barLogoMode") || !Prefs.isDefault("barLogoIcon") || !Prefs.isDefault("barLogoImagePath")
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        icon: "󰑐"
                                        label: "Reset"
                                        fontSize: 11
                                        chipHeight: 24
                                        padX: 8
                                        onClicked: {
                                            Prefs.resetKey("barLogoMode");
                                            Prefs.resetKey("barLogoIcon");
                                            Prefs.resetKey("barLogoImagePath");
                                        }
                                    }
                                }

                                Tabs {
                                    width: 280
                                    height: 30
                                    currentId: Prefs.barLogoMode
                                    tabs: [
                                        { id: "icon",  label: "Icon / Glyph",  icon: "" },
                                        { id: "image", label: "Custom Image",  icon: "󰋩" }
                                    ]
                                    onSelected: (m) => Prefs.set("barLogoMode", m)
                                }

                                // Icon / Glyph selector
                                Column {
                                    visible: Prefs.barLogoMode === "icon"
                                    width: parent.width
                                    spacing: 10

                                    Grid {
                                        width: parent.width
                                        columns: 5
                                        columnSpacing: 6
                                        rowSpacing: 6

                                        readonly property int cellW: Math.floor((width - 24) / 5)

                                        Repeater {
                                            model: win.barLogoPresets

                                            Chip {
                                                required property var modelData
                                                width: parent.cellW
                                                icon: modelData.glyph
                                                label: modelData.label
                                                active: Prefs.barLogoIcon === modelData.glyph
                                                chipHeight: 30
                                                padX: 6
                                                fontSize: 11
                                                onClicked: Prefs.set("barLogoIcon", modelData.glyph)
                                            }
                                        }
                                    }

                                    Row {
                                        width: parent.width
                                        spacing: 8

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "Custom glyph:"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.subtext
                                        }

                                        Rectangle {
                                            width: 140
                                            height: 30
                                            radius: Theme.radiusSm
                                            color: Theme.surfaceLow
                                            border.width: 1
                                            border.color: glyphInput.activeFocus ? Theme.accent : Theme.borderSoft

                                            TextInput {
                                                id: glyphInput
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                verticalAlignment: Text.AlignVCenter
                                                font.family: Theme.iconFont
                                                font.pixelSize: 14
                                                color: Theme.text
                                                text: Prefs.barLogoIcon
                                                onAccepted: {
                                                    if (text.trim() !== "")
                                                        Prefs.set("barLogoIcon", text.trim());
                                                }
                                            }
                                        }

                                        Chip {
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "󰄬"
                                            label: "Apply"
                                            active: true
                                            chipHeight: 28
                                            padX: 10
                                            fontSize: 11
                                            onClicked: {
                                                if (glyphInput.text.trim() !== "")
                                                    Prefs.set("barLogoIcon", glyphInput.text.trim());
                                            }
                                        }
                                    }
                                }

                                // Custom Image selector
                                Row {
                                    visible: Prefs.barLogoMode === "image"
                                    width: parent.width
                                    spacing: 10

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 34
                                        height: 34
                                        radius: 8
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: Theme.accentBorder
                                        clip: true

                                        Image {
                                            id: hubLogoPreview
                                            anchors.fill: parent
                                            anchors.margins: 4
                                            source: (win.open && Prefs.barLogoImagePath !== "") ? ("file://" + Prefs.barLogoImagePath) : ""
                                            sourceSize.width: 64
                                            sourceSize.height: 64
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                        }

                                        Icon {
                                            visible: hubLogoPreview.status !== Image.Ready
                                            anchors.centerIn: parent
                                            text: "󰋩"
                                            size: 16
                                            color: Theme.subtext
                                        }
                                    }

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 156
                                        height: 32
                                        radius: Theme.radiusSm
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: logoPathInput.activeFocus ? Theme.accent : Theme.borderSoft

                                        TextInput {
                                            id: logoPathInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            verticalAlignment: Text.AlignVCenter
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.text
                                            clip: true
                                            text: Prefs.barLogoImagePath
                                            onAccepted: Prefs.set("barLogoImagePath", text.trim())

                                            Text {
                                                visible: logoPathInput.text === ""
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "/path/to/logo.png or .svg"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: Theme.subtext
                                            }
                                        }
                                    }

                                    Chip {
                                        anchors.verticalCenter: parent.verticalCenter
                                        icon: "󰉋"
                                        label: "Browse"
                                        active: true
                                        chipHeight: 30
                                        padX: 10
                                        fontSize: 11
                                        onClicked: win.pickBarLogoImage()
                                    }
                                }
                            }
                        }
                    }

                    // ==========================================
                    // PAGE 3: LAUNCHER & UNIFIED DRAWER
                    // ==========================================
                    Column {
                        visible: win.page === "launcher"
                        width: parent.width
                        spacing: 12

                        Text {
                            text: "Launcher & Unified Drawer"
                            font.family: Theme.fontFamily
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            color: Theme.text
                        }

                        Card {
                            width: parent.width
                            padX: 14
                            padY: 14

                            Column {
                                width: parent.width
                                spacing: 12

                                Text {
                                    text: "Launcher Mode (Super + Space & Nix Bar Icon)"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: Theme.text
                                }

                                Tabs {
                                    width: parent.width
                                    currentId: Prefs.launcherMode
                                    tabs: [
                                        { id: "classic",     label: "Classic (Rofi)",           icon: "󰍉" },
                                        { id: "dock-drawer", label: "Unified Bottom Drawer",    icon: "󰀻" }
                                    ]
                                    onSelected: (m) => Prefs.set("launcherMode", m)
                                }

                                Text {
                                    width: parent.width
                                    text: "Rofi handles application launching (Super+Space), while the dedicated Quickshell Wallpaper Picker (Super+W) supports Carousel, Grid and List views."
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.subtext
                                    wrapMode: Text.WordWrap
                                }

                                Row {
                                    spacing: 8

                                    Chip {
                                        icon: "󰸉"
                                        label: "Open Wallpaper Picker"
                                        active: true
                                        onClicked: win.openDrawer("wallpapers")
                                    }

                                    Chip {
                                        icon: "󰕰"
                                        label: "Open Workspace Overview"
                                        onClicked: win.openOverview()
                                    }
                                }
                            }
                        }
                    }

                    // ==========================================
                    // PAGE 4: WIDGETS & CAVA
                    // ==========================================
                    Column {
                        visible: win.page === "widgets"
                        width: parent.width
                        spacing: 12

                        Text {
                            text: "Desktop Widgets & Cava"
                            font.family: Theme.fontFamily
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            color: Theme.text
                        }

                        // Live Cava spectrum preview
                        Card {
                            width: parent.width
                            padX: 14
                            padY: 12

                            Column {
                                width: parent.width
                                spacing: 8

                                Row {
                                    width: parent.width
                                    spacing: 8

                                    Text {
                                        text: "LIVE CAVA SPECTRUM"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: Theme.tertiary
                                    }

                                    Item { width: Math.max(8, parent.width - 260); height: 1 }

                                    Chip {
                                        icon: "󰏫"
                                        label: "Edit Widget Layout"
                                        active: true
                                        chipHeight: 26
                                        onClicked: win.openEditMode()
                                    }
                                }

                                CavaBars {
                                    width: parent.width
                                    height: 44
                                    demandId: "hub-cava-preview"
                                    barCount: Prefs.cavaBars
                                    activeDemand: win.open && win.page === "widgets" && Prefs.cavaEnabled
                                }
                            }
                        }

                        Card {
                            width: parent.width
                            padX: 14
                            padY: 14

                            Column {
                                width: parent.width
                                spacing: 12

                                ToggleRow {
                                    title: "Show Floating Desktop Widgets"
                                    desc: "Renders on desktop layer and auto-hides in fullscreen"
                                    prefKey: "widgetsEnabled"
                                    checked: Prefs.widgetsEnabled
                                    onToggled: Prefs.set("widgetsEnabled", !Prefs.widgetsEnabled)
                                }

                                ToggleRow {
                                    title: "Digital Clock Widget"
                                    prefKey: "widgetClock"
                                    checked: Prefs.widgetClock
                                    onToggled: Prefs.set("widgetClock", !Prefs.widgetClock)
                                }

                                ToggleRow {
                                    title: "Analog Clock Widget"
                                    desc: "Rounded square dial with fluid hands (Lucid style)"
                                    prefKey: "widgetAnalogClock"
                                    checked: Prefs.widgetAnalogClock
                                    onToggled: Prefs.set("widgetAnalogClock", !Prefs.widgetAnalogClock)
                                }

                                ToggleRow {
                                    title: "Weather Widget"
                                    prefKey: "widgetWeather"
                                    checked: Prefs.widgetWeather
                                    onToggled: Prefs.set("widgetWeather", !Prefs.widgetWeather)
                                }

                                ToggleRow {
                                    title: "Media Widget"
                                    desc: "Cover art, transport controls & live progress wave"
                                    prefKey: "widgetMedia"
                                    checked: Prefs.widgetMedia
                                    onToggled: Prefs.set("widgetMedia", !Prefs.widgetMedia)
                                }

                                ToggleRow {
                                    title: "Cava Audio Spectrum Widget"
                                    prefKey: "widgetCava"
                                    checked: Prefs.widgetCava
                                    onToggled: Prefs.set("widgetCava", !Prefs.widgetCava)
                                }

                                ToggleRow {
                                    title: "Calendar Widget"
                                    prefKey: "widgetCalendar"
                                    checked: Prefs.widgetCalendar
                                    onToggled: Prefs.set("widgetCalendar", !Prefs.widgetCalendar)
                                }

                                ToggleRow {
                                    title: "System Monitor Widget"
                                    desc: "Live CPU, RAM, Disk & GPU circular rings"
                                    prefKey: "widgetSystem"
                                    checked: Prefs.widgetSystem
                                    onToggled: Prefs.set("widgetSystem", !Prefs.widgetSystem)
                                }

                                ToggleRow {
                                    title: "Quick Notes Widget"
                                    desc: "Persistent editable scratchpad on desktop"
                                    prefKey: "widgetNotes"
                                    checked: Prefs.widgetNotes
                                    onToggled: Prefs.set("widgetNotes", !Prefs.widgetNotes)
                                }

                                ToggleRow {
                                    title: "Enable Cava Engine"
                                    desc: "Runs cava on-demand only while audio is playing"
                                    prefKey: "cavaEnabled"
                                    checked: Prefs.cavaEnabled
                                    onToggled: Prefs.set("cavaEnabled", !Prefs.cavaEnabled)
                                }

                                SliderRow {
                                    title: "Cava Bar Count"
                                    prefKey: "cavaBars"
                                    from: 12
                                    to: 64
                                    stepSize: 2
                                    value: Prefs.cavaBars
                                    valueText: Prefs.cavaBars + " bars"
                                    onMoved: (v) => Prefs.set("cavaBars", Math.round(v))
                                }

                                Row {
                                    spacing: 8
                                    Chip {
                                        icon: "󰑐"
                                        label: "Reset Positions & Sizes"
                                        onClicked: Prefs.resetWidgetPositions()
                                    }
                                }
                            }
                        }
                    }

                    // ==========================================
                    // PAGE 5: CLOCK & WEATHER
                    // ==========================================
                    Column {
                        visible: win.page === "weather"
                        width: parent.width
                        spacing: 12

                        Text {
                            text: "Clock & Weather"
                            font.family: Theme.fontFamily
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            color: Theme.text
                        }

                        Card {
                            width: parent.width
                            padX: 14
                            padY: 14

                            Column {
                                width: parent.width
                                spacing: 12

                                ToggleRow {
                                    title: "24-Hour Clock Format"
                                    desc: "Disabling shows unambiguous AM / PM suffix"
                                    prefKey: "clock24h"
                                    checked: Prefs.clock24h
                                    onToggled: Prefs.set("clock24h", !Prefs.clock24h)
                                }

                                ToggleRow {
                                    title: "Show Seconds in Top Bar"
                                    prefKey: "clockSeconds"
                                    checked: Prefs.clockSeconds
                                    onToggled: Prefs.set("clockSeconds", !Prefs.clockSeconds)
                                }

                                Text {
                                    text: "Open-Meteo Location (no API key required)"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: Theme.text
                                }

                                Row {
                                    width: parent.width
                                    spacing: 8

                                    Rectangle {
                                        width: parent.width - 230
                                        height: 32
                                        radius: Theme.radiusSm
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: cityInput.activeFocus ? Theme.accent : Theme.borderSoft

                                        TextInput {
                                            id: cityInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            verticalAlignment: Text.AlignVCenter
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            color: Theme.text
                                            text: Prefs.weatherCity
                                        }
                                    }

                                    Rectangle {
                                        width: 105
                                        height: 32
                                        radius: Theme.radiusSm
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: latInput.activeFocus ? Theme.accent : Theme.borderSoft

                                        TextInput {
                                            id: latInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 8
                                            verticalAlignment: Text.AlignVCenter
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            color: Theme.text
                                            text: String(Prefs.weatherLat)
                                        }
                                    }

                                    Rectangle {
                                        width: 105
                                        height: 32
                                        radius: Theme.radiusSm
                                        color: Theme.surfaceLow
                                        border.width: 1
                                        border.color: lonInput.activeFocus ? Theme.accent : Theme.borderSoft

                                        TextInput {
                                            id: lonInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 8
                                            verticalAlignment: Text.AlignVCenter
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            color: Theme.text
                                            text: String(Prefs.weatherLon)
                                        }
                                    }
                                }

                                Row {
                                    spacing: 8

                                    Chip {
                                        icon: "󰄬"
                                        label: "Save & Refresh Weather"
                                        active: true
                                        onClicked: {
                                            const la = parseFloat(latInput.text);
                                            const lo = parseFloat(lonInput.text);
                                            if (cityInput.text.trim() !== "")
                                                Prefs.set("weatherCity", cityInput.text.trim());
                                            if (!isNaN(la)) Prefs.set("weatherLat", la);
                                            if (!isNaN(lo)) Prefs.set("weatherLon", lo);
                                            WeatherService.refreshWeather();
                                        }
                                    }

                                    Chip {
                                        icon: "󰑐"
                                        label: "Default (São Luís, MA)"
                                        onClicked: {
                                            Prefs.resetKey("weatherCity");
                                            Prefs.resetKey("weatherLat");
                                            Prefs.resetKey("weatherLon");
                                            cityInput.text = Prefs.weatherCity;
                                            latInput.text = String(Prefs.weatherLat);
                                            lonInput.text = String(Prefs.weatherLon);
                                            WeatherService.refreshWeather();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ==========================================
                    // PAGE 6: AUDIO, MEDIA & HUION
                    // ==========================================
                    Column {
                        visible: win.page === "hardware"
                        width: parent.width
                        spacing: 12

                        Text {
                            text: "Audio, Sounds & Huion"
                            font.family: Theme.fontFamily
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            color: Theme.text
                        }

                        Card {
                            width: parent.width
                            padX: 14
                            padY: 14

                            Column {
                                width: parent.width
                                spacing: 12

                                ToggleRow {
                                    title: "Master Output Boost (150%)"
                                    desc: "Allows Master Output volume to exceed 100% up to 150% (apps have independent 150% toggles in Audio Mixer)"
                                    checked: AudioService.masterBoostEnabled
                                    onToggled: AudioService.toggleMasterBoost()
                                }

                                ToggleRow {
                                    title: "Notification Sounds"
                                    desc: "Plays a subtle chime for real incoming notifications (muted in DND)"
                                    prefKey: "soundNotif"
                                    checked: Prefs.soundNotif
                                    onToggled: Prefs.set("soundNotif", !Prefs.soundNotif)
                                }

                                ToggleRow {
                                    title: "Screen Recording Sounds"
                                    desc: "Plays distinct tones when screen recording starts and stops"
                                    prefKey: "soundRec"
                                    checked: Prefs.soundRec
                                    onToggled: Prefs.set("soundRec", !Prefs.soundRec)
                                }

                                Row {
                                    spacing: 8
                                    Chip { icon: "󰕾"; label: "Open Audio Mixer"; onClicked: win.openAudioMixer() }
                                    Chip { icon: "󰎈"; label: "Open My Music"; onClicked: win.openMediaPlayer() }
                                    Chip { icon: "󰂚"; label: "Test Notify"; onClicked: SoundService.preview("notify") }
                                    Chip { icon: "󰑋"; label: "Test Rec"; onClicked: SoundService.preview("rec-start") }
                                }
                            }
                        }

                        Card {
                            width: parent.width
                            padX: 14
                            padY: 14

                            Column {
                                width: parent.width
                                spacing: 12

                                ToggleRow {
                                    title: "Huion Drawing Mode"
                                    desc: "Activates tablet display, maps pen area and enables DND"
                                    checked: HardwareService.drawingMode
                                    onToggled: HardwareService.toggleDrawingMode()
                                }

                                Row {
                                    spacing: 6
                                    Chip { label: "Extend";     active: HardwareService.huionDisplayMode === "extend";     onClicked: HardwareService.setDisplayMode("extend") }
                                    Chip { label: "Mirror";     active: HardwareService.huionDisplayMode === "mirror";     onClicked: HardwareService.setDisplayMode("mirror") }
                                    Chip { label: "Huion Only"; active: HardwareService.huionDisplayMode === "huion-only"; onClicked: HardwareService.setDisplayMode("huion-only") }
                                    Chip { label: "0°";         active: HardwareService.huionRotation === "0";             onClicked: HardwareService.setHuionRotation("0") }
                                    Chip { label: "180°";       active: HardwareService.huionRotation === "180";           onClicked: HardwareService.setHuionRotation("180") }
                                    Chip { icon: "󰏫"; label: "Map Pen"; onClicked: HardwareService.mapHuion() }
                                }
                            }
                        }
                    }

                    // ==========================================
                    // PAGE 7: SCREENSHOTS
                    // ==========================================
                    Column {
                        visible: win.page === "shot"
                        width: parent.width
                        spacing: 12

                        Text {
                            text: "Screenshots"
                            font.family: Theme.fontFamily
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            color: Theme.text
                        }

                        Card {
                            width: parent.width
                            padX: 14
                            padY: 14

                            Column {
                                width: parent.width
                                spacing: 12

                                ToggleRow {
                                    title: "Copy Capture to Clipboard on Enter"
                                    prefKey: "screenshotCopy"
                                    checked: Prefs.screenshotCopy
                                    onToggled: Prefs.set("screenshotCopy", !Prefs.screenshotCopy)
                                }

                                ToggleRow {
                                    title: "Save Capture PNG to ~/Pictures/Screenshots"
                                    prefKey: "screenshotSave"
                                    checked: Prefs.screenshotSave
                                    onToggled: Prefs.set("screenshotSave", !Prefs.screenshotSave)
                                }

                                Text {
                                    text: "Output folder: " + Prefs.screenshotDir
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.subtext
                                }

                                Row {
                                    spacing: 8

                                    Chip {
                                        icon: "󰹑"
                                        label: "Frozen Area + Annotate"
                                        active: true
                                        onClicked: {
                                            win.open = false;
                                            win.openShotOverlay();
                                        }
                                    }

                                    Chip {
                                        icon: "󰊓"
                                        label: "Instant Fullscreen Print"
                                        onClicked: {
                                            win.open = false;
                                            win.runInstantShot();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ==========================================
                    // PAGE 8: KEYBINDS (LIVE PARSED FROM hyprland.conf)
                    // ==========================================
                    Column {
                        visible: win.page === "keybinds"
                        width: parent.width
                        spacing: 12

                        Item {
                            width: parent.width
                            height: 30

                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Keybinds"
                                font.family: Theme.fontFamily
                                font.pixelSize: 20
                                font.weight: Font.Bold
                                color: Theme.text
                            }

                            Row {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: win.filteredKeybinds.length + " shortcuts"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.subtext
                                }

                                Chip {
                                    icon: "󰑐"
                                    label: "Reload"
                                    chipHeight: 26
                                    padX: 9
                                    fontSize: 11
                                    onClicked: win.reloadKeybinds()
                                }
                            }
                        }

                        // Instant search filter for keybinds
                        Rectangle {
                            width: parent.width
                            height: 34
                            radius: Theme.radiusPill
                            color: Theme.surfaceLow
                            border.width: 1
                            border.color: kbSearch.activeFocus ? Theme.accent : Theme.borderSoft

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 8

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰍉"
                                    size: 14
                                    color: Theme.accent
                                }

                                TextInput {
                                    id: kbSearch
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 26
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.text
                                    selectionColor: Theme.accent
                                    selectedTextColor: Theme.fgAccent
                                    clip: true
                                    text: win.keybindFilter
                                    onTextChanged: win.keybindFilter = text

                                    Text {
                                        visible: kbSearch.text === ""
                                        text: "Filter by key (SUPER, PRINT, K) or action (lock, screenshot, workspace)..."
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        color: Theme.subtext
                                    }
                                }
                            }
                        }

                        // Grouped keybinds list
                        Column {
                            width: parent.width
                            spacing: 6

                            Repeater {
                                model: win.page === "keybinds" ? win.filteredKeybinds : []

                                Column {
                                    id: kbItem
                                    required property var modelData
                                    required property int index
                                    width: parent.width
                                    spacing: 6

                                    readonly property bool showHeader: index === 0 || win.filteredKeybinds[index - 1].category !== modelData.category

                                    Text {
                                        visible: kbItem.showHeader
                                        topPadding: kbItem.index === 0 ? 2 : 10
                                        text: kbItem.modelData.category.toUpperCase()
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: Theme.accent
                                    }

                                    Rectangle {
                                        width: parent.width
                                        height: 38
                                        radius: Theme.radiusSm
                                        color: Theme.bgTile
                                        border.width: 1
                                        border.color: Theme.borderSoft

                                        Item {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 10

                                            Text {
                                                anchors.left: parent.left
                                                anchors.right: keyRow.left
                                                anchors.rightMargin: 12
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: kbItem.modelData.desc
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Medium
                                                color: Theme.text
                                                elide: Text.ElideRight
                                            }

                                            Row {
                                                id: keyRow
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: 4

                                                Repeater {
                                                    model: kbItem.modelData.keys

                                                    Rectangle {
                                                        required property string modelData
                                                        height: 22
                                                        width: Math.max(24, keyTxt.implicitWidth + 12)
                                                        radius: 6
                                                        color: Theme.alpha(Theme.primaryContainer, 0.45)
                                                        border.width: 1
                                                        border.color: Theme.accentBorder

                                                        Text {
                                                            id: keyTxt
                                                            anchors.centerIn: parent
                                                            text: modelData
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 10
                                                            font.weight: Font.Bold
                                                            color: Theme.accent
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
        }
    }
}
