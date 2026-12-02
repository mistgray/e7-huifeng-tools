import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts

ColumnLayout {
    id: page
    required property Theme theme
    required property var toolbox
    readonly property var fribbels: toolbox.gearSettings
    spacing: 17

    PageHeading {
        theme: page.theme
        title: "设置"
        summary: "刷取和装备获取共用这些设置。"
        Layout.fillWidth: true
        Layout.bottomMargin: 4
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: mumuContent.implicitHeight + 40
        radius: 15
        color: page.theme.surface
        border.color: page.theme.line

        ColumnLayout {
            id: mumuContent
            anchors.fill: parent
            anchors.margins: 20
            spacing: 11

            UiText {
                theme: page.theme
                text: "MuMu 模拟器"
                font.pixelSize: 17
                font.weight: Font.DemiBold
                Accessible.role: Accessible.Heading
            }
            MumuPicker {
                theme: page.theme
                toolbox: page.toolbox
                Layout.fillWidth: true
            }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: fribbelsContent.implicitHeight + 40
        radius: 15
        color: page.theme.surface
        border.color: page.theme.line

        ColumnLayout {
            id: fribbelsContent
            anchors.fill: parent
            anchors.margins: 20
            spacing: 11

            UiText {
                theme: page.theme
                text: "Fribbels"
                font.pixelSize: 17
                font.weight: Font.DemiBold
                Accessible.role: Accessible.Heading
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 9

                ActionButton {
                    objectName: "chooseFribbelsButton"
                    theme: page.theme
                    text: "选择 Fribbels 程序"
                    enabled: !page.toolbox.busy
                    onClicked: chooseProgram.open()
                }
                UiText {
                    theme: page.theme
                    text: page.fribbels.executable || "尚未设置程序位置"
                    color: theme.muted
                    elide: Text.ElideMiddle
                    Layout.fillWidth: true
                }
            }
            UiText {
                theme: page.theme
                text: page.fribbels.error
                visible: text.length > 0
                color: theme.danger
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                Accessible.role: Accessible.AlertMessage
            }
        }
    }

    FileDialog {
        id: chooseProgram
        title: "选择 FribbelsE7Optimizer.exe"
        nameFilters: ["Fribbels 程序 (*.exe)"]
        onAccepted: page.toolbox.chooseFribbels(selectedFile)
    }
}
