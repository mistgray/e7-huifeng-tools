import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes

Rectangle {
    id: chart
    required property Theme theme
    required property var points
    signal recordRequested(string key)
    readonly property var groups: {
        const byPosition = new Map()
        for (const point of points) {
            const key = point.when + "/" + point.value
            if (!byPosition.has(key))
                byPosition.set(key, {when: point.when, value: point.value, monthOnly: point.monthOnly, rows: []})
            byPosition.get(key).rows.push(point)
        }
        return Array.from(byPosition.values())
    }
    onPointsChanged: if (choices.visible) choices.close()

    Popup {
        id: choices
        objectName: "scorePointChoices"
        property var rows: []
        width: 270
        height: Math.min(232, 12 + rows.length * 38)
        padding: 6
        margins: 8
        background: Rectangle {
            radius: 10
            color: chart.theme.surface
            border.color: chart.theme.line
        }
        contentItem: ListView {
            clip: true
            model: choices.rows
            ScrollBar.vertical: ScrollBar {}
            delegate: ItemDelegate {
                required property var modelData
                required property int index
                objectName: "scorePointOption" + index
                width: ListView.view.width
                height: 38
                text: modelData.label + " · " + modelData.value + " 分"
                palette.text: chart.theme.ink
                palette.buttonText: chart.theme.ink
                background: Rectangle {
                    radius: 6
                    color: parent.hovered || parent.visualFocus ? chart.theme.wash : "transparent"
                }
                onClicked: {
                    const key = modelData.id
                    choices.close()
                    chart.recordRequested(key)
                }
            }
        }
    }
    implicitHeight: content.implicitHeight + 32
    radius: 14
    color: theme.surface
    border.color: theme.line

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            UiText {
                theme: chart.theme
                text: "分数走势"
                font.pixelSize: 18
                font.weight: Font.DemiBold
                Layout.fillWidth: true
                Accessible.role: Accessible.Heading
            }
            UiText {
                theme: chart.theme
                text: chart.points.some(point => point.monthOnly) ? "◆ 仅知月份 · 仅显示已确认总分" : "仅显示已确认总分"
                visible: chart.points.length > 0
                color: theme.muted
                font.pixelSize: 12
            }
        }
        UiText {
            theme: chart.theme
            text: "暂无已确认的总分。"
            visible: !chart.points.length
            color: theme.muted
        }
        Item {
            id: plot
            objectName: "gearScoreTrend"
            visible: chart.points.length > 0
            Layout.fillWidth: true
            Layout.preferredHeight: 145
            readonly property var first: chart.points[0]
            readonly property var last: chart.points[chart.points.length - 1]
            readonly property real plotLeft: Math.max(41, Math.ceil(tickFont.advanceWidth(
                String(limits.start + limits.count * limits.step))) + 10)
            readonly property real plotRight: Math.max(plotLeft + 1, width - plotLeft)
            readonly property real plotTop: 9
            readonly property real plotBottom: height - 27
            readonly property var limits: {
                if (!chart.points.length)
                    return { start: 0, step: 1, count: 4 }
                let low = chart.points[0].value
                let high = low
                for (const point of chart.points) {
                    low = Math.min(low, point.value)
                    high = Math.max(high, point.value)
                }
                if (low === high) {
                    const margin = Math.max(4, Math.round(high * 0.08))
                    low = Math.max(0, low - margin)
                    high += margin
                }
                const unit = Math.pow(10, Math.floor(Math.log10(Math.max(4, high - low) / 4)))
                const step = Math.max(1, Math.ceil((high - low) / (4 * unit)) * unit)
                const start = Math.floor(low / step) * step
                return { start, step, count: Math.max(1, Math.ceil((high - start) / step)) }
            }

            function dateX(when) {
                if (!first || !last || last.when === first.when)
                    return (plotLeft + plotRight) / 2
                return plotLeft + (plotRight - plotLeft) * (when - first.when) / (last.when - first.when)
            }
            function scoreY(value) {
                return plotBottom - (value - limits.start) / (limits.count * limits.step) * (plotBottom - plotTop)
            }
            function trendPath() {
                return chart.points.filter(point => !point.monthOnly).map((point, index) =>
                    (index === 0 ? "M" : "L") + dateX(point.when) + " " + scoreY(point.value)).join(" ")
            }

            FontMetrics {
                id: tickFont
                font.family: "Microsoft YaHei UI"
                font.pixelSize: 11
            }
            FontMetrics {
                id: scoreFont
                font: Qt.font({ family: tickFont.font.family, pixelSize: 11, weight: Font.DemiBold })
            }

            function scoreLabels() {
                const height = Math.ceil(scoreFont.height)
                const markers = chart.groups.map(point => ({x: dateX(point.when), y: scoreY(point.value),
                    text: String(point.value) + (point.rows.length > 1 ? " · " + point.rows.length + " 条" : ""),
                    monthOnly: point.monthOnly}))
                const labels = []
                // Points arrive in time order. Check only markers in the label's horizontal span.
                function overlapsPoint(x, y, width) {
                    let lo = 0, hi = markers.length
                    while (lo < hi) {
                        const mid = (lo + hi) >> 1
                        if (markers[mid].x <= x - 5)
                            lo = mid + 1
                        else
                            hi = mid
                    }
                    for (let i = lo; i < markers.length && markers[i].x < x + width + 5; ++i) {
                        if (markers[i].y > y - 5 && markers[i].y < y + height + 5)
                            return true
                    }
                    return false
                }
                for (const marker of markers) {
                    const width = Math.ceil(scoreFont.advanceWidth(marker.text)) + 2
                    if (width > plotRight - plotLeft)
                        continue
                    const x = Math.max(plotLeft, Math.min(marker.x - width / 2, plotRight - width))
                    for (const y of [marker.y - height - 7, marker.y + 7]) {
                        if (y < 0 || y + height > plotBottom
                                || overlapsPoint(x, y, width)
                                || labels.some(label => label.x < x + width + 5 && label.x + label.width > x - 5
                                               && label.y < y + height + 3 && label.y + height > y - 3))
                            continue
                        labels.push({x, y, width, text: marker.text, monthOnly: marker.monthOnly})
                        break
                    }
                }
                return labels
            }

            Repeater {
                model: plot.limits.count + 1
                delegate: Item {
                    id: grid
                    required property int index
                    readonly property int value: plot.limits.start + index * plot.limits.step
                    y: plot.scoreY(value)
                    width: plot.width
                    Rectangle {
                        x: plot.plotLeft
                        width: Math.max(0, plot.plotRight - x)
                        height: 1
                        color: chart.theme.line
                    }
                    UiText {
                        theme: chart.theme
                        width: plot.plotLeft - 6
                        y: -height / 2
                        text: grid.value.toString()
                        horizontalAlignment: Text.AlignRight
                        font: tickFont.font
                        color: theme.muted
                    }
                    UiText {
                        objectName: "scoreRightTick"
                        theme: chart.theme
                        x: plot.plotRight + 6
                        y: -height / 2
                        text: grid.value.toString()
                        font: tickFont.font
                        color: theme.muted
                    }
                }
            }
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: chart.theme.accent
                    strokeWidth: 2
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    PathSvg { path: plot.trendPath() }
                }
            }
            Repeater {
                model: chart.groups.length
                delegate: Item {
                    id: marker
                    required property int index
                    readonly property var modelData: chart.groups[index] || ({when: 0, value: 0, rows: [{}]})
                    objectName: "scoreTrendMarker" + index
                    width: 20
                    height: 20
                    x: plot.dateX(modelData.when) - width / 2
                    y: plot.scoreY(modelData.value) - height / 2
                    Rectangle {
                        anchors.centerIn: parent
                        width: markerHover.hovered ? 10 : 7
                        height: width
                        radius: marker.modelData.monthOnly ? 1 : width / 2
                        rotation: marker.modelData.monthOnly ? 45 : 0
                        color: marker.modelData.monthOnly ? chart.theme.logWarning : chart.theme.accent
                        border.color: chart.theme.surface
                    }
                    HoverHandler { id: markerHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        onTapped: {
                            const rows = marker.modelData.rows
                            if (rows.length === 1) {
                                chart.recordRequested(rows[0].id)
                                return
                            }
                            const pos = marker.mapToItem(chart, 10, 10)
                            choices.rows = rows
                            choices.x = Math.max(0, Math.min(chart.width - choices.width, pos.x - choices.width / 2))
                            choices.y = pos.y + 10
                            choices.open()
                        }
                    }
                    AppHint {
                        theme: chart.theme
                        active: markerHover.hovered && !choices.visible
                        hoverDelay: 250
                        text: parent.modelData.rows.length > 1 ? parent.modelData.value + " 分 · 点击查看 " + parent.modelData.rows.length + " 条记录"
                        : parent.modelData.rows[0].label + " · " + parent.modelData.value + " 分"
                        + (parent.modelData.monthOnly ? " · 仅知月份" : "")
                    }
                }
            }
            readonly property var labels: scoreLabels()
            Repeater {
                model: plot.labels.length
                delegate: UiText {
                    required property int index
                    readonly property var modelData: plot.labels[index] || ({x: 0, y: 0, width: 0, text: ""})
                    objectName: "scoreTrendValue"
                    theme: chart.theme
                    x: modelData.x
                    y: modelData.y
                    width: modelData.width
                    text: modelData.text
                    horizontalAlignment: Text.AlignHCenter
                    font: scoreFont.font
                    color: modelData.monthOnly ? theme.logWarning : theme.accent
                    style: Text.Outline
                    styleColor: theme.surface
                }
            }
            UiText {
                theme: chart.theme
                x: plot.first && plot.last && plot.first.when === plot.last.when
                    ? Math.max(plot.plotLeft, (plot.plotLeft + plot.plotRight - width) / 2) : plot.plotLeft
                y: plot.plotBottom + 9
                text: plot.first?.label || ""
                font.pixelSize: 11
                color: theme.muted
            }
            UiText {
                theme: chart.theme
                x: plot.plotRight - width
                y: plot.plotBottom + 9
                text: plot.last?.label || ""
                visible: !!plot.first && !!plot.last && plot.first.when !== plot.last.when
                font.pixelSize: 11
                color: theme.muted
            }
        }
    }
}
