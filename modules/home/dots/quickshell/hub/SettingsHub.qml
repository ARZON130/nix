import QtQuick
import Quickshell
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
    property string page: "appearance"   // "appearance" | "bar" | "launcher" | "widgets" | "weather" | "hardware" | "shot"
    property string searchQuery: ""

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
    }

    onPageChanged: {
        if (win.open && win.page === "hardware") {
            HardwareService.refreshControl();
            AudioService.refresh();
        }
    }

    readonly property var navItems: [
        { id: "appearance", group: "LOOK & FEEL", icon: "󰏘", label: "Appearance & Theme", keywords: "color palette wallpaper glass blur radius nautilus folders matugen" },
        { id: "bar",        group: "LOOK & FEEL", icon: "󰕮", label: "Top Bar",            keywords: "bar islands capsule full top bottom height margin clock" },
        { id: "launcher",   group: "WORKFLOW",    icon: "󰀻", label: "Launcher & Drawer",  keywords: "launcher rofi classic dock drawer wallpaper carousel" },
        { id: "widgets",    group: "WORKFLOW",    icon: "󰐰", label: "Widgets & Cava",     keywords: "desktop widgets cava visualizer edit mode clock analog media calendar system notes resize" },
        { id: "weather",    group: "WORKFLOW",    icon: "󰖕", label: "Clock & Weather",    keywords: "clock 24h seconds weather sao luis open meteo city coordinates" },
        { id: "hardware",   group: "SYSTEM",      icon: "󰕾", label: "Audio, Sounds & Huion", keywords: "audio boost 150 mixer media sounds notifications rec recording huion drawing tablet rotation" },
        { id: "shot",       group: "SYSTEM",      icon: "󰹑", label: "Screenshots",        keywords: "screenshot capture freeze annotate instant print copy save" }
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
                                        source: WallpaperService.activePath !== "" ? ("file://" + WallpaperService.activePath) : ""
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
                                    text: Prefs.launcherMode === "dock-drawer"
                                        ? "Uses the Lucid/Caelestia bottom drawer combining App Launcher and Horizontal Wallpaper Carousel with live Tab switching."
                                        : "Keeps your classic Rofi launcher for Super+Space while still keeping the Quickshell Wallpaper Carousel available via Super+W."
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.subtext
                                    wrapMode: Text.WordWrap
                                }

                                Row {
                                    spacing: 8

                                    Chip {
                                        icon: "󰀻"
                                        label: "Test App Drawer"
                                        active: true
                                        onClicked: win.openDrawer("apps")
                                    }

                                    Chip {
                                        icon: "󰸉"
                                        label: "Test Wallpaper Carousel"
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
                                    title: "Audio Volume Boost (150%)"
                                    desc: "Allows master, app sliders and My Music volume to exceed 100% up to 150%"
                                    checked: AudioService.boostEnabled
                                    onToggled: AudioService.toggleBoost()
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
                }
            }
        }
    }
}
