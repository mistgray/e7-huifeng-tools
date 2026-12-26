import QtQuick
import QtQuick.Layouts

Rectangle {
    id: badge
    required property Theme theme
    required property var rating
    property bool prominent: false
    property bool compact: false
    property bool sweepEnabled: true
    property int labelSize: compact ? 11 : 12
    readonly property bool rated: !!rating && rating.rated === true
    readonly property string tier: rated ? rating.tier : ""
    readonly property color tierColor: rated ? rating.color : theme.muted
    readonly property bool layered: theme.layeredGlow || theme.mixedVisuals
    readonly property real tintStrength: !theme.glow ? .15 : theme.dark ? .20 : theme.mixedVisuals ? .09 : .13
    implicitWidth: badgeContent.implicitWidth + (compact ? 14 : 18)
    implicitHeight: Math.max(compact ? 20 : 27, labelSize + (compact ? 9 : 15))
    radius: height / 2
    color: rated ? Qt.tint(theme.glow ? theme.surface : theme.wash,
        Qt.alpha(tierColor, tintStrength)) : theme.raised
    border.width: rated && theme.glow ? 1 : 0
    border.color: tierEffect.edgeColor(layered ? .58 : .33)

    function replayGlint() {
        tierEffect.replaySweep()
    }

    AccentGlow {
        anchors.fill: parent
        anchors.margins: badge.border.width
        theme: badge.theme
        tone: badge.tierColor
        strength: badge.rated && badge.prominent && badge.layered
            ? (!badge.theme.dark && badge.theme.mixedVisuals ? .54 : .75) : 0
        cornerRadius: badge.radius - badge.border.width
        layered: badge.layered
    }

    LuckTierEffect {
        id: tierEffect
        objectName: "luckTierEffect"
        anchors.fill: parent
        anchors.margins: badge.border.width
        theme: badge.theme
        tier: badge.tier
        tone: badge.tierColor
        sweepEnabled: badge.sweepEnabled
        cornerRadius: badge.radius - badge.border.width
    }

    RowLayout {
        id: badgeContent
        anchors.centerIn: parent
        width: Math.min(implicitWidth, Math.max(0, badge.width - (badge.compact ? 14 : 18)))
        spacing: 5
        LuckTierDot {
            visible: badge.rated
            effect: tierEffect
            diameter: badge.labelSize > 12 ? 7 : 6
        }
        UiText {
            theme: badge.theme
            text: badge.rated ? badge.tier + " · " + badge.rating.percentile : "样本过少"
            font.pixelSize: badge.labelSize
            font.weight: badge.rated ? Font.DemiBold : Font.Normal
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            elide: Text.ElideRight
            color: badge.rated && theme.glow ? Qt.tint(theme.ink, Qt.alpha(badge.tierColor, .38))
                : badge.rated ? theme.ink : theme.muted
        }
    }
}
