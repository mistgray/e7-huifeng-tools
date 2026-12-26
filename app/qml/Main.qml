pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: window
    required property var toolbox
    required property var equipment
    property var gearScorer: null
    property int effectsMode: 3
    property int visualMode: 3
    property Component previewToolbar
    property string page: "home"
    property string historySection: "bookmarks"
    property int historyDirection: 0
    property int plannedRefreshes: 100
    property string customRefreshText: ""
    property string simulationRefreshText: "30"
    property var selectedRecord: null
    property string resultOriginPage: "history"
    property real resultOriginScroll: 0
    property point resultHistoryPosition: Qt.point(0, 0)
    property int resultHistoryRow: -1
    property bool fastMode: window.toolbox.fastPreference
    property bool closeAfterTask: false
    property bool startupPending: false
    property bool completionPending: false
    property bool finishedTaskDismissed: false
    property bool arrivingFromCard: false
    readonly property Item loadedPage: pageLoader.item
    readonly property Item startupSurface: titleBar.parent
    readonly property int gutter: width >= 850 ? 28 : 18
    signal taskPresentationRequested()

    objectName: "toolboxWindow"
    title: "e7灰风工具箱"
    width: 1060
    height: 660
    minimumWidth: 640
    minimumHeight: 460
    flags: Qt.Window | Qt.FramelessWindowHint | Qt.WindowSystemMenuHint
           | Qt.CustomizeWindowHint | Qt.WindowMinimizeButtonHint | Qt.WindowCloseButtonHint
    visible: false
    color: "transparent"
    palette.window: colors.canvas
    palette.windowText: colors.ink
    palette.base: colors.surface
    palette.text: colors.ink
    palette.highlight: colors.accent
    palette.highlightedText: colors.accentInk

    Theme {
        id: colors
        dark: window.toolbox.theme === "dark"
        animations: window.toolbox.animationsEnabled
        effectsMode: window.effectsMode
        visualMode: window.visualMode
    }
    Theme {
        id: gearColors
        dark: colors.dark
        animations: colors.animations
        effectsMode: colors.mixedEffects ? 0 : colors.effectsMode
    }
    Theme {
        id: historyColors
        dark: colors.dark
        animations: colors.animations
        effectsMode: colors.mixedEffects ? 1 : colors.effectsMode
        visualMode: colors.visualMode
    }

    Rectangle {
        parent: window.startupSurface
        anchors.fill: parent
        z: -1
        color: colors.canvas
    }

    OnboardingFlow {
        id: onboarding
        toolbox: window.toolbox
        page: window.page === "history" && window.historySection === "scores" ? "scoreHistory" : window.page
        onNavigateRequested: destination => {
            if (destination === "history" || destination === "scoreHistory") {
                window.showHistorySection(destination === "scoreHistory" ? "scores" : "bookmarks", false)
                return
            }
            window.showPage(destination, false)
        }
    }

    function navIndexFor(name) {
        return Math.max(0, ["home", "shop", "gear", "history", "console", "settings"].indexOf(name === "result" ? "history" : name))
    }
    readonly property int navIndex: navIndexFor(page)
    property int pageDirection: 1
    property real opening: 1
    ParallelAnimation {
        id: startupReveal
        NumberAnimation {
            target: window; property: "opening"; from: 0; to: 1
            duration: colors.expressive ? 655 : 270
        }
        onFinished: window.showCompletion()
        NumberAnimation {
            target: window; property: "opacity"; to: 1
            duration: colors.expressive ? 335 : colors.refined ? 190 : 230; easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: window.startupSurface; property: "scale"; to: 1
            duration: colors.expressive ? 490 : colors.refined ? 270 : 365
            easing.type: colors.expressive ? Easing.OutBack : Easing.OutCubic; easing.overshoot: .65
        }
        NumberAnimation {
            target: window.startupSurface; property: "y"; to: 0
            duration: colors.expressive ? 490 : colors.refined ? 270 : 365; easing.type: Easing.OutCubic
        }
    }
    Component.onCompleted: if (toolbox.startupAnimationEnabled) replayStartup()

    function replayStartup() {
        if (!toolbox.startupAnimationEnabled)
            return
        startupReveal.stop()
        opening = 0
        opacity = 0
        startupSurface.scale = colors.expressive ? 0.916 : colors.refined ? 0.978 : 0.965
        startupSurface.y = height * (1 - startupSurface.scale) * 0.47
        startupPending = true
        update()
    }

    function revealStartup() {
        if (!startupPending)
            return
        startupPending = false
        if (toolbox.startupAnimationEnabled) {
            opacity = colors.expressive ? 0.05 : colors.refined ? 0.89 : 0.82
            startupReveal.start()
        } else {
            opacity = 1
            opening = 1
            startupSurface.scale = 1
            startupSurface.y = 0
        }
    }

    function showCompletion() {
        if (!completionPending || closeAfterTask || startupPending || startupReveal.running
                || !visible || visibility === Window.Minimized)
            return
        completionPending = false
        completionFallback.stop()
        taskCompleted.open()
    }

    Rectangle {
        id: successNotice
        objectName: "cleanupNotice"
        z: 30
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: taskBar.height + 22
        width: noticeText.implicitWidth + 36
        height: 42
        radius: 14
        color: colors.surface
        border.color: colors.success
        visible: opacity > 0
        opacity: noticeTime.running ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: colors.animations ? 145 : 0 } }
        UiText {
            id: noticeText
            anchors.centerIn: parent
            theme: colors
            color: colors.success
            Accessible.role: Accessible.AlertMessage
            Accessible.name: text
        }
        Timer { id: noticeTime; interval: 2300 }
        Connections {
            target: window.toolbox
            ignoreUnknownSignals: true
            function onCleanupSucceeded(message) {
                noticeText.text = message
                noticeTime.restart()
            }
        }
    }

    function prepareTaskNotice(mode, title, detail, attention) {
        if (closeAfterTask)
            return
        taskCompleted.taskMode = mode
        taskCompleted.title = title
        taskCompleted.detail = detail
        taskCompleted.attention = attention
        completionPending = true
        taskPresentationRequested()
        completionFallback.restart()
        update()
    }

    function showGearScore() {
        showPage("gear", false)
        Qt.callLater(() => {
            if (window.page === "gear")
                pageLoader.item?.revealScore()
        })
    }

    function closeCompletion() {
        completionPending = false
        completionFallback.stop()
        taskCompleted.close()
    }

    function afterPresentationFrame() {
        if (startupSurface.width > 0 && startupSurface.height > 0)
            revealStartup()
        if (active)
            showCompletion()
    }

    Connections {
        target: window.startupPending || window.completionPending ? window : null
        function onFrameSwapped() { Qt.callLater(window.afterPresentationFrame) }
    }
    Timer {
        interval: 1000
        running: window.startupPending && window.visible
        onTriggered: window.revealStartup()
    }
    Timer {
        id: completionFallback
        interval: 300
        onTriggered: window.showCompletion()
    }
    onActiveChanged: {
        if (active && completionPending)
            update()
    }
    onVisibilityChanged: {
        if (window.completionPending && window.visible && window.visibility !== Window.Minimized) {
            completionFallback.restart()
            update()
        }
    }

    function focusPage() {
        if (pageLoader.item) {
            if (pageLoader.item.focusFirst)
                pageLoader.item.focusFirst()
            else
                pageLoader.item.forceActiveFocus(Qt.TabFocusReason)
        }
    }

    function allowManualNavigation(destination) {
        if (destination !== window.page && onboarding.homeNavigationLocked) {
            guideOverlay.nudge()
            return false
        }
        return true
    }

    function showPage(destination, focusContent, fromHomeCard = false) {
        if (destination === "gear" && toolbox.run.mode === "equipment")
            dismissFinishedTask()
        if (window.page !== destination) {
            settingsScroll.stop()
            scroller.cancelFlick()
            onboarding.changingPage(window.page, destination)
            if (destination === "history" && historySection === "bookmarks")
                toolbox.prepareHistory()
            window.arrivingFromCard = fromHomeCard
            // Loader.onLoaded can run before navIndex has updated for the new page.
            window.pageDirection = navIndexFor(destination) >= navIndexFor(window.page) ? 1 : -1
            window.page = destination
            scroller.contentY = 0
        }
        if (focusContent) {
            Qt.callLater(() => {
                if (window.page !== destination)
                    return
                if (fromHomeCard && destination === "gear")
                    window.loadedPage?.forceActiveFocus(Qt.OtherFocusReason)
                else
                    window.focusPage()
            })
        }
    }

    function showRecord(record, index) {
        if (window.page !== "result") {
            window.resultOriginPage = window.page
            window.resultOriginScroll = scroller.contentY
            if (window.page === "history")
                window.resultHistoryPosition = pageLoader.item.viewPosition
            window.resultHistoryRow = Number.isInteger(index) ? index : -1
        }
        window.selectedRecord = record
        window.showPage("result", true)
    }

    function returnFromResult() {
        const destination = window.resultOriginPage
        const position = window.resultOriginScroll
        const row = window.resultHistoryRow
        const record = window.selectedRecord
        const historyPosition = window.resultHistoryPosition
        window.showPage(destination, false)
        Qt.callLater(() => {
            if (window.page !== destination || !pageLoader.item)
                return
            pageLoader.item.forceActiveFocus(Qt.TabFocusReason)
            window.scrollTo(position)
            if (destination === "history")
                pageLoader.item.restorePosition(historyPosition, row, record)
        })
    }

    function scrollTo(position) {
        scroller.cancelFlick()
        scroller.contentY = Math.max(0, Math.min(position, scroller.contentHeight - scroller.height))
    }

    function stopPointerScroll() {
        settingsScroll.stop()
        if (scroller.moving)
            scroller.cancelFlick()
        if (pageLoader.item?.stopPointerScroll)
            pageLoader.item.stopPointerScroll()
    }

    ScoreImportDialog {
        id: scoreImport
        theme: historyColors
        toolbox: window.toolbox
        scorer: window.gearScorer
        onGearFolderRequested: Qt.openUrlExternally(window.equipment.prepareGearFolder())
        onScoreRequested: (urls, gearTimes) => {
            if (!window.toolbox.busy && window.gearScorer?.startBatch(urls, gearTimes)) {
                window.showPage("gear", false)
                Qt.callLater(() => {
                    if (window.page === "gear")
                        pageLoader.item?.revealScore()
                })
            }
        }
    }

    function showHistory(mode) {
        if (mode === "simulation")
            toolbox.setHistoryIncludeSimulations(true)
        showHistorySection("bookmarks")
    }

    function showHistorySection(section, keyboardFocus = true) {
        if (!allowManualNavigation("history"))
            return
        const switching = page === "history" && historySection !== section
        if (section === "bookmarks")
            toolbox.prepareHistory()
        historyDirection = !switching ? 0 : section === "scores" ? 1 : -1
        historySection = section
        showPage("history", !switching && keyboardFocus)
        scrollTo(0)
        if (switching && keyboardFocus)
            Qt.callLater(() => {
                if (page === "history" && historySection === section)
                    pageLoader.item?.focusSectionTab()
            })
    }

    function dismissFinishedTask() {
        if (toolbox.phase === "finished") {
            finishedTaskDismissed = true
            completionPending = false
            completionFallback.stop()
        }
    }

    function viewTaskResult() {
        if (toolbox.phase !== "finished")
            return
        dismissFinishedTask()
        if (toolbox.run.mode === "equipment")
            showPage("gear", true)
        else
            showRecord(toolbox.latestResult)
    }

    function finishPendingClose() {
        if (closeAfterTask && !toolbox.busy && !toolbox.deviceInfo.checking && !toolbox.fribbelsEnvironment.checking
                && !toolbox.fribbelsInstallers.state.active && !gearScorer?.busy)
            Qt.callLater(window.close)
    }

    onClosing: event => {
        if (scoreImport.working) {
            event.accepted = false
            return
        }
        if (toolbox.busy || toolbox.deviceInfo.checking || toolbox.fribbelsEnvironment.checking
                || toolbox.fribbelsInstallers.state.active || gearScorer?.busy) {
            event.accepted = false
            closeAfterTask = true
            if (toolbox.busy)
                toolbox.stop()
            if (toolbox.fribbelsEnvironment.checking)
                toolbox.cancelFribbelsEnvironmentCheck()
            if (toolbox.fribbelsInstallers.state.active)
                toolbox.fribbelsInstallers.cancel()
            if (gearScorer?.busy)
                gearScorer.cancel()
        }
    }
    Connections {
        target: window.toolbox.fribbelsInstallers
        function onChanged() { window.finishPendingClose() }
    }
    Connections {
        target: window.gearScorer
        function onChanged() { window.finishPendingClose() }
        function onCompleted() {
            if (!window.closeAfterTask && !window.completionPending) {
                window.showGearScore()
                window.taskPresentationRequested()
            }
        }
    }
    Connections {
        target: window.toolbox
        function onRunChanged() {
            if (window.toolbox.busy) {
                window.finishedTaskDismissed = false
                window.completionPending = false
                completionFallback.stop()
            }
            window.finishPendingClose()
        }
        function onDevicesChanged() { window.finishPendingClose() }
        function onFribbelsEnvironmentChanged() { window.finishPendingClose() }
        function onGearReviewRequested() {
            if (!window.closeAfterTask) {
                window.showPage("gear", true)
                window.taskPresentationRequested()
            }
        }
        function onCompletionReady(mode, title, detail) {
            window.prepareTaskNotice(mode, title, detail, false)
        }
        function onTaskAttentionReady(mode, title, detail) {
            window.prepareTaskNotice(mode, title, detail, true)
        }
    }

    ConfirmationDialog {
        id: taskCompleted
        objectName: "taskCompletionDialog"
        theme: colors
        toolbox: window.toolbox
        preferredWidth: 390
        property string taskMode: ""
        property bool attention: false
        property string detail: ""
        onOpened: dismissCompletion.forceActiveFocus(Qt.TabFocusReason)
        onAccepted: {
            if (taskMode === "score")
                window.showGearScore()
            else
                window.viewTaskResult()
        }

        body: RowLayout {
            spacing: 12
            Rectangle {
                implicitWidth: 38
                implicitHeight: 38
                radius: 10
                color: taskCompleted.attention ? taskCompleted.dialogTheme.dangerWash : taskCompleted.dialogTheme.wash
                Icon {
                    anchors.centerIn: parent
                    name: taskCompleted.attention ? "warning" : "check"
                    color: taskCompleted.attention ? taskCompleted.dialogTheme.danger : taskCompleted.dialogTheme.success
                }
            }
            UiText {
                theme: taskCompleted.dialogTheme
                text: taskCompleted.detail
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
        }
        footer: RowLayout {
            spacing: 8
            Item { Layout.fillWidth: true }
            ActionButton {
                id: dismissCompletion
                theme: taskCompleted.dialogTheme
                text: "关闭"
                Layout.bottomMargin: 12
                onClicked: taskCompleted.reject()
            }
            ActionButton {
                objectName: "openTaskNoticeResult"
                theme: taskCompleted.dialogTheme
                text: taskCompleted.taskMode === "score" ? "查看评分"
                    : taskCompleted.taskMode === "equipment" ? (window.toolbox.gearScan.canResume ? "前往继续导出" : "查看装备")
                    : "查看结算"
                appearance: "primary"
                endGlyph: "arrow"
                Layout.rightMargin: 14
                Layout.bottomMargin: 12
                onClicked: taskCompleted.accept()
            }
        }
    }

    function revealFocusedControl() {
        const control = window.activeFocusItem
        if (!control || control["focusReason"] === Qt.MouseFocusReason)
            return
        let parentItem = control
        while (parentItem && parentItem !== pageLoader)
            parentItem = parentItem.parent
        if (!parentItem || control.height + 16 > scroller.height)
            return

        if (window.page === "history")
            pageLoader.item.revealFocus(control)

        const top = control.mapToItem(scroller.contentItem, 0, 0).y
        const bottom = top + control.height
        if (top < scroller.contentY + 8)
            scroller.contentY = Math.max(0, top - 8)
        else if (bottom > scroller.contentY + scroller.height - 8)
            scroller.contentY = Math.min(scroller.contentHeight - scroller.height,
                                         bottom - scroller.height + 8)
    }

    onActiveFocusItemChanged: Qt.callLater(window.revealFocusedControl)

    header: Rectangle {
        id: titleBar
        objectName: "appTitlebar"
        implicitHeight: chromeContent.implicitHeight + 1
        color: colors.titlebar

        AccentGlow {
            anchors.fill: parent
            theme: colors
            tone: colors.accent
            strength: .77
            cornerRadius: 10
            lightX: .91
            lightY: .04
        }

        Rectangle {
            visible: window.opening < 1 && colors.expressive
            width: 240; height: 64
            x: window.opening * (titleBar.width + 480) - 240
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(colors.accent,0) }
                GradientStop { position: .5; color: Qt.alpha(colors.accent,.09) }
                GradientStop { position: 1; color: Qt.alpha(colors.accent,0) }
            }
        }
        ColumnLayout {
            id: chromeContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: window.gutter
                Layout.rightMargin: window.gutter
                Layout.topMargin: 12
                Layout.bottomMargin: 12
                spacing: 11

                Item {
                    Layout.fillWidth: true
                    Layout.minimumWidth: wordmark.implicitWidth
                    implicitHeight: 40

                    RowLayout {
                        id: wordmark
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 11
                        Rectangle {
                            color: "white"
                            radius: 10
                            implicitWidth: 40
                            implicitHeight: 40
                            Image {
                                objectName: "applicationArtwork"
                                anchors.centerIn: parent
                                width: 33
                                height: 33
                                source: "../assets/merurin.png"
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                Accessible.ignored: true
                            }
                        }
                        ColumnLayout {
                            spacing: 1
                            UiText {
                                theme: colors
                                text: "e7灰风工具箱"
                                font.pixelSize: 15
                                font.weight: Font.Bold
                            }
                            UiText {
                                theme: colors
                                text: "e7 huifeng tools"
                                color: colors.muted
                                font.family: "Segoe UI"
                                font.pixelSize: 12
                            }
                        }
                    }
                    MouseArea {
                        id: dragArea
                        objectName: "windowDragArea"
                        anchors.fill: parent
                        property point pressPosition
                        property bool moving: false
                        onPressed: mouse => {
                            pressPosition = Qt.point(mouse.x, mouse.y)
                            moving = false
                        }
                        onPositionChanged: mouse => {
                            if (!pressed || moving)
                                return
                            const distance = Math.abs(mouse.x - pressPosition.x) + Math.abs(mouse.y - pressPosition.y)
                            if (distance >= Qt.styleHints.startDragDistance) {
                                moving = true
                                window.startSystemMove()
                            }
                        }
                    }
                }
                ActionButton {
                    objectName: "titleMuMuSettingsButton"
                    theme: colors
                    appearance: "link"
                    glyph: "monitor"
                    text: window.toolbox.deviceInfo.selected < 0
                        ? "MuMu · 未设置" : "MuMu · 实例 " + window.toolbox.deviceInfo.selected
                    Accessible.name: text + "，打开设备设置"
                    onClicked: {
                        if (window.allowManualNavigation("settings"))
                            window.showPage("settings", true)
                    }
                }
                ActionButton {
                    objectName: "themeToggleButton"
                    theme: colors
                    appearance: "link"
                    implicitWidth: 39
                    implicitHeight: 38
                    glyph: colors.dark ? "moon" : "sun"
                    Accessible.name: colors.dark ? "切换到浅色主题" : "切换到深色主题"
                    AppHint {
                        theme: colors
                        active: parent.hovered || parent.visualFocus
                        hoverDelay: 650
                        text: "切换主题"
                    }
                    onClicked: window.toolbox.setTheme(colors.dark ? "light" : "dark")
                }
                WindowButtons {
                    owner: window
                    theme: colors
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: colors.titlebarLine
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: navigationRow.implicitHeight
                color: colors.chrome

                RowLayout {
                    id: navigationRow
                    opacity: colors.expressive ? Math.max(0,Math.min(1,(window.opening-.14)*4)) : 1
                    anchors.fill: parent
                    anchors.leftMargin: window.gutter - 7
                    anchors.rightMargin: window.gutter
                    spacing: 7
                    Repeater {
                        id: navTabs
                        model: [
                            { page: "home", label: "首页", glyph: "home" },
                            { page: "shop", label: "秘密商店", glyph: "shop" },
                            { page: "gear", label: "装备评分", glyph: "diamond" },
                            { page: "history", label: "历史记录", glyph: "history" },
                            { page: "console", label: "运行日志", glyph: "file" },
                            { page: "settings", label: "设置", glyph: "settings" }
                        ]
                        delegate: ActionButton {
                            required property var modelData
                            objectName: "nav_" + modelData.page
                            theme: colors
                            appearance: "nav"
                            underline: false
                            glyph: modelData.glyph
                            text: modelData.label
                            selected: window.page === modelData.page
                                      || (window.page === "result" && modelData.page === "history")
                            onClicked: {
                                if (window.allowManualNavigation(modelData.page))
                                    window.showPage(modelData.page, false)
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                }
                Rectangle {
                    id: navIndicator
                    readonly property Item tab: navTabs.count ? navTabs.itemAt(window.navIndex) : null
                    x: navigationRow.x + (tab ? tab.x : 0)
                    width: tab ? tab.width : 0
                    height: 3; radius: 2; color: colors.accent; opacity: navigationRow.opacity
                    anchors.bottom: parent.bottom
                    Behavior on x {
                        enabled: colors.animations && window.opening === 1
                        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
                    }
                    Behavior on width {
                        enabled: colors.animations
                        NumberAnimation { duration: 215; easing.type: Easing.OutCubic }
                    }
                    onTabChanged: if (colors.animations && colors.expressive) stretch.restart()
                    SequentialAnimation {
                        id: stretch
                        NumberAnimation { target: navIndicator; property: "scale"; to: 1.11; duration: 120 }
                        NumberAnimation { target: navIndicator; property: "scale"; to: 1; duration: 195 }
                    }
                }
            }
            UiText {
                theme: colors
                text: window.toolbox.settingsError
                color: colors.danger
                visible: text.length > 0
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                Layout.margins: window.gutter
                Accessible.role: Accessible.AlertMessage
            }
            Loader {
                Layout.fillWidth: true
                active: window.previewToolbar !== null
                visible: active
                sourceComponent: window.previewToolbar
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: colors.line
        }
    }

    ConfirmationDialog {
        id: setupReset
        objectName: "setupResetDialog"
        theme: colors
        toolbox: window.toolbox
        preferredWidth: 456
        title: "重置配置与引导？"
        readonly property bool blocked: !!window.gearScorer?.busy || toolbox.busy
            || toolbox.deviceInfo.checking || toolbox.fribbelsEnvironment.checking
            || !!toolbox.fribbelsInstallers.state.active
        property bool failed: false
        onOpened: { failed = false; cancelReset.forceActiveFocus() }
        body: [
            UiText {
                theme: colors
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: "清除 MuMu 路径和实例选择、Fribbels 路径和检查结果、评分授权及首次提示记录，回到首页欢迎引导。"
            },
            UiText {
                theme: colors
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: colors.muted
                text: "保留界面偏好、历史记录、装备文件、日志和已安装的软件。下次配置时会重新检测本机环境。"
            },
            UiText {
                theme: colors
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: colors.danger
                visible: setupReset.blocked || setupReset.failed
                text: setupReset.blocked ? "请等待当前任务或检测结束。" : "未能重置，请检查配置文件是否可写。"
            }
        ]
        footer: RowLayout {
            Item { Layout.fillWidth: true }
            ActionButton {
                id: cancelReset
                theme: colors
                text: "取消"
                Layout.bottomMargin: 14
                onClicked: setupReset.reject()
            }
            ActionButton {
                theme: colors
                appearance: "danger"
                text: "确认重置"
                objectName: "confirmSetupReset"
                enabled: !setupReset.blocked
                Layout.bottomMargin: 14
                Layout.rightMargin: 16
                onClicked: {
                    if (!window.toolbox.resetSetup()) { setupReset.failed = true; return }
                    setupReset.close()
                    window.showPage("home", false)
                }
            }
        }
    }
    SettingsHeading {
        id: settingsTitle
        objectName: "fixedSettingsHeading"
        onResetRequested: setupReset.open()
        theme: colors
        guide: onboarding
        visible: window.page === "settings" && !onboarding.cue
        opacity: onboarding.configuring ? pageLoader.opacity : 1
        transform: Translate { x: onboarding.configuring ? pageShift.x : 0; y: onboarding.configuring ? pageShift.y : 0 }
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: window.gutter
        anchors.rightMargin: window.gutter
        anchors.topMargin: 25
        height: implicitHeight
    }

    Rectangle {
        id: settingsSidebar
        objectName: "settingsSidebar"
        visible: settingsTitle.visible && !onboarding.configuring && window.width >= 780
        anchors.left: parent.left
        anchors.leftMargin: window.gutter
        anchors.top: settingsTitle.bottom
        anchors.topMargin: 17
        width: 154
        height: settingsLinks.implicitHeight + 14
        radius: 13
        color: colors.surface
        border.color: colors.line
        readonly property var settings: window.page === "settings" ? pageLoader.item : null
        readonly property int section: {
            if (!settings?.sectionItem)
                return 0
            const position = scroller.contentY + 42
            for (let i = 3; i > 0; --i)
                if (position >= pageLoader.y + settings.sectionItem(i).y) return i
            return 0
        }

        function jumpTo(index, positionOverride) {
            if (!settings?.sectionItem)
                return
            const target = settings.sectionItem(index)
            const position = positionOverride ?? (index === 0 ? 0 : pageLoader.y + target.y - 12)
            settingsScroll.stop()
            scroller.cancelFlick()
            if (!colors.animations) {
                window.scrollTo(position)
                return
            }
            settingsScroll.section = index
            settingsScroll.duration = Math.min(320, 175 + Math.abs(position - scroller.contentY) * 0.2)
            settingsScroll.to = Math.max(0, Math.min(position, scroller.contentHeight - scroller.height))
            settingsScroll.start()
        }

        ColumnLayout {
            id: settingsLinks
            anchors.fill: parent
            anchors.margins: 7
            spacing: 4
            Repeater {
                model: [
                    { label: "MuMu 模拟器", glyph: "monitor" },
                    { label: "装备自动获取", glyph: "diamond" },
                    { label: "日志与数据", glyph: "file" },
                    { label: "关于", glyph: "info" }
                ]
                ActionButton {
                    required property int index
                    required property var modelData
                    objectName: "settingsSection" + index
                    theme: colors
                    text: modelData.label
                    glyph: modelData.glyph
                    appearance: "segment"
                    selected: (settingsScroll.running ? settingsScroll.section : settingsSidebar.section) === index
                    implicitHeight: 37
                    Layout.fillWidth: true
                    onClicked: settingsSidebar.jumpTo(index)
                }
            }
        }
    }

    SetupCoach {
        id: setupCoach
        theme: colors
        guide: onboarding
        visible: onboarding.configuring && !pageReveal.running
        opacity: visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: colors.animations ? 155 : 0 } }
        transform: Translate { x: pageShift.x; y: pageShift.y }
        scrolling: settingsScroll.running && Math.abs(settingsScroll.to - scroller.contentY) > 2
        readonly property bool compact: window.width < 950 || window.height < 540
        anchors.right: parent.right
        anchors.rightMargin: window.gutter
        height: implicitHeight
        y: compact ? parent.height - height - 8 : settingsTitle.y + settingsTitle.height + 17
        width: compact ? window.width - 2 * window.gutter : 336
        z: 2
    }

    Flickable {
        id: scroller
        objectName: "contentScroller"
        // Isolate scrolling vector icons on the software renderer.
        layer.enabled: window.page === "settings" && GraphicsInfo.api === GraphicsInfo.Software
        Rectangle {
            visible: scroller.layer.enabled && onboarding.configuring
            z: -1
            width: scroller.width
            height: Math.max(scroller.height, scroller.contentHeight)
            color: colors.canvas
        }
        anchors.fill: parent
        anchors.leftMargin: settingsSidebar.visible ? settingsSidebar.width + 13 : 0
        anchors.bottomMargin: onboarding.configuring && setupCoach.compact ? setupCoach.height + 16 : guideOverlay.dockHeight
        anchors.rightMargin: onboarding.configuring && !setupCoach.compact ? setupCoach.width + 18 : 0
        anchors.topMargin: (settingsTitle.visible ? settingsTitle.y + settingsTitle.height + 17 : 0)

        clip: true
        contentWidth: width
        contentHeight: pageLoader.y + pageLoader.height + window.gutter
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
        onMovementStarted: settingsScroll.stop()
        onDraggingChanged: if (dragging) settingsScroll.stop()

        NumberAnimation {
            id: settingsScroll
            property int section: 0
            target: scroller
            property: "contentY"
            duration: 290
            easing.type: Easing.InOutCubic
        }

        WheelHandler {
            enabled: settingsScroll.running
            target: null
            blocking: false
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                settingsScroll.stop()
                event.accepted = false
            }
        }

        Loader {
            id: pageLoader
            objectName: "pageLoader"
            property bool loadedFirstPage: false
            readonly property Theme pageTheme: window.page === "gear" ? gearColors
                : window.page === "history" ? historyColors : colors
            readonly property Theme revealTheme: colors
            property real entry: 1
            x: window.gutter
            y: settingsTitle.visible ? 0 : 25
            width: Math.max(0, scroller.width - 2 * window.gutter)
            height: item ? item.implicitHeight : 0
            transformOrigin: Item.Top
            transform: Translate { id: pageShift }
            ParallelAnimation {
                id: pageReveal
                onFinished: window.arrivingFromCard = false
                NumberAnimation {
                    target: pageLoader; property: "entry"; to: 1
                    duration: pageLoader.revealTheme.expressive ? 315 : 160
                }
                NumberAnimation {
                    target: pageLoader; property: "opacity"; to: 1
                    duration: pageLoader.revealTheme.expressive ? 260 : pageLoader.revealTheme.refined ? 150 : 200
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: pageShift; property: "y"; to: 0
                    duration: pageLoader.revealTheme.expressive ? 320 : pageLoader.revealTheme.refined ? 160 : 235
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: pageShift; property: "x"; to: 0
                    duration: pageLoader.revealTheme.expressive ? 310 : 0; easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: pageLoader; property: "scale"; to: 1
                    duration: pageLoader.revealTheme.expressive ? 310 : 0; easing.type: Easing.OutCubic
                }
            }
            onLoaded: {
                pageReveal.stop()
                const historyMove = window.page === "history" ? window.historyDirection : 0
                window.historyDirection = 0
                const animate = !historyMove && loadedFirstPage && pageTheme.animations
                const fromCard = window.arrivingFromCard && revealTheme.expressive
                entry = animate && revealTheme.expressive ? 0 : 1
                opacity = !animate ? 1 : revealTheme.expressive ? 0.35 : revealTheme.refined ? 0.88 : 0.71
                pageShift.y = !animate ? 0 : fromCard ? 18 : revealTheme.expressive ? 6 : revealTheme.refined ? 6 : 10
                pageShift.x = animate && revealTheme.expressive ? window.pageDirection * 32 : 0
                scale = animate && revealTheme.expressive ? (fromCard ? .958 : .982) : 1
                if (animate)
                    pageReveal.start()
                else {
                    window.arrivingFromCard = false
                    if (historyMove)
                        item.revealSection(historyMove)
                }
                loadedFirstPage = true
            }
            sourceComponent: {
                switch (window.page) {
                case "shop": return shopPage
                case "gear": return gearPage
                case "history": return window.historySection === "scores" ? scoreHistoryPage : historyPage
                case "result": return resultPage
                case "console": return consolePage
                case "settings": return settingsPage
                default: return homePage
                }
            }
        }
    }

    OnboardingOverlay {
        id: guideOverlay
        parent: scroller.parent
        anchors.fill: parent
        z: 3
        theme: colors
        guide: onboarding
        viewport: scroller
        pageItem: pageLoader.item
        presentationReady: window.visible && !window.startupPending && !startupReveal.running
                           && !pageReveal.running && !(pageLoader.item?.sectionMoving) && !taskCompleted.visible
    }

    footer: Rectangle {
        id: taskBar
        objectName: "globalTaskBar"
        visible: window.toolbox.phase !== "idle" && !window.finishedTaskDismissed
        height: visible ? 70 : 0
        color: colors.chrome
        readonly property var snapshot: window.toolbox.run
        readonly property bool gearTask: snapshot.mode === "equipment"
        readonly property bool finished: window.toolbox.phase === "finished"
        readonly property string outcome: !finished ? "" : gearTask ? snapshot.outcome
            : snapshot.status === "已完成" ? "saved" : snapshot.status === "已停止" ? "stopped"
            : snapshot.status === "待核实" || snapshot.status === "记录异常" ? "pending" : "failed"
        readonly property bool stopping: window.toolbox.phase === "stopping"

        Rectangle {
            width: parent.width
            height: 1
            color: colors.line
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: window.gutter
            anchors.rightMargin: window.gutter
            spacing: 13

            Rectangle {
                implicitWidth: 39
                implicitHeight: 39
                color: colors.wash
                radius: 10
                Icon {
                    anchors.centerIn: parent
                    objectName: "taskOutcomeIcon"
                    name: !taskBar.finished ? (taskBar.gearTask ? "file" : "shop")
                        : taskBar.outcome === "saved" ? "check" : taskBar.outcome === "stopped" ? "stop" : "warning"
                    color: !taskBar.finished ? colors.accent : taskBar.outcome === "saved" ? colors.success
                        : taskBar.outcome === "stopped" ? colors.muted
                        : taskBar.outcome === "pending" ? colors.logWarning : colors.danger
                }
            }
            ColumnLayout {
                spacing: 3
                UiText {
                    objectName: "taskStatus"
                    theme: colors
                    text: taskBar.snapshot.status
                    font.weight: Font.DemiBold
                }
                UiText {
                    theme: colors
                    text: taskBar.gearTask
                        ? (taskBar.finished ? (taskBar.snapshot.outcome === "saved"
                                               ? taskBar.snapshot.detail : "在装备页查看结果")
                           : taskBar.stopping ? taskBar.snapshot.detail
                           : taskBar.snapshot.step ? "第 " + taskBar.snapshot.step + " / "
                                                   + taskBar.snapshot.steps + " 阶段" : "准备中")
                        : taskBar.snapshot.refreshes + " / " + taskBar.snapshot.target + " 次"
                          + (taskBar.finished && window.toolbox.resultPending ? " · 历史暂未保存" : "")
                    font.family: "Segoe UI"
                    font.pixelSize: 13
                    color: colors.muted
                }
            }
            ProgressBar {
                id: progress
                objectName: "taskProgress"
                Layout.fillWidth: true
                Layout.leftMargin: 5
                Layout.rightMargin: 6
                from: 0
                to: Math.max(1, taskBar.gearTask ? taskBar.snapshot.steps : taskBar.snapshot.target)
                value: taskBar.gearTask
                    ? (taskBar.finished && taskBar.snapshot.outcome === "saved"
                       ? taskBar.snapshot.steps : Math.max(0, taskBar.snapshot.step - 1))
                    : taskBar.snapshot.refreshes
                Accessible.name: taskBar.gearTask ? "装备获取进度" : "已确认刷取次数"
                background: Rectangle {
                    implicitHeight: 8
                    radius: height / 2
                    color: colors.raised
                }
                contentItem: Item {
                    implicitHeight: 8
                    Rectangle {
                        width: progress.visualPosition * parent.width
                        height: parent.height
                        radius: height / 2
                        color: colors.accent
                        Behavior on width {
                            enabled: colors.animations && window.toolbox.phase === "running"
                            NumberAnimation { duration: colors.expressive ? 280 : colors.refined ? 175 : 210; easing.type: Easing.OutCubic }
                        }
                    }
                }
            }
            ActionButton {
                id: taskAction
                objectName: "taskAction"
                theme: colors
                readonly property bool settling: taskBar.snapshot.skipping === true
                enabled: !settling
                appearance: taskBar.finished ? "primary" : settling ? "link" : "danger"
                text: taskBar.finished ? (taskBar.gearTask ? "查看装备页" : "查看结算")
                    : settling ? "结算中"
                    : taskBar.stopping ? "正在停止"
                    : taskBar.gearTask ? (window.gearScorer?.busy ? "停止评分" : "停止获取") : "停止刷取"
                glyph: taskBar.finished || settling ? "" : "stop"
                endGlyph: taskBar.finished ? "arrow" : ""
                onClicked: {
                    if (taskBar.finished)
                        window.viewTaskResult()
                    else if (!taskBar.stopping)
                        window.toolbox.stop()
                }
            }
            ToolButton {
                id: dismissTaskBarButton
                objectName: "dismissTaskBarButton"
                visible: taskBar.finished
                implicitWidth: 29
                implicitHeight: 34
                focusPolicy: Qt.StrongFocus
                hoverEnabled: true
                Accessible.name: "关闭任务进度条"
                AppHint {
                    theme: colors
                    active: parent.hovered || parent.visualFocus
                    hoverDelay: 600
                    text: "关闭进度条"
                }
                background: Item {}
                contentItem: Item {
                    Icon {
                        anchors.centerIn: parent
                        width: 16
                        height: 16
                        name: "close"
                        color: dismissTaskBarButton.hovered || dismissTaskBarButton.visualFocus ? colors.accent : colors.muted
                    }
                }
                Keys.onReturnPressed: click()
                Keys.onEnterPressed: click()
                onClicked: {
                    window.dismissFinishedTask()
                    Qt.callLater(window.focusPage)
                }
            }
        }
    }

    Component {
        id: homePage
        HomePage {
            theme: colors
            latest: window.toolbox.latestRecord
            arrivalProgress: Math.min(pageLoader.entry, Math.max(0, (window.opening-.23)/.68))
            onOpenTool: destination => {
                if (!window.allowManualNavigation(destination))
                    return
                if (destination === "history")
                    window.showHistory("real")
                else
                    window.showPage(destination, true, true)
            }
        }
    }
    Component {
        id: shopPage
        ShopPage {
            theme: colors
            arrivalProgress: pageLoader.entry
            toolbox: window.toolbox
            target: window.plannedRefreshes
            customText: window.customRefreshText
            simulationText: window.simulationRefreshText
            fastMode: window.fastMode
            onSelectTarget: target => {
                window.customRefreshText = ""
                window.plannedRefreshes = target
            }
            onEditCustom: value => {
                window.customRefreshText = value
                window.plannedRefreshes = window.toolbox.parseRefreshCount(value)
            }
            onChangeFastMode: enabled => { window.fastMode = enabled }
            onEditSimulation: value => { window.simulationRefreshText = value }
            onStartRequested: count => {
                if (window.toolbox.start(count))
                    taskAction.forceActiveFocus(Qt.TabFocusReason)
            }
            onStartBookmarksRequested: {
                if (window.toolbox.startBookmarks(window.plannedRefreshes, window.fastMode)) {
                    onboarding.complete("shop")
                    taskAction.forceActiveFocus(Qt.TabFocusReason)
                }
            }
            onHistoryRequested: window.showHistory(window.toolbox.run.mode)
            onSettingsRequested: window.showPage("settings", true)
        }
    }
    Component {
        id: gearPage
        GearPage {
            entering: pageReveal.running
            theme: gearColors
            equipment: window.equipment
            toolbox: window.toolbox
            scorer: window.gearScorer
            onSettingsRequested: fribbels => {
                window.showPage("settings", true)
                if (fribbels)
                    Qt.callLater(() => {
                        if (window.page === "settings" && !onboarding.configuring)
                            settingsSidebar.jumpTo(1)
                    })
            }
            onScoreResultRequested: position => window.scrollTo(position)
            onRevealOptions: item => {
                if (!item.visible || window.page !== "gear") return
                const bottom = item.mapToItem(scroller.contentItem, 0, item.height).y + 18
                const target = Math.min(scroller.contentHeight, bottom) - scroller.height
                if (target <= scroller.contentY) return
                scroller.cancelFlick()
                settingsScroll.stop()
                if (!colors.animations) window.scrollTo(target)
                else {
                    settingsScroll.duration = 210
                    settingsScroll.to = target
                    settingsScroll.start()
                }
            }
            onHistoryRequested: window.showHistorySection("scores")
        }
    }
    Component {
        id: consolePage
        ConsolePage {
            theme: colors
            logs: window.toolbox.console
            viewportHeight: scroller.height - pageLoader.y - window.gutter
        }
    }
    Component {
        id: settingsPage
        SettingsPage {
            theme: colors
            toolbox: window.toolbox
            entering: pageReveal.running
            guide: onboarding
            coach: setupCoach
            onRevealAt: position => settingsSidebar.jumpTo(0, pageLoader.y + position - 12)
            viewportHeight: scroller.height
            onLogsRequested: window.showPage("console", false)
        }
    }
    Component {
        id: historyPage
        HistoryPage {
            theme: historyColors
            toolbox: window.toolbox
            viewportHeight: scroller.height - pageLoader.y - window.gutter
            scoresAvailable: !!window.gearScorer
            showGuideExample: onboarding.cue?.chapter === "history" && window.toolbox.historyInfo.count === 0
            onScoresRequested: keyboardFocus => window.showHistorySection("scores", keyboardFocus)
            onOpenRecord: (record, index) => {
                window.showRecord(record, index)
                onboarding.complete("history")
            }
        }
    }
    Component {
        id: scoreHistoryPage
        GearScoreHistoryPage {
            showGuideExample: onboarding.cue?.chapter === "scoreHistory"
            theme: historyColors
            history: window.gearScorer?.history || null
            toolbox: window.toolbox
            viewportHeight: scroller.height - pageLoader.y - window.gutter
            onBookmarksRequested: keyboardFocus => window.showHistorySection("bookmarks", keyboardFocus)
            onImportRequested: scoreImport.start()
        }
    }
    Component {
        id: resultPage
        ColumnLayout {
            spacing: 20

            function focusFirst() {
                resultBack.forceActiveFocus(Qt.TabFocusReason)
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ActionButton {
                    id: resultBack
                    objectName: "resultBack"
                    theme: colors
                    appearance: "link"
                    glyph: "back"
                    text: "返回"
                    Layout.alignment: Qt.AlignTop
                    Accessible.name: window.resultOriginPage === "history" ? "返回刷取历史" : "返回上一页"
                    background: Rectangle {
                        objectName: "resultBackBackground"
                        implicitWidth: 32
                        implicitHeight: 34
                        radius: 11
                        color: colors.wash
                        opacity: Math.max(resultBack.feedbackOpacity, resultBack.visualFocus ? 0.65 : 0)
                        scale: resultBack.feedbackScale
                        transform: Translate { y: resultBack.feedbackOffset }
                    }
                    onClicked: window.returnFromResult()
                }
                PageHeading {
                    theme: colors
                    title: "刷取结算"
                    summary: window.selectedRecord.time + " · " + window.selectedRecord.status
                             + (window.selectedRecord.mode === "simulation" ? " · 模拟刷取" : "")
                    Layout.fillWidth: true
                }
                ActionButton {
                    objectName: "resultViewHistory"
                    theme: colors
                    appearance: "link"
                    text: "查看历史"
                    endGlyph: "arrow"
                    visible: window.resultOriginPage !== "history"
                    Layout.alignment: Qt.AlignTop
                    onClicked: window.showHistory(window.selectedRecord.mode)
                }
            }
            UiText {
                theme: colors
                text: window.selectedRecord.reason || ""
                visible: text.length > 0
                color: colors.danger
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            SettlementSummary {
                theme: colors
                stats: window.selectedRecord
                Layout.fillWidth: true
            }
        }
    }
}
