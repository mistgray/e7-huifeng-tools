import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Item {
    id: page
    required property Theme theme
    required property var history
    required property var toolbox
    required property real viewportHeight
    signal bookmarksRequested(bool keyboardFocus)
    signal importRequested()
    property bool showGuideExample: false
    property string selectedKey: ""
    property string saveKey: ""
    property string baselineToReveal: ""
    property string error: ""
    property bool editing: false
    property var editFields: []
    property var edits: ({})
    property bool restoring: false
    property string editDate: ""
    property string editOrder: ""
    property string editPrefix: ""
    property string editGearTime: ""
    property Item firstEditor: null
    readonly property bool hasCandidates: editFields.some(field => !!field.candidate)
    readonly property var state: history.overview
    readonly property bool compact: width < 780
    readonly property bool sectionMoving: sectionContent.moving
    readonly property var record: state.count ? history.visibleRecord(selectedKey) : null
    readonly property bool summary: !selectedKey
    readonly property bool hasFolders: !!state.folders?.length
    readonly property bool showEditOrder: !!record?.isLocal && (!!editOrder
        || history.hasLocalPeers(selectedKey, editDate, editPrefix))

    objectName: "gearScoreHistoryPage"
    implicitHeight: Math.max(viewportHeight, panel.implicitHeight)
    Component.onCompleted: history.prepare()

    component LocalTag: Rectangle {
        implicitWidth: localLabel.implicitWidth + 10
        implicitHeight: 18
        radius: 5
        color: page.theme.raised
        UiText {
            id: localLabel
            anchors.centerIn: parent
            theme: page.theme
            text: "本地"
            color: theme.muted
            font.pixelSize: 11
        }
    }

    component RecordField: TextField {
        id: fieldInput
        Layout.fillWidth: true
        Layout.preferredHeight: 38
        leftPadding: 9
        rightPadding: 9
        color: page.theme.ink
        placeholderTextColor: page.theme.muted
        selectedTextColor: page.theme.accentInk
        selectionColor: page.theme.accent
        background: Rectangle {
            color: page.theme.chrome
            radius: 8
            border.color: fieldInput.activeFocus ? page.theme.accent : page.theme.line
        }
    }

    function focusFirst() { focusSectionTab() }
    function focusSectionTab() { tabs.focusActive() }
    function revealSection(direction) { sectionContent.enter(direction) }

    function stopPointerScroll() {
        if (records.moving)
            records.cancelFlick()
        if (overview.moving)
            overview.cancelFlick()
    }

    function select(key) {
        baselineToReveal = ""
        if (selectedKey === key)
            return
        selectedKey = key
        editing = false
        error = ""
        overview.contentY = 0
    }

    function selectFolder(key) {
        select("")
        overview.contentY = 0
        error = history.showFolder(key)
        records.positionViewAtBeginning()
    }

    function changeBaseline(key) {
        error = history.setBaseline(key)
        if (error)
            return
        if (!key) {
            baselineToReveal = ""
            if (summary)
                overview.contentY = 0
            return
        }
        select("")
        baselineToReveal = key
        Qt.callLater(page.revealComparison)
    }

    function revealComparison() {
        if (!baselineToReveal || !summary || state.baselineId !== baselineToReveal || !comparisonCard.visible)
            return
        if (comparisonCard.y <= 0 || Math.abs(comparisonCard.height - comparisonCard.implicitHeight) > 1
                || overview.contentHeight < comparisonCard.y + comparisonCard.height)
            return
        baselineToReveal = ""
        overview.cancelFlick()
        overview.contentY = Math.max(0, Math.min(comparisonCard.y, overview.contentHeight - overview.height))
    }

    function startReview() {
        if (!record)
            return
        select(record.id)
        restoring = false
        editFields = record.fields
        edits = ({})
        editDate = record.localDate || ""
        editOrder = record.localOrder || ""
        editPrefix = record.localPrefix || ""
        editGearTime = record.gearTime || ""
        useCandidates.checked = false
        error = ""
        editing = true
        Qt.callLater(() => {
            if (page.editing) {
                const first = page.record.isLocal ? localDateEntry
                    : page.record.isGearScore ? gearTimeEntry : page.firstEditor
                first?.forceActiveFocus(Qt.TabFocusReason)
                if (first)
                    page.revealFocus(first)
            }
        })
    }

    function saveReview() {
        const values = Object.assign({}, edits)
        if (useCandidates.checked) {
            for (const field of editFields) {
                if (field.candidate && values[field.key] === undefined)
                    values[field.key] = field.candidate
            }
        }
        if (record.isLocal)
            error = history.updateLocalRecord(selectedKey, values, editDate, editOrder, editPrefix, restoring)
        else if (record.isGearScore)
            error = history.updateGearRecord(selectedKey, values, editGearTime, restoring)
        else
            error = history.updateScores(selectedKey, values, restoring)
        if (!error)
            closeReview()
    }

    function closeReview() {
        editing = false
        error = ""
        overview.contentY = 0
    }

    function revealFocus(control) {
        let ancestor = control
        while (ancestor && ancestor !== overview.contentItem)
            ancestor = ancestor.parent
        if (!ancestor || control.height + 12 > overview.height)
            return
        const y = control.mapToItem(overview.contentItem, 0, 0).y
        if (y < overview.contentY + 6)
            overview.contentY = Math.max(0, y - 6)
        else if (y + control.height > overview.contentY + overview.height - 6)
            overview.contentY = Math.max(0, Math.min(overview.contentHeight - overview.height,
                                                      y + control.height - overview.height + 6))
    }

    function openImage() { error = history.openImage(record.id) }

    function saveImage() {
        if (record) {
            saveKey = record.id
            saveDialog.selectedFile = history.suggestedFile(saveKey)
            saveDialog.defaultSuffix = saveDialog.selectedFile.toString().split(".").pop()
            saveDialog.open()
        }
    }

    Connections {
        target: page.history
        function onChanged() {
            if (page.selectedKey && !page.history.visibleRecord(page.selectedKey).id)
                page.select("")
        }
    }

    FileDialog {
        id: saveDialog
        objectName: "saveGearScoreImageDialog"
        title: "另存百里评分原图"
        fileMode: FileDialog.SaveFile
        nameFilters: ["所有文件 (*)"]
        onAccepted: page.error = page.history.saveImage(page.saveKey, selectedFile)
    }

    HistoryRecordMenu {
        id: recordMenu
        objectName: "gearScoreRecordMenu"
        theme: page.theme

        MenuItem {
            id: editRecordItem
            objectName: "editGearScoreRecord"
            text: "编辑"
            contentItem: UiText {
                theme: page.theme
                text: editRecordItem.text
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: 6
                color: editRecordItem.highlighted ? page.theme.raised : "transparent"
            }
            onTriggered: {
                const key = recordMenu.record?.id
                if (key) {
                    page.select(key)
                    page.startReview()
                }
            }
        }

        MenuItem {
            id: baselineItem
            objectName: "toggleGearScoreBaseline"
            text: recordMenu.record?.id === page.state.baselineId ? "取消对比基准" : "设为对比基准"
            contentItem: UiText {
                theme: page.theme
                text: baselineItem.text
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: 5
                color: baselineItem.highlighted ? page.theme.raised : "transparent"
            }
            onTriggered: {
                const key = recordMenu.record?.id
                if (key)
                    page.changeBaseline(page.state.baselineId === key ? "" : key)
            }
        }

        MenuItem {
            id: folderItem
            objectName: "moveGearScoreRecord"
            text: "移到文件夹"
            contentItem: UiText { theme: page.theme; text: folderItem.text; verticalAlignment: Text.AlignVCenter }
            background: Rectangle { radius: 5; color: folderItem.highlighted ? page.theme.raised : "transparent" }
            onTriggered: folderDialog.choose(recordMenu.record)
        }
        MenuItem {
            id: selectItem
            objectName: "selectManyGearScoreRecords"
            text: "多选"
            contentItem: UiText { theme: page.theme; text: selectItem.text; verticalAlignment: Text.AlignVCenter }
            background: Rectangle { radius: 5; color: selectItem.highlighted ? page.theme.raised : "transparent" }
            onTriggered: selection.start(recordMenu.record.id)
        }
        MenuItem {
            id: deleteItem
            objectName: "deleteGearScoreRecord"
            text: "删除"
            enabled: !page.toolbox.busy
            contentItem: UiText {
                theme: page.theme
                text: deleteItem.text
                color: deleteItem.enabled ? theme.danger : theme.muted
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: 5
                color: deleteItem.highlighted ? page.theme.dangerWash : "transparent"
            }
            onTriggered: page.error = cleanup.reviewScore(recordMenu.record)
        }
    }

    CleanupDialog {
        id: cleanup
        theme: page.theme
        toolbox: page.toolbox
        onRecordsDeleted: selection.clear()
    }

    ScoreFolderDialog {
        id: folderDialog
        theme: page.theme
        toolbox: page.toolbox
        history: page.history
    }

    Rectangle {
        readonly property point position: page.mapFromItem(null, folderBar.dragScene.x, folderBar.dragScene.y)
        visible: !!folderBar.dragKey
        z: 3
        x: Math.max(0, Math.min(page.width - width, position.x + 12))
        y: Math.max(0, Math.min(page.height - height, position.y + 12))
        width: Math.min(190, dragText.implicitWidth + 16)
        height: dragText.implicitHeight + 12
        radius: 7
        color: page.theme.surface
        border.color: page.theme.accent
        UiText {
            id: dragText
            anchors.fill: parent
            anchors.margins: 6
            theme: page.theme
            text: folderBar.dragLabel
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
        }
    }

    ColumnLayout {
        id: panel
        anchors.fill: parent
        spacing: page.compact ? 12 : 16

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            PageHeading {
                theme: page.theme
                title: "历史记录"
                summary: ""
            }
            HistorySectionSwitch {
                id: tabs
                theme: page.theme
                section: "scores"
                onRequested: (section, keyboardFocus) => {
                    if (section === "bookmarks")
                        page.bookmarksRequested(keyboardFocus)
                }
            }
            Item { Layout.fillWidth: true }
            ActionButton {
                theme: page.theme
                appearance: "link"
                text: "打开图库"
                onClicked: page.error = page.history.openGallery()
            }
            ActionButton {
                objectName: "openScoreImport"
                theme: page.theme
                appearance: "link"
                text: "导入评分图 / Gear"
                onClicked: page.importRequested()
            }
        }

        UiText {
            Layout.fillWidth: true
            theme: page.theme
            text: page.error
            visible: !!text
            color: theme.danger
            wrapMode: Text.Wrap
            Accessible.role: Accessible.AlertMessage
        }

        HistoryContent {
            id: sectionContent
            theme: page.theme
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: page.compact ? 12 : 18

            Rectangle {
                objectName: "gearScoreHistorySidebar"
                Layout.preferredWidth: page.compact ? 180 : 234
                Layout.fillHeight: true
                Layout.preferredHeight: 235
                color: page.theme.chrome
                border.color: page.theme.line
                radius: 14

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: page.compact ? 10 : 12
                    spacing: 8

                    ActionButton {
                        objectName: "gearScoreOverview"
                        visible: !page.hasFolders
                        Layout.fillWidth: true
                        theme: page.theme
                        appearance: "segment"
                        text: "评分总览"
                        glyph: "overview"
                        outlined: !selected
                        selected: page.summary
                        onClicked: page.select("")
                    }
                    ScoreFolderSidebar {
                        id: folderBar
                        objectName: "scoreFolderSidebar"
                        Layout.fillWidth: true
                        theme: page.theme
                        state: page.state
                        selectionActive: selection.active
                        onFolderRequested: key => page.selectFolder(key)
                        onNewRequested: folderDialog.createFolder()
                        onPrefixRequested: folderDialog.previewPrefixes()
                        onRenameRequested: folder => folderDialog.renameFolder(folder)
                        onRecordDropped: (key, target) => page.error = page.history.moveScoreToFolder(key, target)
                        onFolderDropped: (key, target, after) => page.error = page.history.reorderScoreFolder(key, target, after)
                    }
                    UiText {
                        visible: folderBar.organizing && !selection.active
                        Layout.fillWidth: true
                        theme: page.theme
                        text: "拖动记录归类，拖动文件夹调整顺序。"
                        color: theme.muted
                        font.pixelSize: 11
                        wrapMode: Text.Wrap
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        Layout.rightMargin: 4
                        UiText {
                            theme: page.theme
                            text: "评分记录"
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                            Accessible.role: Accessible.Heading
                        }
                        UiText {
                            theme: page.theme
                            text: page.state.count + " 条"
                            color: theme.muted
                            font.pixelSize: 12
                        }
                    }
                    HistorySelectionBar {
                        id: selection
                        theme: page.theme
                        busy: page.toolbox.busy
                        Layout.fillWidth: true
                        onDeleteRequested: keys => page.error = cleanup.reviewMany("scores", keys)
                    }
                    Rectangle {
                        objectName: "scoreHistoryExample"
                        visible: page.showGuideExample && !page.state.count
                        Layout.fillWidth: true
                        implicitHeight: 67
                        color: page.theme.wash
                        radius: 9
                        Column {
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 5
                            UiText { theme: page.theme; text: "示例 · 主号"; color: theme.muted; font.pixelSize: 12 }
                            UiText { theme: page.theme; text: "2,485 分      ···"; font.weight: Font.DemiBold; font.pixelSize: 17 }
                        }
                    }
                    ListView {
                        id: records
                        objectName: "gearScoreRecordList"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        model: page.history.recordList
                        clip: true
                        spacing: 2
                        currentIndex: -1
                        boundsBehavior: Flickable.StopAtBounds
                        acceptedButtons: folderBar.organizing ? Qt.NoButton : Qt.LeftButton
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                        delegate: HistoryRecordRow {
                            id: row
                            objectName: "gearScoreRecord"
                            required property int index
                            required property var entry
                            theme: page.theme
                            selected: selection.active ? selection.keys.includes(entry.id) : page.selectedKey === entry.id
                            width: records.width - (records.contentHeight > records.height ? 7 : 0)
                            Accessible.name: entry.displayTime + "，"
                                + (entry.scoreText ? entry.scoreText + " 分" : "总分待核对")
                                + (entry.isLocal ? "，本地导入" : "")
                                + (entry.isBaseline ? "，对比基准" : "")
                            onClicked: selection.active ? selection.toggle(entry.id) : page.select(entry.id)
                            onVisualFocusChanged: if (visualFocus) records.positionViewAtIndex(index, ListView.Contain)
                            ScoreFolderDrag {
                                folderPanel: folderBar
                                key: row.entry.id
                                label: row.entry.displayTime + (row.entry.scoreText ? " · " + row.entry.scoreText + " 分" : "")
                            }
                            contentItem: ColumnLayout {
                                spacing: 2
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    HistoryToggle {
                                        visible: selection.active
                                        theme: page.theme
                                        padding: 1
                                        checked: row.selected
                                        Accessible.name: "选择这条评分记录"
                                        onToggled: selection.toggle(row.entry.id)
                                    }
                                    UiText {
                                        theme: page.theme
                                        text: row.entry.displayTime || "时间未知"
                                        font.pixelSize: 12
                                        color: theme.muted
                                        Layout.preferredWidth: implicitWidth
                                        Layout.minimumWidth: 0
                                        elide: Text.ElideRight
                                        AppHint {
                                            theme: page.theme
                                            active: historyLabelHover.hovered && parent.truncated
                                            text: parent.text
                                        }
                                        HoverHandler { id: historyLabelHover }
                                    }
                                    LocalTag { visible: row.entry.isLocal }
                                    Item { Layout.fillWidth: true }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    UiText {
                                        theme: page.theme
                                        text: row.entry.scoreText ? row.entry.scoreText + " 分"
                                            : row.entry.reading ? "正在识别" : "总分待核对"
                                        color: row.entry.scoreText ? theme.ink : theme.muted
                                        font.pixelSize: row.entry.scoreText ? 17 : 12
                                        font.weight: Font.DemiBold
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                    }
                                    Rectangle {
                                        visible: row.entry.isBaseline
                                        implicitWidth: baselineTag.implicitWidth + 10
                                        implicitHeight: 19
                                        radius: 5
                                        color: page.theme.wash
                                        UiText {
                                            id: baselineTag
                                            anchors.centerIn: parent
                                            theme: page.theme
                                            text: "基准"
                                            color: theme.accent
                                            font.pixelSize: 11
                                        }
                                    }
                                    ActionButton {
                                        id: more
                                        objectName: "gearScoreRecordMore" + row.index
                                        theme: page.theme
                                        appearance: "link"
                                        visible: !selection.active
                                        glyph: "more"
                                        selected: recordMenu.expanded && recordMenu.parent === more
                                        implicitWidth: 24
                                        implicitHeight: 22
                                        padding: 0
                                        Accessible.name: "装备评分记录更多操作"
                                        onClicked: recordMenu.toggle(more, row.entry)
                                    }
                                }
                                UiText {
                                    theme: page.theme
                                    visible: !!row.entry.scoreText && !!row.entry.unknownCount
                                    text: row.entry.reading ? "正在识别六维" : row.entry.unknownCount + " 项待核对"
                                    color: theme.muted
                                    font.pixelSize: 12
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }

            Flickable {
                id: overview
                objectName: "gearScoreHistoryOverview"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: 235
                contentWidth: width
                contentHeight: body.implicitHeight
                onContentHeightChanged: Qt.callLater(page.revealComparison)
                clip: true
                // On the software backend an isolated viewport also clips Shape render nodes.
                layer.enabled: GraphicsInfo.api === GraphicsInfo.Software
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                Rectangle {
                    parent: overview
                    anchors.fill: parent
                    z: -1
                    visible: overview.layer.enabled
                    color: page.theme.canvas
                }

                ColumnLayout {
                    id: body
                    width: Math.max(0, overview.width - 8)
                    spacing: 13

                    Rectangle {
                        visible: !page.record
                        Layout.fillWidth: true
                        implicitHeight: emptyContent.implicitHeight + 38
                        color: page.theme.surface
                        radius: 14
                        border.color: page.theme.line
                        ColumnLayout {
                            id: emptyContent
                            anchors.fill: parent
                            anchors.margins: 19
                            spacing: 7
                            UiText {
                                theme: page.theme
                                text: page.showGuideExample ? "示例 · 评分总览" : page.state.activeFolder ? "这里还没有评分记录" : "还没有装备评分"
                                font.pixelSize: 20
                                font.weight: Font.DemiBold
                            }
                            UiText {
                                theme: page.theme
                                text: page.showGuideExample ? "最新 2,485 分　·　基准 2,400 分　·　提升 85 分"
                                      : page.state.activeFolder ? "可从记录的更多菜单移入，也可以在管理时拖入。"
                                                              : "完成一次百里评分后，原图和分数会保存在这里。"
                                color: theme.muted
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                            }
                        }
                    }

                    Rectangle {
                        visible: !!page.record
                        Layout.fillWidth: true
                        implicitHeight: headline.implicitHeight + 32
                        color: page.theme.surface
                        radius: 14
                        border.color: page.theme.line
                        GridLayout {
                            id: headline
                            anchors.fill: parent
                            anchors.margins: 16
                            columns: width >= 565 ? 2 : 1
                            columnSpacing: 15
                            rowSpacing: 10

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 7
                                RowLayout {
                                    spacing: 7
                                    UiText {
                                        theme: page.theme
                                        text: page.summary ? "最新装备数据" : "本次评分"
                                        font.pixelSize: 17
                                        font.weight: Font.DemiBold
                                        Accessible.role: Accessible.Heading
                                    }
                                    LocalTag { visible: !!page.record?.isLocal }
                                }
                                RowLayout {
                                    visible: !!page.record?.scoreText
                                    spacing: 6
                                    UiText {
                                        objectName: "gearScoreHistoryTotal"
                                        theme: page.theme
                                        text: page.record?.scoreText || ""
                                        color: page.summary ? (theme.dark ? "#ffb373" : "#a64d0e") : theme.accent
                                        font.pixelSize: 47
                                        font.weight: Font.Bold
                                    }
                                    UiText {
                                        theme: page.theme
                                        text: "分"
                                        color: theme.muted
                                        Layout.alignment: Qt.AlignBottom
                                        Layout.bottomMargin: 7
                                    }
                                }
                                UiText {
                                    theme: page.theme
                                    text: page.record?.reading ? "正在识别总分" : "总分待核对"
                                    visible: !page.record?.scoreText
                                    color: theme.accent
                                    font.pixelSize: 22
                                    font.weight: Font.DemiBold
                                }
                                UiText {
                                    theme: page.theme
                                    text: (page.record?.gearTime ? "装备数据 " : "") + (page.record?.displayTime || "时间未知")
                                        + (page.record?.itemCount === undefined
                                        ? "" : " · " + page.record.itemCount + " 件装备")
                                    color: theme.muted
                                    wrapMode: Text.Wrap
                                    Layout.fillWidth: true
                                }
                                UiText {
                                    theme: page.theme
                                    visible: !!page.record?.gearTime && !!page.record?.generatedTime
                                    text: "评分生成于 " + (page.record?.generatedTime || "")
                                    color: theme.muted
                                    font.pixelSize: 12
                                }
                                UiText {
                                    theme: page.theme
                                    text: page.record?.recognitionHint || ""
                                    visible: !page.record?.reading && !!page.record?.unknownCount && !!text
                                    color: theme.muted
                                    font.pixelSize: 12
                                    wrapMode: Text.Wrap
                                    Layout.fillWidth: true
                                }
                                RowLayout {
                                    visible: !!page.record?.code
                                    Layout.fillWidth: true
                                    spacing: 4
                                    UiText {
                                        theme: page.theme
                                        text: "战力代码 " + (page.record?.code || "")
                                        color: theme.muted
                                        font.pixelSize: 12
                                        wrapMode: Text.WrapAnywhere
                                        Layout.fillWidth: true
                                    }
                                    ActionButton {
                                        id: copyCodeButton
                                        objectName: "copyGearHistoryCode"
                                        property string copiedKey: ""
                                        readonly property bool copied: copyFeedback.running && copiedKey === page.record?.id
                                        theme: page.theme
                                        appearance: "link"
                                        glyph: copied ? "check" : "copy"
                                        implicitWidth: 28
                                        implicitHeight: 28
                                        padding: 3
                                        Accessible.name: "复制战力代码"
                                        AppHint {
                                            theme: page.theme
                                            active: parent.hovered || parent.visualFocus
                                            hoverDelay: parent.copied ? 0 : 250
                                            text: parent.copied ? "已复制" : "复制战力代码"
                                        }
                                        onClicked: {
                                            if (page.history.copyCode(page.record.id)) {
                                                copiedKey = page.record.id
                                                copyFeedback.restart()
                                            }
                                        }
                                        Timer { id: copyFeedback; interval: 1450 }
                                    }
                                }
                                RowLayout {
                                    visible: page.summary
                                    ActionButton {
                                        theme: page.theme
                                        text: "打开原图"
                                        glyph: "file"
                                        onClicked: page.openImage()
                                    }
                                    ActionButton {
                                        theme: page.theme
                                        text: "另存为"
                                        onClicked: page.saveImage()
                                    }
                                }
                                RowLayout {
                                    visible: !page.editing
                                    spacing: 2
                                    ActionButton {
                                        objectName: "reviewGearScores"
                                        theme: page.theme
                                        appearance: "link"
                                        text: "编辑"
                                        endGlyph: "arrow"
                                        onClicked: page.startReview()
                                    }
                                    ActionButton {
                                        id: correctionHelp
                                        objectName: "gearScoreCorrectionHelp"
                                        readonly property string explanation: "视觉识别可能误读数据。可以对照百里原图，修正总分和六维分数，或补填漏读的数字。\n"
                                            + (page.record?.isLocal ? "本地记录也可以调整日期和编号。保存后，图表会同步更新。"
                                              : page.record?.isGearScore ? "可以调整装备数据时间。保存后，图表会同步更新。"
                                                                         : "修正后，相应的图表会同步更新。")
                                        theme: page.theme
                                        appearance: "link"
                                        glyph: "help"
                                        implicitWidth: 27
                                        implicitHeight: 30
                                        padding: 2
                                        Accessible.name: "编辑评分说明"
                                        Accessible.description: explanation
                                        AppHint {
                                            theme: page.theme
                                            active: parent.hovered || parent.visualFocus
                                            hoverDelay: 250
                                            id: explanationHint
                                            text: parent.explanation
                                        }
                                        onClicked: explanationHint.explain()
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 305
                                spacing: 2
                                UiText {
                                    theme: page.theme
                                    text: "六维分数"
                                    Layout.alignment: Qt.AlignHCenter
                                    font.weight: Font.DemiBold
                                }
                                ScoreRadar {
                                    animateEntry: true
                                    objectName: "gearScoreRadar"
                                    theme: page.theme
                                    axes: page.record?.fields.slice(1) || []
                                    Layout.fillWidth: true
                                }
                                UiText {
                                    theme: page.theme
                                    text: page.record?.reading ? "正在识别" : "— 为待核对"
                                    visible: (page.record?.fields.slice(1).some(field => !field.known)) || false
                                    color: theme.muted
                                    font.pixelSize: 12
                                    Layout.alignment: Qt.AlignHCenter
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: page.editing && !page.summary && !!page.record
                        Layout.fillWidth: true
                        implicitHeight: review.implicitHeight + 32
                        color: page.theme.surface
                        border.color: page.theme.line
                        radius: 14
                        ColumnLayout {
                            id: review
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 9
                            UiText {
                                theme: page.theme
                                text: "编辑评分记录"
                                font.pixelSize: 17
                                font.weight: Font.DemiBold
                            }
                            UiText {
                                visible: !!page.record?.isLocal || !!page.record?.isGearScore
                                theme: page.theme
                                text: "记录信息"
                                font.weight: Font.DemiBold
                                Layout.topMargin: 3
                            }
                            GridLayout {
                                visible: !!page.record?.isLocal
                                Layout.fillWidth: true
                                columns: width >= 320 ? 2 : 1
                                columnSpacing: 9
                                rowSpacing: 6
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3
                                    UiText { theme: page.theme; text: "评分日期"; color: theme.muted; font.pixelSize: 12 }
                                    RecordField {
                                        id: localDateEntry
                                        objectName: "gearScoreLocalDate"
                                        text: page.editDate
                                        placeholderText: "例如 2026-4 或 2026-4-4"
                                        maximumLength: 10
                                        Accessible.name: "评分日期"
                                        onTextEdited: page.editDate = text
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3
                                    UiText { theme: page.theme; text: "记录前缀（可选）"; color: theme.muted; font.pixelSize: 12 }
                                    RecordField {
                                        objectName: "gearScoreLocalPrefix"
                                        text: page.editPrefix
                                        maximumLength: 32
                                        placeholderText: "如 自己、朋友 A"
                                        Accessible.name: "记录前缀"
                                        onTextEdited: page.editPrefix = text
                                    }
                                }
                                RowLayout {
                                    visible: page.showEditOrder
                                    Layout.columnSpan: parent.columns
                                    Layout.fillWidth: true
                                    spacing: 6
                                    UiText { theme: page.theme; text: "顺序编号"; color: theme.muted; font.pixelSize: 12 }
                                    RecordField {
                                        objectName: "gearScoreLocalOrder"
                                        Layout.fillWidth: false
                                        Layout.preferredWidth: 92
                                        text: page.editOrder
                                        placeholderText: "可留空"
                                        inputMethodHints: Qt.ImhDigitsOnly
                                        validator: RegularExpressionValidator { regularExpression: /[0-9]{0,2}/ }
                                        Accessible.name: "顺序编号"
                                        onTextEdited: page.editOrder = text
                                    }
                                    UiText {
                                        theme: page.theme
                                        text: "同日或同月有多条记录时，请填写实际先后。"
                                        color: theme.muted
                                        font.pixelSize: 12
                                        wrapMode: Text.Wrap
                                        Layout.fillWidth: true
                                    }
                                }
                                UiText {
                                    theme: page.theme
                                    text: "只知道月份时，可以只填年和月。前缀会显示在历史列表和评分详情中。"
                                    color: theme.muted
                                    wrapMode: Text.Wrap
                                    Layout.columnSpan: parent.columns
                                    Layout.fillWidth: true
                                }
                            }
                            ColumnLayout {
                                visible: !!page.record?.isGearScore
                                Layout.fillWidth: true
                                spacing: 4
                                UiText { theme: page.theme; text: "装备数据时间"; color: theme.muted; font.pixelSize: 12 }
                                RecordField {
                                    id: gearTimeEntry
                                    objectName: "gearScoreDataTime"
                                    text: page.editGearTime
                                    placeholderText: "如 2026-4-4 18:25"
                                    maximumLength: 16
                                    Accessible.name: "装备数据时间"
                                    onTextEdited: page.editGearTime = text
                                }
                                UiText {
                                    theme: page.theme
                                    text: "历史按装备数据时间排列。留空时使用评分生成时间。"
                                    color: theme.muted
                                    wrapMode: Text.Wrap
                                    Layout.fillWidth: true
                                }
                            }
                            Rectangle {
                                visible: !!page.record?.isLocal || !!page.record?.isGearScore
                                Layout.fillWidth: true
                                Layout.preferredHeight: 1
                                Layout.topMargin: 4
                                color: page.theme.line
                            }
                            UiText {
                                visible: !!page.record?.isLocal || !!page.record?.isGearScore
                                theme: page.theme
                                text: "评分数据"
                                font.weight: Font.DemiBold
                            }
                            UiText {
                                theme: page.theme
                                text: !page.hasCandidates ? "请对照下方原图补填或修正，暂时无法确认的字段可留空。"
                                    : "标为「候选」的数字仍待核对。可逐项修正，或对照原图确认后勾选「同时保存候选分数」。"
                                color: theme.muted
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                            }
                            GridLayout {
                                Layout.fillWidth: true
                                columns: width >= 480 ? 4 : 2
                                columnSpacing: 9
                                rowSpacing: 6
                                Repeater {
                                    model: page.editFields
                                    delegate: ColumnLayout {
                                        id: field
                                        required property int index
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 105
                                        spacing: 3
                                        Component.onCompleted: {
                                            if (index === 0)
                                                page.firstEditor = entry
                                        }
                                        UiText {
                                            theme: page.theme
                                            text: field.modelData.label + (field.modelData.candidate ? " · 候选" : "")
                                            color: field.modelData.candidate ? theme.logWarning : theme.muted
                                            font.pixelSize: 12
                                        }
                                        RecordField {
                                            id: entry
                                            objectName: "gearScoreField_" + field.modelData.key
                                            text: field.modelData.text || field.modelData.candidate || ""
                                            placeholderText: "待核对"
                                            inputMethodHints: Qt.ImhDigitsOnly
                                            validator: RegularExpressionValidator { regularExpression: /[0-9]{0,9}/ }
                                            Accessible.name: field.modelData.label
                                            onTextEdited: page.edits[field.modelData.key] = text
                                        }
                                    }
                                }
                            }
                            UiText {
                                theme: page.theme
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                visible: page.restoring
                                text: "已填回原值，点击「保存」后更新分数和图表。日期与分类不受还原影响。"
                                color: theme.accent
                            }
                            CheckBox {
                                id: useCandidates
                                objectName: "saveGearScoreCandidates"
                                visible: page.hasCandidates
                                text: "同时保存候选分数"
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                ActionButton {
                                    objectName: "restoreGearScores"
                                    theme: page.theme
                                    appearance: "link"
                                    visible: !!page.record?.initialFields?.length
                                    text: page.record?.beforeEditOnly ? "还原编辑前分数" : "还原首次识别"
                                    onClicked: {
                                        page.edits = ({})
                                        useCandidates.checked = false
                                        page.editFields = page.record.initialFields
                                        page.restoring = true
                                        page.error = ""
                                    }
                                }
                                Item { Layout.fillWidth: true }
                                ActionButton {
                                    theme: page.theme
                                    appearance: "link"
                                    text: "取消"
                                    onClicked: page.closeReview()
                                }
                                ActionButton {
                                    objectName: "saveGearScoreFields"
                                    theme: page.theme
                                    appearance: "primary"
                                    text: "保存"
                                    onClicked: page.saveReview()
                                }
                            }
                        }
                    }

                    ScoreComparisonCard {
                        id: comparisonCard
                        theme: page.theme
                        visible: page.summary && !!page.state.baselineId
                        Layout.fillWidth: true
                        comparison: page.state.comparison
                        onYChanged: Qt.callLater(page.revealComparison)
                        onHeightChanged: Qt.callLater(page.revealComparison)
                        onClearRequested: page.changeBaseline("")
                    }

                    ScoreTrendChart {
                        theme: page.theme
                        visible: page.summary && !!page.record
                        Layout.fillWidth: true
                        points: page.history.trendPoints
                        onRecordRequested: key => page.select(key)
                    }

                    Rectangle {
                        visible: !page.summary && !!page.record
                        Layout.fillWidth: true
                        implicitHeight: original.implicitHeight + 32
                        color: page.theme.surface
                        border.color: page.theme.line
                        radius: 14
                        ColumnLayout {
                            id: original
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 9
                            RowLayout {
                                Layout.fillWidth: true
                                UiText {
                                    theme: page.theme
                                    text: "百里评分原图"
                                    font.pixelSize: 17
                                    font.weight: Font.DemiBold
                                    Layout.fillWidth: true
                                }
                                ActionButton {
                                    theme: page.theme
                                    text: "另存为"
                                    glyph: "file"
                                    onClicked: page.saveImage()
                                }
                            }
                            AbstractButton {
                                objectName: "openGearScoreOriginalImage"
                                Layout.fillWidth: true
                                Layout.preferredHeight: Math.min(585, width * 1.345)
                                Accessible.name: "打开评分原图"
                                onClicked: page.openImage()
                                Keys.onReturnPressed: click()
                                HoverHandler { cursorShape: Qt.PointingHandCursor }
                                contentItem: Image {
                                    source: page.summary ? "" : page.record?.imageUrl || ""
                                    asynchronous: true
                                    fillMode: Image.PreserveAspectFit
                                    mipmap: true
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
