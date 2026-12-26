import QtQuick
import QtQuick.Layouts

RowLayout {
    id: selection
    required property Theme theme
    property bool busy: false
    property bool active: false
    property var keys: []
    signal deleteRequested(var keys)
    visible: active
    spacing: 4

    function start(key) {
        keys = [key]
        active = true
    }

    function toggle(key) {
        if (key)
            keys = keys.includes(key) ? keys.filter(value => value !== key) : [...keys, key]
    }

    function clear() {
        active = false
        keys = []
    }

    UiText {
        theme: selection.theme
        text: "已选 " + selection.keys.length
        color: theme.muted
        font.pixelSize: 12
        Layout.fillWidth: true
    }
    ActionButton {
        theme: selection.theme
        appearance: "link"
        text: "取消"
        implicitHeight: 29
        onClicked: selection.clear()
    }
    ActionButton {
        objectName: "deleteSelectedHistoryRecords"
        theme: selection.theme
        appearance: "danger"
        text: "删除"
        implicitHeight: 29
        enabled: selection.keys.length > 0 && !selection.busy
        onClicked: selection.deleteRequested(selection.keys)
    }
}
