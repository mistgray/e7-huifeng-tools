import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ConfirmationDialog {
    id: dialog
    required property var history
    readonly property var folders: history.overview.folders || []
    property string operation: ""
    property string key: ""
    property string originalName: ""
    property string error: ""
    property var plan: []
    property bool canUnfile: false
    objectName: "scoreFolderDialog"
    preferredWidth: 480
    title: ({move: "移到文件夹", create: "新建评分文件夹", rename: "编辑文件夹",
             prefix: "按记录前缀整理", remove: "移除文件夹？"})[operation] || "评分文件夹"

    function choose(record) {
        operation = "move"
        key = record.id
        canUnfile = !!record.folderId
        nameEntry.text = ""
        error = ""
        open()
    }

    function createFolder() {
        operation = "create"
        key = ""
        nameEntry.text = ""
        error = ""
        open()
    }

    function renameFolder(folder) {
        operation = "rename"
        key = folder.id
        originalName = folder.name
        nameEntry.text = folder.name
        error = ""
        open()
    }

    function previewPrefixes() {
        const result = history.previewPrefixFolders()
        operation = "prefix"
        plan = result.groups || []
        error = result.error || ""
        open()
    }

    function moveRecord(target) {
        error = history.moveScoreToFolder(key, target)
        if (!error)
            close()
    }

    function submit() {
        switch (operation) {
        case "prefix": error = history.organizeScoreFolders(plan); break
        case "rename": error = history.renameScoreFolder(key, nameEntry.text); break
        case "remove": error = history.removeScoreFolder(key); break
        case "move":
        case "create": error = history.createScoreFolder(nameEntry.text, key); break
        }
        if (!error)
            close()
    }

    body: [
        ColumnLayout {
            visible: dialog.operation === "move"
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: dialog.folders
                ActionButton {
                    required property var modelData
                    objectName: "moveScoreIntoFolder_" + modelData.id
                    theme: dialog.theme
                    appearance: "row"
                    glyph: "folder"
                    text: modelData.name
                    implicitHeight: 36
                    Layout.fillWidth: true
                    onClicked: dialog.moveRecord(modelData.id)
                }
            }
            ActionButton {
                visible: dialog.canUnfile
                theme: dialog.theme
                appearance: "link"
                text: "放回未归类"
                onClicked: dialog.moveRecord("")
            }
        },
        UiText {
            visible: nameEntry.visible
            theme: dialog.theme
            text: dialog.operation === "move" ? "也可以创建一个新文件夹" : "文件夹名称"
            font.weight: Font.DemiBold
            Layout.fillWidth: true
        },
        TextField {
            id: nameEntry
            objectName: "scoreFolderName"
            visible: ["move", "create", "rename"].includes(dialog.operation)
            Layout.fillWidth: true
            maximumLength: 32
            placeholderText: "如 自己、朋友 A"
            color: dialog.theme.ink
            placeholderTextColor: dialog.theme.muted
            padding: 10
            Accessible.name: "文件夹名称"
            background: Rectangle {
                radius: 8
                color: dialog.theme.chrome
                border.color: nameEntry.activeFocus ? dialog.theme.accent : dialog.theme.line
            }
            onAccepted: if (text.trim()) dialog.submit()
        },
        ColumnLayout {
            visible: dialog.operation === "prefix"
            Layout.fillWidth: true
            spacing: 6
            UiText {
                theme: dialog.theme
                text: dialog.plan.length ? "仅整理尚未归类且已填写前缀的评分记录。" : "暂无可整理的记录。前缀是给评分图起的分组名，例如「主号」或「朋友 A」。导入图片时可填写，也可在本地记录的「… → 编辑」里补填。已放入文件夹的记录不会移动。"
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }
            Repeater {
                model: dialog.plan
                RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    UiText {
                        theme: dialog.theme
                        text: modelData.name
                        wrapMode: Text.WrapAnywhere
                        Layout.fillWidth: true
                    }
                    UiText {
                        theme: dialog.theme
                        color: theme.muted
                        text: (modelData.target ? "移入现有文件夹" : "新建文件夹") + " · " + modelData.records.length + " 条"
                    }
                }
            }
        },
        UiText {
            theme: dialog.theme
            visible: dialog.operation === "remove"
            text: "「" + dialog.originalName + "」中的评分记录将放回未归类。"
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        },
        UiText {
            theme: dialog.theme
            visible: !!dialog.error
            text: dialog.error
            color: theme.danger
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            Accessible.role: Accessible.AlertMessage
        }
    ]
    footer: RowLayout {
        ActionButton {
            visible: dialog.operation === "move" || dialog.operation === "rename"
            theme: dialog.theme
            appearance: "link"
            text: dialog.operation === "move" ? "按前缀整理" : "移除文件夹"
            Layout.leftMargin: 14
            Layout.bottomMargin: 12
            onClicked: {
                if (dialog.operation === "move")
                    dialog.previewPrefixes()
                else {
                    dialog.operation = "remove"
                    dialog.error = ""
                }
            }
        }
        Item { Layout.fillWidth: true }
        ActionButton {
            theme: dialog.theme
            text: "取消"
            Layout.bottomMargin: 12
            onClicked: dialog.close()
        }
        ActionButton {
            objectName: "confirmScoreFolder"
            theme: dialog.theme
            appearance: dialog.operation === "remove" ? "danger" : "primary"
            text: ({move: "创建并移入", create: "创建", rename: "保存", prefix: "确认整理", remove: "移除"})[dialog.operation] || "确定"
            enabled: dialog.operation === "prefix" ? dialog.plan.length > 0 : dialog.operation === "remove" || !!nameEntry.text.trim()
            Layout.rightMargin: 14
            Layout.bottomMargin: 12
            onClicked: dialog.submit()
        }
    }
}
