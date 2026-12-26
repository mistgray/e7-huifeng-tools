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
    property bool underline: true
    property bool outlined: appearance === "secondary" || appearance === "row"

    readonly property bool primary: appearance === "primary"
    readonly property bool navigation: appearance === "nav"
    readonly property bool segment: appearance === "segment"
    readonly property bool link: appearance === "link"
    readonly property bool danger: appearance === "danger"
    readonly property bool hovering: enabled && hovered
    readonly property bool pressing: enabled && down
    readonly property color foreground: primary ? theme.accentInk
            : danger ? theme.danger
            : link || selected ? theme.accent
            : theme.ink
    readonly property color restingFill: primary ? theme.accent
        : danger ? theme.dangerWash
        : selected && !navigation ? theme.wash
        : appearance === "row" ? theme.surface : "transparent"
    readonly property color interactiveFill: primary ? (pressing ? theme.accentPressed : theme.accentHover)
        : danger ? Qt.tint(theme.dangerWash, Qt.alpha(theme.danger, pressing ? 0.20 : 0.09))
        : pressing && selected ? Qt.tint(theme.wash, Qt.alpha(theme.accent, 0.14))
        : pressing || selected ? theme.wash : theme.raised
    property real feedbackOpacity: hovering || pressing ? 1 : 0
    property real feedbackScale: theme.animations && pressing ? (theme.refined ? 0.982 : 0.975) : 1
    property real feedbackOffset: !theme.animations ? 0 : pressing ? 1
        : hovering && (primary || (theme.expressive && appearance === "row")) ? -1 : 0

    Behavior on feedbackOpacity {
        enabled: control.theme.animations
        NumberAnimation { duration: control.theme.refined && !control.pressing ? 110 : 75; easing.type: Easing.OutCubic }
    }
    Behavior on feedbackScale {
        enabled: control.theme.animations
        NumberAnimation { duration: control.pressing ? 72 : control.theme.expressive ? 145 : 105; easing.type: Easing.OutCubic }
    }
    Behavior on feedbackOffset {
        enabled: control.theme.animations
        NumberAnimation { duration: 85; easing.type: Easing.OutCubic }
    }

    implicitHeight: appearance === "row" ? 68 : segment ? 34 : 42
    leftPadding: link ? 6 : segment ? 11 : 13
    rightPadding: leftPadding
    topPadding: 5
    bottomPadding: 5
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    HoverHandler { cursorShape: control.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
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
        scale: control.feedbackScale
        transform: Translate { y: control.feedbackOffset }
        Icon {
            name: control.glyph
            color: control.foreground
            visible: name.length > 0
            Layout.alignment: control.text.length ? Qt.AlignVCenter : Qt.AlignCenter
        }
        UiText {
            theme: control.theme
            text: control.text
            visible: text.length > 0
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
            transform: Translate {
                x: control.theme.expressive && control.theme.animations && control.hovering && !control.pressing ? 2 : 0
                Behavior on x { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
            }
        }
    }

    background: Rectangle {
        implicitWidth: 32
        implicitHeight: 34
        radius: control.navigation ? 8 : control.appearance === "row" ? 13 : 11
        scale: control.feedbackScale
        transform: Translate { y: control.feedbackOffset }
        color: control.restingFill
        border.width: control.visualFocus ? 2
                    : control.outlined ? 1 : 0
        border.color: control.visualFocus ? control.theme.accent
            : control.hovering ? Qt.tint(control.theme.line, Qt.alpha(control.theme.accent, 0.36)) : control.theme.line
        Rectangle {
            objectName: "buttonHighlight"
            anchors.fill: parent
            anchors.margins: parent.border.width
            radius: parent.radius - parent.border.width
            color: control.interactiveFill
            opacity: control.feedbackOpacity
        }
        Rectangle {
            visible: control.theme.expressive && (control.primary || control.appearance === "row")
            anchors.fill: parent
            anchors.margins: 1
            radius: parent.radius - 1
            color: "transparent"
            border.color: Qt.alpha(control.primary ? control.theme.accentInk : control.theme.accent, 0.28)
            opacity: control.pressing ? 0 : control.feedbackOpacity
        }
    }
    Rectangle {
        height: 2
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: control.theme.refined && !control.selected ? parent.width * 0.4 : parent.width
        opacity: control.selected ? 1 : 0
        color: control.theme.accent
        visible: control.navigation && control.underline
        Behavior on width {
            enabled: control.theme.refined && control.theme.animations
            NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
        }
        Behavior on opacity {
            enabled: control.theme.refined && control.theme.animations
            NumberAnimation { duration: 115 }
        }
    }
}
