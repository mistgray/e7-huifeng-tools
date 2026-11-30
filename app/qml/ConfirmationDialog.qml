import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Dialog {
    id: dialog
    required property Theme theme
    required property var toolbox
    required property int preferredWidth
    property bool animateEntrance: false
    property alias body: bodyLayout.data
    readonly property var owner: parent ? parent.Window.window : null
    property rect workArea

    parent: Overlay.overlay
    modal: true
    anchors.centerIn: parent
    width: Math.max(1, Math.min(parent.width - 32, preferredWidth,
                              workArea.width > 0 ? workArea.width - 32 : preferredWidth))
    height: Math.max(1, Math.min(implicitHeight, parent.height - 32,
                               workArea.height > 0 ? workArea.height - 32 : implicitHeight))
    padding: 20
    closePolicy: Popup.CloseOnEscape

    enter: animateEntrance && theme.animations ? entrance : null
    property Transition entrance: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 170; easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; from: 0.97; to: 1; duration: 190; easing.type: Easing.OutCubic }
    }

    function keepOnScreen() {
        if (!owner)
            return
        workArea = toolbox.windowWorkArea(owner)
        if (owner.visibility !== Window.Windowed || workArea.width <= 0 || workArea.height <= 0)
            return
        const insetX = (parent.width - width) / 2
        const insetY = (parent.height - height) / 2
        const left = owner.x + insetX
        const top = owner.y + insetY
        const visibleLeft = Math.max(workArea.x + 12, Math.min(left,
                                              workArea.x + workArea.width - width - 12))
        const visibleTop = Math.max(workArea.y + 12, Math.min(top,
                                              workArea.y + workArea.height - height - 12))
        owner.x += Math.round(visibleLeft - left)
        owner.y += Math.round(visibleTop - top)
    }

    onAboutToShow: keepOnScreen()

    Connections {
        target: dialog.owner
        function onScreenChanged() {
            if (dialog.visible)
                Qt.callLater(dialog.keepOnScreen)
        }
    }

    background: Rectangle {
        radius: 15
        color: dialog.theme.surface
        border.color: dialog.theme.line
    }

    header: Item {
        implicitHeight: titleLabel.implicitHeight + 24

        UiText {
            id: titleLabel
            theme: dialog.theme
            text: dialog.title
            anchors.left: parent.left
            anchors.leftMargin: 20
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 6
            font.pixelSize: 18
            font.weight: Font.DemiBold
            Accessible.role: Accessible.Heading
        }
        MouseArea {
            objectName: "confirmationDragArea"
            anchors.fill: parent
            cursorShape: Qt.SizeAllCursor
            property point pressPosition
            property bool moving: false
            onPressed: mouse => {
                pressPosition = Qt.point(mouse.x, mouse.y)
                moving = false
            }
            onPositionChanged: mouse => {
                if (!pressed || moving || !dialog.owner)
                    return
                const distance = Math.abs(mouse.x - pressPosition.x) + Math.abs(mouse.y - pressPosition.y)
                if (distance >= Qt.styleHints.startDragDistance) {
                    moving = true
                    dialog.owner.startSystemMove()
                }
            }
        }
    }

    contentItem: ScrollView {
        id: viewport
        implicitHeight: bodyLayout.implicitHeight
        contentWidth: availableWidth
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

        ColumnLayout {
            id: bodyLayout
            width: viewport.availableWidth
            spacing: 10
        }
    }
}
