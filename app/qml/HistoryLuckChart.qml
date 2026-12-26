import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes

Rectangle {
    id: chart
    required property Theme theme
    required property var points
    property int recentWindow: 500
    property int plotHeight: 174
    property bool showSingle: true
    property bool showRecent: true
    property bool showSeriesControls: true
    property int selected: -1
    readonly property var selectedPoint: points[selected] || null
    readonly property var cumulativeRefreshes: {
        let total = 0
        // Each point marks the end of a run. The first one anchors the visible range.
        return points.map((point, index) => {
            if (index > 0)
                total += point.refreshes
            return total
        })
    }
    readonly property real totalRefreshes: cumulativeRefreshes[cumulativeRefreshes.length - 1] || 0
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

    function escapeText(text) {
        return String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    }

    function describe(rating) {
        if (!rating.rated)
            return "样本过少"
        const tone = Qt.tint(theme.ink, Qt.alpha(rating.color, theme.dark ? .60 : .62))
        return `<font color="${tone}"><b>${escapeText(rating.tier)} ${escapeText(rating.percentile)}</b></font>`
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
            RowLayout {
                visible: chart.hasRating && chart.showSeriesControls
                spacing: 4
                HistoryToggle {
                    objectName: "historySingleSeries"
                    theme: chart.theme
                    text: "单局运势"
                    lineColor: chart.singleColor
                    dashed: true
                    checked: chart.showSingle
                    onToggled: chart.showSingle = checked
                }
                HistoryToggle {
                    objectName: "historyRecentSeries"
                    theme: chart.theme
                    text: "阶段运势"
                    lineColor: chart.recentColor
                    checked: chart.showRecent
                    onToggled: chart.showRecent = checked
                }
                ActionButton {
                    objectName: "historyStageLuckHelp"
                    readonly property string explanation: "阶段运势的每个点以对应的一局为截止，往回取近 " + chart.recentWindow
                        + " 刷重新评分。\n它代表当时那段刷取的运气。"
                    theme: chart.theme
                    appearance: "link"
                    glyph: "info"
                    implicitWidth: 30
                    implicitHeight: 30
                    Accessible.name: "阶段运势说明"
                    Accessible.description: explanation
                    AppHint {
                        theme: chart.theme
                        active: parent.hovered || parent.visualFocus
                        hoverDelay: 250
                        id: explanationHint
                        text: parent.explanation
                    }
                    onClicked: explanationHint.explain()
                }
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
            property real reveal: 1
            Component.onCompleted: if (chart.theme.animations && chart.hasRating) trace.start()
            NumberAnimation {
                id: trace; target: plot; property: "reveal"; from: 0; to: 1
                duration: 840; easing.type: Easing.OutCubic
            }
            objectName: "luckTrendPlot"
            visible: chart.hasRating
            Layout.fillWidth: true
            Layout.preferredHeight: chart.plotHeight
            readonly property int plotLeft: 41
            readonly property int plotRight: Math.max(plotLeft + 1, width - plotLeft)
            readonly property int plotTop: 11
            readonly property int plotBottom: height - 19
            readonly property int dateLabelY: plotBottom + (chart.theme.mixedVisuals ? 11 : 7)
            readonly property real recentSpacing: chart.totalRefreshes > 0
                ? (plotRight - plotLeft) * chart.recentWindow / chart.totalRefreshes : 0
            // Keep marks distinguishable when several window intervals fit in one pixel.
            readonly property int tickStride: recentSpacing > 0 ? Math.max(1, Math.ceil(5 / recentSpacing)) : 1
            readonly property int labelStride: recentSpacing > 0 ? Math.max(1, Math.ceil(
                (axisFont.advanceWidth(scaleLabel(chart.totalRefreshes)) + 10) / (recentSpacing * tickStride))) : 1
            Accessible.name: "单局与阶段运势百分位走势"

            function xAtRefreshes(refreshes) {
                return chart.totalRefreshes > 0
                    ? plotLeft + (plotRight - plotLeft) * refreshes / chart.totalRefreshes : (plotLeft + plotRight) / 2
            }
            function xAt(index) { return xAtRefreshes(chart.cumulativeRefreshes[index]) }
            function yAt(percent) { return plotBottom - (plotBottom - plotTop) * percent / 100 }
            function scaleLabel(refreshes) { return "前 " + refreshes.toLocaleString(Qt.locale("zh_CN"), "f", 0) + " 刷" }

            FontMetrics {
                id: axisFont
                font.family: "Microsoft YaHei UI"
                font.pixelSize: 10
            }

            function nearestIndex(x) {
                let closest = -1
                let distance = Infinity
                for (let i = 0; i < chart.points.length; ++i) {
                    const gap = Math.abs(xAt(i) - x)
                    if (gap < distance) {
                        distance = gap
                        closest = i
                    }
                }
                return chart.points.length === 1 && distance > 14 ? -1 : closest
            }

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
                    UiText {
                        objectName: "luckRightTick"
                        theme: chart.theme
                        x: plot.plotRight + 7
                        y: -height / 2
                        text: gridMark.modelData + "%"
                        color: theme.muted
                        font.pixelSize: 11
                    }
                }
            }

            Rectangle {
                visible: !!chart.selectedPoint
                x: visible ? plot.xAt(chart.selected) : 0
                y: plot.plotTop
                width: 1
                height: plot.plotBottom - plot.plotTop
                color: chart.theme.line
            }

            Item {
                objectName: "luckTrendLines"
                height: plot.height; width: plot.width * plot.reveal
                clip: plot.reveal < 1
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
                    visible: x <= plot.width * plot.reveal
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
                x: plot.plotLeft - 5
                y: plot.plotTop - 5
                width: plot.plotRight - plot.plotLeft + 10
                height: plot.plotBottom - plot.plotTop + 10
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                onEntered: chart.selected = plot.nearestIndex(x + mouseX)
                onPositionChanged: mouse => chart.selected = plot.nearestIndex(x + mouse.x)
                onExited: chart.selected = -1
            }
            Rectangle {
                objectName: "luckTrendHoverCard"
                visible: !!chart.selectedPoint && (chart.showSingle || chart.showRecent)
                readonly property real pointX: visible ? plot.xAt(chart.selected) : 0
                width: Math.min(plot.plotRight - plot.plotLeft, hoverText.implicitWidth + 20)
                height: hoverText.implicitHeight + 14
                x: pointX + width + 10 <= plot.plotRight ? pointX + 10 : Math.max(plot.plotLeft, pointX - width - 10)
                y: plot.plotTop + 6
                color: chart.theme.surface
                border.color: chart.theme.titlebarLine
                radius: 8
                z: 1
                UiText {
                    id: hoverText
                    objectName: "luckTrendHoverText"
                    theme: chart.theme
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    anchors.topMargin: 7
                    anchors.bottomMargin: 7
                    font.pixelSize: 12
                    textFormat: Text.StyledText
                    wrapMode: Text.Wrap
                    text: {
                        const point = chart.selectedPoint
                        if (!point)
                            return ""
                        const lines = [chart.escapeText(point.time)]
                        if (chart.showSingle)
                            lines.push("单局运势 " + chart.describe(point.single))
                        if (chart.showRecent)
                            lines.push("阶段运势 " + chart.describe(point.recent))
                        return lines.join("<br>")
                    }
                }
            }
            UiText {
                id: firstDate
                objectName: "luckTrendFirstDate"
                theme: chart.theme
                x: plot.plotLeft
                y: plot.dateLabelY
                visible: chart.points.length > 1
                text: chart.points.length ? chart.points[0].time : ""
                color: theme.muted
                font: axisFont.font
            }
            UiText {
                id: lastDate
                objectName: "luckTrendLastDate"
                theme: chart.theme
                x: chart.points.length === 1 ? (plot.plotLeft + plot.plotRight - width) / 2 : plot.plotRight - width
                y: plot.dateLabelY
                visible: chart.points.length > 0
                text: chart.points.length ? chart.points[chart.points.length - 1].time : ""
                color: theme.muted
                font: axisFont.font
            }
            Repeater {
                model: plot.recentSpacing > 0 ? Math.floor(chart.totalRefreshes / (chart.recentWindow * plot.tickStride)) : 0
                delegate: Item {
                    id: tick
                    objectName: "luckRecentScaleTick"
                    required property int index
                    readonly property real refreshesBack: (index + 1) * chart.recentWindow * plot.tickStride
                    x: plot.xAtRefreshes(chart.totalRefreshes - refreshesBack)
                    y: plot.plotBottom
                    Rectangle {
                        x: -0.5
                        width: 1
                        height: 5
                        color: chart.theme.muted
                    }
                    UiText {
                        theme: chart.theme
                        x: -width / 2
                        y: plot.dateLabelY - tick.y
                        visible: (tick.index + 1) % plot.labelStride === 0
                            && tick.x + x >= (firstDate.visible ? firstDate.x + firstDate.width + 8 : plot.plotLeft)
                            && tick.x - x <= lastDate.x - 8
                        text: plot.scaleLabel(tick.refreshesBack)
                        color: theme.muted
                        font: axisFont.font
                    }
                }
            }
        }

        UiText {
            objectName: "luckTrendSummary"
            theme: chart.theme
            visible: chart.hasRating
            Layout.fillWidth: true
            Layout.minimumHeight: chart.width < 540 ? 34 : 16
            wrapMode: Text.Wrap
            font.pixelSize: 12
            color: theme.muted
            textFormat: Text.StyledText
            text: {
                const point = chart.selectedPoint
                if (!point)
                    return "最近 " + chart.points.length + " 局 · 悬停可查看各局。"
                const context = [chart.escapeText(point.time), point.mode === "simulation" ? "模拟" : "",
                                 point.status === "已完成" ? "" : chart.escapeText(point.status), point.refreshes + " 刷"]
                if (chart.showSingle)
                    context.push("单局 " + chart.describe(point.single))
                if (chart.showRecent)
                    context.push("阶段 " + chart.describe(point.recent) + "（取样 " + point.recentRefreshes + " 刷）")
                return context.filter(value => value).join(" · ")
            }
        }
    }
}
