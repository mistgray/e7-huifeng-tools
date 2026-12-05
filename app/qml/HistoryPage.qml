import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: page
    required property Theme theme
    required property var toolbox
    required property real viewportHeight
    property bool showGuideExample: false
    readonly property var info: toolbox.historyInfo
    readonly property var totals: info.summary
    readonly property var recent: info.overview.recent
    readonly property var dropRates: toolbox.dropRates
    readonly property bool compact: width < 780
    readonly property point viewPosition: Qt.point(records.contentY - records.originY, overview.contentY)
    signal openRecord(var record, int index)

    implicitHeight: Math.max(viewportHeight, content.implicitHeight)

    function focusFirst() { includeToggle.forceActiveFocus(Qt.TabFocusReason) }
    function countText(value) { return Number(value).toLocaleString(Qt.locale("zh_CN"), "f", 0) }

    function restorePosition(position, index, record) {
        records.forceLayout()
        records.contentY = records.originY + Math.max(0, Math.min(position.x, records.contentHeight - records.height))
        overview.contentY = Math.max(0, Math.min(position.y, overview.contentHeight - overview.height))
        if (index >= 0 && toolbox.history[index] && toolbox.history[index].sort_at === record.sort_at) {
            records.positionViewAtIndex(index, ListView.Contain)
            const row = records.itemAtIndex(index)
            if (row)
                row.forceActiveFocus(Qt.TabFocusReason)
        }
    }

    function revealFocus(control) {
        let parentItem = control
        while (parentItem && parentItem !== overview.contentItem)
            parentItem = parentItem.parent
        if (!parentItem || control.height + 12 > overview.height)
            return
        const y = control.mapToItem(overview.contentItem, 0, 0).y
        if (y < overview.contentY + 6)
            overview.contentY = Math.max(0, y - 6)
        else if (y + control.height > overview.contentY + overview.height - 6)
            overview.contentY = Math.max(0, Math.min(overview.contentHeight - overview.height,
                                                      y + control.height - overview.height + 6))
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        spacing: page.compact ? 12 : 16

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            PageHeading {
                theme: page.theme
                title: "刷取历史"
                summary: ""
            }
            Item { Layout.fillWidth: true }
            HistoryToggle {
                id: includeToggle
                objectName: "includeSimulationHistory"
                theme: page.theme
                text: "包含模拟记录"
                checked: page.info.includeSimulations
                onToggled: page.toolbox.setHistoryIncludeSimulations(checked)
            }
            HistoryToggle {
                objectName: "includeAbnormalHistory"
                theme: page.theme
                text: "包含异常记录"
                checked: page.info.includeAbnormal
                onToggled: page.toolbox.setHistoryIncludeAbnormal(checked)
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

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: page.compact ? 12 : 18

            Rectangle {
                objectName: "historySidebar"
                Layout.preferredWidth: page.compact ? 180 : 234
                Layout.fillHeight: true
                Layout.preferredHeight: 212
                radius: 14
                color: page.theme.chrome
                border.color: page.theme.line

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: page.compact ? 10 : 12
                    spacing: 7

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        Layout.rightMargin: 4
                        Layout.topMargin: 2
                        Layout.bottomMargin: 4
                        UiText {
                            theme: page.theme
                            text: "刷取记录"
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                            Accessible.role: Accessible.Heading
                        }
                        UiText {
                            theme: page.theme
                            text: page.countText(page.info.count) + " 局"
                            color: theme.muted
                            font.pixelSize: 12
                        }
                    }
                    UiText {
                        theme: page.theme
                        objectName: "historyEmptyHint"
                        text: "还没有刷取记录。"
                        visible: !page.showGuideExample && !page.toolbox.history.length && !page.info.error
                        color: theme.muted
                        Layout.leftMargin: 4
                        font.pixelSize: 12
                    }

                    Rectangle {
                        objectName: "historyGuideExample"
                        visible: page.showGuideExample
                        Layout.fillWidth: true
                        implicitHeight: exampleContent.implicitHeight + 18
                        radius: 9
                        color: page.theme.surface
                        border.color: page.theme.line

                        ColumnLayout {
                            id: exampleContent
                            anchors.fill: parent
                            anchors.margins: 9
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                UiText {
                                    theme: page.theme
                                    text: "100 刷"
                                    font.weight: Font.DemiBold
                                    Layout.fillWidth: true
                                }
                                UiText {
                                    theme: page.theme
                                    text: "示例记录"
                                    color: theme.accent
                                    font.pixelSize: 12
                                }
                            }
                            UiText {
                                theme: page.theme
                                text: "书签 4 抽 · 奖牌 1 抽"
                                color: theme.muted
                                font.pixelSize: 12
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                            }
                        }
                    }

                    ListView {
                        id: records
                        objectName: "historyRecords"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 2
                        model: page.toolbox.history
                        boundsBehavior: Flickable.StopAtBounds
                        onModelChanged: positionViewAtBeginning()
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        delegate: ActionButton {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property var rating: modelData.evaluation ? modelData.evaluation.total : null
                            readonly property bool rated: !!rating && rating.rated

                            objectName: "historyRecord" + index
                            theme: page.theme
                            appearance: "plain"
                            width: records.width - (records.contentHeight > records.height ? 7 : 0)
                            implicitHeight: 73
                            leftPadding: 5
                            rightPadding: 5
                            Accessible.name: modelData.label + "，" + modelData.time + "，"
                                             + modelData.status + "，刷新 " + modelData.refreshes
                                             + " 次，书签 " + modelData.bookmarks + " 抽，奖牌 " + modelData.medals + " 抽"
                            onClicked: page.openRecord(modelData, index)
                            onActiveFocusChanged: if (activeFocus) records.positionViewAtIndex(index, ListView.Contain)

                            contentItem: ColumnLayout {
                                spacing: 2
                                scale: row.feedbackScale
                                transform: Translate { y: row.feedbackOffset }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    UiText {
                                        theme: page.theme
                                        text: row.modelData.time
                                        color: theme.muted
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    UiText {
                                        theme: page.theme
                                        text: row.modelData.status
                                        color: text === "已完成" ? theme.success : theme.muted
                                        font.pixelSize: 11
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    UiText {
                                        theme: page.theme
                                        text: page.countText(row.modelData.refreshes) + " 刷"
                                        font.pixelSize: 15
                                        font.weight: Font.DemiBold
                                    }
                                    Item { Layout.fillWidth: true }
                                    CurrencyIcon { name: "bookmark"; size: 14 }
                                    UiText { theme: page.theme; text: page.countText(row.modelData.bookmarks); font.pixelSize: 12 }
                                    CurrencyIcon { name: "medal"; size: 14 }
                                    UiText { theme: page.theme; text: page.countText(row.modelData.medals); font.pixelSize: 12 }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    LuckBadge {
                                        visible: page.theme.mixedVisuals && row.rated
                                        theme: page.theme
                                        rating: row.rating
                                        compact: true
                                        sweepEnabled: false
                                    }
                                    UiText {
                                        visible: !page.theme.mixedVisuals || !row.rated
                                        theme: page.theme
                                        text: row.rated ? row.rating.tier + " " + row.rating.percentile
                                            : "样本过少"
                                        color: row.rated ? Qt.tint(theme.ink, Qt.alpha(row.rating.color, 0.62)) : theme.muted
                                        font.pixelSize: 11
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                    }
                                    Item {
                                        visible: page.theme.mixedVisuals && row.rated
                                        Layout.fillWidth: true
                                    }
                                    UiText {
                                        theme: page.theme
                                        visible: row.modelData.mode === "simulation"
                                        text: "模拟"
                                        color: theme.accent
                                        font.pixelSize: 11
                                    }
                                    Icon {
                                        name: "arrow"
                                        color: row.hovering ? page.theme.accent : page.theme.muted
                                    }
                                }
                            }
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: 1
                                color: page.theme.line
                            }
                        }
                    }

                    RowLayout {
                        visible: page.info.pages > 1
                        Layout.fillWidth: true
                        spacing: 3
                        ActionButton {
                            objectName: "historyPrevPage"
                            theme: page.theme
                            text: "上一页"
                            appearance: "segment"
                            leftPadding: 5
                            rightPadding: 5
                            enabled: page.info.page > 0
                            onClicked: page.toolbox.showHistoryPage(page.info.page - 1)
                        }
                        UiText {
                            theme: page.theme
                            text: (page.info.page + 1) + " / " + page.info.pages
                            color: theme.muted
                            font.pixelSize: 12
                            horizontalAlignment: Text.AlignHCenter
                            Layout.fillWidth: true
                            Accessible.name: "第 " + (page.info.page + 1) + " 页，共 " + page.info.pages + " 页"
                        }
                        ActionButton {
                            objectName: "historyNextPage"
                            theme: page.theme
                            text: "下一页"
                            appearance: "segment"
                            leftPadding: 5
                            rightPadding: 5
                            enabled: page.info.page + 1 < page.info.pages
                            onClicked: page.toolbox.showHistoryPage(page.info.page + 1)
                        }
                    }
                }
            }

            Flickable {
                id: overview
                objectName: "historyOverviewScroll"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: 212
                contentWidth: width
                contentHeight: overviewSections.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                ColumnLayout {
                    id: overviewSections
                    width: overview.width - 8
                    spacing: 12

                    Rectangle {
                        objectName: "savedHistorySummary"
                        Layout.fillWidth: true
                        implicitHeight: summary.implicitHeight + (page.compact ? 24 : 32)
                        radius: 14
                        color: page.theme.surface
                        border.color: page.theme.line

                        ColumnLayout {
                            id: summary
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.margins: page.compact ? 12 : 16
                            spacing: 9

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                UiText {
                                    theme: page.theme
                                    text: "刷取汇总"
                                    font.pixelSize: page.compact ? 17 : 19
                                    font.weight: Font.DemiBold
                                    Accessible.role: Accessible.Heading
                                }
                                Item { Layout.fillWidth: true }
                                UiText {
                                    theme: page.theme
                                    text: "近期范围"
                                    color: theme.muted
                                    font.pixelSize: 12
                                }
                                Repeater {
                                    model: page.toolbox.recentWindows
                                    delegate: ActionButton {
                                        required property int modelData
                                        objectName: "historyRecent" + modelData
                                        theme: page.theme
                                        text: modelData + " 刷"
                                        appearance: "segment"
                                        implicitHeight: 29
                                        leftPadding: page.compact ? 6 : 9
                                        rightPadding: leftPadding
                                        selected: page.info.recentWindow === modelData
                                        onClicked: page.toolbox.setHistoryRecent(modelData)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: page.compact ? 10 : 17
                                HistoryRating {
                                    objectName: "historyLuckSummary"
                                    theme: page.theme
                                    title: "累计运势"
                                    rating: page.totals.evaluation ? page.totals.evaluation.total : null
                                    context: page.info.includeSimulations ? "含模拟记录" : ""
                                    scoreSize: page.compact ? 21 : 24
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.alignment: Qt.AlignTop
                                }
                                HistoryRating {
                                    objectName: "historyRecentLuck"
                                    theme: page.theme
                                    title: "近期运势"
                                    rating: page.recent.evaluation ? page.recent.evaluation.total : null
                                    context: page.recent.refreshes
                                        ? page.countText(page.recent.refreshes) + " 刷 · 书签 " + page.recent.bookmarks
                                          + " 抽 · 奖牌 " + page.recent.medals + " 抽"
                                          + (page.recent.expanded ? " · 边界局整局计入"
                                             : page.recent.refreshes < page.info.recentWindow ? " · 不足所选范围" : "")
                                        : "暂无近期数据"
                                    scoreSize: page.compact ? 21 : 24
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.alignment: Qt.AlignTop
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 1
                                color: page.theme.line
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                UiText {
                                    theme: page.theme
                                    text: "累计刷取"
                                    font.pixelSize: 15
                                    font.weight: Font.DemiBold
                                    Accessible.role: Accessible.Heading
                                }
                                UiText {
                                    theme: page.theme
                                    text: page.countText(page.totals.runs) + " 局计入汇总"
                                    color: theme.muted
                                    font.pixelSize: 12
                                }
                                Item { Layout.fillWidth: true }
                            }
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 3
                                columnSpacing: page.compact ? 8 : 14
                                uniformCellWidths: true

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.maximumWidth: Number.POSITIVE_INFINITY
                                    Layout.alignment: Qt.AlignTop
                                    spacing: 0
                                    UiText {
                                        theme: page.theme
                                        text: "刷新次数"
                                        color: theme.muted
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                    }
                                    RowLayout {
                                        spacing: 4
                                        UiText {
                                            theme: page.theme
                                            text: page.countText(page.totals.refreshes)
                                            font.family: "Segoe UI"
                                            font.pixelSize: page.compact ? 23 : 27
                                            font.weight: Font.DemiBold
                                        }
                                        UiText {
                                            theme: page.theme
                                            text: "刷"
                                            color: theme.muted
                                            font.pixelSize: 12
                                            Layout.alignment: Qt.AlignBaseline
                                        }
                                    }
                                }
                                Repeater {
                                    model: [{ key: "bookmarks", icon: "bookmark", label: "誓约书签" },
                                            { key: "medals", icon: "medal", label: "神秘奖牌" }]
                                    delegate: DrawMetric {
                                        required property var modelData
                                        objectName: modelData.key === "bookmarks" ? "historyBookmarks" : "historyMedals"
                                        theme: page.theme
                                        currency: modelData.icon
                                        label: modelData.label
                                        amount: page.totals[modelData.key]
                                        refreshes: page.totals.refreshes
                                        referenceRate: page.dropRates[modelData.key]
                                        numberSize: page.compact ? 23 : 27
                                        iconSize: page.compact ? 22 : 30
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                    }
                                }
                            }
                            ShopCosts {
                                theme: page.theme
                                stats: page.totals
                                Layout.fillWidth: true
                            }
                            UiText {
                                theme: page.theme
                                text: "消耗含模拟记录的估算。"
                                color: theme.muted
                                font.pixelSize: 12
                                visible: page.info.includeSimulations && page.totals.runs > 0
                            }
                        }
                    }

                    HistoryLuckChart {
                        objectName: "historyLuckChart"
                        theme: page.theme
                        points: page.info.overview.trend
                        plotHeight: page.compact ? 150 : 167
                        Layout.fillWidth: true
                    }
                }
            }
        }
    }
}
