import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

ColumnLayout {
    id: picker
    required property Theme theme
    required property var toolbox
    readonly property var devices: picker.toolbox.deviceInfo
    spacing: 8

    FolderDialog {
        id: installationPicker
        title: "选择 MuMu 安装目录"
        onAccepted: picker.toolbox.discoverDevicesAt(selectedFolder)
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 7
        ActionButton {
            objectName: "discoverDevicesButton"
            theme: picker.theme
            text: picker.devices.checking ? "正在检测设备…"
                : picker.devices.directory ? "刷新实例列表" : "检测 MuMu 设备"
            enabled: !picker.devices.checking && !picker.toolbox.busy
            glyph: "monitor"
            onClicked: picker.toolbox.discoverDevices()
        }
        ActionButton {
            theme: picker.theme
            text: "选择安装目录"
            enabled: !picker.devices.checking && !picker.toolbox.busy
            appearance: "link"
            onClicked: installationPicker.open()
        }
    }
    UiText {
        theme: picker.theme
        text: picker.devices.directory || "尚未设置安装目录"
        color: theme.muted
        elide: Text.ElideMiddle
        Layout.fillWidth: true
    }
    UiText {
        objectName: "deviceDiscoveryError"
        theme: picker.theme
        text: picker.devices.error
        color: theme.danger
        visible: text.length > 0
        wrapMode: Text.Wrap
        Layout.fillWidth: true
        Accessible.role: Accessible.AlertMessage
    }
    ComboBox {
        id: deviceCombo
        objectName: "mumuDeviceCombo"
        Layout.fillWidth: true
        visible: picker.devices.choices.length > 0
        enabled: !picker.toolbox.busy && !picker.devices.checking
        model: picker.devices.choices
        textRole: "label"
        valueRole: "index"
        currentIndex: picker.devices.choices.findIndex(choice => choice.index === picker.devices.selected)
        displayText: currentIndex < 0 ? "请选择 MuMu 实例" : currentText
        Accessible.name: "MuMu 实例"
        onActivated: picker.toolbox.selectDevice(currentValue)
        implicitHeight: 42
        leftPadding: 12
        rightPadding: 36
        hoverEnabled: true

        contentItem: UiText {
            theme: picker.theme
            text: deviceCombo.displayText
            verticalAlignment: Text.AlignVCenter
            color: deviceCombo.currentIndex >= 0 ? theme.ink : theme.muted
            elide: Text.ElideRight
        }
        indicator: Icon {
            x: deviceCombo.width - width - 12
            y: (deviceCombo.height - height) / 2
            name: "chevronDown"
            color: picker.theme.accent
        }
        background: Rectangle {
            radius: 9
            color: deviceCombo.down || deviceCombo.hovered ? picker.theme.raised : picker.theme.canvas
            border.width: deviceCombo.visualFocus ? 2 : 1
            border.color: deviceCombo.visualFocus ? picker.theme.accent : picker.theme.line
        }

        delegate: ItemDelegate {
            id: option
            required property var model
            required property int index
            readonly property bool selected: deviceCombo.currentIndex === index
            objectName: "mumuOption" + index
            width: ListView.view ? ListView.view.width : deviceCombo.width
            implicitHeight: 39
            leftPadding: 10
            rightPadding: 9
            text: model[deviceCombo.textRole]
            highlighted: deviceCombo.highlightedIndex === index
            hoverEnabled: true
            Accessible.checkable: true
            Accessible.checked: selected

            contentItem: RowLayout {
                UiText {
                    objectName: option.objectName + "Label"
                    theme: picker.theme
                    text: option.text
                    color: option.selected ? theme.accent : theme.ink
                    font.weight: option.selected ? Font.DemiBold : Font.Normal
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }
                Icon {
                    name: "check"
                    color: picker.theme.accent
                    opacity: option.selected ? 1 : 0
                }
            }
            background: Rectangle {
                objectName: option.objectName + "Background"
                radius: 6
                color: option.selected ? picker.theme.wash
                    : option.highlighted || option.hovered ? picker.theme.raised : "transparent"
                border.width: option.highlighted ? 1 : 0
                border.color: picker.theme.accent
            }
        }

        popup: Popup {
            y: deviceCombo.height + 4
            width: deviceCombo.width
            topMargin: 8
            bottomMargin: 8
            padding: 4
            implicitHeight: Math.min(popupList.implicitHeight + topPadding + bottomPadding, 310)
            background: Rectangle {
                objectName: "mumuPopupFrame"
                radius: 12
                color: picker.theme.surface
                border.color: picker.theme.line
            }
            contentItem: ListView {
                id: popupList
                clip: true
                implicitHeight: contentHeight
                model: deviceCombo.delegateModel
                currentIndex: deviceCombo.highlightedIndex
                highlightMoveDuration: 0
                ScrollIndicator.vertical: ScrollIndicator {}
            }
        }
    }
}
