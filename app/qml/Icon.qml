import QtQuick
import QtQuick.Shapes

Item {
    id: icon
    property string name
    property color color
    implicitWidth: 18
    implicitHeight: 18
    Accessible.ignored: true

    readonly property var paths: ({
        home: "M3 11 L12 4 L21 11 M5.5 10 V20 H10 V14 H14 V20 H18.5 V10",
        shop: "M4 10 L6 5 H18 L20 10 M4 10 V12 C4 15 8 15 8 12 C8 15 12 15 12 12 C12 15 16 15 16 12 C16 15 20 15 20 12 V10 H4 M6 14 V20 H18 V14 M10 20 V16 H14 V20",
        diamond: "M3 9 L7 5 H17 L21 9 L12 20 Z M3 9 H21 M9 9 L12 20 L15 9 M9 9 L12 5 L15 9",
        history: "M4 11 A8 8 0 1 1 5.7 17 M4 6 V11 H9 M12 8 V12 L15 14",
        monitor: "M4 5 H20 V16 H4 Z M12 16 V20 M8 20 H16",
        bookmark: "M6 4 H18 V20 L12 16 L6 20 Z",
        sparkle: "M11 3 L12.9 8.9 L19 11 L12.9 13.1 L11 19 L9.1 13.1 L3 11 L9.1 8.9 Z M19 2 V8 M16 5 H22",
        arrow: "M5 12 H19 M13 6 L19 12 L13 18",
        play: "M7 4 L20 12 L7 20 Z",
        stop: "M6 6 H18 V18 H6 Z",
        file: "M6 3 H14 L19 8 V21 H6 Z M14 3 V8 H19 M9 12 H16 M9 16 H16",
        check: "M5 12 L10 17 L19 7",
        minus: "M5 12 H19",
        maximize: "M5 5 H19 V19 H5 Z",
        restore: "M4 9 H15 V20 H4 Z M8 9 V4 H20 V15 H15",
        close: "M6 6 L18 18 M18 6 L6 18",
        chevronDown: "M6 9 L12 15 L18 9"
    })

    Shape {
        width: 24
        height: 24
        anchors.centerIn: parent
        preferredRendererType: Shape.CurveRenderer
        transform: Scale {
            origin.x: 12
            origin.y: 12
            xScale: Math.min(icon.width, icon.height) / 24
            yScale: xScale
        }
        ShapePath {
            fillColor: "transparent"
            strokeColor: icon.color
            strokeWidth: 1.65
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: icon.paths[icon.name] || "" }
        }
    }
}
