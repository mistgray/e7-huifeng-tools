import QtQuick
import QtQuick.Shapes

Item {
    id: radar
    required property Theme theme
    required property var axes
    property var referenceAxes: []
    property color seriesColor: theme.accent
    property color referenceColor: theme.muted
    property bool showKnownPoints: false
    property real maximum: Math.max(1, ...axes.map(field => field.value), ...referenceAxes.map(field => field.value))
    implicitWidth: 278
    implicitHeight: 193

    property bool animateEntry: false
    property real expansion: 1
    function reveal() {
        if (animateEntry && theme.animations && visible && complete)
            grow.restart()
    }
    Component.onCompleted: reveal()
    onVisibleChanged: if (visible) Qt.callLater(reveal)
    onCompleteChanged: if (complete) Qt.callLater(reveal)
    NumberAnimation {
        id: grow; target: radar; property: "expansion"; from: 0; to: 1
        duration: 660; easing.type: Easing.OutCubic
    }
    readonly property bool complete: axes.length === 6 && axes.every(field => field.known)
    readonly property bool referenceComplete: referenceAxes.length === 6 && referenceAxes.every(field => field.known)
    readonly property real radius: Math.max(1, Math.min((height - 65) / 2, (width - 112) / 2))
    readonly property real centerX: width / 2
    readonly property real centerY: height / 2
    Accessible.name: "装备六维分数"
    Accessible.description: describeAxes(axes)
        + (referenceAxes.length ? "。基准六维为 " + describeAxes(referenceAxes) : "")

    function describeAxes(fields) {
        return fields.map(field => field.label + (field.known ? field.text : "待核对")).join("，")
    }

    function vertex(index, scale) {
        const angle = (index - 1) * Math.PI / 3 - Math.PI / 3
        return Qt.point(centerX + Math.cos(angle) * radius * scale,
                        centerY + Math.sin(angle) * radius * scale)
    }
    function polygon(valueAt) {
        let path = ""
        for (let i = 0; i < 6; i++) {
            const point = vertex(i, valueAt(i))
            path += (i === 0 ? "M" : "L") + point.x + " " + point.y + " "
        }
        return path + "Z"
    }
    function spokes() {
        let path = ""
        for (let i = 0; i < 6; i++) {
            const limit = vertex(i, 1)
            path += "M" + centerX + " " + centerY + " L" + limit.x + " " + limit.y + " "
        }
        return path
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: radar.theme.line
            strokeWidth: 1
            fillColor: "transparent"
            PathSvg {
                path: radar.polygon(() => 1) + " " + radar.polygon(() => 2 / 3)
                    + " " + radar.polygon(() => 1 / 3) + " " + radar.spokes()
            }
        }
        ShapePath {
            strokeColor: radar.seriesColor
            strokeWidth: 2
            fillColor: Qt.alpha(radar.seriesColor, radar.theme.dark ? 0.31 : 0.16)
            PathSvg { path: radar.complete ? radar.polygon(index => radar.expansion * radar.axes[index].value / radar.maximum) : "" }
        }
        ShapePath {
            strokeColor: radar.referenceColor
            strokeWidth: 1.75
            strokeStyle: ShapePath.DashLine
            dashPattern: [3, 2]
            fillColor: "transparent"
            PathSvg {
                path: radar.referenceComplete
                    ? radar.polygon(index => radar.referenceAxes[index].value / radar.maximum) : ""
            }
        }
    }

    component KnownPoint: Rectangle {
        required property int index
        required property var modelData
        readonly property point position: radar.vertex(index, modelData.value / radar.maximum)
        visible: modelData.known
        width: 5
        height: width
        radius: width / 2
        x: position.x - width / 2
        y: position.y - height / 2
    }
    Repeater {
        model: radar.showKnownPoints && !radar.complete ? radar.axes : []
        delegate: KnownPoint { color: radar.seriesColor }
    }
    Repeater {
        model: radar.showKnownPoints && !radar.referenceComplete ? radar.referenceAxes : []
        delegate: KnownPoint { color: radar.referenceColor }
    }
    Repeater {
        model: radar.axes
        delegate: UiText {
            id: label
            required property int index
            required property var modelData
            readonly property point anchorPoint: radar.vertex(index, 1.12)
            x: index === 2 ? anchorPoint.x + 5 : index === 5 ? anchorPoint.x - width - 5 : anchorPoint.x - width / 2
            y: index < 2 ? anchorPoint.y - height : index === 3 || index === 4 ? anchorPoint.y : anchorPoint.y - height / 2
            text: modelData.label + " " + (modelData.known ? modelData.text : "—")
            theme: radar.theme
            color: modelData.known ? theme.ink : theme.muted
            font.pixelSize: 12
            font.weight: Font.Medium
        }
    }
}
