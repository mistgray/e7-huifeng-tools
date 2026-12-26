import QtQuick
import QtQuick.Controls

Menu {
    id: menu
    required property Theme theme
    property var record
    property bool belowAnchor: false
    property bool expanded: false
    property bool closing: false
    property Item nextAnchor: null
    property var nextRecord
    width: 135
    padding: 4
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
    enter: theme.animations ? menuEnter : null
    exit: theme.animations ? menuExit : null
    onAboutToShow: expanded = true
    onAboutToHide: {
        expanded = false
        closing = true
    }
    onClosed: {
        closing = false
        if (nextAnchor) {
            const anchor = nextAnchor
            const entry = nextRecord
            nextAnchor = null
            Qt.callLater(() => {
                if (anchor && anchor.visible)
                    toggle(anchor, entry)
            })
        }
    }

    function toggle(anchor, entry) {
        if (expanded && parent === anchor) {
            close()
            return
        }
        if (expanded || closing) {
            nextAnchor = anchor
            nextRecord = entry
            if (expanded)
                close()
            return
        }
        record = entry
        if (belowAnchor)
            popup(anchor, anchor.width - width, anchor.height + 4)
        else
            popup(anchor, -width - 6, 0)
    }

    property Transition menuEnter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 135; easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: 150; easing.type: Easing.OutCubic }
    }
    property Transition menuExit: Transition {
        NumberAnimation { property: "opacity"; to: 0; duration: 95; easing.type: Easing.InQuad }
    }

    background: Rectangle {
        color: menu.theme.surface
        border.color: menu.theme.line
        radius: 9
    }
}
