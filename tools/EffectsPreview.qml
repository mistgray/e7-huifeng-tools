pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../app/qml" as Toolbox

Toolbox.Main {
    id: preview
    title: visualPreview ? "e7灰风工具箱 · 视觉预览" : "e7灰风工具箱 · 动效预览"
    objectName: "effectsPreview"
    visible: true
    width: Math.min(1060, Screen.desktopAvailableWidth - 36)
    height: Math.min(735, Screen.desktopAvailableHeight - 54)
    minimumWidth: 760
    minimumHeight: 530
    effectsMode: 3
    visualMode: visualPreview ? 3 : 0
    property bool visualPreview: false
    property string scene: visualPreview ? "luck-result" : "home"
    property string luckFixture: "lucky"
    property int rewardBeat: 0
    readonly property int activeProfile: visualPreview ? visualMode : effectsMode
    readonly property var profiles: visualPreview ? ["原版", "柔光", "层次光效", "定稿"] : ["原版", "轻量", "增强", "定稿"]
    readonly property var luckFixtures: [{key: "lucky", label: "欧皇"}, {key: "double_lucky", label: "欧欧"},
        {key: "euro", label: "偏欧"}, {key: "typical", label: "平"}, {key: "double_unlucky", label: "非非"},
        {key: "unlucky", label: "非酋"}, {key: "small", label: "样本过少"}]
    readonly property var exampleRecord: visualPreview ? toolbox.luckExample(luckFixture) : ({})
    readonly property var exampleTrend: visualPreview ? toolbox.historyInfo.overview.trend : []
    readonly property var scenes: visualPreview ? [
        { key: "luck-result", label: "刷取结算 · 运势评价" },
        { key: "luck-live", label: "刷取进度 · 当前运势" },
        { key: "home", label: "首页 · 最近刷取" },
        { key: "history", label: "刷取历史 · 累计与近期" }
    ] : [
        { key: "home", label: "开场与首页" },
        { key: "card", label: "首页卡片进页" },
        { key: "shop-dialog", label: "刷取确认弹窗" },
        { key: "rewards", label: "刷取进度与奖励" },
        { key: "complete", label: "完成弹窗与结算" },
        { key: "gear-dialog", label: "装备获取确认" },
        { key: "gear-run", label: "装备获取进度与完成" },
        { key: "gear-file", label: "选择装备文件" },
        { key: "settings", label: "设置与安装包展开" },
        { key: "history", label: "刷取历史与走势" },
        { key: "console", label: "运行日志" }
    ]

    Toolbox.Theme {
        id: previewColors
        dark: preview.toolbox.theme === "dark"
        animations: preview.toolbox.animationsEnabled
    }
    Toolbox.Theme {
        id: alternateColors
        dark: previewColors.dark
        animations: previewColors.animations
        visualMode: preview.visualPreview ? (preview.visualMode || 3) : 0
    }

    Component.onCompleted: {
        if (visualPreview)
            replay()
    }

    function control(item, name) {
        if (!item || item.objectName === name)
            return item
        for (const child of item.children) {
            const result = control(child, name)
            if (result)
                return result
        }
        return null
    }

    function setProfile(profile) {
        if (activeProfile === profile || profile >= profiles.length)
            return
        if (visualPreview)
            visualMode = profile
        else
            effectsMode = profile
        if (comparison.opened)
            comparison.replayEffect()
    }

    function selectLuckFixture(key) {
        luckFixture = key
        toolbox.selectLuckExample(key)
        if ((comparison.opened && comparison.view === "overlay") || (page === "shop" && scene === "luck-live"))
            toolbox.playLuckExample(key)
        if (page === "result" && scene === "luck-result")
            showRecord(exampleRecord)
    }

    function replay() {
        if (comparison.visible)
            comparison.close()
        closeCompletion()
        replayAction.stop()
        rewardTimeline.stop()
        toolbox.reset()
        if (visualPreview)
            toolbox.selectLuckExample(luckFixture)
        const settings = scene === "settings"
        const gear = scene.startsWith("gear-")
        const shop = scene === "shop-dialog" || scene === "rewards" || scene === "complete" || scene.startsWith("luck-")
        showPage(settings ? "settings" : gear ? "gear" : shop ? "shop"
                 : scene === "history" || scene === "console" ? scene : "home", false)
        scrollTo(0)
        if (settings && loadedPage)
            loadedPage.openInstaller = ""
        if (scene === "home")
            replayStartup()
        else
            replayAction.restart()
    }

    function openComparison() {
        replayAction.stop()
        rewardTimeline.stop()
        closeCompletion()
        if (!visualPreview) {
            toolbox.shopStage(false)
            showPage("shop", false)
        }
        comparison.gearMode = false
        comparison.view = !visualPreview ? "overlay" : page === "history" ? "trend" : "rating"
        comparison.open()
    }

    Timer {
        id: replayAction
        interval: 430
        onTriggered: {
            switch (preview.scene) {
            case "luck-result":
                preview.showRecord(preview.exampleRecord)
                break
            case "luck-live":
                preview.toolbox.playLuckExample(preview.luckFixture)
                break
            case "card":
                preview.control(preview.loadedPage, "homeShopButton")?.click()
                break
            case "shop-dialog":
                preview.control(preview.loadedPage, "openBookmarkConfirmation")?.click()
                break
            case "gear-dialog":
                preview.control(preview.loadedPage, "openGearScanConfirmation")?.click()
                break
            case "settings":
                preview.control(preview.loadedPage, "installerPanelButtonFribbels")?.click()
                preview.scrollTo(220)
                break
            case "rewards":
                preview.toolbox.shopStage(true)
                preview.rewardBeat = 0
                rewardTimeline.start()
                break
            case "complete":
                preview.toolbox.complete(false)
                break
            case "gear-run":
                preview.toolbox.startGearScan()
                break
            case "gear-file":
                preview.equipment.example()
                break
            }
        }
    }

    Timer {
        id: rewardTimeline
        interval: 780
        repeat: true
        onTriggered: {
            preview.toolbox.reward(preview.rewardBeat === 0 ? "bookmark" : "medal")
            if (++preview.rewardBeat === 2)
                stop()
        }
    }

    Shortcut { sequence: "Ctrl+1"; context: Qt.ApplicationShortcut; onActivated: preview.setProfile(0) }
    Shortcut { sequence: "Ctrl+2"; context: Qt.ApplicationShortcut; onActivated: preview.setProfile(1) }
    Shortcut { sequence: "Ctrl+3"; context: Qt.ApplicationShortcut; onActivated: preview.setProfile(2) }
    Shortcut { sequence: "Ctrl+4"; context: Qt.ApplicationShortcut; onActivated: preview.setProfile(3) }
    Shortcut {
        sequence: "Ctrl+R"
        context: Qt.ApplicationShortcut
        onActivated: comparison.opened ? comparison.replayEffect() : preview.replay()
    }

    previewToolbar: Rectangle {
        color: previewColors.chrome
        implicitHeight: preview.visualPreview ? 81 : 48
        Rectangle { width: parent.width; height: 1; color: previewColors.line }

        RowLayout {
            id: profileControls
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 48
            anchors.leftMargin: preview.gutter
            anchors.rightMargin: preview.gutter
            spacing: 9

            Toolbox.UiText {
                theme: previewColors
                text: preview.visualPreview ? "视觉预览" : "动效预览"
                color: previewColors.muted
                font.weight: Font.DemiBold
                font.pixelSize: 13
            }
            Repeater {
                model: preview.profiles
                Toolbox.ActionButton {
                    required property string modelData
                    required property int index
                    objectName: "previewProfile" + index
                    theme: previewColors
                    appearance: "segment"
                    text: modelData
                    selected: preview.activeProfile === index
                    onClicked: preview.setProfile(index)
                }
            }
            Item { Layout.fillWidth: true }
            ComboBox {
                id: scenario
                objectName: "previewScenes"
                model: preview.scenes
                textRole: "label"
                valueRole: "key"
                currentIndex: preview.scenes.findIndex(item => item.key === preview.scene)
                implicitHeight: 33
                Layout.preferredWidth: 162
                leftPadding: 11
                rightPadding: 27
                hoverEnabled: true
                palette.buttonText: previewColors.ink
                palette.text: previewColors.ink
                palette.window: previewColors.surface
                palette.base: previewColors.surface
                palette.highlight: previewColors.wash
                palette.highlightedText: previewColors.accent
                Accessible.name: "预览场景"
                background: Rectangle {
                    radius: 9
                    color: scenario.hovered || scenario.down ? previewColors.raised : previewColors.surface
                    border.color: scenario.visualFocus ? previewColors.accent : previewColors.line
                }
                indicator: Toolbox.Icon {
                    name: "chevronDown"
                    color: previewColors.accent
                    x: parent.width - width - 7
                    y: (parent.height - height) / 2
                }
                onActivated: {
                    preview.scene = currentValue
                    preview.replay()
                }
            }
            Toolbox.ActionButton {
                objectName: "previewReplay"
                theme: previewColors
                appearance: "segment"
                glyph: "history"
                text: "重播"
                onClicked: preview.replay()
            }
            Toolbox.ActionButton {
                objectName: "compareLocalEffects"
                theme: previewColors
                appearance: "segment"
                text: preview.visualPreview ? "并排对比" : "小窗对比"
                onClicked: preview.openComparison()
            }
            Toolbox.ActionButton {
                theme: previewColors
                appearance: "segment"
                text: "动效 " + (preview.toolbox.animationsEnabled ? "开" : "关")
                onClicked: preview.toolbox.toggleMotion()
            }
        }
        RowLayout {
            visible: preview.visualPreview
            anchors.top: profileControls.bottom
            anchors.left: parent.left
            anchors.leftMargin: preview.gutter
            spacing: 7
            Toolbox.UiText {
                theme: previewColors
                text: "运势样例"
                color: previewColors.muted
                font.pixelSize: 12
            }
            Repeater {
                model: preview.luckFixtures
                Toolbox.ActionButton {
                    required property var modelData
                    theme: previewColors
                    text: modelData.label
                    appearance: "segment"
                    implicitHeight: 28
                    selected: preview.luckFixture === modelData.key
                    onClicked: preview.selectLuckFixture(modelData.key)
                }
            }
            Repeater {
                model: [{ type: "bookmark", label: "书签 +1" }, { type: "medal", label: "奖牌 +1" }]
                Toolbox.ActionButton {
                    required property var modelData
                    visible: preview.scene === "luck-live" && preview.toolbox.run.shopReady === true
                    theme: previewColors
                    text: modelData.label
                    appearance: "link"
                    implicitHeight: 28
                    onClicked: preview.toolbox.reward(modelData.type)
                }
            }
        }
    }

    Popup {
        id: comparison
        objectName: "overlayComparison"
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(726, parent.width - 30)
        height: compareContent.implicitHeight + 36
        padding: 18
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape
        property bool gearMode: false
        property string view: "overlay"
        readonly property bool showRatings: view === "rating"
        readonly property bool showTrend: view === "trend"
        property bool showSingle: true
        property bool showRecent: true

        function selectView(viewName) {
            if (view === viewName)
                return
            const leavingOverlay = view === "overlay"
            view = viewName
            if (view === "overlay") {
                preview.toolbox.playLuckExample(preview.luckFixture)
                Qt.callLater(replayEffect)
            } else if (leavingOverlay && (preview.scene !== "luck-live" || preview.page !== "shop")) {
                preview.toolbox.reset()
            }
        }

        function replayEffect() {
            if (showRatings) {
                baseRating.replayGlow()
                alternateRating.replayGlow()
                alternateBadge.replayGlint()
            } else if (view === "overlay") {
                restartEntrance()
            }
        }

        function restartEntrance() {
            baseline.replayEntrance()
            alternate.replayEntrance()
        }

        onOpened: Qt.callLater(replayEffect)
        onClosed: {
            if (!preview.visualPreview || preview.scene !== "luck-live" || preview.page !== "shop")
                preview.toolbox.reset()
        }

        background: Rectangle {
            color: previewColors.surface
            radius: 16
            border.color: previewColors.titlebarLine
        }

        contentItem: ColumnLayout {
            id: compareContent
            spacing: 11
            RowLayout {
                Layout.fillWidth: true
                Toolbox.UiText {
                    theme: previewColors
                    text: comparison.showTrend ? "运势图对比" : comparison.showRatings ? "运势评价对比" : "小窗同步对比"
                    font.pixelSize: 19
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                }
                Repeater {
                    model: preview.profiles.slice(1)
                    Toolbox.ActionButton {
                        required property string modelData
                        required property int index
                        theme: previewColors
                        appearance: "segment"
                        text: modelData
                        selected: (preview.visualPreview ? alternateColors.visualMode : alternate.effectsMode) === index + 1
                        onClicked: preview.setProfile(index + 1)
                    }
                }
                Toolbox.ActionButton {
                    theme: previewColors
                    appearance: "segment"
                    visible: preview.visualPreview
                    glyph: previewColors.dark ? "moon" : "sun"
                    Accessible.name: "切换主题"
                    onClicked: preview.toolbox.setTheme(previewColors.dark ? "light" : "dark")
                }
                Toolbox.ActionButton {
                    theme: previewColors
                    appearance: "segment"
                    text: "关闭"
                    onClicked: comparison.close()
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                visible: preview.visualPreview
                Repeater {
                    model: [{key: "rating", label: "运势评价"}, {key: "overlay", label: "运行小窗"},
                        {key: "trend", label: "运势图"}]
                    Toolbox.ActionButton {
                        required property var modelData
                        theme: previewColors
                        appearance: "segment"
                        text: modelData.label
                        selected: comparison.view === modelData.key
                        onClicked: comparison.selectView(modelData.key)
                    }
                }
                Item { Layout.fillWidth: true }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Repeater {
                    model: 2
                    Toolbox.UiText {
                        required property int index
                        theme: previewColors
                        text: index === 0 ? preview.profiles[0] : preview.profiles[preview.visualPreview
                            ? alternateColors.visualMode : alternate.effectsMode]
                        font.weight: Font.DemiBold
                        color: index === 0 ? previewColors.muted : previewColors.accent
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                    }
                }
            }
            RowLayout {
                spacing: 12
                Layout.fillWidth: true
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: comparison.showRatings ? 172 : 260
                    radius: 11
                    color: comparison.showRatings ? previewColors.surface : previewColors.heroStart
                    border.color: previewColors.line
                    ComparisonOverlay {
                        id: baseline
                        objectName: "originalPreviewOverlay"
                    }
                    Toolbox.LuckSpotlight {
                        id: baseRating
                        objectName: "originalPreviewRating"
                        anchors.centerIn: parent
                        width: parent.width - 22
                        height: implicitHeight + 14
                        theme: previewColors
                        rating: preview.exampleRecord.evaluation?.total
                        visible: comparison.opened && comparison.showRatings
                    }
                    ComparisonBadge {
                        objectName: "originalPreviewBadge"
                        theme: previewColors
                    }
                    ComparisonChart {
                        objectName: "originalPreviewTrend"
                        theme: previewColors
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: comparison.showRatings ? 172 : 260
                    radius: 11
                    color: comparison.showRatings ? previewColors.surface : previewColors.heroStart
                    border.color: previewColors.line
                    ComparisonOverlay {
                        id: alternate
                        objectName: "alternatePreviewOverlay"
                        effectsMode: preview.visualPreview ? 3 : (preview.effectsMode || 3)
                        visualMode: alternateColors.visualMode
                    }
                    Toolbox.LuckSpotlight {
                        id: alternateRating
                        objectName: "alternatePreviewRating"
                        anchors.centerIn: parent
                        width: parent.width - 22
                        height: implicitHeight + 14
                        theme: alternateColors
                        rating: preview.exampleRecord.evaluation?.total
                        visible: comparison.opened && comparison.showRatings
                    }
                    ComparisonBadge {
                        id: alternateBadge
                        objectName: "alternatePreviewBadge"
                        theme: alternateColors
                    }
                    ComparisonChart {
                        objectName: "alternatePreviewTrend"
                        theme: alternateColors
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 7
                visible: preview.visualPreview && !comparison.showTrend
                Repeater {
                    model: preview.luckFixtures
                    Toolbox.ActionButton {
                        required property var modelData
                        theme: previewColors
                        appearance: "segment"
                        text: modelData.label
                        selected: preview.luckFixture === modelData.key
                        onClicked: preview.selectLuckFixture(modelData.key)
                    }
                }
                Item { Layout.fillWidth: true }
                Toolbox.ActionButton {
                    theme: previewColors
                    appearance: "segment"
                    text: "重播"
                    onClicked: comparison.replayEffect()
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                visible: comparison.showTrend
                Toolbox.HistoryToggle {
                    theme: previewColors
                    text: "单局运势"
                    checked: comparison.showSingle
                    onToggled: comparison.showSingle = checked
                }
                Toolbox.HistoryToggle {
                    theme: previewColors
                    text: "近期运势"
                    checked: comparison.showRecent
                    onToggled: comparison.showRecent = checked
                }
                Item { Layout.fillWidth: true }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 7
                visible: !preview.visualPreview
                Toolbox.ActionButton {
                    theme: previewColors
                    appearance: "segment"
                    text: "重播入场"
                    onClicked: comparison.restartEntrance()
                }
                Toolbox.ActionButton {
                    theme: previewColors
                    appearance: "segment"
                    text: "商店准备"
                    onClicked: {
                        comparison.gearMode = false
                        preview.toolbox.shopStage(false)
                        Qt.callLater(comparison.restartEntrance)
                    }
                }
                Toolbox.ActionButton {
                    theme: previewColors
                    appearance: "segment"
                    text: "刷取进度"
                    onClicked: {
                        comparison.gearMode = false
                        preview.toolbox.shopStage(true)
                    }
                }
                Toolbox.ActionButton {
                    objectName: "compareBookmark"
                    theme: previewColors
                    appearance: "segment"
                    text: "书签 +1"
                    enabled: baseline.running
                    onClicked: preview.toolbox.reward("bookmark")
                }
                Toolbox.ActionButton {
                    objectName: "compareMedal"
                    theme: previewColors
                    appearance: "segment"
                    text: "奖牌 +1"
                    enabled: baseline.running
                    onClicked: preview.toolbox.reward("medal")
                }
                Toolbox.ActionButton {
                    theme: previewColors
                    appearance: "segment"
                    text: "装备获取"
                    onClicked: {
                        comparison.gearMode = true
                        preview.toolbox.gearStep(5)
                        Qt.callLater(comparison.restartEntrance)
                    }
                }
                Item { Layout.fillWidth: true }
            }
        }
    }

    component ComparisonOverlay: Toolbox.BookmarkOverlayView {
        toolbox: preview.toolbox
        gearMode: comparison.gearMode
        effectsMode: preview.visualPreview ? 3 : 0
        width: preferredWidth
        height: preferredHeight
        y: 12
        anchors.horizontalCenter: parent.horizontalCenter
        visible: comparison.opened && comparison.view === "overlay"
    }

    component ComparisonBadge: Toolbox.LuckBadge {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 12
        width: implicitWidth
        height: implicitHeight
        rating: preview.exampleRecord.evaluation?.total
        visible: comparison.opened && comparison.showRatings
    }

    component ComparisonChart: Toolbox.HistoryLuckChart {
        anchors.fill: parent
        points: preview.exampleTrend
        showSeriesControls: false
        showSingle: comparison.showSingle
        showRecent: comparison.showRecent
        visible: comparison.opened && comparison.showTrend
    }
}
