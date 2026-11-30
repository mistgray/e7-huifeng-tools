pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: window
    required property var toolbox
    required property var equipment
    property string page: "home"
    property int plannedRefreshes: 100
    property string customRefreshText: ""
    property var selectedRecord: null
    property bool fastMode: window.toolbox.fastPreference
    property bool closeAfterTask: false
    readonly property int gutter: width >= 850 ? 28 : 18
    signal completionPresentationRequested()

    objectName: "toolboxWindow"
    title: "e7灰风工具箱"
    width: 1060
    height: 660
    minimumWidth: 640
    minimumHeight: 460
    flags: Qt.Window | Qt.FramelessWindowHint | Qt.WindowSystemMenuHint
           | Qt.WindowMinimizeButtonHint | Qt.WindowMaximizeButtonHint | Qt.WindowCloseButtonHint
    visible: true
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
    }

    NumberAnimation {
        id: startupReveal
        target: window
        property: "opacity"
        from: 0
        to: 1
        duration: 210
        easing.type: Easing.OutCubic
    }
    Component.onCompleted: {
        if (window.toolbox.startupAnimationEnabled)
            startupReveal.start()
    }

    function focusPage() {
        if (pageLoader.item) {
            if (pageLoader.item.focusFirst)
                pageLoader.item.focusFirst()
            else
                pageLoader.item.forceActiveFocus(Qt.TabFocusReason)
        }
    }

    function showPage(destination, focusContent) {
        if (window.page !== destination) {
            window.page = destination
            scroller.contentY = 0
        }
        if (focusContent)
            Qt.callLater(window.focusPage)
    }

    function showRecord(record) {
        window.selectedRecord = record
        window.showPage("result", true)
    }

    function toggleMaximized() {
        if (window.visibility === Window.Maximized)
            window.showNormal()
        else
            window.showMaximized()
    }

    function finishPendingClose() {
        if (closeAfterTask && !toolbox.busy && !toolbox.deviceInfo.checking)
            Qt.callLater(window.close)
    }

    onClosing: event => {
        if (toolbox.busy || toolbox.deviceInfo.checking) {
            event.accepted = false
            closeAfterTask = true
            if (toolbox.busy)
                toolbox.stop()
        }
    }
    Connections {
        target: window.toolbox
        function onRunChanged() { window.finishPendingClose() }
        function onDevicesChanged() { window.finishPendingClose() }
        function onCompletionReady(mode, title, detail) {
            if (window.closeAfterTask)
                return
            taskCompleted.gearTask = mode === "equipment"
            taskCompleted.title = title
            taskCompleted.detail = detail
            window.completionPresentationRequested()
            taskCompleted.open()
        }
    }

    ConfirmationDialog {
        id: taskCompleted
        objectName: "taskCompletionDialog"
        theme: colors
        toolbox: window.toolbox
        preferredWidth: 390
        animateEntrance: true
        property bool gearTask: false
        property string detail: ""
        onOpened: dismissCompletion.forceActiveFocus(Qt.TabFocusReason)
        onAccepted: {
            if (gearTask)
                window.showPage("gear", true)
            else
                window.showRecord(window.toolbox.latestResult)
        }

        body: RowLayout {
            spacing: 12
            Rectangle {
                implicitWidth: 38
                implicitHeight: 38
                radius: 10
                color: colors.wash
                Icon {
                    anchors.centerIn: parent
                    name: "check"
                    color: colors.success
                }
            }
            UiText {
                theme: colors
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
                theme: colors
                text: "关闭"
                Layout.bottomMargin: 12
                onClicked: taskCompleted.reject()
            }
            ActionButton {
                theme: colors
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
        objectName: "appTitlebar"
        implicitHeight: chromeContent.implicitHeight + 1
        color: colors.titlebar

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
                Icon { name: "monitor"; color: colors.muted; visible: window.width >= 740 }
                UiText {
                    theme: colors
                    text: window.toolbox.deviceInfo.selected < 0
                        ? "MuMu · 待检测" : "MuMu · 实例 " + window.toolbox.deviceInfo.selected
                    color: colors.muted
                    font.pixelSize: 13
                }
                Rectangle {
                    implicitWidth: demoLabel.implicitWidth + 15
                    implicitHeight: 25
                    radius: 5
                    color: colors.raised
                    visible: window.width >= 785
                    UiText {
                        id: demoLabel
                        anchors.centerIn: parent
                        theme: colors
                        text: window.toolbox.run.mode === "equipment" ? "装备获取"
                            : window.toolbox.run.mode === "real" ? "真实刷取" : "刷取演示"
                        color: colors.muted
                        font.pixelSize: 12
                    }
                }
                Rectangle {
                    implicitWidth: themeButtons.implicitWidth + 6
                    implicitHeight: themeButtons.implicitHeight + 6
                    radius: 9
                    color: colors.canvas
                    border.color: colors.line
                    RowLayout {
                        id: themeButtons
                        anchors.centerIn: parent
                        spacing: 2
                        ActionButton {
                            objectName: "darkThemeButton"
                            theme: colors
                            appearance: "segment"
                            text: "深色"
                            selected: colors.dark
                            onClicked: window.toolbox.setTheme("dark")
                        }
                        ActionButton {
                            objectName: "lightThemeButton"
                            theme: colors
                            appearance: "segment"
                            text: "浅色"
                            selected: !colors.dark
                            onClicked: window.toolbox.setTheme("light")
                        }
                    }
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
                            { page: "history", label: "刷取历史", glyph: "history" }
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
                            onClicked: window.showPage(modelData.page, false)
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
        clip: true
        contentWidth: width
        contentHeight: pageLoader.y + pageLoader.height + window.gutter
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Loader {
            id: pageLoader
            x: window.gutter
            y: 25
            width: Math.max(0, scroller.width - 2 * window.gutter)
            height: item ? item.implicitHeight : 0
            sourceComponent: {
                switch (window.page) {
                case "shop": return shopPage
                case "gear": return gearPage
                case "history": return historyPage
                case "result": return resultPage
                default: return homePage
                }
            }
        }
    }

    footer: Rectangle {
        id: taskBar
        objectName: "globalTaskBar"
        visible: window.toolbox.phase !== "idle"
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
                Accessible.name: "已确认刷取次数"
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
                            NumberAnimation { duration: 210; easing.type: Easing.OutCubic }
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
                    if (taskBar.finished) {
                        if (taskBar.gearTask)
                            window.showPage("gear", true)
                        else
                            window.showRecord(window.toolbox.latestResult)
                    }
                    else if (!taskBar.stopping)
                        window.toolbox.stop()
                }
            }
        }
    }

    Component {
        id: homePage
        HomePage {
            theme: colors
            latest: window.toolbox.latestRecord
            onOpenTool: destination => window.showPage(destination, true)
        }
    }
    Component {
        id: shopPage
        ShopPage {
            theme: colors
            toolbox: window.toolbox
            target: window.plannedRefreshes
            customText: window.customRefreshText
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
            onStartRequested: {
                if (window.toolbox.start(window.plannedRefreshes))
                    taskAction.forceActiveFocus(Qt.TabFocusReason)
            }
            onStartBookmarksRequested: {
                if (window.toolbox.startBookmarks(window.plannedRefreshes, window.fastMode))
                    taskAction.forceActiveFocus(Qt.TabFocusReason)
            }
            onHistoryRequested: window.showPage("history", true)
        }
    }
    Component {
        id: gearPage
        GearPage {
            theme: colors
            equipment: window.equipment
            toolbox: window.toolbox
        }
    }
    Component {
        id: historyPage
        HistoryPage {
            theme: colors
            toolbox: window.toolbox
            onOpenRecord: record => window.showRecord(record)
        }
    }
    Component {
        id: resultPage
        ColumnLayout {
            id: settlement
            spacing: 20

            function focusFirst() {
                backToHistory.forceActiveFocus(Qt.TabFocusReason)
            }

            NumberAnimation {
                id: reveal
                target: settlement
                property: "opacity"
                from: 0.84
                to: 1
                duration: 150
                easing.type: Easing.OutCubic
            }
            Component.onCompleted: {
                if (colors.animations)
                    reveal.start()
            }

            PageHeading {
                theme: colors
                title: "刷取结算"
                summary: window.selectedRecord.time + " · " + window.selectedRecord.status
                         + (window.selectedRecord.sample ? " · 示例任务"
                            : window.selectedRecord.mode === "real" ? " · 真实任务" : " · 模拟任务")
                Layout.fillWidth: true
            }
            UiText {
                theme: colors
                text: window.selectedRecord.reason || ""
                visible: text.length > 0
                color: colors.danger
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            Metrics {
                theme: colors
                stats: window.selectedRecord
                Layout.fillWidth: true
            }
            RowLayout {
                spacing: 10
                ActionButton {
                    id: backToHistory
                    theme: colors
                    appearance: "primary"
                    text: "查看历史"
                    endGlyph: "arrow"
                    onClicked: window.showPage("history", true)
                }
                ActionButton {
                    theme: colors
                    text: window.selectedRecord.mode === "real" ? "返回刷取" : "再模拟一次"
                    enabled: !window.toolbox.busy
                    onClicked: window.showPage("shop", true)
                }
            }
        }
    }
}
