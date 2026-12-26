pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

ColumnLayout {
    id: page
    required property Theme theme
    required property var toolbox
    property OnboardingFlow guide
    property real viewportHeight: 0
    signal logsRequested()
    readonly property var fribbels: toolbox.gearSettings
    readonly property var environment: toolbox.fribbelsEnvironment
    readonly property var downloads: toolbox.fribbelsInstallers.state
    readonly property bool hasMissingInstaller: environment.items.some(item =>
        item.needsDownload && !downloads.components[item.name].prepared)
    property string openInstaller: ""
    readonly property string visibleInstaller: downloads.active ? "" : openInstaller
    property string managedLookup: ""
    spacing: 17

    property SetupCoach coach
    signal revealAt(real position)
    readonly property bool guided: !!guide?.configuring
    readonly property bool shopOnly: guided && guide.settingsOrigin === "shop"
    readonly property var devices: toolbox.deviceInfo
    readonly property bool deviceReady: !!devices.ready
    readonly property bool programReady: !!fribbels.locationReady && environment.verified
        && environment.items.some(row => row.name === "Fribbels" && row.state === "ready")
    readonly property string highlight: guided ? coach.errorTarget : ""
    readonly property bool locked: toolbox.busy || environment.checking || !!downloads.active
    readonly property bool pendingPlan: hasMissingInstaller && !!environment.verified && !environment.restartRequired
    property bool editDevice: false
    property bool showDetails: false
    property bool tutorial: false
    property bool entering: false
    onEnteringChanged: {
        if (entering) settleLesson.stop()
        else if (guided) settleLesson.restart()
    }
    readonly property bool automatic: guided && coach.automatic
    readonly property bool choosingProgram: automatic && coach.automaticAction === "program"
    function detectSetup() {
        if (!automatic || toolbox.busy) return
        if (!devices.checking) toolbox.discoverDevices()
        if (!shopOnly && !environment.checking && !downloads.active)
            toolbox.checkFribbelsEnvironment()
    }
    Connections {
        target: page.coach
        function onActionRequested(action) {
            if (!page.automatic || page.toolbox.busy) return
            switch (action) {
            case "start": page.detectSetup(); break
            case "directory": picker.chooseDirectory(); break
            case "instance": picker.chooseInstance(); break
            case "discover": page.toolbox.discoverDevices(); break
            case "program": chooseProgram.open(); break
            case "install": plan.prepare(); break
            case "npcap": plan.prepare("Npcap", "open"); break
            case "check": case "restart": page.toolbox.checkFribbelsEnvironment(); break
            }
        }
    }
    readonly property string lesson: guided ? coach.lesson : ""
    readonly property bool learningDevice: ["practice","practiceDirectory","practiceInstance"].includes(lesson)
    readonly property bool learningGear: guided && !learningDevice && !coach.confirming
    readonly property Item focusItem: {
        switch (lesson) {
        case "practice": return tutorial && shopOnly ? deviceExample : picker
        case "practiceDirectory": return picker
        case "practiceInstance": return picker.instanceBox.visible ? picker.instanceBox : picker
        case "practiceIntro": return programTitle
        case "practiceProgram": return choosingProgram ? programTitle : programActions
        case "practiceInstall": return automatic ? environmentTitle : programActions
        case "practiceEnvironment": return environmentTitle
        default: return null
        }
    }
    function presentLesson() {
        if (!guided) return
        tutorial = lesson === "practice"
        editDevice = learningDevice || (coach.confirming && !deviceReady)
        showDetails = lesson === "practiceEnvironment" || lesson === "practiceInstall"
        // Let the example image and dependency rows finish changing the card heights.
        settleLesson.restart()
    }
    Timer { id: settleLesson; interval: 50; onTriggered: page.positionLesson() }
    function positionLesson() {
        if (!guided || entering) return
        if (coach.awaitingStart) { revealAt(0); return }
        if (coach.confirming) {
            if (coach.missing) locate(coach.missing)
            else revealAt(shopOnly ? 0 : fribbelsSettings.y)
            return
        }
        const card = learningDevice ? mumuSettings : fribbelsSettings
        const anchor = focusItem.mapToItem(page, 0, 0).y
        const top = lesson === "practiceEnvironment" && viewportHeight >= 230
            ? programActions.mapToItem(page, 0, 0).y : anchor
        const padding = focusItem === deviceExample ? 0 : 32
        revealAt(card.height <= viewportHeight - 12 ? card.y : Math.max(card.y, top - padding))
    }
    onLessonChanged: Qt.callLater(presentLesson)
    onChoosingProgramChanged: if (choosingProgram) settleLesson.restart()
    Icon {
        objectName: "lessonPointer"
        parent: page.learningGear ? fribbelsSettings : mumuSettings
        visible: !!page.focusItem
        name: "arrow"
        color: page.theme.accent
        width: 16; height: 16
        x: 1; z: 1
        y: page.focusItem ? page.focusItem.y + Math.min(21, page.focusItem.height / 2) - 8
                + (page.learningGear ? fribbelsContent.y : mumuContent.y)
                + (page.focusItem === picker.instanceBox ? picker.y : 0) : 0
    }
    readonly property bool details: showDetails || choosingProgram || !!downloads.active || !!environment.restartRequired ||
        (programReady && !environment.ready) || (guided && !shopOnly && deviceReady && programReady)
    function sectionItem(index) {
        return [mumuSettings, fribbelsSettings, logSettings, aboutSettings][index]
    }
    function locate(target) {
        tutorial = false
        if (target === "instance" || target === "directory") {
            editDevice = true
            Qt.callLater(() => {
                const box = picker.instanceBox
                if (target === "instance" && box.visible && viewportHeight < mumuSettings.height)
                    revealAt(box.mapToItem(page, 0, 0).y - 54)
                else
                    revealAt(mumuSettings.y)
            })
        } else if (target === "Fribbels" || target === "restart") {
            revealAt(fribbelsSettings.y)
        } else {
            showDetails = true
            Qt.callLater(() => {
                const index = environment.items.findIndex(item => item.name === target)
                const row = dependencyList.itemAt(index)
                if (row) revealAt(row.mapToItem(page, 0, 0).y)
            })
        }
    }
    Connections {
        target: page.guide
        function onLocateRequested(target) { page.locate(target) }
    }
    Component.onCompleted: {
        Qt.callLater(presentLesson)
    }
    InstallPlanDialog {
        id: plan
        theme: page.theme
        toolbox: page.toolbox
        environment: page.environment
        onChooseProgram: chooseProgram.open()
    }

    Connections {
        target: page.toolbox.fribbelsInstallers
        function onInstalled(name, executable, restartRequired) {
            if (name === "Fribbels")
                page.managedLookup = ""
        }
    }

    Rectangle {
        id: mumuSettings
        objectName: "mumuSettingsCard"
        Layout.fillWidth: true
        implicitHeight: mumuContent.implicitHeight + 36
        radius: 15
        color: page.theme.surface
        border.color: page.highlight === "directory" || page.devices.error ? page.theme.danger
            : page.learningDevice ? page.theme.accent : page.theme.line
        ColumnLayout {
            id: mumuContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 10
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Icon { name: "monitor"; color: page.theme.accent }
                UiText { theme: page.theme; text: "MuMu 模拟器"; font.pixelSize: 18; font.weight: Font.Bold }
                UiText {
                    theme: page.theme
                    text: page.deviceReady ? page.devices.selectedLabel : page.guided ? "" : "刷书签和获取装备共用"
                    font.pixelSize: 13
                    color: page.deviceReady ? theme.success : theme.muted
                    Layout.fillWidth: true
                    elide: Text.ElideMiddle
                }
                ActionButton {
                    theme: page.theme
                    visible: page.deviceReady && !page.learningDevice
                    text: page.editDevice ? "收起" : "更换实例"
                    endGlyph: page.editDevice ? "chevronUp" : "chevronDown"
                    appearance: "link"
                    onClicked: page.editDevice = !page.editDevice
                }
            }
            UiText {
                theme: page.theme
                visible: !page.deviceReady || page.editDevice || (page.guided && !page.automatic)
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: page.highlight === "directory" ? "请先检测 MuMu，找不到时可以手动选择安装目录。"
                    : "检测会自动查找安装位置。每个实例是一台虚拟设备，请选装有国服《第七史诗》的那一台。"
                color: page.highlight === "directory" ? theme.danger : theme.muted
                font.pixelSize: 13
            }
            MumuPicker {
                id: picker
                theme: page.theme
                toolbox: page.toolbox
                highlight: page.highlight
                visible: !page.deviceReady || page.editDevice
                Layout.fillWidth: true
            }
            ActionButton {
                visible: (page.guided && !page.automatic) || page.editDevice
                theme: page.theme
                appearance: "link"
                text: page.tutorial ? "收起实例示意图" : "查看 MuMu 实例示意图"
                onClicked: page.tutorial = !page.tutorial
            }
            Image {
                id: deviceExample
                objectName: "deviceExample"
                visible: page.tutorial
                source: visible ? "../assets/onboarding/mumu-device-manager.png" : ""
                sourceClipRect: Qt.rect(0,0,860,372)
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(204, Math.max(112, page.viewportHeight - 246))
                fillMode: Image.PreserveAspectFit
                mipmap: true
            }
        }
    }
    Rectangle {
        id: fribbelsSettings
        objectName: "fribbelsSettingsCard"
        visible: !page.shopOnly
        Layout.fillWidth: true
        implicitHeight: fribbelsContent.implicitHeight + 40
        radius: 15
        color: page.theme.surface
        border.color: ["Fribbels","restart"].includes(page.highlight) || page.fribbels.error ? page.theme.danger
            : page.learningGear ? page.theme.accent : page.theme.line
        ColumnLayout {
            id: fribbelsContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 20
            spacing: 11
            RowLayout {
                id: programTitle
                objectName: "fribbelsProgramControls"
                Layout.fillWidth: true
                spacing: 9
                Image { source: "../assets/onboarding/fribbels.png"; Layout.preferredWidth: 28; Layout.preferredHeight: 28; mipmap: true }
                UiText { theme: page.theme; text: "Fribbels 配装器"; font.pixelSize: 18; font.weight: Font.Bold }
                Item { Layout.fillWidth: true }
                UiText {
                    objectName: "fribbelsLocationReadyBadge"
                    theme: page.theme
                    text: page.downloads.active ? "正在准备" : page.environment.checking ? "检查中…"
                        : page.environment.restartRequired ? "等待重启"
                        : page.environment.ready ? "扫描环境已就绪"
                        : page.programReady ? "程序已找到" : page.environment.items[0]?.status || "未检查"
                    color: page.environment.ready ? theme.success : theme.logWarning
                    font.pixelSize: 13
                }
            }
            UiText {
                theme: page.theme
                visible: !page.programReady || page.guided
                text: "工具箱用它从游戏导出装备，再交给百里评分。已有 gear.txt 可以直接选择文件评分。"
                color: theme.muted
                font.pixelSize: 13
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }
            UiText {
                theme: page.theme
                visible: !!page.fribbels.executable
                text: page.fribbels.executable
                color: theme.muted
                elide: Text.ElideMiddle
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                HoverHandler { id: pathHover }
                AppHint {
                    theme: page.theme
                    active: pathHover.hovered && parent.truncated
                    text: parent.text
                }
            }
            UiText {
                theme: page.theme
                visible: !page.programReady && !page.environment.checking && !page.choosingProgram
                text: page.fribbels.locationReady ? page.environment.items[0].detail || "请重新检查配装器。"
                    : "电脑上已经有配装器？请选择 FribbelsE7Optimizer.exe，无需重复安装。"
                color: page.highlight === "Fribbels" ? theme.danger : theme.ink
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }
            Flow {
                id: programActions
                Layout.fillWidth: true
                spacing: 8
                ActionButton {
                    objectName: "chooseFribbelsButton"
                    visible: !page.choosingProgram
                    theme: page.theme
                    text: page.programReady ? "更换程序" : "选择已有程序"
                    appearance: page.programReady ? "secondary" : "primary"
                    enabled: !page.locked
                    onClicked: chooseProgram.open()
                }
                ActionButton {
                    objectName: "checkFribbelsEnvironmentButton"
                    theme: page.theme
                    text: page.environment.checking ? "正在检查…" : "重新检查"
                    enabled: !page.locked
                    onClicked: page.toolbox.checkFribbelsEnvironment()
                }
                ActionButton {
                    objectName: "downloadMissingFribbelsButton"
                    theme: page.theme
                    text: page.programReady ? "查看缺少的组件" : "没有安装？查看安装方案"
                    appearance: page.programReady ? "primary" : "link"
                    visible: page.pendingPlan && !page.locked && !page.automatic
                    onClicked: plan.prepare()
                }
            }
            UiText {
                theme: page.theme
                text: page.fribbels.error || page.environment.error || page.downloads.folderError
                visible: !!text
                color: theme.danger
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            UiText {
                theme: page.theme
                visible: page.environment.restartRequired || !!page.downloads.active || !!page.downloads.batch.phase
                text: {
                    const b = page.downloads.batch
                    if (page.downloads.active)
                        return "正在处理 " + page.downloads.active + (b.total ? "　·　已处理 " + (b.ready+b.failed) + " / " + b.total : "")
                    if (page.environment.restartRequired)
                        return "请重启 Windows 再检查。可以在装备评分页继续上次配置。"
                    return (b.phase === "cancelled" ? "已取消后续操作" : "已处理 " + (b.ready + b.failed) + " 项")
                        + (b.failed ? "，失败 " + b.failed + " 项，请展开查看" : "")
                }
                color: page.environment.restartRequired || page.downloads.batch.failed ? theme.logWarning : theme.muted
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.fillWidth: true
                visible: !!page.downloads.active
                readonly property var current: page.downloads.components[page.downloads.active] || ({})
                LoadingProgress {
                    theme: page.theme
                    Layout.fillWidth: true
                    from: 0
                    to: parent.current.size || 1
                    value: parent.current.received || 0
                    indeterminate: !value || parent.current.phase === "installing"
                }
                ActionButton {
                    theme: page.theme
                    visible: parent.current.phase !== "installing" || page.downloads.batch.phase === "working"
                    text: parent.current.phase === "installing" ? "取消后续任务" : "取消下载"
                    enabled: parent.current.phase !== "stopping"
                    onClicked: page.toolbox.fribbelsInstallers.cancel()
                }
            }
            RowLayout {
                id: environmentTitle
                Layout.fillWidth: true
                UiText {
                    theme: page.theme
                    text: "扫描环境"
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                }
                ActionButton {
                    objectName: "openFribbelsInstallerFolderButton"
                    theme: page.theme
                    visible: page.details
                    appearance: "link"
                    text: "安装包目录"
                    onClicked: page.toolbox.fribbelsInstallers.openCacheFolder()
                }
                ActionButton {
                    theme: page.theme
                    text: page.details ? "收起检查结果" : "查看检查结果"
                    endGlyph: page.details ? "chevronUp" : "chevronDown"
                    appearance: "link"
                    visible: !page.choosingProgram && !page.downloads.active && !page.environment.restartRequired &&
                        !(page.programReady && (!page.environment.ready || page.guided))
                    onClicked: page.showDetails = !page.showDetails
                }
            }
            ColumnLayout {
                objectName: "fribbelsDependencyRows"
                visible: page.details
                Layout.fillWidth: true
                spacing: 0

                Repeater {
                    id: dependencyList
                    model: page.environment.items

                    ColumnLayout {
                        id: checkRow
                        readonly property string name: modelData.name
                        readonly property var pkg: page.downloads.components[name]
                        readonly property bool manual: name === "Npcap" && pkg.phase === "ready" && modelData.state !== "ready"
                        readonly property bool warn: page.highlight === name || pkg.phase === "failed" || !!pkg.installFailed
                        visible: name !== "Fribbels" || !page.programReady || page.downloads.active === name
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 0

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 1
                            color: page.theme.line
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: summary.implicitHeight + 14
                            radius: 10
                            color: checkRow.warn ? Qt.alpha(page.theme.danger, 0.04) : "transparent"
                            border.color: checkRow.warn ? page.theme.danger : "transparent"
                            RowLayout {
                                id: summary
                                anchors.fill: parent
                                anchors.margins: 7
                                spacing: 8

                                UiText {
                                    theme: page.theme
                                    text: checkRow.modelData.name
                                    font.weight: Font.Medium
                                    Layout.preferredWidth: 74
                                }
                                UiText {
                                    theme: page.theme
                                    text: checkRow.pkg.installFailed || checkRow.pkg.phase === "failed" ? checkRow.pkg.status
                                        : checkRow.manual ? "安装包已下载，请手动安装。首次安装后请重启 Windows 再检查。"
                                        : checkRow.modelData.detail || "请先检查环境"
                                    color: checkRow.warn ? theme.danger : theme.muted
                                    font.pixelSize: 13
                                    wrapMode: Text.Wrap
                                    Layout.fillWidth: true
                                }
                                UiText {
                                    theme: page.theme
                                    text: checkRow.manual ? "待安装" : checkRow.modelData.status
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
                                    text: checkRow.manual ? "打开安装包" : page.downloads.active === checkRow.name ? "进行中"
                                        : packageSection.expanded ? "收起" : checkRow.modelData.state === "ready" ? "详情" : "处理"
                                    enabled: !page.locked && !!page.environment.verified
                                    Accessible.name: checkRow.name + " " + text
                                    onClicked: {
                                        if (checkRow.manual) plan.prepare("Npcap", "open")
                                        else page.openInstaller = page.openInstaller === checkRow.name ? "" : checkRow.name
                                    }
                                }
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
                                    taskBusy: page.locked || !page.environment.verified
                                    allowAutomatic: componentName === "Fribbels" || !!checkRow.modelData.needsDownload
                                    needsDownload: !!checkRow.modelData.needsDownload
                                    lookupStatus: page.managedLookup
                                    onPlanRequested: mode => plan.prepare(checkRow.name, mode)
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

    Rectangle {
        id: logSettings
        visible: !page.guided
        objectName: "logSettingsSection"
        Layout.fillWidth: true
        implicitHeight: logContent.implicitHeight + 40
        radius: 15
        color: page.theme.surface
        border.color: page.theme.line

        ColumnLayout {
            id: logContent
            anchors.fill: parent
            anchors.margins: 20
            spacing: 10

            UiText {
                theme: page.theme
                text: "日志与数据"
                font.pixelSize: 17
                font.weight: Font.DemiBold
                Accessible.role: Accessible.Heading
            }
            UiText {
                theme: page.theme
                text: "可按类型清理运行日志、历史记录、装备文件和评分图。删除前会列出清单，供你确认。"
                color: theme.muted
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font.pixelSize: 13
            }
            RowLayout {
                Layout.fillWidth: true
                ActionButton {
                    theme: page.theme
                    text: "查看运行日志"
                    glyph: "file"
                    onClicked: page.logsRequested()
                }
                ActionButton {
                    objectName: "openCleanupTypeDialog"
                    theme: page.theme
                    text: "清理本地数据"
                    enabled: !!page.toolbox.cleanupTypes && !page.toolbox.busy
                    onClicked: cleanup.chooseTypes()
                }
                Item { Layout.fillWidth: true }
            }
            UiText {
                theme: page.theme
                text: page.toolbox.storageMessage || ""
                visible: !!text
                color: theme.muted
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                Accessible.role: Accessible.AlertMessage
            }
        }
    }

    Rectangle {
        id: aboutSettings
        visible: !page.guided
        objectName: "aboutSettingsSection"
        Layout.fillWidth: true
        implicitHeight: aboutContent.implicitHeight + 40
        radius: 15
        color: page.theme.surface
        border.color: page.theme.line

        ColumnLayout {
            id: aboutContent
            anchors.fill: parent
            anchors.margins: 20
            spacing: 8
            UiText {
                theme: page.theme
                text: "关于"
                font.pixelSize: 17
                font.weight: Font.DemiBold
                Accessible.role: Accessible.Heading
            }
            UiText {
                theme: page.theme
                text: "e7灰风工具箱" + (page.toolbox.version ? " · v" + page.toolbox.version : "")
                color: page.theme.muted
            }
        }
    }

    Item {
        visible: !page.guided
        implicitHeight: Math.max(0, page.viewportHeight - aboutSettings.implicitHeight - 60)
    }

    CleanupDialog {
        id: cleanup
        theme: page.theme
        toolbox: page.toolbox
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
