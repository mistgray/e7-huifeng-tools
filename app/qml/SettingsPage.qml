pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts

ColumnLayout {
    id: page
    required property Theme theme
    required property var toolbox
    property OnboardingFlow guide
    readonly property var fribbels: toolbox.gearSettings
    readonly property var environment: toolbox.fribbelsEnvironment
    readonly property var downloads: toolbox.fribbelsInstallers.state
    readonly property bool hasMissingInstaller: environment.items.some(item =>
        item.needsDownload && !downloads.components[item.name].prepared)
    property string openInstaller: downloads.active
    readonly property string visibleInstaller: downloads.active || openInstaller
    property string managedLookup: ""
    spacing: 17

    Connections {
        target: page.toolbox.fribbelsInstallers
        function onInstalled(name, executable, restartRequired) {
            if (name === "Fribbels")
                page.managedLookup = ""
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.bottomMargin: 4
        PageHeading {
            theme: page.theme
            title: "设置"
            summary: "刷取和装备获取共用这些设置。"
            Layout.fillWidth: true
        }
        ActionButton {
            objectName: "restartOnboarding"
            theme: page.theme
            text: "重新查看引导"
            appearance: "link"
            visible: page.guide?.available || false
            onClicked: page.guide.restart()
        }
    }

    Rectangle {
        objectName: "mumuSettingsCard"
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
        objectName: "fribbelsSettingsCard"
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

            RowLayout {
                Layout.fillWidth: true
                UiText {
                    theme: page.theme
                    text: "Fribbels 环境"
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                    Layout.fillWidth: true
                }
                ActionButton {
                    objectName: "checkFribbelsEnvironmentButton"
                    theme: page.theme
                    text: page.environment.checking ? "正在检查…" : "检查环境"
                    enabled: !page.environment.checking && !page.toolbox.busy && !page.downloads.active
                    onClicked: page.toolbox.checkFribbelsEnvironment()
                }
                ActionButton {
                    objectName: "downloadMissingFribbelsButton"
                    theme: page.theme
                    text: "一键下载并安装"
                    Accessible.description: "下载并安装缺少的 Fribbels、Java 或 Python。Npcap 下载后手动安装。"
                    enabled: page.hasMissingInstaller && !page.downloads.active
                        && !page.environment.checking && !page.toolbox.busy
                    onClicked: page.toolbox.downloadMissingFribbelsInstallers()
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 9
                objectName: "fribbelsProgramControls"

                ActionButton {
                    objectName: "chooseFribbelsButton"
                    theme: page.theme
                    text: "选择 Fribbels 程序"
                    enabled: !page.environment.checking && !page.toolbox.busy
                    onClicked: chooseProgram.open()
                }
                UiText {
                    theme: page.theme
                    text: page.fribbels.executable || page.environment.detected || "尚未设置程序位置"
                    color: theme.muted
                    elide: Text.ElideMiddle
                    Layout.fillWidth: true
                }
                ActionButton {
                    theme: page.theme
                    text: "使用检测到的程序"
                    appearance: "link"
                    visible: !!page.environment.detected
                    enabled: !page.toolbox.busy
                    onClicked: page.toolbox.useDetectedFribbels()
                }
            }
            UiText {
                theme: page.theme
                text: page.fribbels.error || page.environment.error || page.downloads.folderError
                visible: text.length > 0
                color: theme.danger
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                Accessible.role: Accessible.AlertMessage
            }

            RowLayout {
                Layout.fillWidth: true
                UiText {
                    theme: page.theme
                    text: page.environment.restartRequired ? "安装器要求重启。请重启 Windows 后复检，再开始获取装备。"
                        : "首次安装 Java，或首次配置自动扫描所需的 Python 和 Npcap 后，请重启 Windows 再检查。"
                    color: theme.muted
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
                ActionButton {
                    objectName: "openFribbelsInstallerFolderButton"
                    theme: page.theme
                    appearance: "link"
                    text: "打开安装包文件夹"
                    onClicked: page.toolbox.fribbelsInstallers.openCacheFolder()
                }
            }

            UiText {
                theme: page.theme
                visible: !!page.downloads.batch.phase
                text: {
                    const batch = page.downloads.batch
                    if (!batch.phase)
                        return ""
                    const prefix = batch.phase === "cancelled" ? "批量下载已取消 · " : ""
                    const failures = batch.failed ? "，" + batch.failed + " 项失败" : ""
                    return prefix + "已准备 " + batch.ready + " / " + batch.total + " 个安装包" + failures
                }
                color: page.downloads.batch.failed ? theme.logWarning : theme.muted
                font.pixelSize: 13
                Layout.fillWidth: true
            }

            ColumnLayout {
                objectName: "fribbelsDependencyRows"
                Layout.fillWidth: true
                spacing: 0

                Repeater {
                    model: page.environment.items

                    ColumnLayout {
                        id: checkRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 0

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 1
                            color: page.theme.line
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: 9
                            Layout.bottomMargin: 9
                            spacing: 14

                            UiText {
                                theme: page.theme
                                text: checkRow.modelData.name
                                font.weight: Font.Medium
                                Layout.preferredWidth: 74
                            }
                            UiText {
                                theme: page.theme
                                text: checkRow.modelData.detail
                                color: theme.muted
                                font.pixelSize: 13
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                            }
                            UiText {
                                theme: page.theme
                                text: checkRow.modelData.status
                                color: checkRow.modelData.state === "ready" ? theme.success
                                    : checkRow.modelData.state === "warning" ? theme.logWarning : theme.muted
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                            ActionButton {
                                objectName: "installerPanelButton" + checkRow.modelData.name
                                theme: page.theme
                                appearance: "link"
                                visible: checkRow.modelData.name === "Fribbels" || checkRow.modelData.state !== "idle"
                                    || page.downloads.active === checkRow.modelData.name
                                text: page.downloads.active === checkRow.modelData.name ? "查看进度" : "安装包"
                                Accessible.name: checkRow.modelData.name + " " + text
                                onClicked: page.openInstaller = page.openInstaller === checkRow.modelData.name
                                    ? "" : checkRow.modelData.name
                            }
                        }
                        Item {
                            id: packageSection
                            readonly property bool expanded: page.visibleInstaller === checkRow.modelData.name
                            Layout.fillWidth: true
                            implicitHeight: expanded && packageLoader.item ? packageLoader.item.implicitHeight + 13 : 0
                            visible: expanded || implicitHeight > 0
                            clip: page.theme.refined
                            Behavior on implicitHeight {
                                enabled: page.theme.refined && page.theme.animations
                                NumberAnimation { duration: page.theme.expressive ? 250 : 165; easing.type: Easing.OutCubic }
                            }
                            Loader {
                                id: packageLoader
                                width: parent.width
                                active: packageSection.expanded || packageSection.implicitHeight > 0
                                opacity: page.theme.expressive && item
                                    ? Math.min(1, 0.4 + 0.6 * packageSection.implicitHeight / Math.max(1, item.implicitHeight)) : 1
                                sourceComponent: FribbelsInstallerPane {
                                    theme: page.theme
                                    installers: page.toolbox.fribbelsInstallers
                                    componentName: checkRow.modelData.name
                                    taskBusy: page.toolbox.busy || page.environment.checking
                                    allowAutomatic: componentName === "Fribbels" || !!checkRow.modelData.needsDownload
                                    needsDownload: !!checkRow.modelData.needsDownload
                                    lookupStatus: page.managedLookup
                                    onLocateRequested: page.managedLookup = page.toolbox.findManagedFribbels() ? "found" : "missing"
                                    onChooseProgramRequested: chooseProgram.open()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    FileDialog {
        id: chooseProgram
        title: "选择 FribbelsE7Optimizer.exe"
        nameFilters: ["Fribbels 程序 (*.exe)"]
        onAccepted: {
            page.managedLookup = ""
            page.toolbox.chooseFribbels(selectedFile)
        }
    }
}
