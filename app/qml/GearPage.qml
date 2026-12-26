import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts

ColumnLayout {
    id: page
    signal settingsRequested(bool fribbels)
    signal scoreResultRequested(real position)
    signal historyRequested()
    required property Theme theme
    required property var equipment
    required property var toolbox
    property var scorer: null
    property bool showResult: false
    property var summary: ({})
    readonly property bool working: scanning || !!scorer?.busy
    readonly property bool showChecks: !setup.configured && !working && !setup.scoreError && !setup.pendingExport
    signal revealOptions(Item item)
    property bool showFileOptions: false
    property bool entering: false
    onShowFileOptionsChanged: {
        if (showFileOptions) optionsLayout.restart()
        else optionsLayout.stop()
    }
    Timer {
        id: optionsLayout
        interval: 40
        onTriggered: {
            if (!page.showFileOptions || !fileOptions.visible) return
            if (page.entering || !fileOptions.height) {
                restart()
                return
            }
            page.revealOptions(fileOptions)
        }
    }
    readonly property bool onlineScoring: !!scorer?.available
    readonly property var selected: page.equipment.selection
    readonly property bool hasFile: page.selected.path.length > 0
    readonly property bool scanning: page.toolbox.busy && page.toolbox.run.mode === "equipment"
    readonly property bool confirmingSelection: page.hasFile && selectionFeedback.running
    spacing: 19

    function focusFirst() {
        historyButton.forceActiveFocus(Qt.TabFocusReason)
    }

    function revealScore() {
        showResult = !working && scorer?.state.phase === "saved" && !!scorer.state.result?.id
        scoreResultRequested(0)
    }

    function syncSummary() {
        const key = showResult ? scorer?.state.result?.id : ""
        summary = scorer?.history?.scoreSummary(key || "") || ({})
    }

    function openSettings() {
        settingsRequested(setup.hasDevice && !setup.environment.ready)
    }

    function chooseGear() {
        chooser.currentFolder = equipment.prepareGearFolder()
        chooser.open()
    }

    onWorkingChanged: if (working) showResult = false
    onShowResultChanged: syncSummary()
    Component.onCompleted: {
        scorer?.history?.prepare()
        syncSummary()
    }
    Connections {
        target: page.scorer?.history ?? null
        function onChanged() { page.syncSummary() }
    }

    function startFileScore() {
        if (!onlineScoring || scorer.busy || toolbox.busy || !hasFile)
            return
        if (!toolbox.gearSettings.scoreAllowed) {
            scoreConsent.open()
            return
        }
        scorer.start(equipment.selectedFile)
        Qt.callLater(page.revealScore)
    }

    Timer {
        id: selectionFeedback
        interval: 1600
    }

    Connections {
        target: page.equipment
        function onSelectionSucceeded() { selectionFeedback.restart() }
    }

    RowLayout {
        Layout.fillWidth: true
        PageHeading {
            theme: page.theme
            title: "装备评分"
            summary: ""
            Layout.maximumWidth: implicitWidth
        }
        Item { Layout.fillWidth: true }
        ActionButton {
            id: historyButton
            theme: page.theme
            text: "评分历史"
            appearance: "link"
            endGlyph: "arrow"
            onClicked: page.historyRequested()
        }
    }

    FileDialog {
        id: chooser
        objectName: "gearFileDialog"
        title: "选择 Fribbels 装备导出"
        fileMode: FileDialog.OpenFile
        currentFolder: page.equipment.folder
        nameFilters: ["装备导出和快捷方式 (*.txt *.json *.lnk)", "所有文件 (*)"]
        onAccepted: {
            const folder = page.equipment.chooseFile(chooser.selectedFile)
            if (folder.toString().length)
                Qt.callLater(() => {
                    chooser.currentFolder = folder
                    chooser.open()
                })
            else if (page.onlineScoring && page.hasFile)
                page.startFileScore()
        }
    }

    ConfirmationDialog {
        id: scoreConsent
        objectName: "gearFileScoreConsent"
        theme: page.theme
        toolbox: page.toolbox
        preferredWidth: 440
        title: "提交装备文件评分？"
        onAccepted: {
            page.toolbox.allowGearScoring()
            page.startFileScore()
        }
        body: [
            UiText {
                theme: page.theme
                text: "工具箱会将所选装备文件提交给百里评分（e7bot.top），并把返回的评分图保存到本机。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
        ]
        footer: RowLayout {
            Item { Layout.fillWidth: true }
            ActionButton {
                theme: page.theme
                text: "取消"
                Layout.bottomMargin: 12
                onClicked: scoreConsent.reject()
            }
            ActionButton {
                objectName: "acceptGearFileScoreButton"
                theme: page.theme
                text: "提交评分"
                appearance: "primary"
                Layout.rightMargin: 14
                Layout.bottomMargin: 12
                enabled: !page.toolbox.busy && !page.scorer?.busy && page.hasFile
                onClicked: scoreConsent.accept()
            }
        }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: page.width >= 790 ? 2 : 1
        columnSpacing: 17
        rowSpacing: 16

        GearScanSetup {
            id: setup
            theme: page.theme
            toolbox: page.toolbox
            scorer: page.scorer
            visible: !page.showResult
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 590
            onSettingsRequested: page.openSettings()
        }
        GearScoreCard {
            theme: page.theme
            scorer: page.scorer
            record: page.summary
            expanded: page.showResult
            visible: page.showResult || !page.showChecks
            Layout.columnSpan: page.showResult && page.width >= 790 ? 2 : 1
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 375
        }
        GearCheckCard {
            theme: page.theme
            environment: setup.environment
            hasDevice: setup.hasDevice
            visible: !page.showResult && page.showChecks
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 375
            onClicked: page.openSettings()
        }
    }

    RowLayout {
        visible: page.showResult
        Layout.fillWidth: true
        ActionButton {
            theme: page.theme
            text: "重新获取评分"
            onClicked: page.showResult = false
        }
        Item { Layout.fillWidth: true }
        ActionButton {
            theme: page.theme
            text: "使用已有 Gear 评分"
            appearance: "link"
            onClicked: {
                page.showResult = false
                page.chooseGear()
            }
        }
    }

    Rectangle {
        visible: !page.showResult && !page.working
        objectName: "gearFileCard"
        Layout.fillWidth: true
        implicitHeight: fileContent.implicitHeight + 36
        color: page.theme.surface
        border.color: page.theme.line
        radius: 14

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: "transparent"
            border.color: page.theme.success
            opacity: page.confirmingSelection ? (page.theme.expressive ? 0.81 : 0.65) : 0
            Behavior on opacity {
                enabled: page.theme.animations
                NumberAnimation { duration: page.confirmingSelection ? 170 : 300; easing.type: Easing.OutCubic }
            }
        }

        ColumnLayout {
            id: fileContent
            anchors.fill: parent
            anchors.margins: 18
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 13
                Rectangle {
                    implicitWidth: 43
                    implicitHeight: 43
                    radius: 10
                    color: page.theme.wash
                    Icon {
                        anchors.centerIn: parent
                        name: page.confirmingSelection ? "check" : "file"
                        color: page.confirmingSelection ? page.theme.success : page.theme.accent
                        scale: page.theme.expressive && page.confirmingSelection ? 1.14 : 1
                        Behavior on scale {
                            enabled: page.theme.animations
                            NumberAnimation { duration: 185; easing.type: Easing.OutCubic }
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 9
                        UiText {
                            objectName: "gearFileName"
                            theme: page.theme
                            text: page.hasFile ? page.selected.name : "已有装备文件"
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                            elide: Text.ElideMiddle
                        }
                        UiText {
                            objectName: "gearSelectionSuccess"
                            theme: page.theme
                            text: "已选中"
                            color: theme.success
                            visible: page.confirmingSelection
                            font.pixelSize: 12
                            Accessible.role: Accessible.AlertMessage
                        }
                    }
                    UiText {
                        objectName: "gearItemCount"
                        theme: page.theme
                        color: theme.muted
                        text: page.hasFile
                            ? "共 " + Number(page.selected.count).toLocaleString(Qt.locale("zh_CN"), "f", 0) + " 件装备"
                            : "已经有 Fribbels 装备导出？可以直接用它评分。"
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                    }
                }
                ActionButton {
                    id: chooseButton
                    objectName: "chooseGearButton"
                    theme: page.theme
                    appearance: "secondary"
                    text: page.onlineScoring ? (page.hasFile ? "换文件评分" : "选择文件评分")
                        : (page.hasFile ? "重新选择" : "选择装备文件")
                    enabled: !page.scanning && !page.scorer?.busy && (!page.onlineScoring || !page.toolbox.busy)
                    onClicked: page.chooseGear()
                }
            }
            UiText {
                theme: page.theme
                visible: page.hasFile && (page.showFileOptions || !page.onlineScoring)
                text: page.selected.path
                color: theme.muted
                font.family: "Consolas"
                font.pixelSize: 12
                Layout.fillWidth: true
                elide: Text.ElideMiddle
            }
            Rectangle {
                visible: page.hasFile
                Layout.fillWidth: true
                enabled: !page.scanning
                implicitHeight: 1
                color: page.theme.line
            }
            RowLayout {
                visible: page.hasFile
                Layout.fillWidth: true
                spacing: 8
                ActionButton {
                    objectName: "scoreSelectedGearButton"
                    theme: page.theme
                    text: "用此文件评分"
                    visible: page.onlineScoring
                    appearance: "primary"
                    enabled: !page.toolbox.busy && !page.scorer?.busy
                    onClicked: page.startFileScore()
                }
                ActionButton {
                    theme: page.theme
                    objectName: "toggleGearFileOptions"
                    text: page.showFileOptions ? "收起文件操作" : "文件操作"
                    appearance: "link"
                    visible: page.onlineScoring
                    onClicked: page.showFileOptions = !page.showFileOptions
                }
                ActionButton {
                    objectName: "openGearScoreButton"
                    theme: page.theme
                    visible: !page.onlineScoring
                    appearance: "secondary"
                    text: "打开评分网页"
                    endGlyph: "arrow"
                    onClicked: page.equipment.openScore()
                }
            }
            RowLayout {
                id: fileOptions
                visible: page.hasFile && (page.showFileOptions || !page.onlineScoring)
                Layout.fillWidth: true
                spacing: 8
                ActionButton {
                    theme: page.theme
                    text: "在浏览器打开百里"
                    appearance: "link"
                    visible: page.onlineScoring
                    onClicked: page.equipment.openScore()
                }
                ActionButton {
                    objectName: "openGearFolderButton"
                    theme: page.theme
                    text: "打开所在文件夹"
                    onClicked: page.equipment.openFolder()
                }
                ActionButton {
                    objectName: "copyGearPathButton"
                    theme: page.theme
                    appearance: "link"
                    text: "复制文件路径"
                    onClicked: page.equipment.copyPath()
                }
            }
            UiText {
                visible: page.hasFile && !page.onlineScoring
                theme: page.theme
                color: theme.muted
                text: "在网页上点击上传，在「打开」窗口中选择文件，或把路径粘贴到「文件名」栏。"
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }
            UiText {
                objectName: "gearError"
                theme: page.theme
                text: page.selected.error
                color: theme.danger
                visible: text.length > 0
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                Accessible.role: Accessible.AlertMessage
            }
            UiText {
                objectName: "gearNotice"
                theme: page.theme
                text: page.selected.notice
                color: theme.accent
                visible: text.length > 0
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }
        }
    }
}
