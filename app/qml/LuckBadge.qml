import QtQuick
import QtQuick.Layouts

Rectangle {
    id: badge
    required property Theme theme
    required property var rating
    readonly property bool rated: !!rating && rating.rated === true
    readonly property color tierColor: rated ? rating.color : theme.muted
    implicitWidth: badgeContent.implicitWidth + 18
    implicitHeight: 27
    radius: height / 2
    color: rated ? Qt.tint(theme.wash, Qt.alpha(tierColor, 0.15)) : theme.raised

    RowLayout {
        id: badgeContent
        anchors.centerIn: parent
        spacing: 5
        Rectangle {
            visible: badge.rated
            implicitWidth: 6
            implicitHeight: 6
            radius: 3
            color: badge.tierColor
        }
        UiText {
            theme: badge.theme
            text: badge.rated ? badge.rating.tier + " · " + badge.rating.percentile : "样本过少"
            font.pixelSize: 12
            font.weight: badge.rated ? Font.DemiBold : Font.Normal
            color: badge.rated ? theme.ink : theme.muted
        }
    }
}
