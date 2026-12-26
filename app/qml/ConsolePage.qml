import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: page
    required property Theme theme
    required property var logs
    required property real viewportHeight
    property int displayedStart: 0
    property int displayedEnd: -1
    property bool displayedDark: false
    property real frameAccent: 0

    implicitHeight: Math.max(viewportHeight, content.implicitHeight)

    function focusFirst() {
        folderButton.forceActiveFocus(Qt.TabFocusReason)
    }

    function stopPointerScroll() {
        if (logScroll.moving)
            logScroll.cancelFlick()
    }

    function scheduleRender() {
        if (page.visible && !renderTimer.running)
            renderTimer.start()
    }

    function scrollToBottom() {
        logScroll.contentY = Math.max(0, logScroll.contentHeight - logScroll.height)
    }

    function renderLog() {
        const initial = displayedEnd < 0
        const recolor = displayedDark !== theme.dark
        if (!initial && !recolor && displayedEnd === logs.count)
            return

        const previousY = logScroll.contentY
        const selectionStart = logText.selectionStart
        const selectionEnd = logText.selectionEnd
        const selected = selectionEnd > selectionStart
        const followBottom = initial || (!selected && logScroll.atYEnd)
        const keepSelection = recolor && selected && displayedStart === logs.dropped
        const removed = logs.syncDocument(logText.textDocument, displayedStart,
            recolor ? -1 : displayedEnd, {
                prefix: theme.muted,
                normal: theme.ink,
                bookmark: theme.logBookmark,
                medal: theme.logMedal,
                warning: theme.logWarning,
                error: theme.danger,
                success: theme.success
            })
        displayedStart = logs.dropped
        displayedEnd = logs.count
        displayedDark = theme.dark

        if (keepSelection)
            logText.select(selectionStart, selectionEnd)
        if (followBottom) {
            scrollToBottom()
            bottomRestore.restart()
        } else if (removed || recolor || logScroll.contentY !== previousY) {
            logScroll.contentY = Math.max(0, previousY - removed)
        }
    }

    Component.onCompleted: {
        renderLog()
        if (theme.refined && theme.animations) {
            frameAccent = 1
            frameArrival.start()
        }
    }
    onVisibleChanged: scheduleRender()
    SequentialAnimation {
        id: frameArrival
        PauseAnimation { duration: page.theme.expressive ? 90 : 40 }
        NumberAnimation {
            target: page; property: "frameAccent"; to: 0
            duration: page.theme.expressive ? 430 : 250; easing.type: Easing.OutCubic
        }
    }
    Connections {
        target: page.logs
        function onLogsChanged() { page.scheduleRender() }
    }
    Connections {
        target: page.theme
        function onDarkChanged() { page.scheduleRender() }
    }
    Timer {
        id: renderTimer
        interval: 100
        onTriggered: page.renderLog()
    }
    Timer {
        id: bottomRestore
        interval: 16
        onTriggered: {
            if (!logScroll.moving && logText.selectionStart === logText.selectionEnd)
                page.scrollToBottom()
        }
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            PageHeading {
                theme: page.theme
                title: "运行日志"
                summary: page.logs.dropped > 0 ? "另有 " + page.logs.dropped + " 条见日志文件" : ""
                Layout.alignment: Qt.AlignTop
            }
            Item { Layout.fillWidth: true }
            ColumnLayout {
                Layout.alignment: Qt.AlignTop
                spacing: 4

                ActionButton {
                    id: folderButton
                    objectName: "openConsoleLogFolder"
                    theme: page.theme
                    glyph: "folder"
                    text: "打开日志文件夹"
                    Layout.alignment: Qt.AlignRight
                    onClicked: page.logs.openFolder()
                }
                UiText {
                    theme: page.theme
                    text: page.logs.filename
                    color: theme.muted
                    font.pixelSize: 12
                    Layout.alignment: Qt.AlignRight
                }
            }
        }

        UiText {
            theme: page.theme
            text: page.logs.error
            visible: text.length > 0
            color: theme.danger
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            Accessible.role: Accessible.AlertMessage
        }

        Rectangle {
            objectName: "consoleLogFrame"
            Layout.fillWidth: true
            Layout.fillHeight: true
            implicitHeight: 158
            radius: 15
            color: page.theme.surface
            border.color: Qt.tint(page.theme.line, Qt.alpha(page.theme.accent,
                page.theme.animations ? (page.theme.expressive ? .68 : .38) * page.frameAccent : 0))

            Flickable {
                id: logScroll
                objectName: "consoleLogScroll"
                anchors.fill: parent
                anchors.margins: 14
                clip: true
                flickableDirection: Flickable.VerticalFlick
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                TextArea.flickable: TextArea {
                    id: logText
                    objectName: "consoleLogText"
                    readOnly: true
                    textFormat: TextEdit.RichText
                    wrapMode: TextEdit.Wrap
                    selectByMouse: true
                    selectByKeyboard: true
                    color: page.theme.ink
                    selectionColor: page.theme.accent
                    selectedTextColor: page.theme.accentInk
                    placeholderTextColor: page.theme.muted
                    placeholderText: "正在等待日志。"
                    padding: 2
                    leftPadding: 0
                    rightPadding: 16
                    background: null
                    font.family: "Consolas"
                    font.pixelSize: 13
                    Accessible.name: "任务日志内容"
                }
            }
        }
    }
}
