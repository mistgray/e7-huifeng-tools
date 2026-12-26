import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: panel
    objectName: "gearAcquisitionCard"
    required property Theme theme
    required property var toolbox
    property var scorer: null
    signal settingsRequested
    readonly property var settings: toolbox.gearSettings
    readonly property var result: toolbox.gearScan
    readonly property var devices: toolbox.deviceInfo
    readonly property var environment: toolbox.fribbelsEnvironment
    readonly property bool configured: environment.ready && hasDevice
    readonly property bool needsConfiguration: !devices.checking && !environment.checking
                                  && !toolbox.fribbelsInstallers.state.active && !configured
    readonly property bool onlineScoring: !!scorer?.available
    readonly property bool ready: !toolbox.busy && !scorer?.busy && !devices.checking
                                  && !toolbox.fribbelsInstallers.state.active
                                  && configured
    readonly property bool hasDevice: devices.ready ?? (devices.directory.length > 0 && devices.selected >= 0)
    readonly property bool scanning: toolbox.busy && toolbox.run.mode === "equipment"
    readonly property bool working: scanning || !!scorer?.busy
    readonly property var score: scorer?.state || ({})
    readonly property bool pendingExport: !working && !!result.canResume
    readonly property bool batchStopped: !!score.batchStopped && !score.retry
    readonly property bool scoreError: !working && (!!score.retry || batchStopped) && !pendingExport
    readonly property bool setupMode: !working && !scoreError && !pendingExport && !configured
    readonly property string setupTitle: {
        if (devices.checking) return "正在检测 MuMu"
        if (devices.error) return "请检查 MuMu 设备"
        if (!devices.directory) return "请先检测 MuMu"
        if (!hasDevice) return devices.selected < 0 && devices.choices?.length
            ? "请选择 MuMu 实例" : "请重新检测 MuMu"
        if (environment.checking) return "正在检查扫描环境"
        if (toolbox.fribbelsInstallers.state.active) return "正在准备扫描环境"
        if (environment.restartRequired) return "请重启 Windows"
        return "请检查配装器和扫描环境"
    }
    readonly property string setupHint: {
        if (!hasDevice) {
            if (devices.checking) return "正在查找安装目录和可用实例。"
            if (devices.error) return devices.error
            if (!devices.directory) return "点此卡片前往设置，检测 MuMu 安装位置。"
            if (devices.selected < 0 && devices.choices?.length)
                return "已找到 " + devices.choices.length + " 个实例。点此卡片，选装有国服《第七史诗》的那台。"
            return "点此卡片，在设置中核对 MuMu 安装目录并刷新实例列表。"
        }
        if (environment.restartRequired) return "重启后请回到设置重新检查环境。"
        if (!needsConfiguration) return "准备完成后会自动更新状态。"
        const missing = environment.items.filter(item => item.state === "warning").map(item => item.name)
        return (missing.length ? missing.join("、") + " 尚未就绪。" : "") + "点此卡片前往设置检查环境。"
    }
    implicitHeight: Math.max(306, content.implicitHeight + 48)
    gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: panel.theme.heroStart }
        GradientStop { position: 1; color: panel.theme.heroEnd }
    }
    radius: 16
    border.color: cardAction.visualFocus || cardAction.hovered ? theme.accent
                  : Qt.tint(theme.line, Qt.alpha(theme.accent, 0.12))
    scale: cardAction.down ? 0.986 : 1
    Behavior on scale { enabled: panel.theme.animations; NumberAnimation { duration: 110 } }
    Behavior on border.color { enabled: panel.theme.animations; ColorAnimation { duration: 140 } }

    AbstractButton {
        id: cardAction
        objectName: "openGearScanConfirmation"
        contentItem: Item {}
        background: null
        anchors.fill: parent
        visible: !panel.working && !panel.scoreError && !panel.result.canResume
        enabled: visible && (panel.setupMode || panel.ready)
        hoverEnabled: true
        text: panel.setupMode ? "前往设备设置" : panel.onlineScoring ? "一键获取评分" : "获取装备"
        HoverHandler { enabled: cardAction.enabled; cursorShape: Qt.PointingHandCursor }
        onClicked: {
            if (panel.setupMode)
                panel.settingsRequested()
            else
                confirmation.openForScan(panel.onlineScoring)
        }
    }
    Item {
        anchors.fill: parent
        anchors.margins: 2
        clip: true
        Canvas {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: -42
            width: 265
            height: width
            opacity: 0.12
            property color ink: panel.theme.accent
            onInkChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.scale(width / 200, height / 200)
                ctx.translate(100, 100)
                ctx.rotate(Math.PI / 18)
                ctx.strokeStyle = ink
                ctx.lineWidth = 1.6
                ctx.setLineDash([2, 5])
                ctx.beginPath()
                ctx.arc(0, 0, 91, 0, 2 * Math.PI)
                ctx.stroke()
                ctx.setLineDash([])
                ctx.beginPath()
                ctx.arc(0, 0, 77, 0, 2 * Math.PI)
                ctx.stroke()
                ctx.translate(-100, -100)
                ctx.beginPath()
                ctx.moveTo(36, 81)
                ctx.lineTo(65, 46)
                ctx.lineTo(135, 46)
                ctx.lineTo(164, 81)
                ctx.lineTo(100, 158)
                ctx.closePath()
                ctx.moveTo(36, 81)
                ctx.lineTo(164, 81)
                ctx.moveTo(65, 46)
                ctx.lineTo(76, 81)
                ctx.lineTo(100, 46)
                ctx.lineTo(124, 81)
                ctx.lineTo(135, 46)
                ctx.moveTo(76, 81)
                ctx.lineTo(100, 158)
                ctx.lineTo(124, 81)
                ctx.stroke()
            }
        }
    }
    ColumnLayout {
        id: content
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 27
        spacing: 11
        RowLayout {
            Layout.fillWidth: true
            Rectangle {
                radius: 15
                implicitHeight: 30
                implicitWidth: badge.implicitWidth + 24
                color: Qt.alpha(panel.theme.surface, 0.86)
                Row {
                    id: badge
                    anchors.centerIn: parent
                    spacing: 7
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 7
                        height: 7
                        radius: 4
                        color: panel.working ? panel.theme.accent : panel.scoreError || panel.setupMode || panel.pendingExport
                               ? panel.theme.logWarning : panel.theme.success
                    }
                    UiText {
                        theme: panel.theme
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        text: panel.scanning ? "第 " + Math.max(1, panel.result.step) + " / " + panel.result.steps + " 步"
                            : panel.working ? "评分中" : panel.pendingExport ? "待导出"
                            : panel.scoreError ? (panel.batchStopped ? "批量评分" : "可重试")
                            : panel.configured ? "已就绪" : panel.needsConfiguration ? "待配置" : "检查中"
                    }
                }
            }
            Item { Layout.fillWidth: true }
        }
        UiText {
            theme: panel.theme
            text: panel.scanning ? panel.result.status : panel.working ? "正在获取百里评分"
                : panel.pendingExport ? "装备尚未导出"
                : panel.scoreError && panel.batchStopped ? (panel.score.phase === "failed" ? "批量评分未完成" : "已停止批量评分")
                : panel.scoreError ? (panel.score.phase === "failed" ? "评分未完成" : "已取消评分")
                : panel.setupMode ? panel.setupTitle : "从 MuMu 获取装备"
            font.pixelSize: 28
            font.weight: Font.Bold
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            Accessible.role: Accessible.Heading
        }
        UiText {
            theme: panel.theme
            visible: !!text
            text: panel.pendingExport ? "" : panel.setupMode ? (panel.hasDevice ? "MuMu · 实例 " + panel.devices.selected
                : panel.environment.ready ? "Fribbels 扫描环境已就绪" : "") : panel.scoreError || (panel.working && !panel.scanning)
                ? "" : "MuMu · 实例 " + panel.devices.selected + (panel.working ? "" : "　 /　约 1–2 分钟")
            font.weight: Font.DemiBold
        }
        UiText {
            theme: panel.theme
            text: panel.pendingExport ? panel.result.detail
                : panel.scanning ? panel.result.detail : panel.working || panel.scoreError ? panel.score.detail
                : panel.setupMode ? panel.setupHint
                : panel.onlineScoring ? "工具箱会导出 gear.txt，提交给百里并保存评分原图。"
                : "使用 Fribbels 从选定的 MuMu 实例导出 gear.txt。"
            visible: !!text
            color: panel.scoreError ? theme.danger : theme.muted
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        LoadingProgress {
            objectName: "gearScoringProgress"
            theme: panel.theme
            Layout.fillWidth: true
            visible: panel.working
            indeterminate: !panel.scanning || !panel.result.step || panel.result.step === panel.result.steps
            value: panel.result.step / Math.max(1, panel.result.steps)
        }
        UiText {
            theme: panel.theme
            text: panel.settings.error
            visible: !!text
            color: theme.danger
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 9
            Layout.topMargin: 10
            visible: !panel.scanning
            ActionButton {
                objectName: "cancelGearScoring"
                theme: panel.theme
                text: panel.score.batchActive ? "停止批量评分" : "取消评分"
                visible: panel.working
                onClicked: panel.scorer.cancel()
            }
            ActionButton {
                objectName: "retryGearScoring"
                theme: panel.theme
                text: "重试评分"
                appearance: "primary"
                visible: panel.scoreError && !!panel.score.retry
                enabled: !panel.toolbox.busy
                onClicked: panel.scorer.retry()
            }
            ActionButton {
                theme: panel.theme
                text: panel.batchStopped ? "知道了" : "退出重试"
                visible: panel.scoreError
                onClicked: panel.scorer.dismissRetry()
            }
            Rectangle {
                objectName: "startGearScanAndScore"
                visible: cardAction.visible && panel.configured
                implicitWidth: actionLabel.implicitWidth + 28
                implicitHeight: 42
                radius: 11
                color: cardAction.down ? panel.theme.accentPressed
                       : cardAction.hovered ? panel.theme.accentHover : panel.theme.accent
                opacity: cardAction.enabled ? 1 : 0.55
                Behavior on color { enabled: panel.theme.animations; ColorAnimation { duration: 120 } }
                Row {
                    id: actionLabel
                    anchors.centerIn: parent
                    spacing: 8
                    UiText {
                        theme: panel.theme
                        color: theme.accentInk
                        text: cardAction.text
                        font.weight: Font.DemiBold
                    }
                    Icon { name: "arrow"; color: panel.theme.accentInk; anchors.verticalCenter: parent.verticalCenter }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: !panel.working && !panel.scoreError && !panel.pendingExport
                     && panel.result.outcome === "failed" && !panel.result.path
            UiText {
                objectName: "gearScanDetail"
                theme: panel.theme
                text: panel.result.detail.length > 0
                    ? panel.result.status + " · " + panel.result.detail : panel.result.status
                color: theme.danger
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            ActionButton {
                objectName: "dismissGearFailureButton"
                theme: panel.theme
                text: "关闭提示"
                appearance: "link"
                Layout.alignment: Qt.AlignTop
                onClicked: panel.toolbox.dismissGearFailure()
            }
        }
        UiText {
            objectName: "gearResumeHint"
            theme: panel.theme
            text: "点「继续导出」后，请保持 Fribbels 导入页和完成弹窗可见。"
                + (panel.result.resumeWithScore ? "保存后会继续提交给百里评分。" : "本次只保存 Gear 文件。")
            visible: panel.pendingExport
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        RowLayout {
            visible: panel.pendingExport
            spacing: 10
            ActionButton {
                objectName: "resumeGearExportButton"
                theme: panel.theme
                text: "继续导出"
                appearance: "primary"
                endGlyph: "arrow"
                onClicked: panel.toolbox.resumeGearExport()
            }
            ActionButton {
                objectName: "dismissGearExportButton"
                theme: panel.theme
                text: "退出本次导出"
                onClicked: leaveExport.open()
            }
        }
        UiText {
            theme: panel.theme
            text: panel.result.logPath
            visible: !panel.working && !panel.scoreError && text.length > 0 && (panel.result.outcome === "failed" || panel.result.outcome === "pending")
            color: theme.muted
            font.pixelSize: 12
            elide: Text.ElideMiddle
            Layout.fillWidth: true
        }
    }

    ConfirmationDialog {
        id: leaveExport
        objectName: "leaveGearExportDialog"
        theme: panel.theme
        toolbox: panel.toolbox
        preferredWidth: 430
        title: "退出本次导出？"
        body: [
            UiText {
                theme: panel.theme
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: "退出后将无法从工具箱继续这次导出。Fribbels 会保持打开，如需本次结果，请在开始新扫描前手动保存。已有文件和历史记录都会保留。"
            }
        ]
        footer: RowLayout {
            Item { Layout.fillWidth: true }
            ActionButton {
                theme: panel.theme
                text: "返回"
                Layout.bottomMargin: 12
                onClicked: leaveExport.reject()
            }
            ActionButton {
                theme: panel.theme
                objectName: "confirmLeaveGearExport"
                text: "确认退出"
                appearance: "danger"
                Layout.bottomMargin: 12
                Layout.rightMargin: 14
                enabled: panel.pendingExport
                onClicked: leaveExport.accept()
            }
        }
        onAccepted: if (panel.pendingExport) panel.toolbox.dismissGearExport()
    }

    ConfirmationDialog {
        id: confirmation
        objectName: "gearScanConfirmation"
        theme: panel.theme
        toolbox: panel.toolbox
        preferredWidth: 530
        property bool withScore: false
        title: panel.onlineScoring ? "确认获取装备并评分" : "确认自动获取装备"

        function openForScan(score) {
            withScore = score
            noticeCountdown.prepare(panel.settings.waitComplete === false ? 8 : 0)
            open()
        }

        onOpened: {
            cancel.forceActiveFocus(Qt.TabFocusReason)
            noticeCountdown.begin()
        }
        onAboutToHide: noticeCountdown.stop()
        onAccepted: {
            if (noticeCountdown.secondsRemaining !== 0)
                return
            if (withScore) {
                panel.toolbox.allowGearScoring()
                panel.toolbox.startGearScanAndScore()
            } else {
                panel.toolbox.startGearScan()
            }
        }

        CountdownTimer {
            id: noticeCountdown
            onElapsed: panel.toolbox.completeGearScanWait()
        }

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
                text: "工具箱会按需将 MuMu 和 Fribbels 切到前台。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                objectName: "gearScanHandsOffNotice"
                theme: panel.theme
                text: "运行期间请尽量不要操作电脑，避免切换、遮挡或最小化窗口。"
                color: theme.danger
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                theme: panel.theme
                text: "Fribbels 会把采集数据发给自己的服务器解析。扫描开始后取消，已采集的数据仍可能发送。"
                color: theme.muted
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            UiText {
                theme: panel.theme
                visible: panel.onlineScoring
                text: "选择「确认获取并评分」会将 gear.txt 提交给百里（e7bot.top）并保存评分图。「仅导出装备」只保存文件，不提交给百里。"
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            },
            Rectangle {
                objectName: "gearScanNetworkNotice"
                Layout.fillWidth: true
                implicitHeight: networkNotice.implicitHeight + 20
                color: panel.theme.raised
                border.color: panel.theme.line
                radius: 10

                ColumnLayout {
                    id: networkNotice
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.topMargin: 10
                    anchors.bottomMargin: 10
                    spacing: 4

                    UiText {
                        theme: panel.theme
                        text: "扫描前建议暂时关闭 VPN 或代理的 TUN 模式，以免影响 Fribbels 读取装备。"
                        font.weight: Font.DemiBold
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }
                    UiText {
                        theme: panel.theme
                        text: "如果 Fribbels 报错或扫不到装备，可以查阅官方 README 的排障说明。"
                        color: panel.theme.muted
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }
                    ActionButton {
                        theme: panel.theme
                        text: "查看 Fribbels 排障说明"
                        appearance: "link"
                        endGlyph: "arrow"
                        onClicked: Qt.openUrlExternally("https://github.com/fribbels/Fribbels-Epic-7-Optimizer#automatic-importer-troubleshooting")
                    }
                }
            }
        ]
        footer: RowLayout {
            spacing: 8

            UiText {
                objectName: "gearScanCountdownLabel"
                theme: panel.theme
                text: noticeCountdown.secondsRemaining > 0 ? noticeCountdown.secondsRemaining + " 秒后可开始" : ""
                color: panel.theme.muted
                font.pixelSize: 12
                elide: Text.ElideRight
                Layout.fillWidth: true
                Layout.leftMargin: 20
                Layout.bottomMargin: 12
            }
            ActionButton {
                id: cancel
                objectName: "cancelGearScanButton"
                theme: panel.theme
                text: "取消"
                Layout.bottomMargin: 12
                onClicked: confirmation.reject()
            }
            ActionButton {
                objectName: "exportGearOnlyButton"
                theme: panel.theme
                visible: panel.onlineScoring
                text: "仅导出装备"
                enabled: panel.ready && noticeCountdown.secondsRemaining === 0
                Layout.bottomMargin: 12
                onClicked: {
                    confirmation.withScore = false
                    confirmation.accept()
                }
            }
            ActionButton {
                objectName: "confirmGearScanButton"
                theme: panel.theme
                text: panel.onlineScoring ? "确认获取并评分" : "开始获取"
                appearance: "primary"
                enabled: panel.ready && noticeCountdown.secondsRemaining === 0
                Layout.rightMargin: 14
                Layout.bottomMargin: 12
                onClicked: confirmation.accept()
            }
        }
    }
}
