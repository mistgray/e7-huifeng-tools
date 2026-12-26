import QtQuick
import QtQuick.Layouts

Item {
    id: cleanup
    required property Theme theme
    required property var toolbox
    property var selected: []
    property var summary: ({})
    property string recordLabel: ""
    property string selectionError: ""
    property string reviewError: ""
    property bool showReviewWhenClosed: false
    signal recordsDeleted()
    readonly property var types: toolbox.cleanupTypes || []
    readonly property var ordinaryKeys: types.filter(type => !type.important).map(type => type.key)
    readonly property bool allOrdinarySelected: ordinaryKeys.length > 0
        && ordinaryKeys.every(key => selected.includes(key))

    implicitWidth: 0
    implicitHeight: 0

    function chooseTypes() {
        selected = []
        selectionError = ""
        recordLabel = ""
        chooser.open()
    }

    function reviewRecord(record) {
        recordLabel = record.time + " · " + record.refreshes + " 刷"
        summary = toolbox.previewCleanup(["history"], record.id)
        if (summary.error)
            return summary.error
        openReview()
        return ""
    }

    function reviewScore(record) {
        recordLabel = (record.displayTime || "时间未知") + (record.scoreText ? " · " + record.scoreText + " 分" : "")
        summary = toolbox.previewScoreCleanup(record.id)
        if (summary.error)
            return summary.error
        openReview()
        return ""
    }

    function reviewMany(kind, keys) {
        summary = toolbox.previewRecordCleanup(kind, keys)
        if (summary.error)
            return summary.error
        recordLabel = summary.scores ? summary.scoreCount + " 条装备评分记录" : summary.recordCount + " 局刷取记录"
        openReview()
        return ""
    }

    function openReview() {
        reviewError = ""
        caution.prepare(!recordLabel && summary.important ? 5 : 0)
        review.open()
    }

    ConfirmationDialog {
        id: chooser
        objectName: "cleanupTypeDialog"
        theme: cleanup.theme
        toolbox: cleanup.toolbox
        preferredWidth: 480
        title: "选择清理内容"
        onClosed: {
            if (cleanup.showReviewWhenClosed) {
                cleanup.showReviewWhenClosed = false
                cleanup.openReview()
            }
        }
        body: [
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                HistoryToggle {
                    objectName: "cleanupSelectAll"
                    theme: cleanup.theme
                    text: "全选普通日志"
                    checked: cleanup.allOrdinarySelected
                    Layout.fillWidth: true
                    onToggled: {
                        const important = cleanup.selected.filter(key => !cleanup.ordinaryKeys.includes(key))
                        cleanup.selected = checked ? [...cleanup.ordinaryKeys, ...important] : important
                        cleanup.selectionError = ""
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    Layout.topMargin: 4
                    Layout.bottomMargin: 4
                    color: cleanup.theme.line
                }
                Repeater {
                    model: cleanup.types
                    RowLayout {
                        id: typeRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 8
                        HistoryToggle {
                            objectName: "cleanupType_" + typeRow.modelData.key
                            theme: cleanup.theme
                            text: typeRow.modelData.label
                            checked: cleanup.selected.includes(typeRow.modelData.key)
                            Layout.fillWidth: true
                            onToggled: {
                                const key = typeRow.modelData.key
                                cleanup.selected = checked
                                    ? [...cleanup.selected, key]
                                    : cleanup.selected.filter(selectedKey => selectedKey !== key)
                                cleanup.selectionError = ""
                            }
                        }
                        Rectangle {
                            objectName: "cleanupImportant_" + typeRow.modelData.key
                            visible: typeRow.modelData.important
                            implicitWidth: flag.implicitWidth + 14
                            implicitHeight: 21
                            radius: 6
                            color: cleanup.theme.dangerWash
                            UiText {
                                id: flag
                                theme: cleanup.theme
                                text: "重要"
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                color: theme.danger
                                anchors.centerIn: parent
                            }
                        }
                    }
                }
            },
            UiText {
                theme: cleanup.theme
                text: cleanup.selectionError || "本次运行日志和待继续导出的装备任务会保留。"
                color: cleanup.selectionError ? theme.danger : theme.muted
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
        ]
        footer: RowLayout {
            Item { Layout.fillWidth: true }
            ActionButton {
                theme: cleanup.theme
                text: "取消"
                Layout.bottomMargin: 12
                onClicked: chooser.reject()
            }
            ActionButton {
                objectName: "reviewCleanupButton"
                theme: cleanup.theme
                text: "下一步"
                appearance: "primary"
                enabled: cleanup.selected.length > 0 && !cleanup.toolbox.busy
                Layout.rightMargin: 14
                Layout.bottomMargin: 12
                onClicked: {
                    cleanup.summary = cleanup.toolbox.previewCleanup(cleanup.selected, "")
                    cleanup.selectionError = cleanup.summary.error || ""
                    if (!cleanup.selectionError) {
                        cleanup.showReviewWhenClosed = true
                        chooser.close()
                    }
                }
            }
        }
    }

    ConfirmationDialog {
        id: review
        objectName: "cleanupConfirmationDialog"
        theme: cleanup.theme
        toolbox: cleanup.toolbox
        preferredWidth: 510
        title: !cleanup.recordLabel ? "确认清理"
            : cleanup.summary.scoreCount > 1 || cleanup.summary.recordCount > 1 ? "删除所选记录？"
            : cleanup.summary.scores ? "删除这条装备评分？" : "删除这局刷取？"
        onOpened: {
            cancel.forceActiveFocus(Qt.TabFocusReason)
            caution.begin()
        }
        onAboutToHide: caution.stop()

        CountdownTimer { id: caution }
        body: [
            UiText {
                theme: cleanup.theme
                text: cleanup.recordLabel || (cleanup.summary.types || []).join("、")
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                objectName: "cleanupEstimatedSize"
                theme: cleanup.theme
                text: "预计释放约 " + (cleanup.summary.size || "0 B") + " · "
                    + (cleanup.summary.fileCount || 0) + " 个文件"
                    + (cleanup.summary.recordCount ? " · " + cleanup.summary.recordCount + " 条刷取记录" : "")
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                theme: cleanup.theme
                visible: cleanup.summary.exports === true
                text: "删除装备导出会移除对应的 gear.txt 和快捷方式。要再次使用这些数据评分，需要重新获取装备。"
                color: theme.danger
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                theme: cleanup.theme
                visible: cleanup.summary.history === true
                text: "删除刷取记录后，所选局及其排障文件会移出历史，累计统计和运势会重新计算。"
                color: theme.danger
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                theme: cleanup.theme
                text: cleanup.summary.scores && cleanup.recordLabel
                    ? "所选记录的原图、分数和战力代码将从本机删除，分数走势会随之更新。删除后无法恢复。"
                    : cleanup.summary.scores
                    ? "删除百里评分数据会移除本地评分原图和战力代码记录，删除后无法恢复。"
                    : "删除后无法恢复。"
                color: cleanup.summary.important ? theme.danger : theme.muted
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                theme: cleanup.theme
                visible: cleanup.reviewError.length > 0
                text: cleanup.reviewError
                color: theme.danger
                Accessible.role: Accessible.AlertMessage
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
        ]
        footer: RowLayout {
            UiText {
                theme: cleanup.theme
                text: caution.secondsRemaining > 0 ? caution.secondsRemaining + " 秒后可确认" : ""
                color: theme.muted
                font.pixelSize: 12
                Layout.fillWidth: true
                Layout.leftMargin: 20
                Layout.bottomMargin: 12
            }
            ActionButton {
                id: cancel
                theme: cleanup.theme
                text: "取消"
                Layout.bottomMargin: 12
                onClicked: review.reject()
            }
            ActionButton {
                objectName: "confirmCleanupButton"
                theme: cleanup.theme
                text: "确认删除"
                appearance: "danger"
                enabled: caution.secondsRemaining === 0 && !cleanup.reviewError && !cleanup.toolbox.busy
                Layout.rightMargin: 14
                Layout.bottomMargin: 12
                onClicked: {
                    cleanup.reviewError = cleanup.toolbox.executeCleanup()
                    if (!cleanup.reviewError) {
                        review.accept()
                        if (cleanup.recordLabel)
                            cleanup.recordsDeleted()
                    }
                }
            }
        }
    }
}
