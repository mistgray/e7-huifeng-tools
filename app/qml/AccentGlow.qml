pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes

Loader {
    id: glow
    required property Theme theme
    required property color tone
    property real strength: 1
    property real cornerRadius: 14
    property real lightX: .90
    property real lightY: .15
    property real radiusScale: 1
    property bool layered: theme.layeredGlow
    property bool contours: false

    active: visible && theme.glow && strength > 0 && width > 0 && height > 0
    Accessible.ignored: true

    sourceComponent: Shape {
        id: field
        readonly property real power: (glow.layered ? (glow.theme.dark ? .36 : .23)
            : (glow.theme.dark ? .20 : .13)) * glow.strength
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: field.width * glow.lightX
                centerY: field.height * glow.lightY
                focalX: centerX
                focalY: centerY
                centerRadius: glow.radiusScale * Math.max(field.width * (glow.layered ? .87 : .66), field.height * 1.2)
                GradientStop { position: 0; color: Qt.alpha(glow.tone, Math.min(.65, field.power)) }
                GradientStop { position: .44; color: Qt.alpha(glow.tone, field.power * .38) }
                GradientStop { position: 1; color: Qt.alpha(glow.tone, 0) }
            }
            PathRectangle { width: field.width; height: field.height; radius: glow.cornerRadius }
        }

        ShapePath {
            strokeColor: glow.contours && glow.layered ? Qt.alpha(glow.tone, field.power * .82) : "transparent"
            strokeWidth: 1
            capStyle: ShapePath.RoundCap
            fillColor: "transparent"
            startX: field.width * .11
            startY: field.height * .86
            PathCubic {
                control1X: field.width * .36; control1Y: field.height * .94
                control2X: field.width * .74; control2Y: field.height * .12
                x: field.width * .95; y: field.height * .23
            }
        }
        ShapePath {
            strokeColor: glow.contours && glow.layered ? Qt.alpha(glow.tone, field.power * .46) : "transparent"
            strokeWidth: 1
            capStyle: ShapePath.RoundCap
            fillColor: "transparent"
            startX: field.width * .25
            startY: field.height * .92
            PathCubic {
                control1X: field.width * .48; control1Y: field.height * .95
                control2X: field.width * .77; control2Y: field.height * .33
                x: field.width * .95; y: field.height * .38
            }
        }
    }
}
