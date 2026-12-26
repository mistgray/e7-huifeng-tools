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
        overview: "M4 4 H10 V10 H4 Z M14 4 H20 V10 H14 Z M4 14 H10 V20 H4 Z M14 14 H20 V20 H14 Z",
        home: "M3 11 L12 4 L21 11 M5.5 10 V20 H10 V14 H14 V20 H18.5 V10",
        shop: "M4 10 L6 5 H18 L20 10 M4 10 V12 C4 15 8 15 8 12 C8 15 12 15 12 12 C12 15 16 15 16 12 C16 15 20 15 20 12 V10 H4 M6 14 V20 H18 V14 M10 20 V16 H14 V20",
        diamond: "M3 9 L7 5 H17 L21 9 L12 20 Z M3 9 H21 M9 9 L12 20 L15 9 M9 9 L12 5 L15 9",
        history: "M4 11 A8 8 0 1 1 5.7 17 M4 6 V11 H9 M12 8 V12 L15 14",
        info: "M21 12 A9 9 0 1 1 3 12 A9 9 0 1 1 21 12 M12 11 V16 M12 7.8 V8",
        warning: "M12 3 L22 20 H2 Z M12 9 V13 M12 16 V16.2",
        help: "M21 12 A9 9 0 1 1 3 12 A9 9 0 1 1 21 12 M9.5 9 A2.5 2.5 0 1 1 13.2 11.2 Q12 12 12 13 M12 16 V16.15",
        monitor: "M4 5 H20 V16 H4 Z M12 16 V20 M8 20 H16",
        settings: "M4 6 H8 M12 6 H20 M8 4 H12 V8 H8 Z M4 12 H13 M17 12 H20 M13 10 H17 V14 H13 Z M4 18 H7 M11 18 H20 M7 16 H11 V20 H7 Z",
        sun: "M16 12 A4 4 0 1 1 8 12 A4 4 0 1 1 16 12 M12 2 V5 M12 19 V22 M2 12 H5 M19 12 H22 M4.9 4.9 L7 7 M17 17 L19.1 19.1 M4.9 19.1 L7 17 M17 7 L19.1 4.9",
        moon: "M20.5 15.1 A8.4 8.4 0 0 1 8.9 3.5 A8.6 8.6 0 1 0 20.5 15.1 Z",
        bookmark: "M6 4 H18 V20 L12 16 L6 20 Z",
        sparkle: "M11 3 L12.9 8.9 L19 11 L12.9 13.1 L11 19 L9.1 13.1 L3 11 L9.1 8.9 Z M19 2 V8 M16 5 H22",
        arrow: "M5 12 H19 M13 6 L19 12 L13 18",
        back: "M19 12 H5 M11 6 L5 12 L11 18",
        play: "M7 4 L20 12 L7 20 Z",
        stop: "M6 6 H18 V18 H6 Z",
        file: "M6 3 H14 L19 8 V21 H6 Z M14 3 V8 H19 M9 12 H16 M9 16 H16",
        copy: "M9 8 H20 V21 H9 Z M5 16 H4 V3 H15 V4",
        console: "M4 5 H20 V19 H4 Z M7 9 L10 12 L7 15 M12 15 H17",
        folder: "M3 7 V19 H21 V8 H12 L10 5 H3 Z",
        check: "M5 12 L10 17 L19 7",
        more: "M5 12 H6 M11.5 12 H12.5 M18 12 H19",
        pin: "M9 4 H15 L14 10 L17 13 V15 H7 V13 L10 10 Z M12 15 V21",
        minus: "M5 12 H19",
        maximize: "M5 5 H19 V19 H5 Z",
        restore: "M4 9 H15 V20 H4 Z M8 9 V4 H20 V15 H15",
        close: "M6 6 L18 18 M18 6 L6 18",
        chevronUp: "M6 15 L12 9 L18 15",
        chevronDown: "M6 9 L12 15 L18 9"
    })

    Shape {
        width: 24
        height: 24
        anchors.centerIn: parent
        preferredRendererType: Shape.GeometryRenderer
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
