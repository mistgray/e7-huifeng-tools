import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: page
    required property Theme theme
    required property var toolbox
    readonly property var info: page.toolbox.historyInfo
    readonly property int valueWidth: 79
    signal openRecord(var record)
    spacing: 11

    function focusFirst() {
        const record = rows.itemAt(0)
        if (record)
            record.forceActiveFocus(Qt.TabFocusReason)
    }

    PageHeading {
        theme: page.theme
        title: "刷取历史"
        summary: page.info.sample
            ? "当前显示示例记录，完成一次模拟刷取后会显示你自己的记录。"
            : page.info.mode === "real"
              ? "已计入汇总 " + page.info.summary.runs + " 局真实刷取，选择一局查看详情。"
              : "已保存 " + page.info.summary.runs + " 局模拟刷取，选择一局查看详情。"
        Layout.fillWidth: true
        Layout.bottomMargin: 9
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 7
        ActionButton {
            theme: page.theme
            text: "真实刷取"
            appearance: "segment"
            selected: page.info.mode === "real"
            onClicked: page.toolbox.selectHistoryMode("real")
        }
        ActionButton {
            theme: page.theme
            text: "模拟刷取"
            appearance: "segment"
            selected: page.info.mode === "simulation"
            onClicked: page.toolbox.selectHistoryMode("simulation")
        }
    }

    RowLayout {
        visible: page.info.error.length > 0
        Layout.fillWidth: true
        UiText {
            objectName: "historyError"
            theme: page.theme
            text: page.info.error
            color: theme.danger
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            Accessible.role: Accessible.AlertMessage
        }
        ActionButton {
            theme: page.theme
            text: page.info.pending ? "重新保存" : "重新读取"
            onClicked: page.toolbox.showHistoryPage(page.info.page)
        }
    }

    Metrics {
        objectName: "savedHistorySummary"
        theme: page.theme
        stats: page.info.summary
        visible: page.info.summary.runs > 0
        Layout.fillWidth: true
        Layout.bottomMargin: 10
        Accessible.name: "已保存的刷取汇总"
    }

    RowLayout {
        visible: page.info.pages > 1
        Layout.fillWidth: true
        Item { Layout.fillWidth: true }
        ActionButton {
            objectName: "historyPrevPage"
            theme: page.theme
            text: "上一页"
            enabled: page.info.page > 0
            onClicked: page.toolbox.showHistoryPage(page.info.page - 1)
        }
        UiText {
            theme: page.theme
            color: theme.muted
            text: (page.info.page + 1) + " / " + page.info.pages + " 页"
        }
        ActionButton {
            objectName: "historyNextPage"
            theme: page.theme
            text: "下一页"
            enabled: page.info.page + 1 < page.info.pages
            onClicked: page.toolbox.showHistoryPage(page.info.page + 1)
        }
    }

    Item {
        visible: page.toolbox.history.length > 0
        Layout.fillWidth: true
        Layout.leftMargin: 13
        Layout.rightMargin: 13
        implicitHeight: taskHeading.implicitHeight

        UiText {
            id: taskHeading
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            theme: page.theme
            text: "任务"
            color: theme.muted
        }
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            Repeater {
                model: ["刷新", "誓约书签", "神秘奖牌"]
                delegate: UiText {
                    required property string modelData
                    required property int index
                    objectName: "historyColumn" + index
                    width: page.valueWidth
                    theme: page.theme
                    text: modelData
                    color: theme.muted
                    horizontalAlignment: Text.AlignRight
                }
            }
            Item { width: 18; height: 1 }
        }
    }

    UiText {
        theme: page.theme
        text: "还没有真实刷取记录。"
        color: theme.muted
        visible: page.info.mode === "real" && !page.toolbox.history.length && !page.info.error
        Layout.fillWidth: true
    }

    Repeater {
        id: rows
        model: page.toolbox.history
        delegate: ActionButton {
            id: row
            required property var modelData
            required property int index
            objectName: "historyRecord" + index
            theme: page.theme
            appearance: "row"
            text: modelData.label
            Layout.fillWidth: true
            Accessible.name: modelData.label + "，" + modelData.time + "，"
                             + modelData.status + "，刷新 " + modelData.refreshes + " 次"
            onClicked: page.openRecord(modelData)

            contentItem: Item {
                Column {
                    anchors.left: parent.left
                    anchors.right: values.left
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    UiText {
                        theme: page.theme
                        text: row.modelData.label
                        font.weight: Font.DemiBold
                        width: parent.width
                        elide: Text.ElideRight
                    }
                    UiText {
                        theme: page.theme
                        text: row.modelData.time + " · " + row.modelData.status
                        color: theme.muted
                        font.pixelSize: 12
                        width: parent.width
                        elide: Text.ElideRight
                    }
                }
                Row {
                    id: values
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10
                    Repeater {
                        model: [row.modelData.refreshes, row.modelData.bookmarks, row.modelData.medals]
                        delegate: UiText {
                            required property var modelData
                            required property int index
                            objectName: row.objectName + "Value" + index
                            width: page.valueWidth
                            theme: page.theme
                            text: modelData
                            font.family: "Segoe UI"
                            font.pixelSize: 17
                            font.weight: Font.DemiBold
                            horizontalAlignment: Text.AlignRight
                        }
                    }
                    Item {
                        width: 18
                        height: 23
                        Icon {
                            anchors.centerIn: parent
                            name: "arrow"
                            color: page.theme.muted
                        }
                    }
                }
            }
        }
    }
}
