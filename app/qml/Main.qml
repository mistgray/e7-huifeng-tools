pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: window
    required property var toolbox
    required property var equipment
    property int effectsMode: 3
    property int visualMode: 3
    property Component previewToolbar
    property string page: "home"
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
           | Qt.WindowMinimizeButtonHint | Qt.WindowMaximizeButtonHint | Qt.WindowCloseButtonHint
    visible: false
    color: colors.canvas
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

    OnboardingFlow {
        id: onboarding
        toolbox: window.toolbox
        page: window.page
        onNavigateRequested: destination => window.showPage(destination, false)
    }

    ParallelAnimation {
        id: startupReveal
        onFinished: window.showCompletion()
        NumberAnimation {
            target: window.startupSurface; property: "opacity"; to: 1
            duration: colors.expressive ? 310 : colors.refined ? 210 : 250; easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: window.startupSurface; property: "scale"; to: 1
            duration: colors.expressive ? 475 : colors.refined ? 270 : 365; easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: window.startupSurface; property: "y"; to: 0
            duration: colors.expressive ? 440 : colors.refined ? 270 : 365; easing.type: Easing.OutCubic
        }
    }
    Component.onCompleted: if (toolbox.startupAnimationEnabled) replayStartup()

    function replayStartup() {
        if (!toolbox.startupAnimationEnabled)
            return
        startupReveal.stop()
        startupSurface.opacity = colors.expressive ? 0.88 : colors.refined ? 0.94 : 0.85
        startupSurface.scale = colors.expressive ? 0.958 : colors.refined ? 0.984 : 0.976
        startupSurface.y = colors.expressive ? 25 : colors.refined ? 9 : 13
        startupPending = true
        update()
    }

    function revealStartup() {
        if (!startupPending)
            return
        startupPending = false
        if (toolbox.startupAnimationEnabled) {
            startupReveal.start()
        } else {
            startupSurface.opacity = 1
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

    function closeCompletion() {
        completionPending = false
        completionFallback.stop()
        taskCompleted.close()
    }

    function afterPresentationFrame() {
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

    function showPage(destination, focusContent) {
        if (destination === "gear" && toolbox.run.mode === "equipment")
            dismissFinishedTask()
        if (window.page !== destination) {
            onboarding.changingPage(window.page, destination)
            if (destination === "history")
                toolbox.prepareHistory()
            window.page = destination
            scroller.contentY = 0
        }
        if (focusContent)
            Qt.callLater(window.focusPage)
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

    function showHistory(mode) {
        if (mode === "simulation")
            toolbox.setHistoryIncludeSimulations(true)
        showPage("history", true)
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

    function toggleMaximized() {
        if (window.visibility === Window.Maximized)
            window.showNormal()
        else
            window.showMaximized()
    }

    function finishPendingClose() {
        if (closeAfterTask && !toolbox.busy && !toolbox.deviceInfo.checking && !toolbox.fribbelsEnvironment.checking
                && !toolbox.fribbelsInstallers.state.active)
            Qt.callLater(window.close)
    }

    onClosing: event => {
        if (toolbox.busy || toolbox.deviceInfo.checking || toolbox.fribbelsEnvironment.checking
                || toolbox.fribbelsInstallers.state.active) {
            event.accepted = false
            closeAfterTask = true
            if (toolbox.busy)
                toolbox.stop()
            if (toolbox.fribbelsEnvironment.checking)
                toolbox.cancelFribbelsEnvironmentCheck()
            if (toolbox.fribbelsInstallers.state.active)
                toolbox.fribbelsInstallers.cancel()
        }
    }
    Connections {
        target: window.toolbox.fribbelsInstallers
        function onChanged() { window.finishPendingClose() }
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
            if (window.closeAfterTask)
                return
            taskCompleted.gearTask = mode === "equipment"
            taskCompleted.title = title
            taskCompleted.detail = detail
            window.completionPending = true
            window.taskPresentationRequested()
            completionFallback.restart()
            window.update()
        }
    }

    ConfirmationDialog {
        id: taskCompleted
        objectName: "taskCompletionDialog"
        theme: colors
        toolbox: window.toolbox
        preferredWidth: 390
        property bool gearTask: false
        property string detail: ""
        onOpened: dismissCompletion.forceActiveFocus(Qt.TabFocusReason)
        onAccepted: window.viewTaskResult()

        body: RowLayout {
            spacing: 12
            Rectangle {
                implicitWidth: 38
                implicitHeight: 38
                radius: 10
                color: taskCompleted.dialogTheme.wash
                Icon {
                    anchors.centerIn: parent
                    name: "check"
                    color: taskCompleted.dialogTheme.success
                }
            }
            UiText {
                theme: taskCompleted.dialogTheme
                text: taskCompleted.detail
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
                theme: taskCompleted.dialogTheme
                text: taskCompleted.gearTask ? "查看装备" : "查看结算"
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
                        onDoubleClicked: window.toggleMaximized()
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
                    ToolTip.visible: hovered
                    ToolTip.delay: 650
                    ToolTip.text: "切换主题"
                    onClicked: window.toolbox.setTheme(colors.dark ? "light" : "dark")
                }
                WindowButtons {
                    owner: window
                    theme: colors
                    onMaximizeRequested: window.toggleMaximized()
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
                    anchors.fill: parent
                    anchors.leftMargin: window.gutter - 7
                    anchors.rightMargin: window.gutter
                    spacing: 7
                    Repeater {
                        model: [
                            { page: "home", label: "首页", glyph: "home" },
                            { page: "shop", label: "秘密商店", glyph: "shop" },
                            { page: "gear", label: "装备评分", glyph: "diamond" },
                            { page: "history", label: "刷取历史", glyph: "history" },
                            { page: "console", label: "控制台", glyph: "console" },
                            { page: "settings", label: "设置", glyph: "settings" }
                        ]
                        delegate: ActionButton {
                            required property var modelData
                            objectName: "nav_" + modelData.page
                            theme: colors
                            appearance: "nav"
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

    ResizeHandles {
        objectName: "windowResizeHandles"
        owner: window
        parent: window.header.parent
        anchors.fill: parent
    }

    Flickable {
        id: scroller
        objectName: "contentScroller"
        anchors.fill: parent
        anchors.bottomMargin: guideOverlay.dockHeight
        anchors.rightMargin: guideOverlay.settingsRightInset
        anchors.topMargin: guideOverlay.settingsTopInset
        clip: true
        contentWidth: width
        contentHeight: pageLoader.y + pageLoader.height + window.gutter
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Loader {
            id: pageLoader
            objectName: "pageLoader"
            property bool loadedFirstPage: false
            readonly property Theme pageTheme: window.page === "gear" ? gearColors
                : window.page === "history" ? historyColors : colors
            x: window.gutter
            y: 25
            width: Math.max(0, scroller.width - 2 * window.gutter)
            height: item ? item.implicitHeight : 0
            transformOrigin: Item.TopLeft
            transform: Translate { id: pageShift }
            ParallelAnimation {
                id: pageReveal
                onFinished: window.arrivingFromCard = false
                NumberAnimation {
                    target: pageLoader; property: "opacity"; to: 1
                    duration: pageLoader.pageTheme.expressive ? 260 : pageLoader.pageTheme.refined ? 150 : 200
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: pageShift; property: "y"; to: 0
                    duration: pageLoader.pageTheme.expressive ? 320 : pageLoader.pageTheme.refined ? 160 : 235
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: pageShift; property: "x"; to: 0
                    duration: pageLoader.pageTheme.expressive ? 310 : 0; easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: pageLoader; property: "scale"; to: 1
                    duration: pageLoader.pageTheme.expressive ? 330 : 0; easing.type: Easing.OutCubic
                }
            }
            onLoaded: {
                pageReveal.stop()
                const animate = loadedFirstPage && pageTheme.animations
                const fromCard = window.arrivingFromCard && pageTheme.expressive
                opacity = !animate ? 1 : pageTheme.expressive ? 0.69 : pageTheme.refined ? 0.88 : 0.71
                pageShift.y = !animate ? 0 : fromCard ? 20 : pageTheme.expressive ? 14 : pageTheme.refined ? 6 : 10
                pageShift.x = animate && fromCard ? 10 : 0
                scale = animate && fromCard ? 0.984 : 1
                if (animate)
                    pageReveal.start()
                else
                    window.arrivingFromCard = false
                loadedFirstPage = true
            }
            sourceComponent: {
                switch (window.page) {
                case "shop": return shopPage
                case "gear": return gearPage
                case "history": return historyPage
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
                           && !pageReveal.running && !taskCompleted.visible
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
                    name: taskBar.finished && (!taskBar.gearTask || taskBar.snapshot.outcome === "saved")
                        ? "check" : taskBar.gearTask ? "file" : "shop"
                    color: name === "check" ? colors.success : colors.accent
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
                appearance: taskBar.finished ? "primary" : "danger"
                text: taskBar.finished ? (taskBar.gearTask ? "查看装备页" : "查看结算")
                    : taskBar.stopping ? "正在停止" : taskBar.gearTask ? "停止获取" : "停止刷取"
                glyph: taskBar.finished ? "" : "stop"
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
                ToolTip.visible: hovered
                ToolTip.delay: 600
                ToolTip.text: "关闭进度条"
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
            onOpenTool: destination => {
                if (!window.allowManualNavigation(destination))
                    return
                window.arrivingFromCard = colors.expressive && (destination === "shop" || destination === "gear")
                if (destination === "history")
                    window.showHistory("real")
                else
                    window.showPage(destination, true)
            }
        }
    }
    Component {
        id: shopPage
        ShopPage {
            theme: colors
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
            theme: gearColors
            equipment: window.equipment
            toolbox: window.toolbox
            onSettingsRequested: window.showPage("settings", true)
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
            guide: onboarding
        }
    }
    Component {
        id: historyPage
        HistoryPage {
            theme: historyColors
            toolbox: window.toolbox
            viewportHeight: scroller.height - pageLoader.y - window.gutter
            showGuideExample: onboarding.cue?.chapter === "history" && window.toolbox.historyInfo.count === 0
            onOpenRecord: (record, index) => {
                window.showRecord(record, index)
                onboarding.complete("history")
            }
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
