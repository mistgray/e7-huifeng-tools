pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

Item {
    id: overlay
    required property var toolbox
    property bool gearMode: false
    property int effectsMode: 0
    property int visualMode: 0
    readonly property var run: toolbox.run
    readonly property var gear: toolbox.gearScan
    readonly property bool running: !gearMode && run.shopReady === true
    readonly property int panelBaseWidth: 248
    readonly property int panelBaseHeight: 188
    readonly property real panelZoom: 1.25
    readonly property int preferredWidth: running ? Math.round(panelBaseWidth * panelZoom) : panelBaseWidth
    readonly property int preferredHeight: gearMode ? 56 : (running ? Math.round(panelBaseHeight * panelZoom) : 48)
    readonly property real panelScale: Math.max(1, Math.min(panelZoom, width / panelBaseWidth, height / panelBaseHeight))
    readonly property bool showPanel: running && height >= panelBaseHeight - 2
    readonly property real progress: run.target > 0 ? Math.min(1, (run.refreshes || 0) / run.target) : 0
    readonly property real bookmarks: Number(run.bookmarks || 0)
    readonly property var rating: (run.evaluation || ({})).total
    readonly property bool rated: !!rating && rating.rated === true
    readonly property color ratingTone: rated ? rating.color : colors.muted
    readonly property bool warmRating: colors.mixedVisuals && rated && rating.pct >= 60
    readonly property bool presented: visible && !!Window.window && Window.window.visible
    readonly property bool motion: presented && colors.animations
    readonly property bool rewardMotion: motion && showPanel
    readonly property int entranceStyle: colors.mixedEffects ? 0 : effectsMode
    readonly property real entranceContent: Math.max(0, Math.min(1,
        (entranceProgress - (entranceStyle === 2 ? .51 : entranceStyle === 1 ? .28 : .38))
        / (entranceStyle === 2 ? .42 : .52)))
    property real previousBookmarks: 0
    property real bookmarkEmphasis: 0
    property real previousMedals: 0
    property real medalEmphasis: 0
    readonly property real medals: Number(run.medals || 0)
    property bool entrancePending: false
    property real entranceProgress: 1
    property real brandPanelProgress: showPanel ? 1 : 0

    Behavior on brandPanelProgress {
        enabled: overlay.motion
        NumberAnimation { duration: 215; easing.type: Easing.InOutCubic }
    }

    function amount(value) {
        return Number(value || 0).toLocaleString(Qt.locale("zh_CN"), "f", 0)
    }

    function startEntrance() {
        if (!presented || !entrancePending)
            return
        entrancePending = false
        if (colors.animations)
            entrance.start()
        else
            entranceProgress = 1
    }

    function resetEntrance() {
        entrancePending = false
        entrance.stop()
        entranceProgress = 1
    }

    function replayEntrance() {
        resetEntrance()
        if (motion) {
            entrancePending = true
            Window.window.update()
        }
    }

    onEntrancePendingChanged: {
        if (entrancePending)
            entranceProgress = 0
    }
    onMotionChanged: {
        if (!motion)
            resetEntrance()
    }
    onBookmarksChanged: {
        if (rewardMotion && bookmarks > previousBookmarks)
            bookmarkGain.restart()
        previousBookmarks = bookmarks
    }
    onMedalsChanged: {
        if (rewardMotion && colors.refined && medals > previousMedals)
            medalGain.restart()
        previousMedals = medals
    }
    onRewardMotionChanged: {
        if (!rewardMotion) {
            bookmarkGain.stop()
            bookmarkEmphasis = 0
            medalGain.stop()
            medalEmphasis = 0
        }
    }
    Component.onCompleted: {
        previousBookmarks = bookmarks
        previousMedals = medals
    }

    Connections {
        target: overlay.entrancePending && overlay.presented ? overlay.Window.window : null
        function onFrameSwapped() { Qt.callLater(overlay.startEntrance) }
    }
    Timer {
        running: overlay.entrancePending && overlay.presented
        interval: 500
        onTriggered: overlay.startEntrance()
    }
    SequentialAnimation {
        id: entrance
        PauseAnimation { duration: overlay.entranceStyle === 2 ? 100 : overlay.entranceStyle === 1 ? 45 : overlay.gearMode ? 40 : 110 }
        NumberAnimation {
            target: overlay; property: "entranceProgress"; to: 1
            duration: overlay.entranceStyle === 2 ? 475 : overlay.entranceStyle === 1 ? 255 : overlay.gearMode ? 300 : 420
            easing.type: overlay.entranceStyle === 2 ? Easing.OutQuart : Easing.InOutCubic
        }
    }
    SequentialAnimation {
        id: bookmarkGain
        NumberAnimation {
            target: overlay; property: "bookmarkEmphasis"; to: 1
            duration: 105; easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: overlay; property: "bookmarkEmphasis"; to: 0
            duration: colors.expressive ? 460 : colors.refined ? 255 : 375; easing.type: Easing.InOutQuad
        }
    }
    SequentialAnimation {
        id: medalGain
        NumberAnimation { target: overlay; property: "medalEmphasis"; to: 1; duration: 105; easing.type: Easing.OutCubic }
        NumberAnimation {
            target: overlay; property: "medalEmphasis"; to: 0
            duration: colors.expressive ? 460 : 255; easing.type: Easing.InOutQuad
        }
    }

    Theme {
        id: colors
        dark: overlay.toolbox.theme === "dark"
        animations: overlay.toolbox.animationsEnabled
        effectsMode: overlay.effectsMode
        visualMode: overlay.visualMode
    }

    component BrandIcon: Rectangle {
        id: brand
        required property real size
        implicitWidth: size
        implicitHeight: size
        radius: size / 3
        color: "#fdfdff"
        Accessible.ignored: true

        Image {
            anchors.fill: parent
            anchors.margins: brand.size * .09
            source: "../assets/merurin.png"
            fillMode: Image.PreserveAspectFit
            mipmap: true
        }
    }

    component StatusLine: RowLayout {
        id: status
        required property string message
        property bool prominent: false
        spacing: 7

        UiText {
            theme: colors
            text: status.message
            color: status.prominent ? colors.ink : colors.muted
            font.pixelSize: status.prominent ? 14 : 11
            font.weight: status.prominent ? Font.DemiBold : Font.Normal
            elide: Text.ElideRight
            Layout.fillWidth: true
            Layout.maximumWidth: implicitWidth
        }
        Item {
            id: activity
            objectName: status.objectName + "Activity"
            readonly property bool pulsing: overlay.motion && visible
            property real phase: 0
            implicitWidth: 22
            implicitHeight: 12
            Accessible.ignored: true

            NumberAnimation on phase {
                from: 0; to: 1
                duration: 1100
                loops: Animation.Infinite
                running: activity.pulsing
            }
            Repeater {
                model: 3
                delegate: Rectangle {
                    required property int index
                    readonly property real pulse: Math.max(0, Math.cos((activity.phase - index * .17) * 2 * Math.PI))
                    x: index * 8
                    y: (activity.height - height) / 2 - (activity.pulsing ? pulse * 1.5 : 0)
                    width: 5
                    height: width
                    radius: width / 2
                    color: colors.accent
                    opacity: activity.pulsing ? .32 + .68 * pulse : .65
                }
            }
        }
        Item { Layout.fillWidth: true }
    }

    component DropStat: Item {
        id: drop
        required property string currency
        required property string label
        required property real count
        required property real referenceRate
        readonly property string observedRate: overlay.run.refreshes > 0
            ? (100 * count / overlay.run.refreshes).toLocaleString(Qt.locale("zh_CN"), "f", 2) + "%"
            : "—"
        readonly property string reference: Number((referenceRate * 100).toFixed(4)) + "%"
        property real emphasis: 0
        implicitWidth: dropContent.implicitWidth
        implicitHeight: dropContent.implicitHeight

        Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            radius: 7
            color: colors.expressive ? Qt.tint(colors.wash, Qt.alpha(drop.currency === "medal" ? colors.logMedal : colors.logBookmark, .11)) : colors.wash
            border.color: colors.expressive ? Qt.alpha(drop.currency === "medal" ? colors.logMedal : colors.logBookmark, .35) : colors.titlebarLine
            opacity: drop.emphasis * .85
        }
        ColumnLayout {
            id: dropContent
            anchors.fill: parent
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                spacing: 5

                CurrencyIcon {
                    name: drop.currency
                    size: 23
                    scale: 1 + .08 * drop.emphasis
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    UiText {
                        theme: colors
                        text: drop.label
                        color: colors.muted
                        font.pixelSize: 11
                    }
                    UiText {
                        theme: colors
                        text: overlay.amount(drop.count) + " 抽"
                        font.family: "Segoe UI"
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                        transformOrigin: Item.Left
                        scale: 1 + .14 * drop.emphasis
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 3
                Accessible.name: drop.label + "爆率 " + drop.observedRate + "，参考 " + drop.reference
                UiText {
                    theme: colors
                    text: "爆率"
                    color: colors.muted
                    font.pixelSize: 10
                }
                UiText {
                    theme: colors
                    text: drop.observedRate
                    font.family: "Segoe UI"
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
                UiText {
                    theme: colors
                    text: "/"
                    color: colors.muted
                    font.pixelSize: 10
                }
                UiText {
                    theme: colors
                    text: drop.reference
                    color: colors.muted
                    font.family: "Segoe UI"
                    font.pixelSize: 10
                }
                Item { Layout.fillWidth: true }
            }
        }
    }

    Rectangle {
        objectName: "overlaySurface"
        width: Math.min(overlay.width, 48 + (overlay.width - 48) * overlay.entranceProgress)
        height: Math.min(overlay.height, 48 + (overlay.height - 48) * (overlay.entranceStyle === 2
            ? Math.max(0, (overlay.entranceProgress - .18) / .82) : overlay.entranceProgress))
        radius: 24 + ((overlay.showPanel ? 14 : 19) - 24) * overlay.entranceProgress
        color: Qt.alpha(colors.surface, .97)
        border.color: colors.dark ? "#a9766b9b" : "#aac4b7e0"
        clip: true

        RowLayout {
            x: 8
            y: 8
            width: overlay.width - 16
            height: overlay.height - 16
            visible: !overlay.gearMode && !overlay.showPanel
            opacity: overlay.entranceContent
            spacing: 9

            Item { implicitWidth: 32; implicitHeight: 32 }
            StatusLine {
                objectName: "overlayPreparationStatus"
                message: overlay.run.status || "正在准备刷取"
                prominent: true
                Layout.fillWidth: true
                Layout.rightMargin: 4
            }
        }

        RowLayout {
            x: 8
            y: 7
            width: overlay.width - 16
            height: overlay.height - 14
            visible: overlay.gearMode
            spacing: 9

            Item { implicitWidth: 32; implicitHeight: 32 }

            ColumnLayout {
                Layout.fillWidth: true
                opacity: overlay.entranceContent
                spacing: 1

                UiText {
                    objectName: "overlayGearStage"
                    theme: colors
                    text: overlay.toolbox.phase === "stopping" ? "装备获取 · 收尾中，请稍后"
                        : "装备获取 · 第 " + overlay.gear.step + " / " + (overlay.gear.steps || overlay.run.steps) + " 步"
                    color: colors.muted
                    font.pixelSize: 11
                }
                StatusLine {
                    objectName: "overlayGearStatus"
                    message: overlay.gear.status
                    prominent: true
                    Layout.fillWidth: true
                }
            }
        }

        ColumnLayout {
            id: progressPanel
            x: 12 * overlay.panelScale
            y: 12 * overlay.panelScale
            width: overlay.width / overlay.panelScale - 24
            height: overlay.height / overlay.panelScale - 24
            scale: overlay.panelScale
            transformOrigin: Item.TopLeft
            visible: overlay.showPanel
            opacity: overlay.entranceContent
            spacing: 6

            RowLayout {
                id: progressHeader
                Layout.fillWidth: true
                spacing: 6

                Item {
                    id: progressBrandSlot
                    implicitWidth: 23
                    implicitHeight: 23
                }
                UiText {
                    theme: colors
                    text: "刷取进度"
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                }
                UiText {
                    theme: colors
                    text: overlay.amount(overlay.run.refreshes) + " / " + overlay.amount(overlay.run.target)
                    font.family: "Segoe UI"
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    elide: Text.ElideLeft
                    Layout.maximumWidth: overlay.width * 0.58
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 3
                radius: 1.5
                color: colors.wash
                Rectangle {
                    width: parent.width * overlay.progress
                    height: parent.height
                    radius: parent.radius
                    color: colors.accent
                    Behavior on width {
                        enabled: colors.animations && overlay.showPanel
                        NumberAnimation { duration: colors.expressive ? 250 : colors.refined ? 155 : 170; easing.type: Easing.OutCubic }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                DropStat {
                    currency: "bookmark"
                    label: "誓约书签"
                    count: overlay.bookmarks
                    referenceRate: overlay.toolbox.dropRates.bookmarks
                    emphasis: overlay.bookmarkEmphasis
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                }
                DropStat {
                    currency: "medal"
                    label: "神秘奖牌"
                    count: overlay.medals
                    referenceRate: overlay.toolbox.dropRates.medals
                    emphasis: overlay.medalEmphasis
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                }
            }
            Rectangle {
                id: luckSummary
                objectName: "overlayLuckSummary"
                Layout.fillWidth: true
                implicitHeight: 23
                radius: 7
                color: overlay.warmRating ? Qt.tint(colors.surface, Qt.alpha(overlay.ratingTone, colors.dark ? .32 : .25))
                    : overlay.rated ? Qt.tint(colors.wash, Qt.alpha(overlay.ratingTone, .15)) : colors.raised
                border.width: overlay.rated && colors.glow ? 1 : 0
                border.color: luckTierEffect.edgeColor(overlay.warmRating ? .64 : colors.layeredGlow ? .55 : .32)

                AccentGlow {
                    anchors.fill: parent
                    anchors.margins: luckSummary.border.width
                    theme: colors
                    tone: overlay.ratingTone
                    strength: overlay.warmRating ? 1.12 : overlay.rated ? .86 : 0
                    cornerRadius: luckSummary.radius - luckSummary.border.width
                }

                LuckTierEffect {
                    id: luckTierEffect
                    objectName: "overlayLuckTierEffect"
                    anchors.fill: parent
                    anchors.margins: luckSummary.border.width
                    theme: colors
                    tier: overlay.rated ? overlay.rating.tier : ""
                    tone: overlay.ratingTone
                    intensity: .72
                    cornerRadius: luckSummary.radius - luckSummary.border.width
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 7
                    anchors.rightMargin: 7
                    spacing: 5

                    UiText {
                        theme: colors
                        text: "运势总评"
                        font.pixelSize: 11
                        color: colors.muted
                    }
                    Item { Layout.fillWidth: true }
                    LuckTierDot {
                        visible: overlay.rated
                        diameter: 5
                        effect: luckTierEffect
                    }
                    UiText {
                        theme: colors
                        text: overlay.rated ? overlay.rating.tier : "样本过少"
                        color: overlay.warmRating ? Qt.tint(colors.ink, Qt.alpha(overlay.ratingTone, .35))
                            : overlay.rated ? colors.ink : colors.muted
                        font.pixelSize: 12
                        font.weight: overlay.rated ? Font.DemiBold : Font.Normal
                    }
                    UiText {
                        theme: colors
                        visible: overlay.rated
                        text: overlay.rated ? overlay.rating.percentile : ""
                        color: colors.muted
                        font.family: "Segoe UI"
                        font.pixelSize: 11
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Repeater {
                    model: [
                        {icon: "gem", label: "天空石消耗", amount: overlay.run.skystones},
                        {icon: "gold", label: "金币消耗", amount: overlay.run.gold}
                    ]
                    delegate: RowLayout {
                        id: cost
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        spacing: 5

                        CurrencyIcon { name: cost.modelData.icon; size: 15 }
                        UiText {
                            theme: colors
                            text: overlay.amount(cost.modelData.amount)
                            Accessible.name: cost.modelData.label + " " + text
                            color: colors.muted
                            font.pixelSize: 12
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }
                }
            }
            StatusLine {
                objectName: "overlayRunningStatus"
                message: overlay.run.status || "正在刷取秘密商店"
                Layout.fillWidth: true
            }
        }
        BrandIcon {
            objectName: "overlayBrand"
            readonly property real travel: overlay.brandPanelProgress * overlay.entranceProgress
            readonly property real panelX: progressPanel.x + (progressHeader.x + progressBrandSlot.x) * overlay.panelScale
            readonly property real panelY: progressPanel.y + (progressHeader.y + progressBrandSlot.y) * overlay.panelScale
            x: 8 + (panelX - 8) * travel
            y: (overlay.gearMode ? 7 : 8) + (panelY - 8) * travel
            size: 32 + (23 * overlay.panelScale - 32) * travel
            width: size
            height: size
            radius: size * (.5 - overlay.entranceProgress / 6)
        }
    }
}
