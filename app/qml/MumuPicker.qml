import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

ColumnLayout {
    id: picker
    required property Theme theme
    required property var toolbox
    readonly property var devices: picker.toolbox.deviceInfo
    readonly property bool locationMissing: !!devices.locationMissing
    readonly property alias instanceBox: deviceCombo
    property string highlight: ""
    property bool locationHelpOpen: false
    function chooseDirectory() { installationPicker.open() }
    function chooseInstance() { deviceCombo.popup.open() }
    spacing: 8
    onLocationMissingChanged: {
        if (locationMissing)
            locationHelpOpen = true
    }

    FolderDialog {
        id: installationPicker
        title: "选择 MuMu 安装目录"
        onAccepted: picker.toolbox.discoverDevicesAt(selectedFolder)
    }

    RowLayout {
        objectName: "mumuDiscoveryControls"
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
        Item { Layout.fillWidth: true }
        ActionButton {
            id: locationHelp
            objectName: "mumuLocationHelpButton"
            theme: picker.theme
            text: "找不到 MuMu 位置？"
            appearance: "link"
            implicitHeight: 30
            Accessible.description: picker.locationHelpOpen ? "已展开手动查找方法" : "展开手动查找方法"
            contentItem: UiText {
                theme: picker.theme
                text: locationHelp.text
                color: locationHelp.foreground
                font.pixelSize: 12
                verticalAlignment: Text.AlignVCenter
            }
            onClicked: picker.locationHelpOpen = !picker.locationHelpOpen
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 7

        UiText {
            theme: picker.theme
            text: picker.devices.directory || "尚未设置安装目录"
            color: theme.muted
            elide: Text.ElideMiddle
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.maximumWidth: implicitWidth
        }
        ReadyBadge {
            objectName: "mumuLocationReadyBadge"
            theme: picker.theme
            visible: picker.toolbox.mumuLocationReady === true
        }
        Item { Layout.fillWidth: true }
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
    Rectangle {
        objectName: "mumuLocationHelp"
        visible: picker.locationHelpOpen
        Layout.fillWidth: true
        implicitHeight: helpSteps.implicitHeight + 18
        radius: 8
        color: picker.theme.canvas
        border.color: picker.theme.line

        UiText {
            id: helpSteps
            theme: picker.theme
            anchors.fill: parent
            anchors.margins: 9
            text: "1. 在 Windows 开始菜单搜索 MuMu，右键点「打开文件位置」。如果打开的是快捷方式文件夹，对 MuMu 快捷方式再点一次「打开文件所在的位置」。\n"
                + "2. 复制资源管理器地址栏里的路径。回到工具箱点「选择安装目录」，在文件夹选择窗口的地址栏粘贴路径，进入后点「选择文件夹」。"
            font.pixelSize: 12
            color: theme.muted
            wrapMode: Text.Wrap
        }
    }
    UiText {
        theme: picker.theme
        visible: (picker.devices.choices.length > 0 && picker.devices.selected < 0) || picker.highlight === "instance"
        text: picker.devices.choices.length ? "请选择安装了国服《第七史诗》的实例" : "未找到实例，请先在 MuMu 中创建设备，再刷新列表。"
        color: picker.highlight === "instance" ? theme.danger : theme.muted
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
            border.width: deviceCombo.visualFocus || picker.highlight === "instance" ? 2 : 1
            border.color: picker.highlight === "instance" ? picker.theme.danger : deviceCombo.visualFocus ? picker.theme.accent : picker.theme.line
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
            enter: picker.theme.refined && picker.theme.animations ? revealOptions : null
            property Transition revealOptions: Transition {
                NumberAnimation { property: "opacity"; from: 0.55; to: 1; duration: 150; easing.type: Easing.OutCubic }
            }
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
