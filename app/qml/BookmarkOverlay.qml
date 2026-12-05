pragma ComponentBehavior: Bound

import QtQuick

Window {
    id: overlay
    required property var toolbox
    property bool gearMode: false
    property int effectsMode: 3
    property int visualMode: 3
    property alias entrancePending: view.entrancePending
    readonly property alias running: view.running
    readonly property alias panelBaseWidth: view.panelBaseWidth
    readonly property alias panelBaseHeight: view.panelBaseHeight
    readonly property alias preferredWidth: view.preferredWidth
    readonly property alias preferredHeight: view.preferredHeight

    objectName: "bookmarkOverlay"
    title: gearMode ? "装备获取小窗" : "刷取小窗"
    width: preferredWidth
    height: gearMode ? preferredHeight : 48
    visible: false
    color: "transparent"
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
           | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus

    BookmarkOverlayView {
        id: view
        anchors.fill: parent
        toolbox: overlay.toolbox
        gearMode: overlay.gearMode
        effectsMode: overlay.effectsMode
        visualMode: overlay.visualMode
    }
}
