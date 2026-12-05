import QtQuick

Item {
    id: dot
    required property LuckTierEffect effect
    property int diameter: 6
    implicitWidth: diameter
    implicitHeight: diameter
    Accessible.ignored: true

    AccentGlow {
        objectName: "luckTierDotGlow"
        anchors.centerIn: parent
        width: dot.diameter * 2.5
        height: width
        theme: dot.effect.theme
        tone: dot.effect.tone
        strength: (theme.dark ? 1.08 : 1.38) * dot.effect.intensity
        cornerRadius: width / 2
        lightX: .5
        lightY: .5
        radiusScale: .41
        opacity: .86 * dot.effect.markerGlow
        visible: dot.effect.superTier
    }

    Rectangle {
        anchors.centerIn: parent
        width: dot.diameter
        height: width
        radius: width / 2
        scale: 1 + .20 * dot.effect.markerGlow
        color: Qt.tint(dot.effect.tone, Qt.alpha("#fff6f3", (dot.effect.theme.dark ? .38 : .20)
            * dot.effect.markerGlow))
    }
}
