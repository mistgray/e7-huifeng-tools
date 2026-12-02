import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts

ColumnLayout {
    id: page
    signal settingsRequested
    required property Theme theme
    required property var equipment
    required property var toolbox
    readonly property var selected: page.equipment.selection
    readonly property bool hasFile: page.selected.path.length > 0
    readonly property bool scanning: page.toolbox.busy && page.toolbox.run.mode === "equipment"
    spacing: 19

    function focusFirst() {
        chooseButton.forceActiveFocus(Qt.TabFocusReason)
    }

    PageHeading {
        theme: page.theme
        title: "装备评分"
        summary: "用 Fribbels 导出的装备文件查看百里评分。"
        Layout.fillWidth: true
    }

    FileDialog {
        id: chooser
        objectName: "gearFileDialog"
        title: "选择 Fribbels 装备导出"
        fileMode: FileDialog.OpenFile
        currentFolder: page.equipment.folder
        nameFilters: ["装备导出 (*.txt *.json)", "所有文件 (*)"]
        onAccepted: page.equipment.chooseFile(chooser.selectedFile)
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: fileContent.implicitHeight + 36
        color: page.theme.surface
        border.color: page.theme.line
        radius: 14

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
                    Icon { anchors.centerIn: parent; name: "file"; color: page.theme.accent }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    UiText {
                        objectName: "gearFileName"
                        theme: page.theme
                        text: page.hasFile ? page.selected.name : "装备文件"
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                        elide: Text.ElideMiddle
                    }
                    UiText {
                        objectName: "gearItemCount"
                        theme: page.theme
                        color: theme.muted
                        text: page.hasFile
                            ? "共 " + Number(page.selected.count).toLocaleString(Qt.locale("zh_CN"), "f", 0) + " 件装备"
                            : "选择已有的 gear.txt 或其他 Fribbels 装备导出。"
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                    }
                }
                ActionButton {
                    id: chooseButton
                    objectName: "chooseGearButton"
                    theme: page.theme
                    appearance: page.hasFile ? "secondary" : "primary"
                    text: page.hasFile ? "重新选择" : "选择装备文件"
                    enabled: !page.scanning
                    onClicked: chooser.open()
                }
            }
            UiText {
                theme: page.theme
                visible: page.hasFile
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
                    objectName: "openGearScoreButton"
                    theme: page.theme
                    appearance: "primary"
                    text: "打开评分网页"
                    endGlyph: "arrow"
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
                visible: page.hasFile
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

    GearScanSetup {
        theme: page.theme
        toolbox: page.toolbox
        Layout.fillWidth: true
        onSettingsRequested: page.settingsRequested()
    }
}
