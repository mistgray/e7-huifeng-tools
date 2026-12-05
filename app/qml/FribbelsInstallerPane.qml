import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

ColumnLayout {
    id: pane
    signal locateRequested
    signal chooseProgramRequested
    required property Theme theme
    required property var installers
    required property string componentName
    required property bool taskBusy
    required property bool allowAutomatic
    required property bool needsDownload
    required property string lookupStatus
    readonly property var downloads: installers.state
    readonly property var packageInfo: downloads.components[componentName]
    readonly property bool active: downloads.active === componentName
    readonly property bool ready: packageInfo.phase === "ready"
    readonly property bool automatic: packageInfo.canInstall && allowAutomatic
    readonly property bool archive: packageInfo.file.endsWith(".zip")
    readonly property bool canPrepare: !active && (!packageInfo.installed || needsDownload)
    spacing: 7

    UiText {
        theme: pane.theme
        text: pane.packageInfo.file + " · " + (pane.packageInfo.size / 1048576).toFixed(1) + " MiB"
        color: theme.muted
        font.pixelSize: 13
        wrapMode: Text.Wrap
        Layout.fillWidth: true
    }
    UiText {
        theme: pane.theme
        text: pane.packageInfo.status || pane.packageInfo.sources
        color: pane.packageInfo.phase === "failed" || pane.packageInfo.installFailed ? theme.danger
            : pane.ready || pane.packageInfo.installed ? theme.success : theme.muted
        font.pixelSize: 13
        wrapMode: Text.Wrap
        Layout.fillWidth: true
        Accessible.role: pane.packageInfo.phase === "failed" || pane.packageInfo.installFailed
            ? Accessible.AlertMessage : Accessible.StaticText
    }
    ProgressBar {
        visible: pane.active
        Layout.fillWidth: true
        from: 0
        to: pane.packageInfo.size
        value: pane.packageInfo.received || 0
        indeterminate: (value === 0 || pane.packageInfo.phase === "installing") && pane.theme.animations
        palette.highlight: pane.theme.accent
        Accessible.name: pane.componentName + " 安装包下载进度"
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 9

        ActionButton {
            objectName: "prepareInstallerButton" + pane.componentName
            theme: pane.theme
            appearance: "primary"
            visible: pane.canPrepare
            enabled: !pane.downloads.active && !pane.taskBusy
            text: !pane.ready ? (pane.automatic ? "下载并安装" : "下载安装包")
                : pane.automatic ? "自动安装" : pane.archive ? "打开安装包文件夹" : "打开安装包"
            onClicked: {
                if (!pane.ready)
                    pane.installers.download(pane.componentName, pane.automatic)
                else if (pane.automatic)
                    pane.installers.install(pane.componentName)
                else if (pane.archive)
                    pane.installers.openCacheFolder()
                else
                    pane.installers.openInstaller(pane.componentName)
            }
        }
        ActionButton {
            theme: pane.theme
            appearance: "link"
            visible: pane.canPrepare && pane.ready && pane.automatic && !pane.archive
            enabled: !pane.downloads.active && !pane.taskBusy
            text: "打开安装包"
            onClicked: pane.installers.openInstaller(pane.componentName)
        }
        ActionButton {
            theme: pane.theme
            appearance: "link"
            visible: pane.componentName === "Fribbels" && pane.canPrepare && pane.ready && !pane.archive
            enabled: !pane.downloads.active && !pane.taskBusy
            text: "下载并部署"
            onClicked: pane.installers.download(pane.componentName)
        }
        ActionButton {
            theme: pane.theme
            appearance: "link"
            visible: pane.canPrepare && !pane.ready
            enabled: !pane.downloads.active && !pane.taskBusy
            text: "选择本地安装包"
            onClicked: localInstaller.open()
        }
        UiText {
            theme: pane.theme
            visible: pane.active && pane.packageInfo.phase !== "installing"
            Layout.fillWidth: true
            text: ((pane.packageInfo.received || 0) / 1048576).toFixed(1) + " / "
                + (pane.packageInfo.size / 1048576).toFixed(1) + " MiB"
            color: theme.muted
            font.pixelSize: 13
        }
        ActionButton {
            theme: pane.theme
            appearance: "link"
            visible: pane.active && (pane.packageInfo.phase !== "installing" || pane.downloads.batch.phase === "working")
            enabled: pane.packageInfo.phase !== "stopping"
            text: pane.packageInfo.phase === "installing" ? "取消后续任务"
                : pane.downloads.batch.phase === "working" || pane.downloads.batch.phase === "stopping"
                ? "取消批量下载" : "取消"
            onClicked: pane.installers.cancel()
        }
    }
    UiText {
        theme: pane.theme
        visible: pane.ready && !pane.packageInfo.installed
        text: pane.packageInfo.hint
        color: theme.muted
        font.pixelSize: 13
        wrapMode: Text.Wrap
        Layout.fillWidth: true
    }
    RowLayout {
        visible: pane.componentName === "Fribbels"
        Layout.fillWidth: true

        ActionButton {
            objectName: "locateManagedFribbelsButton"
            theme: pane.theme
            appearance: "link"
            text: "查找默认位置"
            enabled: !pane.downloads.active && !pane.taskBusy
            onClicked: pane.locateRequested()
        }
        UiText {
            objectName: "managedFribbelsLookupStatus"
            theme: pane.theme
            text: pane.lookupStatus === "found" ? "已找到并填入程序位置"
                : pane.lookupStatus === "missing" ? "工具箱目录里未找到可用的 Fribbels。可以下载，或选择其他位置的安装。" : ""
            color: pane.lookupStatus === "found" ? theme.success : theme.muted
            visible: text.length > 0
            Layout.fillWidth: true
            font.pixelSize: 13
            wrapMode: Text.Wrap
        }
        ActionButton {
            theme: pane.theme
            appearance: "link"
            visible: pane.lookupStatus === "missing"
            enabled: !pane.downloads.active && !pane.taskBusy
            text: "选择其他位置"
            onClicked: pane.chooseProgramRequested()
        }
        Item { visible: !pane.lookupStatus; Layout.fillWidth: true }
    }
    FileDialog {
        id: localInstaller
        title: "选择 " + pane.componentName + " 安装包"
        nameFilters: pane.componentName === "Fribbels" ? ["Fribbels 安装包 (*.zip *.exe)"]
            : pane.packageInfo.file.endsWith(".msi") ? ["MSI 安装包 (*.msi)"] : ["EXE 安装包 (*.exe)"]
        onAccepted: pane.installers.useLocalFile(pane.componentName, selectedFile)
    }
}
