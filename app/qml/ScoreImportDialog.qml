import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Item {
    id: panel
    required property Theme theme
    required property var toolbox
    required property var scorer
    readonly property var importer: scorer?.importer || null
    readonly property var state: importer?.state || ({})
    readonly property string phase: state.phase || "idle"
    readonly property bool working: phase === "scanning" || phase === "importing"
    readonly property bool hasImages: (state.rows || []).some(row => row.kind === "image")
    readonly property bool hasGear: {
        const currentRevision = revision
        for (let i = 0; i < drafts.count; ++i)
            if (drafts.get(i).chosen && drafts.get(i).kind === "gear")
                return true
        return false
    }
    property int revision: 0
    readonly property int chosenCount: {
        const currentRevision = revision
        let count = 0
        for (let i = 0; i < drafts.count; ++i)
            if (drafts.get(i).chosen) count++
        return count
    }
    property string error: ""
    property int issueIndex: -1
    property string issueField: ""
    property var orderPlan: []
    property var expandedOrderGroups: ({})
    readonly property bool showsOrders: orderPlan.some(entry => entry.multiple && expandedOrderGroups[entry.group])
    signal scoreRequested(var urls, var gearTimes)
    signal gearFolderRequested()

    function countDateCandidates(field) {
        const currentRevision = revision
        let count = 0
        for (let i = 0; i < drafts.count; ++i) {
            const row = drafts.get(i)
            if (row.chosen && row.kind === "image" && !row.date.trim() && row[field])
                count++
        }
        return count
    }

    function fillFileDates(field, label) {
        for (let i = 0; i < drafts.count; ++i) {
            const row = drafts.get(i)
            if (row.chosen && row.kind === "image" && !row.date.trim() && row[field]) {
                const day = row[field].slice(0, 10)
                drafts.setProperty(i, "date", row.month ? day.slice(0, 7) : day)
                drafts.setProperty(i, "dateSource", label)
            }
        }
        revision++
        error = ""
        updateOrderPlan()
        dateConfirm.close()
    }

    component ImportField: TextField {
        id: field
        implicitHeight: 34
        leftPadding: 8
        rightPadding: 8
        color: panel.theme.ink
        placeholderTextColor: panel.theme.muted
        selectedTextColor: panel.theme.accentInk
        selectionColor: panel.theme.accent
        background: Rectangle {
            radius: 7
            color: panel.theme.surface
            border.color: field.activeFocus ? panel.theme.accent : panel.theme.line
        }
    }

    function start() {
        if (!importer || working)
            return
        importer.reset()
        drafts.clear()
        orderPlan = []
        expandedOrderGroups = ({})
        error = ""
        issueIndex = -1
        issueField = ""
        guide.open()
    }

    function updateDrafts() {
        if (phase !== "preview" || drafts.count)
            return
        for (const row of state.rows || []) {
            drafts.append({kind: row.kind, name: row.name, date: row.date, order: row.order,
                          prefix: row.prefix,
                          month: row.date.split("-").length === 2, chosen: true, count: row.count,
                          local: row.local, thumbnail: row.thumbnail.toString(),
                          modifiedAt: row.modifiedAt, createdAt: row.createdAt, dateSource: ""})
        }
    }

    function selectSource(url, folder) {
        drafts.clear()
        orderPlan = []
        expandedOrderGroups = ({})
        error = ""
        issueIndex = -1
        issueField = ""
        importer.preview(url, folder)
    }

    function draftEdits() {
        const edits = []
        for (let i = 0; i < drafts.count; ++i) {
            const row = drafts.get(i)
            const matchesPrecision = row.date.trim().split("-").length === (row.month ? 2 : 3)
            edits.push({selected: row.chosen, kind: row.kind, date: matchesPrecision ? row.date : "",
                        order: row.order, prefix: row.prefix})
        }
        return edits
    }

    function updateOrderPlan() {
        const plan = importer.orderPreview(draftEdits())
        const expanded = Object.assign({}, expandedOrderGroups)
        for (const entry of plan) {
            if (entry.prompt)
                expanded[entry.group] = true
        }
        expandedOrderGroups = expanded
        orderPlan = plan
    }

    function editDraft(index, field, value) {
        drafts.setProperty(index, field, value)
        if (field === "date")
            drafts.setProperty(index, "dateSource", "")
        revision++
        error = ""
        updateOrderPlan()
    }

    function showIssue(issue) {
        error = issue.message || ""
        issueIndex = issue.index ?? -1
        issueField = issue.field || ""
        if (issueIndex < 0)
            return
        Qt.callLater(() => {
            if (panel.phase !== "preview" || panel.issueIndex < 0)
                return
            previewList.forceLayout()
            previewList.positionViewAtIndex(panel.issueIndex, ListView.Center)
            previewList.forceLayout()
            previewList.itemAtIndex(panel.issueIndex)?.focusField(panel.issueField)
        })
    }

    function commit(scoring) {
        showIssue(importer.commit(draftEdits(), scoring))
    }

    function complete() {
        const result = state.result || ({})
        if (state.autoScore && (result.gearUrls || []).length)
            scoreRequested(result.gearUrls, result.gearTimes || [])
        guide.close()
    }

    Connections {
        target: panel.importer
        function onChanged() {
            panel.updateDrafts()
            if (panel.phase === "preview") {
                panel.updateOrderPlan()
                if (panel.state.error)
                    panel.showIssue(panel.state.issue?.message ? panel.state.issue : {message: panel.state.error})
            }
            if (panel.phase === "done" && panel.state.autoScore
                    && (panel.state.result?.gearUrls || []).length && !panel.state.result.failures.length)
                Qt.callLater(panel.complete)
        }
    }
    ListModel { id: drafts }

    FileDialog {
        id: filePicker
        objectName: "scoreImportFilePicker"
        title: "选择一张评分图或一个 Gear 文件"
        fileMode: FileDialog.OpenFile
        nameFilters: ["评分图和 Gear (*.jpg *.jpeg *.png *.webp *.txt *.json)"]
        onAccepted: panel.selectSource(selectedFile, false)
    }

    FolderDialog {
        id: folderPicker
        objectName: "scoreImportFolderPicker"
        title: "选择包含评分图或 Gear 的文件夹"
        onAccepted: panel.selectSource(selectedFolder, true)
    }

    ConfirmationDialog {
        id: dateConfirm
        objectName: "scoreImportUseFileDates"
        theme: panel.theme
        toolbox: panel.toolbox
        preferredWidth: 530
        title: "用文件日期补填评分日期？"
        onAboutToShow: originalsConfirmed.checked = false
        body: [
            UiText {
                theme: panel.theme
                text: "工具箱会读取每张已勾选图片自己的文件日期，只补填空白的评分日期。填入后仍可修改或清空。"
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            },
            UiText {
                theme: panel.theme
                text: "建议只用于从百里直接保存的原图。经转发、从其他来源下载、压缩或重新保存的图片，文件日期可能已经改变，建议手动填写。"
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.logWarning
            },
            HistoryToggle {
                id: originalsConfirmed
                objectName: "scoreImportConfirmOriginals"
                theme: panel.theme
                text: "我已确认要补填的评分图是原图"
                Layout.fillWidth: true
            }
        ]
        footer: RowLayout {
            Item { Layout.fillWidth: true }
            ActionButton {
                theme: panel.theme
                appearance: "link"
                text: "取消"
                Layout.bottomMargin: 12
                onClicked: dateConfirm.close()
            }
            ActionButton {
                theme: panel.theme
                text: "用创建日期"
                enabled: originalsConfirmed.checked && panel.countDateCandidates("createdAt") > 0
                Layout.bottomMargin: 12
                onClicked: panel.fillFileDates("createdAt", "文件创建日期")
            }
            ActionButton {
                objectName: "scoreImportUseModifiedDate"
                theme: panel.theme
                appearance: "primary"
                text: "用修改日期"
                enabled: originalsConfirmed.checked && panel.countDateCandidates("modifiedAt") > 0
                Layout.rightMargin: 14
                Layout.bottomMargin: 12
                onClicked: panel.fillFileDates("modifiedAt", "文件修改日期")
            }
        }
    }

    ConfirmationDialog {
        id: guide
        objectName: "scoreImportDialog"
        title: panel.phase === "preview" && panel.hasImages ? "核对文件与日期" : "导入评分图或 Gear"
        theme: panel.theme
        toolbox: panel.toolbox
        preferredWidth: 760
        closePolicy: panel.working ? Popup.NoAutoClose : Popup.CloseOnEscape
        body: [
            UiText {
                theme: panel.theme
                visible: panel.phase === "idle"
                text: "选择一个文件，或选择包含评分图或 Gear 的文件夹。评分图会导入历史，Gear 可以存入装备目录或直接用于评分。"
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            },
            Rectangle {
                visible: panel.phase === "idle"
                Layout.fillWidth: true
                implicitHeight: examples.implicitHeight + 20
                radius: 9
                color: panel.theme.chrome
                border.color: panel.theme.line
                ColumnLayout {
                    id: examples
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 4
                    UiText {
                        theme: panel.theme
                        text: "提前给评分图命名（可选）"
                        font.weight: Font.DemiBold
                    }
                    UiText {
                        theme: panel.theme
                        text: "用评分日期给图片命名，工具箱会在预览中填好日期。"
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                    }
                    GridLayout {
                        columns: width >= 470 ? 2 : 1
                        Layout.fillWidth: true
                        columnSpacing: 12
                        rowSpacing: 3
                        UiText { theme: panel.theme; text: "2026-4-4.jpg"; color: theme.accent }
                        UiText { theme: panel.theme; text: "记录到 2026 年 4 月 4 日"; color: theme.muted }
                        UiText { theme: panel.theme; text: "2026-4.png"; color: theme.accent }
                        UiText { theme: panel.theme; text: "只记录到 2026 年 4 月"; color: theme.muted }
                        UiText { theme: panel.theme; text: "朋友A_2026-4_2.png"; color: theme.accent }
                        UiText {
                            theme: panel.theme
                            text: "前缀为「朋友A」，同月顺序编号为 2"
                            color: theme.muted
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                        }
                    }
                    UiText {
                        theme: panel.theme
                        text: "前缀和顺序编号均可省略。文件名省略日期时，可在预览中补填。"
                        color: theme.muted
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                    }
                }
            },
            UiText {
                theme: panel.theme
                visible: panel.phase === "idle"
                text: "Gear 可保留原文件名。评分图导入后，工具箱会在本机识别分数。"
                color: theme.muted
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            },
            RowLayout {
                Layout.fillWidth: true
                visible: panel.phase === "idle"
                ActionButton {
                    objectName: "chooseScoreImportFile"
                    theme: panel.theme
                    glyph: "file"
                    text: "选择文件"
                    onClicked: filePicker.open()
                }
                ActionButton {
                    objectName: "chooseScoreImportFolder"
                    theme: panel.theme
                    glyph: "folder"
                    text: "选择文件夹"
                    onClicked: folderPicker.open()
                }
            },
            UiText {
                theme: panel.theme
                visible: panel.working
                text: panel.phase === "scanning" ? "正在读取所选文件…" : "正在复制所选文件…"
            },
            LoadingProgress {
                visible: panel.working
                theme: panel.theme
                indeterminate: true
                Layout.fillWidth: true
            },
            UiText {
                objectName: "scoreImportDateInstructions"
                theme: panel.theme
                visible: panel.phase === "preview" && panel.hasImages
                text: "勾选要导入的文件并核对评分日期。按天填写年-月-日，按月填写年-月。可加前缀区分自己和朋友的记录。"
                color: theme.muted
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            },
            UiText {
                objectName: "scoreImportOrderInstructions"
                theme: panel.theme
                visible: panel.phase === "preview" && panel.showsOrders
                text: "同组有多条同日或同月记录时，请填写实际先后顺序。较早的记录填较小的数字。"
                color: theme.muted
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            },
            RowLayout {
                visible: panel.phase === "preview"
                Layout.fillWidth: true
                ActionButton {
                    objectName: "toggleAllScoreImports"
                    theme: panel.theme
                    appearance: "link"
                    text: panel.chosenCount === drafts.count ? "取消全选" : "全选"
                    onClicked: {
                        const choose = panel.chosenCount !== drafts.count
                        for (let i = 0; i < drafts.count; ++i)
                            drafts.setProperty(i, "chosen", choose)
                        panel.issueIndex = -1
                        panel.issueField = ""
                        panel.error = ""
                        panel.revision++
                        panel.updateOrderPlan()
                    }
                }
                UiText {
                    theme: panel.theme
                    color: theme.muted
                    text: "已选 " + panel.chosenCount + " / " + drafts.count
                }
                Item { Layout.fillWidth: true }
                ActionButton {
                    objectName: "scoreImportFillFileDates"
                    theme: panel.theme
                    appearance: "link"
                    visible: panel.hasImages
                        && (panel.countDateCandidates("modifiedAt") > 0 || panel.countDateCandidates("createdAt") > 0)
                    text: "用文件日期补填"
                    onClicked: dateConfirm.open()
                }
            },
            ListView {
                id: previewList
                objectName: "scoreImportDrafts"
                visible: panel.phase === "preview"
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(310, drafts.count * 99 + (panel.showsOrders ? 38 : 0))
                model: drafts
                spacing: 5
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                acceptedButtons: Qt.NoButton
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                delegate: Rectangle {
                    id: draft
                    required property int index
                    required property string kind
                    required property string name
                    required property string date
                    required property string order
                    required property string prefix
                    required property bool month
                    required property bool chosen
                    required property int count
                    required property bool local
                    required property string thumbnail
                    required property string modifiedAt
                    required property string createdAt
                    required property string dateSource
                    readonly property var placement: panel.orderPlan[index] || ({})
                    readonly property bool showOrder: (panel.issueIndex === index && panel.issueField === "order")
                        || (!!placement.multiple && !!panel.expandedOrderGroups[placement.group])
                    width: previewList.width - 9
                    height: Math.max(kind === "image" ? 90 : 65, rowFields.implicitHeight + 14)
                    radius: 9
                    color: panel.theme.chrome
                    border.color: panel.theme.line

                    function focusField(field) {
                        const control = field === "order" ? orderEntry : field === "prefix" ? prefixEntry : dateEntry
                        if (control.visible) {
                            control.forceActiveFocus(Qt.OtherFocusReason)
                            control.selectAll()
                        }
                    }

                    RowLayout {
                        id: rowFields
                        anchors.fill: parent
                        anchors.margins: 7
                        spacing: 8
                        HistoryToggle {
                            theme: panel.theme
                            checked: draft.chosen
                            Accessible.name: "导入 " + draft.name
                            onToggled: panel.editDraft(draft.index, "chosen", checked)
                        }
                        Image {
                            visible: draft.kind === "image"
                            source: draft.thumbnail
                            sourceSize: Qt.size(44, 53)
                            Layout.preferredWidth: 40
                            Layout.preferredHeight: 53
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                        }
                        Icon {
                            visible: draft.kind === "gear"
                            name: "file"
                            color: panel.theme.accent
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 88
                            spacing: 3
                            UiText {
                                theme: panel.theme
                                text: draft.name
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                                AppHint {
                                    theme: panel.theme
                                    active: fileHover.hovered && parent.truncated
                                    text: parent.text
                                }
                                HoverHandler { id: fileHover }
                            }
                            UiText {
                                theme: panel.theme
                                visible: draft.kind === "gear"
                                text: draft.count + " 件装备" + (draft.local ? " · 已在装备库" : "")
                                    + ((draft.modifiedAt || draft.createdAt) ? " · 装备数据时间 "
                                        + (draft.modifiedAt || draft.createdAt).slice(0, 16).replace("T", " ") : "")
                                color: theme.muted
                                font.pixelSize: 12
                            }
                            GridLayout {
                                Layout.fillWidth: true
                                visible: draft.kind === "image"
                                columns: width >= 430 ? 2 : 1
                                columnSpacing: 10
                                rowSpacing: 6
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3
                                    UiText {
                                        theme: panel.theme
                                        color: theme.muted
                                        text: "评分日期" + (draft.dateSource ? " · " + draft.dateSource : "")
                                        font.pixelSize: 12
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        ActionButton {
                                            theme: panel.theme
                                            appearance: "segment"
                                            text: "按天"
                                            selected: !draft.month
                                            onClicked: panel.editDraft(draft.index, "month", false)
                                        }
                                        ActionButton {
                                            theme: panel.theme
                                            appearance: "segment"
                                            text: "按月"
                                            selected: draft.month
                                            onClicked: {
                                                drafts.setProperty(draft.index, "month", true)
                                                const parts = draft.date.split("-")
                                                if (parts.length === 3)
                                                    panel.editDraft(draft.index, "date", parts.slice(0, 2).join("-"))
                                            }
                                        }
                                        ImportField {
                                            id: dateEntry
                                            objectName: "scoreImportDate" + draft.index
                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 135
                                            maximumLength: draft.month ? 7 : 10
                                            text: draft.date
                                            placeholderText: draft.month ? "如 2026-4" : "如 2026-4-4"
                                            Accessible.name: "评分日期"
                                            onTextEdited: panel.editDraft(draft.index, "date", text)
                                        }
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3
                                    UiText {
                                        theme: panel.theme
                                        text: "记录前缀（可选）"
                                        color: theme.muted
                                        font.pixelSize: 12
                                    }
                                    ImportField {
                                        id: prefixEntry
                                        objectName: "scoreImportPrefix" + draft.index
                                        Layout.fillWidth: true
                                        maximumLength: 32
                                        text: draft.prefix
                                        placeholderText: "如 自己、朋友 A"
                                        Accessible.name: "记录前缀"
                                        onTextEdited: panel.editDraft(draft.index, "prefix", text)
                                    }
                                }
                                RowLayout {
                                    visible: draft.showOrder
                                    Layout.columnSpan: parent.columns
                                    Layout.fillWidth: true
                                    spacing: 6
                                    UiText { theme: panel.theme; color: theme.muted; text: "顺序编号"; font.pixelSize: 12 }
                                    ImportField {
                                        id: orderEntry
                                        objectName: "scoreImportOrder" + draft.index
                                        Layout.preferredWidth: 86
                                        text: draft.order
                                        placeholderText: "如 1"
                                        inputMethodHints: Qt.ImhDigitsOnly
                                        validator: RegularExpressionValidator { regularExpression: /[0-9]{0,2}/ }
                                        Accessible.name: "顺序编号"
                                        onTextEdited: panel.editDraft(draft.index, "order", text)
                                    }
                                    UiText {
                                        theme: panel.theme
                                        text: draft.placement.conflict ? "该编号已占用，请换一个。"
                                            : (draft.month ? "同月已有多条记录，请填写先后顺序。"
                                                           : "同一天已有多条记录，请填写先后顺序。")
                                        color: draft.placement.conflict ? theme.danger : theme.muted
                                        font.pixelSize: 12
                                        wrapMode: Text.Wrap
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                        }
                    }
                }
            },
            UiText {
                theme: panel.theme
                visible: panel.phase === "preview" && panel.hasGear
                text: "「仅导入」将 Gear 存入装备目录。「导入并评分」还会把所选 Gear 逐个提交给百里评分。"
                color: theme.muted
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            },
            UiText {
                theme: panel.theme
                visible: panel.phase === "preview" && !!panel.scorer?.busy
                text: "当前评分完成后即可导入。"
                color: theme.muted
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            },
            UiText {
                theme: panel.theme
                visible: !!panel.state.skipped && (panel.phase === "preview" || panel.phase === "idle")
                text: "跳过 " + panel.state.skipped + " 个重复或无法读取的文件。"
                color: theme.muted
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            },
            UiText {
                theme: panel.theme
                visible: panel.phase === "done"
                text: "已导入 " + (panel.state.result?.images || 0) + " 张评分图、"
                    + (panel.state.result?.gears || 0) + " 个 Gear。重复 "
                    + (panel.state.result?.duplicates || 0) + " 个。"
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            },
            UiText {
                theme: panel.theme
                visible: panel.phase === "done" && !!panel.state.result?.failures.length
                text: "以下文件未能导入，可重新选择后重试。\n" + (panel.state.result?.failures || []).join("、")
                color: theme.danger
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            },
            UiText {
                objectName: "scoreImportError"
                theme: panel.theme
                visible: !!text
                text: panel.error || (panel.phase === "idle" ? panel.state.error : "") || ""
                color: theme.danger
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                Accessible.role: Accessible.AlertMessage
            }
        ]
        footer: RowLayout {
            ActionButton {
                theme: panel.theme
                text: "打开装备目录"
                appearance: "link"
                visible: panel.phase === "done" && !!panel.state.result?.gearUrls.length
                Layout.leftMargin: 14
                Layout.bottomMargin: 12
                onClicked: panel.gearFolderRequested()
            }
            Item { Layout.fillWidth: true }
            ActionButton {
                theme: panel.theme
                text: panel.phase === "done" ? "关闭" : "取消"
                visible: !panel.working
                Layout.bottomMargin: 12
                Layout.rightMargin: panel.phase === "idle" || panel.phase === "done"
                    && !panel.state.autoScore ? 14 : 0
                onClicked: guide.close()
            }
            ActionButton {
                objectName: "confirmLocalScoreImport"
                theme: panel.theme
                text: panel.hasGear ? "仅导入" : "导入所选"
                appearance: panel.hasGear && panel.scorer?.available ? "secondary" : "primary"
                visible: panel.phase === "preview"
                enabled: panel.chosenCount > 0 && !panel.scorer?.busy
                Layout.bottomMargin: 12
                Layout.rightMargin: panel.hasGear && panel.scorer?.available ? 0 : 14
                onClicked: panel.commit(false)
            }
            ActionButton {
                objectName: "confirmOnlineScoreImport"
                theme: panel.theme
                text: panel.phase === "done" ? "评分已导入的 Gear" : "导入并评分"
                appearance: "primary"
                visible: !!panel.scorer?.available && (panel.phase === "preview" && panel.hasGear
                    || panel.phase === "done" && panel.state.autoScore && !!panel.state.result?.gearUrls.length)
                enabled: !panel.toolbox.busy && !panel.scorer?.busy
                Layout.rightMargin: 14
                Layout.bottomMargin: 12
                onClicked: panel.phase === "done" ? panel.complete() : panel.commit(true)
            }
        }
    }
}
