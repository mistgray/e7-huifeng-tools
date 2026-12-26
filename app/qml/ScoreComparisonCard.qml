import QtQuick
import QtQuick.Layouts

Rectangle {
    id: card
    required property Theme theme
    required property var comparison
    signal clearRequested()

    readonly property var baselineAxes: comparison.baseline?.fields.slice(1) || []
    readonly property var latestAxes: comparison.latest?.fields.slice(1) || []
    readonly property bool comparing: !!comparison.baseline && !comparison.waiting
    readonly property real chartMaximum: Math.max(1, ...baselineAxes.map(field => field.value),
                                                   ...latestAxes.map(field => field.value))
    readonly property color baselineColor: theme.dark ? "#8ebdd0" : "#537d90"
    readonly property color overlayColor: Qt.alpha(baselineColor, 0.82)

    objectName: "gearScoreComparison"
    implicitHeight: content.implicitHeight + 32
    color: theme.surface
    border.color: theme.line
    radius: 14

    function hasNumber(value) { return typeof value === "number" }
    function deltaText(value) {
        if (!hasNumber(value))
            return "待核对"
        return (value > 0 ? "+" : value < 0 ? "−" : "") + Math.abs(value).toLocaleString(Qt.locale("zh_CN"), "f", 0)
    }
    function deltaColor(value) {
        return !hasNumber(value) ? theme.muted : value > 0 ? theme.success : value < 0 ? theme.danger : theme.ink
    }

    component Metric: ColumnLayout {
        id: metric
        required property string caption
        required property string value
        property color valueColor: card.theme.ink

        spacing: 4
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        UiText {
            theme: card.theme
            text: metric.caption
            color: theme.muted
            font.pixelSize: 12
        }
        UiText {
            theme: card.theme
            text: metric.value
            color: metric.valueColor
            font.pixelSize: 25
            font.weight: Font.DemiBold
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
    }

    component ChartCaption: ColumnLayout {
        id: caption
        required property string title
        required property string date
        spacing: 2
        UiText {
            theme: card.theme
            text: caption.title
            font.weight: Font.DemiBold
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
        }
        UiText {
            theme: card.theme
            text: caption.date
            color: theme.muted
            font.pixelSize: 12
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
        }
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: 16
        spacing: 11

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            UiText {
                theme: card.theme
                text: "与基准对比"
                font.pixelSize: 18
                font.weight: Font.DemiBold
                Layout.fillWidth: true
                Accessible.role: Accessible.Heading
            }
            ActionButton {
                objectName: "clearGearScoreBaseline"
                theme: card.theme
                text: "取消基准"
                appearance: "link"
                implicitHeight: 30
                onClicked: card.clearRequested()
            }
        }

        UiText {
            theme: card.theme
            visible: !!card.comparison.waiting
            text: "已将最近一次评分设为基准。完成新的评分后，这里会显示变化。"
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            color: theme.muted
        }

        GridLayout {
            visible: card.comparing
            Layout.fillWidth: true
            columns: width >= 600 ? 4 : 2
            columnSpacing: 13
            rowSpacing: 12

            Metric {
                caption: "评分间隔"
                value: card.comparison.elapsed || ""
            }
            Metric {
                objectName: "scoreComparisonTotal"
                caption: "总分变化"
                value: card.deltaText(card.comparison.totalChange)
                valueColor: card.deltaColor(card.comparison.totalChange)
            }
            Metric {
                objectName: "scoreComparisonBest"
                caption: "最大提升"
                value: card.comparison.bestLabels
                    ? card.comparison.bestLabels + " " + card.deltaText(card.comparison.bestChange)
                    : card.comparison.canCompareAxes ? "暂无提升" : "待核对"
                valueColor: card.comparison.bestLabels ? card.theme.success : card.theme.muted
            }
            Metric {
                objectName: "scoreComparisonOpener"
                caption: "一速提升"
                value: card.deltaText(card.comparison.openerChange)
                valueColor: card.deltaColor(card.comparison.openerChange)
            }
        }

        Rectangle {
            visible: card.comparing
            Layout.fillWidth: true
            implicitHeight: 1
            color: card.theme.line
        }

        GridLayout {
            visible: card.comparing
            Layout.fillWidth: true
            columns: width >= 524 ? 2 : 1
            columnSpacing: 8
            rowSpacing: 16
            uniformCellWidths: true

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: 3
                ChartCaption {
                    Layout.fillWidth: true
                    title: "基准评分"
                    date: card.comparison.baseline?.displayTime || "日期待核对"
                }
                ScoreRadar {
                    objectName: "scoreComparisonBaselineRadar"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    theme: card.theme
                    axes: card.baselineAxes
                    seriesColor: card.baselineColor
                    maximum: card.chartMaximum
                    showKnownPoints: true
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: 3
                ChartCaption {
                    Layout.fillWidth: true
                    title: "最新评分"
                    date: card.comparison.latest?.displayTime || "日期待核对"
                }
                ScoreRadar {
                    objectName: "scoreComparisonLatestRadar"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    theme: card.theme
                    axes: card.latestAxes
                    referenceAxes: card.baselineAxes
                    referenceColor: card.overlayColor
                    maximum: card.chartMaximum
                    showKnownPoints: true
                }
                RowLayout {
                    objectName: "scoreComparisonLatestLegend"
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 6
                    Rectangle {
                        implicitWidth: 16
                        implicitHeight: 2
                        radius: 1
                        color: card.theme.accent
                    }
                    UiText {
                        theme: card.theme
                        text: "最新"
                        font.pixelSize: 12
                    }
                    Row {
                        Layout.leftMargin: 8
                        spacing: 2
                        Repeater {
                            model: 3
                            Rectangle { width: 4; height: 2; radius: 1; color: card.overlayColor }
                        }
                    }
                    UiText {
                        theme: card.theme
                        text: "基准"
                        font.pixelSize: 12
                    }
                }
            }
        }

        UiText {
            theme: card.theme
            visible: card.comparing && (card.baselineAxes.some(field => !field.known)
                || card.latestAxes.some(field => !field.known))
            text: "— 为待核对。六维未读全时，圆点表示已确认的分数。"
            color: theme.muted
            font.pixelSize: 12
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }
    }
}
