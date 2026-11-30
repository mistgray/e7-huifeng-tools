import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Rectangle {
    id: panel
    required property Theme theme
    required property var toolbox
    readonly property var settings: toolbox.gearSettings
    readonly property var result: toolbox.gearScan
    readonly property bool ready: !toolbox.busy && !toolbox.deviceInfo.checking
                                  && settings.executable.length > 0 && toolbox.deviceInfo.selected >= 0
    implicitHeight: content.implicitHeight + 36
    color: theme.surface
    border.color: theme.line
    radius: 14

    FileDialog {
        id: chooseProgram
        title: "选择 FribbelsE7Optimizer.exe"
        nameFilters: ["Fribbels 程序 (*.exe)"]
        onAccepted: panel.toolbox.chooseFribbels(chooseProgram.selectedFile)
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: 18
        spacing: 10

        UiText {
            theme: panel.theme
            text: "自动获取装备"
            font.pixelSize: 17
            font.weight: Font.DemiBold
            Accessible.role: Accessible.Heading
        }
        UiText {
            theme: panel.theme
            text: "使用已安装且能扫描的 Fribbels，从选定的 MuMu 实例导出装备。"
            color: theme.muted
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        MumuPicker {
            theme: panel.theme
            toolbox: panel.toolbox
            Layout.fillWidth: true
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            ActionButton {
                theme: panel.theme
                objectName: "chooseFribbelsButton"
                text: "选择 Fribbels 程序"
                enabled: !panel.toolbox.busy
                onClicked: chooseProgram.open()
            }
            UiText {
                theme: panel.theme
                text: panel.settings.executable || "尚未选择程序"
                color: theme.muted
                font.pixelSize: 12
                elide: Text.ElideMiddle
                Layout.fillWidth: true
            }
        }
        UiText {
            theme: panel.theme
            text: panel.settings.error
            visible: text.length > 0
            color: theme.danger
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            Accessible.role: Accessible.AlertMessage
        }
        ActionButton {
            objectName: "openGearScanConfirmation"
            theme: panel.theme
            text: "确认获取装备"
            appearance: "primary"
            endGlyph: "arrow"
            enabled: panel.ready
            onClicked: confirmation.open()
        }
        UiText {
            objectName: "gearScanDetail"
            theme: panel.theme
            text: panel.result.detail.length > 0
                ? panel.result.status + " · " + panel.result.detail : panel.result.status
            visible: text.length > 0
            color: panel.result.outcome === "failed" ? theme.danger : theme.muted
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        UiText {
            objectName: "gearResumeHint"
            theme: panel.theme
            text: "本次装备还没保存。可直接点「继续导出」，工具箱会在需要时将 Fribbels 切到前台。切换后请让完成弹窗保持可见。"
            visible: panel.result.canResume
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        ActionButton {
            objectName: "resumeGearExportButton"
            theme: panel.theme
            text: "继续导出"
            visible: panel.result.canResume
            appearance: "primary"
            endGlyph: "arrow"
            onClicked: panel.toolbox.resumeGearExport()
        }
        UiText {
            theme: panel.theme
            text: panel.result.logPath
            visible: text.length > 0 && (panel.result.outcome === "failed" || panel.result.outcome === "pending")
            color: theme.muted
            font.pixelSize: 12
            elide: Text.ElideMiddle
            Layout.fillWidth: true
        }
    }

    ConfirmationDialog {
        id: confirmation
        objectName: "gearScanConfirmation"
        theme: panel.theme
        toolbox: panel.toolbox
        preferredWidth: 490
        title: "确认自动获取装备"
        onOpened: cancel.forceActiveFocus(Qt.TabFocusReason)
        onAccepted: panel.toolbox.startGearScan()

        body: [
            UiText {
                theme: panel.theme
                text: "获取装备约需 1–2 分钟。工具箱会在 MuMu 实例 " + panel.toolbox.deviceInfo.selected
                      + " 中重启第七史诗，打开全部装备并保存 gear.txt。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                theme: panel.theme
                text: "工具箱会在需要时将 Fribbels 切到前台。请保持 Fribbels 未最小化，切到前台后请勿遮挡窗口。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                theme: panel.theme
                text: "Fribbels 会把采集数据发给自己的服务器解析。扫描开始后取消，已采集的数据仍可能发送。"
                color: theme.muted
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
        ]
        footer: RowLayout {
            spacing: 8
            Item { Layout.fillWidth: true }
            ActionButton {
                id: cancel
                objectName: "cancelGearScanButton"
                theme: panel.theme
                text: "取消"
                Layout.bottomMargin: 12
                onClicked: confirmation.reject()
            }
            ActionButton {
                objectName: "confirmGearScanButton"
                theme: panel.theme
                text: "开始获取"
                appearance: "primary"
                enabled: panel.ready
                Layout.rightMargin: 14
                Layout.bottomMargin: 12
                onClicked: confirmation.accept()
            }
        }
    }
}
