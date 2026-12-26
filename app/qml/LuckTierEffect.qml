import QtQuick
import QtQuick.Shapes

Item {
    id: effect
    required property Theme theme
    required property string tier
    required property color tone
    required property real cornerRadius
    property real intensity: 1
    property bool sweepEnabled: true
    readonly property int accentLevel: theme.mixedVisuals ? theme.luckAccent(tier) : 0
    readonly property bool superTier: accentLevel === 2
    readonly property bool animated: accentLevel > 0 && theme.animations && visible
        && !!Window.window && Window.window.visible && Window.window.visibility !== Window.Minimized
    readonly property bool canSweep: animated && sweepEnabled
    property real sweep: 0
    property real sweepX: 0
    property real breath: 0
    property real markerGlow: 0
    Accessible.ignored: true

    function replaySweep() {
        sweepAnimation.stop()
        sweep = 0
        if (canSweep)
            sweepAnimation.start()
    }

    function edgeColor(baseOpacity) {
        const brightness = superTier ? breath * intensity : 0
        const edgeTone = theme.dark ? Qt.tint(tone, Qt.alpha("#fff1fa", .20 * brightness)) : tone
        return Qt.alpha(edgeTone, Math.min(1, baseOpacity + (theme.dark ? .08 : .15) * brightness))
    }

    onCanSweepChanged: Qt.callLater(replaySweep)
    onTierChanged: Qt.callLater(replaySweep)

    SequentialAnimation {
        id: sweepAnimation
        PauseAnimation { duration: 420 }
        PropertyAction { target: effect; property: "sweep"; value: 1 }
        NumberAnimation {
            target: effect; property: "sweepX"; from: -.5; to: 1.5
            duration: 960; easing.type: Easing.InOutSine
        }
        PropertyAction { target: effect; property: "sweep"; value: 0 }
    }
    Repeater {
        model: effect.animated && effect.superTier && effect.sweepEnabled && effect.intensity === 1 ? 2 : 0
        Icon {
            required property int index
            name: "sparkle"; width: 14 - index*2; height: width
            x: index ? 2 : effect.width - 17; y: index ? effect.height - 6 : -7
            color: effect.theme.dark ? Qt.lighter(effect.tone,1.6) : effect.tone
            opacity: Math.pow(Math.max(0, (index ? effect.breath : 1-effect.breath)*2-1),2)
            scale: opacity; rotation: 30*opacity
        }
    }

    ParallelAnimation {
        running: effect.animated && effect.superTier
        loops: Animation.Infinite
        onStopped: {
            effect.breath = 0
            effect.markerGlow = 0
        }
        SequentialAnimation {
            NumberAnimation { target: effect; property: "breath"; from: 0; to: 1; duration: 1850; easing.type: Easing.InOutSine }
            NumberAnimation { target: effect; property: "breath"; to: 0; duration: 2550; easing.type: Easing.InOutSine }
        }
        SequentialAnimation {
            PauseAnimation { duration: 1240 }
            NumberAnimation { target: effect; property: "markerGlow"; to: 1; duration: 200; easing.type: Easing.OutCubic }
            NumberAnimation { target: effect; property: "markerGlow"; to: 0; duration: 680; easing.type: Easing.InOutSine }
            PauseAnimation { duration: 2280 }
        }
    }

    AccentGlow {
        objectName: "luckTierBreath"
        anchors.fill: parent
        theme: effect.theme
        tone: Qt.tint(effect.tone, Qt.alpha("#fff6ff", effect.theme.dark ? .52 : .07))
        strength: (effect.theme.dark ? 1.10 : 1.60) * effect.intensity
        cornerRadius: effect.cornerRadius
        layered: true
        lightX: effect.theme.dark ? .69 : .55
        lightY: effect.theme.dark ? .34 : .50
        radiusScale: effect.theme.dark ? .80 : .96
        visible: effect.superTier
        opacity: effect.theme.dark ? .30 + .34 * effect.breath : .25 + .40 * effect.breath
    }

    Loader {
        objectName: "luckTierSweep"
        anchors.fill: parent
        active: effect.canSweep && effect.sweep > 0
        opacity: effect.sweep * effect.intensity

        sourceComponent: Shape {
            id: shine
            readonly property real center: width * effect.sweepX
            readonly property real band: Math.max(24, width * .56)
            readonly property color reflection: Qt.tint(effect.tone, Qt.alpha("#fffafa", effect.theme.dark ? .67 : .83))
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeWidth: -1
                fillGradient: LinearGradient {
                    x1: shine.center - shine.band / 2; y1: shine.height * .71
                    x2: shine.center + shine.band / 2; y2: shine.height * .30
                    GradientStop { position: 0; color: Qt.alpha(effect.tone, 0) }
                    GradientStop { position: .36; color: Qt.alpha(effect.tone, effect.theme.dark ? .28 : .38) }
                    GradientStop { position: .52; color: Qt.alpha(shine.reflection, effect.theme.dark ? .52 : .78) }
                    GradientStop { position: .68; color: Qt.alpha(effect.tone, .31) }
                    GradientStop { position: 1; color: Qt.alpha(effect.tone, 0) }
                }
                PathRectangle { width: shine.width; height: shine.height; radius: effect.cornerRadius }
            }
        }
    }
}
