import QtQuick
import QtQuick.Layouts

GridLayout {
    id: metrics
    required property Theme theme
    required property var stats
    readonly property bool showGold: stats.gold !== undefined
    columns: width >= 740 && showGold ? 5 : width >= 515 ? 4 : 2
    columnSpacing: 10
    rowSpacing: 10
    uniformCellWidths: true

    Repeater {
        model: {
            const items = [
                { title: "已刷新", value: metrics.stats.refreshes, unit: "次" },
                { title: "誓约书签", value: metrics.stats.bookmarks, unit: "" },
                { title: "神秘奖牌", value: metrics.stats.medals, unit: "" },
                { title: "消耗天空石", value: metrics.stats.skystones, unit: "" }
            ]
            if (metrics.showGold)
                items.push({ title: "消耗金币", value: metrics.stats.gold, unit: "" })
            return items
        }

        delegate: Rectangle {
            required property var modelData
            color: metrics.theme.surface
            border.color: metrics.theme.line
            radius: 11
            implicitHeight: 94
            Layout.fillWidth: true

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 3
                UiText {
                    theme: metrics.theme
                    text: modelData.title
                    color: theme.muted
                    font.pixelSize: 13
                }
                RowLayout {
                    spacing: 4
                    UiText {
                        theme: metrics.theme
                        text: Number(modelData.value).toLocaleString(Qt.locale("zh_CN"), "f", 0)
                        font.family: "Segoe UI"
                        font.pixelSize: 26
                        font.weight: Font.DemiBold
                    }
                    UiText {
                        theme: metrics.theme
                        text: modelData.unit
                        visible: text.length > 0
                        color: theme.muted
                        font.pixelSize: 12
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 3
                    }
                }
            }
        }
    }
}
