import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

Rectangle {
    id: chart
    required property Theme theme
    required property var points
    property int plotHeight: 174
    property bool showSingle: true
    property bool showRecent: true
    property bool showSeriesControls: true
    property int selected: -1
    readonly property color singleColor: theme.dark ? "#ffc67d" : "#98601e"
    readonly property color recentColor: theme.dark ? "#c4b4ff" : "#6146ac"
    readonly property bool hasRating: points.some(point => point.single.rated || point.recent.rated)
    readonly property bool hasSuperMarkers: theme.mixedVisuals && points.length <= 30 && points.some(point =>
        (showSingle && point.single.rated && theme.luckAccent(point.single.tier) === 2)
        || (showRecent && point.recent.rated && theme.luckAccent(point.recent.tier) === 2))
    property real markerBreath: 0
    implicitHeight: content.implicitHeight + 28
    radius: 15
    color: theme.surface
    border.color: theme.line

    onPointsChanged: selected = -1

    function describe(rating) {
        return rating.rated ? rating.tier + " " + rating.percentile : "样本过少"
    }

    SequentialAnimation {
        running: chart.hasSuperMarkers && chart.theme.animations && chart.visible
            && !!chart.Window.window && chart.Window.window.visible && chart.Window.window.visibility !== Window.Minimized
        loops: Animation.Infinite
        onStopped: chart.markerBreath = 0
        NumberAnimation { target: chart; property: "markerBreath"; from: 0; to: 1; duration: 1800; easing.type: Easing.InOutSine }
        NumberAnimation { target: chart; property: "markerBreath"; to: 0; duration: 2100; easing.type: Easing.InOutSine }
    }

    component TrendDot: Item {
        id: dot
        required property var rating
        required property color seriesColor
        required property bool highlighted
        readonly property bool superTier: chart.theme.mixedVisuals && rating.rated && chart.theme.luckAccent(rating.tier) === 2
        readonly property color tone: superTier ? rating.color : seriesColor
        readonly property real breath: superTier ? chart.markerBreath : 0

        AccentGlow {
            objectName: "superLuckMarkerGlow"
            visible: dot.superTier
            anchors.centerIn: parent
            width: 18
            height: width
            theme: chart.theme
            tone: dot.tone
            strength: chart.theme.dark ? 1.80 : 1.60
            cornerRadius: width / 2
            lightX: .5
            lightY: .5
            radiusScale: .41
            opacity: .68 + .22 * dot.breath
        }
        Rectangle {
            anchors.centerIn: parent
            width: dot.superTier ? (dot.highlighted ? 8 : 6) : (dot.highlighted ? 7 : 4)
            height: width
            radius: width / 2
            color: dot.tone
            Behavior on width {
                enabled: chart.theme.refined && chart.theme.animations
                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
            }
        }
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: 14
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            UiText {
                theme: chart.theme
                text: "运势走势"
                font.pixelSize: 20
                font.weight: Font.DemiBold
                Layout.fillWidth: true
                Accessible.role: Accessible.Heading
            }
            HistoryToggle {
                objectName: "historySingleSeries"
                theme: chart.theme
                text: "单局运势"
                lineColor: chart.singleColor
                dashed: true
                visible: chart.hasRating && chart.showSeriesControls
                checked: chart.showSingle
                onToggled: chart.showSingle = checked
            }
            HistoryToggle {
                objectName: "historyRecentSeries"
                theme: chart.theme
                text: "近期运势"
                lineColor: chart.recentColor
                visible: chart.hasRating && chart.showSeriesControls
                checked: chart.showRecent
                onToggled: chart.showRecent = checked
            }
        }

        UiText {
            theme: chart.theme
            visible: !chart.hasRating
            text: "累计达到 25 刷后显示趋势。"
            color: theme.muted
            Layout.bottomMargin: 8
        }

        Item {
            id: plot
            objectName: "luckTrendPlot"
            visible: chart.hasRating
            Layout.fillWidth: true
            Layout.preferredHeight: chart.plotHeight
            readonly property int plotLeft: 41
            readonly property int plotRight: Math.max(plotLeft + 1, width - 14)
            readonly property int plotTop: 11
            readonly property int plotBottom: height - 19
            readonly property int dateLabelY: plotBottom + (chart.theme.mixedVisuals ? 11 : 4)
            Accessible.name: "单局与近期运势百分位走势"

            function xAt(index) {
                return chart.points.length === 1 ? (plotLeft + plotRight) / 2
                    : plotLeft + (plotRight - plotLeft) * index / Math.max(1, chart.points.length - 1)
            }
            function yAt(percent) { return plotBottom - (plotBottom - plotTop) * percent / 100 }

            function seriesPath(key) {
                let path = ""
                let connected = false
                for (let i = 0; i < chart.points.length; ++i) {
                    const rating = chart.points[i][key]
                    if (rating.rated)
                        path += (connected ? "L" : "M") + xAt(i) + " " + yAt(rating.pct) + " "
                    connected = rating.rated
                }
                return path
            }

            Repeater {
                model: [{ low: 60, high: 100, color: Qt.alpha(chart.singleColor, 0.08) },
                        { low: 40, high: 60, color: chart.theme.canvas },
                        { low: 0, high: 40, color: Qt.alpha(chart.recentColor, 0.08) }]
                delegate: Rectangle {
                    required property var modelData
                    x: plot.plotLeft
                    y: plot.yAt(modelData.high)
                    width: plot.plotRight - plot.plotLeft
                    height: plot.yAt(modelData.low) - y
                    color: modelData.color
                }
            }

            Repeater {
                model: [0, 25, 50, 75, 100]
                delegate: Item {
                    id: gridMark
                    required property int modelData
                    y: plot.yAt(modelData)
                    width: plot.width
                    Rectangle {
                        x: plot.plotLeft
                        width: plot.plotRight - plot.plotLeft
                        height: gridMark.modelData === 50 ? 1.5 : 1
                        color: chart.theme.line
                    }
                    UiText {
                        theme: chart.theme
                        width: plot.plotLeft - 7
                        y: -height / 2
                        horizontalAlignment: Text.AlignRight
                        text: gridMark.modelData + "%"
                        color: theme.muted
                        font.pixelSize: 11
                    }
                }
            }

            Rectangle {
                visible: chart.selected >= 0
                x: plot.xAt(chart.selected)
                y: plot.plotTop
                width: 1
                height: plot.plotBottom - plot.plotTop
                color: chart.theme.line
            }

            Item {
                objectName: "luckTrendLines"
                anchors.fill: parent
                layer.enabled: true
                layer.samples: 4

                Repeater {
                    model: [{ key: "single", shown: chart.showSingle, tone: chart.singleColor, dashed: true },
                            { key: "recent", shown: chart.showRecent, tone: chart.recentColor, dashed: false }]
                    delegate: Shape {
                        id: curve
                        required property var modelData
                        anchors.fill: parent
                        visible: modelData.shown || opacity > 0
                        opacity: modelData.shown ? 1 : 0
                        Behavior on opacity {
                            enabled: chart.theme.refined && chart.theme.animations
                            NumberAnimation { duration: chart.theme.expressive ? 250 : 135; easing.type: Easing.OutCubic }
                        }
                        preferredRendererType: Shape.GeometryRenderer
                        ShapePath {
                            fillColor: "transparent"
                            strokeColor: curve.modelData.tone
                            strokeWidth: 2
                            strokeStyle: curve.modelData.dashed ? ShapePath.DashLine : ShapePath.SolidLine
                            dashPattern: [3, 2.5]
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            PathSvg { path: plot.seriesPath(curve.modelData.key) }
                        }
                    }
                }
            }

            Repeater {
                model: chart.points.length <= 30 ? chart.points : []
                delegate: Item {
                    id: marker
                    required property int index
                    required property var modelData
                    x: plot.xAt(index)
                    TrendDot {
                        rating: marker.modelData.single
                        seriesColor: chart.singleColor
                        highlighted: chart.selected === marker.index
                        visible: chart.showSingle && marker.modelData.single.rated
                        y: plot.yAt(rating.pct)
                    }
                    TrendDot {
                        rating: marker.modelData.recent
                        seriesColor: chart.recentColor
                        highlighted: chart.selected === marker.index
                        visible: chart.showRecent && marker.modelData.recent.rated
                        y: plot.yAt(rating.pct)
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                onPositionChanged: mouse => {
                    const fraction = (mouse.x - plot.plotLeft) / (plot.plotRight - plot.plotLeft)
                    chart.selected = Math.max(0, Math.min(chart.points.length - 1,
                                              Math.round(fraction * (chart.points.length - 1))))
                }
                onExited: chart.selected = -1
            }
            UiText {
                theme: chart.theme
                x: plot.plotLeft
                y: plot.dateLabelY
                text: chart.points.length ? chart.points[0].time : ""
                color: theme.muted
                font.pixelSize: 10
            }
            UiText {
                theme: chart.theme
                x: plot.plotRight - width
                y: plot.dateLabelY
                visible: chart.points.length > 1
                text: chart.points.length ? chart.points[chart.points.length - 1].time : ""
                color: theme.muted
                font.pixelSize: 10
            }
        }

        UiText {
            theme: chart.theme
            visible: chart.hasRating
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.pixelSize: 12
            color: theme.muted
            text: {
                const point = chart.points[chart.selected]
                if (!point)
                    return "最近 " + chart.points.length + " 局 · 悬停可查看各局。"
                const context = [point.time, point.mode === "simulation" ? "模拟" : "",
                                 point.status === "已完成" ? "" : point.status, point.refreshes + " 刷"]
                if (chart.showSingle)
                    context.push("单局 " + chart.describe(point.single))
                if (chart.showRecent)
                    context.push("近 " + point.recentRefreshes + " 刷 " + chart.describe(point.recent))
                return context.filter(value => value).join(" · ")
            }
        }
    }
}
