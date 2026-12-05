import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Dialog {
    id: dialog
    required property Theme theme
    required property var toolbox
    required property int preferredWidth
    property alias body: bodyLayout.data
    readonly property var owner: parent ? parent.Window.window : null
    readonly property Theme dialogTheme: theme.mixedEffects ? originalTheme : theme
    property rect workArea
    property real detailReveal: 1

    parent: Overlay.overlay
    modal: true
    anchors.centerIn: parent
    width: Math.max(1, Math.min(parent.width - 32, preferredWidth,
                              workArea.width > 0 ? workArea.width - 32 : preferredWidth))
    height: Math.max(1, Math.min(implicitHeight, parent.height - 32,
                               workArea.height > 0 ? workArea.height - 32 : implicitHeight))
    padding: 20
    closePolicy: Popup.CloseOnEscape

    Theme {
        id: originalTheme
        dark: dialog.theme.dark
        animations: dialog.theme.animations
    }

    enter: dialogTheme.animations ? entrance : null
    property Transition entrance: Transition {
        NumberAnimation {
            property: "opacity"; from: dialog.dialogTheme.expressive ? 0.55 : dialog.dialogTheme.refined ? 0.7 : 0.18; to: 1
            duration: dialog.dialogTheme.expressive ? 200 : dialog.dialogTheme.refined ? 150 : 245; easing.type: Easing.OutCubic
        }
        NumberAnimation {
            property: "scale"; from: dialog.dialogTheme.expressive ? 0.95 : dialog.dialogTheme.refined ? 0.98 : 0.91; to: 1
            duration: dialog.dialogTheme.expressive ? 315 : dialog.dialogTheme.refined ? 180 : 340
            easing.type: dialog.dialogTheme.refined ? Easing.OutCubic : Easing.OutBack; easing.overshoot: 0.9
        }
    }
    exit: dialogTheme.animations && dialogTheme.refined ? departure : null
    property Transition departure: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: dialog.dialogTheme.expressive ? 145 : 105 }
    }
    SequentialAnimation {
        id: detailArrival
        PauseAnimation { duration: 45 }
        NumberAnimation { target: dialog; property: "detailReveal"; to: 1; duration: 215; easing.type: Easing.OutCubic }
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

    onAboutToShow: {
        keepOnScreen()
        detailArrival.stop()
        detailReveal = dialogTheme.animations && dialogTheme.expressive ? 0 : 1
        if (detailReveal === 0)
            detailArrival.start()
    }

    Connections {
        target: dialog.owner
        function onScreenChanged() {
            if (dialog.visible)
                Qt.callLater(dialog.keepOnScreen)
        }
    }

    background: Rectangle {
        radius: 15
        color: dialog.dialogTheme.surface
        border.color: dialog.dialogTheme.expressive ? dialog.dialogTheme.titlebarLine : dialog.dialogTheme.line
    }

    header: Item {
        implicitHeight: titleLabel.implicitHeight + 24

        UiText {
            id: titleLabel
            theme: dialog.dialogTheme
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
            opacity: 0.42 + 0.58 * dialog.detailReveal
            transform: Translate { y: 6 * (1 - dialog.detailReveal) }
        }
    }
}
