import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Button {
    id: control
    required property Theme theme
    property string appearance: "secondary"
    property string glyph
    property string endGlyph
    property bool selected: false

    readonly property bool primary: appearance === "primary"
    readonly property bool navigation: appearance === "nav"
    readonly property bool segment: appearance === "segment"
    readonly property bool link: appearance === "link"
    readonly property bool danger: appearance === "danger"
    readonly property color foreground: primary ? theme.accentInk
            : danger ? theme.danger
            : link || selected ? theme.accent
            : theme.ink

    implicitHeight: appearance === "row" ? 68 : segment ? 34 : 42
    leftPadding: link ? 6 : segment ? 11 : 13
    rightPadding: leftPadding
    topPadding: 5
    bottomPadding: 5
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    Accessible.checkable: navigation || segment
    Accessible.checked: selected
    Keys.onReturnPressed: event => {
        event.accepted = true
        if (control.enabled)
            control.click()
    }
    Keys.onEnterPressed: event => {
        event.accepted = true
        if (control.enabled)
            control.click()
    }

    contentItem: RowLayout {
        spacing: 7
        opacity: control.enabled ? 1 : 0.68
        Icon {
            name: control.glyph
            color: control.foreground
            visible: name.length > 0
            Layout.alignment: Qt.AlignVCenter
        }
        UiText {
            theme: control.theme
            text: control.text
            color: control.foreground
            font.pixelSize: control.segment ? 12 : 14
            font.weight: control.primary || control.selected ? Font.DemiBold : Font.Medium
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            Layout.fillWidth: true
        }
        Icon {
            name: control.endGlyph
            color: control.foreground
            visible: name.length > 0
            Layout.alignment: Qt.AlignVCenter
        }
    }

    background: Rectangle {
        implicitWidth: 32
        implicitHeight: 34
        radius: control.navigation ? 0 : 8
        color: {
            if (control.primary)
                return control.down ? control.theme.accentPressed
                    : control.hovered ? control.theme.accentHover
                    : control.theme.accent
            if (control.danger)
                return control.theme.dangerWash
            if (control.selected)
                return control.navigation ? "transparent" : control.theme.wash
            if (control.down)
                return control.theme.wash
            if (control.hovered)
                return control.theme.raised
            return control.appearance === "row" ? control.theme.surface : "transparent"
        }
        border.width: control.visualFocus ? 2
                    : control.appearance === "secondary" || control.appearance === "row" ? 1 : 0
        border.color: control.visualFocus ? control.theme.accent : control.theme.line
        Rectangle {
            height: 2
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            color: control.theme.accent
            visible: control.navigation && control.selected
        }
        transform: Translate {
            y: control.primary && control.hovered && !control.down && control.theme.animations ? -1 : 0
            Behavior on y {
                enabled: control.theme.animations
                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
            }
        }
    }
}
