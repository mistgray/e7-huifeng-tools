import QtQuick
import QtQuick.Layouts

Rectangle {
    id: coach
    objectName: "setupCoach"
    required property Theme theme
    required property OnboardingFlow guide
    property bool scrolling: false
    readonly property var toolbox: guide.toolbox
    readonly property var devices: toolbox.deviceInfo
    readonly property var env: toolbox.fribbelsEnvironment
    readonly property var downloads: toolbox.fribbelsInstallers.state
    readonly property bool gear: guide.settingsOrigin === "gear"
    readonly property bool automatic: guide.steps[guide.settingsOrigin] === "practiceAuto"
    property bool started: false
    readonly property bool awaitingStart: automatic && !started
    Timer { id: introduction; interval: 1200 }
    onAutomaticChanged: {
        started = false
        introduction.stop()
    }
    signal actionRequested(string action)
    readonly property bool needsDevice: introduction.running || devices.checking || !devices.ready
    readonly property bool pendingInstall: gear && env.verified && env.items.some(row =>
        row.needsDownload && !downloads.components[row.name].prepared)
    readonly property string automaticAction: {
        if (awaitingStart) return "start"
        if (introduction.running || devices.checking || toolbox.busy) return "wait"
        if (!devices.ready) {
            if (devices.locationMissing) return "directory"
            if (!devices.error && devices.choices.length) return "instance"
            return "discover"
        }
        if (checking) return "wait"
        if (done) return "continue"
        if (env.restartRequired) return "restart"
        if (!env.verified) return "check"
        if (!programReady) return "program"
        if (pendingInstall) return "install"
        if (env.items.some(row => row.name === "Npcap" && row.state !== "ready")
                && downloads.components.Npcap.phase === "ready") return "npcap"
        return "check"
    }
    readonly property string automaticTitle: ({
        start: gear ? "自动配置装备获取" : "自动配置 MuMu",
        wait: introduction.running ? "正在自动配置" : devices.checking ? "正在查找 MuMu" : "正在准备",
        directory: "找到 MuMu 安装目录", instance: "已找到 " + (devices.choices?.length || 0) + " 个实例",
        discover: "检查 MuMu 设备", program: "需要 Fribbels 配装器",
        install: "补齐扫描环境", npcap: "手动安装 Npcap", restart: "请重启 Windows",
        check: "重新检查扫描环境", continue: "自动配置完成"
    })[automaticAction]
    readonly property string automaticText: {
        if (awaitingStart) return gear
            ? "我会查找 MuMu 和 Fribbels 配装器，检查扫描环境。已有组件可以直接使用，缺少组件时会先请你确认安装。"
            : "我会查找 MuMu 的安装位置和安卓实例。只有一台时自动选中，有多台时请选装有国服《第七史诗》的那台。"
        if (introduction.running) return gear ? "自动查找 MuMu 实例，并检查配装器和扫描环境。"
            : "自动查找 MuMu 安装目录和实例。只有一台设备时会自动选中。"
        switch (automaticAction) {
        case "directory": return "没找到 MuMu。按提示找到安装文件夹，再点「选择安装目录」。"
        case "discover": return devices.error || "请先在 MuMu 中创建安卓设备，安装国服《第七史诗》后再检测。"
        case "instance": return "已自动找到 MuMu。每台安卓设备就是一个实例，请选装有国服《第七史诗》的那台。工具箱会记住你的选择。"
        case "wait": return devices.checking ? "正在查找安装位置和安卓实例。只有一台时会自动选中。" : reason
        case "program": return "已有配装器？请选择 FribbelsE7Optimizer.exe。没装过就点「帮我安装」，确认后我会一起补齐缺少的组件。"
        case "install": return "还缺 " + env.items.filter(row => row.needsDownload && !downloads.components[row.name].prepared)
            .map(row => row.name).join("、") + "。确认清单后自动准备，Npcap 需要手动安装。"
        case "npcap": return "打开安装包，按提示完成安装。首次安装后请重启 Windows，再回到装备评分继续。"
        case "restart": return "安装程序要求重启。重启后打开「装备评分」，继续上次配置即可。"
        case "check": return env.error || "请按检查结果处理未就绪的项目，完成后重新检查。"
        default: return "已自动检测 MuMu，当前使用 " + devices.selectedLabel + "。" + (gear
            ? "配装器和扫描环境均已通过检查，无需再安装。" : "无需手动填写路径，接下来按图核对模拟器和游戏设置。")
        }
    }
    readonly property string actionLabel: ({
        wait: "请稍候…", directory: "选择安装目录", discover: "重新检测", instance: "选择实例",
        program: "选择已有程序", install: "补齐运行环境", npcap: "打开安装包",
        restart: "重新检查", check: "重新检查", continue: "核对游戏设置"
    })[automaticAction]
    readonly property bool narrow: width > 400
    // Lesson position is saved independently of the live readiness checks.
    readonly property var lessons: gear
        ? ["practice", "practiceIntro", "practiceProgram", "practiceEnvironment", "practiceInstall", "practiceConfirm"]
        : ["practice", "practiceDirectory", "practiceInstance", "practiceConfirm"]
    readonly property int step: Math.max(0, lessons.indexOf(guide.steps[guide.settingsOrigin]))
    readonly property string lesson: awaitingStart ? "practiceReady" : !automatic ? lessons[step]
        : needsDevice ? (automaticAction === "instance" ? "practiceInstance" : "practiceDirectory")
        : done ? "practiceConfirm" : programReady ? "practiceInstall" : "practiceProgram"
    readonly property bool confirming: lesson === "practiceConfirm"
    readonly property string heading: {
        if (automatic) return automaticTitle
        switch (lesson) {
        case "practice": return gear ? "选择 MuMu 实例" : "认识 MuMu 实例"
        case "practiceDirectory": return "找到 MuMu 安装目录"
        case "practiceInstance": return "选择游戏所在的实例"
        case "practiceIntro": return "认识 Fribbels 配装器"
        case "practiceProgram": return "选择或安装配装器"
        case "practiceEnvironment": return "查看扫描环境"
        case "practiceInstall": return "补齐组件与复检"
        default: return done ? "配置已完成" : checking ? "正在检查配置" : "确认配置"
        }
    }
    readonly property string instructions: {
        switch (lesson) {
        case "practice": return gear
            ? "每台安卓设备就是一个实例。点「检测 MuMu 设备」或「刷新实例列表」自动搜索安装位置，对照下方示意图中的编号，选装有国服《第七史诗》的那台。找不到时点「找不到 MuMu 位置？」。"
            : "打开 MuMu 模拟器的设备管理页。图中 #0 和 #1 是两台独立的安卓设备，也叫实例。记下装有国服《第七史诗》的那台设备的编号和名称。"
        case "practiceDirectory": return "点「检测 MuMu 设备」或「刷新实例列表」，工具箱会自动搜索安装位置。找不到时，点「找不到 MuMu 位置？」查看方法，再用「选择安装目录」指定文件夹。"
        case "practiceInstance": return "在实例列表中对照编号和名称，选装有游戏的那台。没有找到？先在 MuMu 中创建设备、安装游戏，再回来刷新列表。"
        case "practiceIntro": return "认准卡片上的图标。Fribbels 是《第七史诗》的配装器，能从游戏中导出装备。工具箱会调用它获取 Gear 文件，再交给百里评分。"
        case "practiceProgram": return programReady
            ? "工具箱已找到配装器。核对程序路径，想用另一个版本时点「更换程序」。不需要重复安装。"
            : "已有配装器时，点「选择已有程序」，选中 FribbelsE7Optimizer.exe。还没安装时，先点「重新检查」，再查看安装方案，确认后工具箱会自动部署配装器。"
        case "practiceEnvironment": return "点「重新检查」，查看下方各项状态。Java 运行配装器后台，Python 执行扫描脚本，Npcap 用来读取扫描数据。绿色表示该项已就绪。"
        case "practiceInstall": return "有缺项时，查看安装方案并确认下载。Npcap 需要点「打开安装包」手动安装。首次安装这些依赖后请重启 Windows，再从装备评分继续配置，点「重新检查」。全部就绪可直接继续。"
        default: return ""
        }
    }
    readonly property bool programReady: !!toolbox.gearSettings.locationReady && !!env.verified
        && env.items.some(row => row.name === "Fribbels" && row.state === "ready")
    readonly property bool readyHere: automatic ? automaticAction === "continue" : !checking && (confirming ? done
        : lesson === "practiceDirectory" ? toolbox.mumuLocationReady
        : lesson === "practice" || lesson === "practiceInstance" ? !!devices.ready
        : lesson === "practiceIntro" || lesson === "practiceProgram" ? programReady : done)
    function go(index) {
        if (index < 0 || index >= lessons.length) return
        reset()
        guide.toolbox.setOnboardingStep(guide.settingsOrigin, lessons[index])
    }
    readonly property bool checking: devices.checking || (gear && (env.checking || !!downloads.active))
    readonly property string missing: !toolbox.mumuLocationReady ? "directory"
        : devices.error ? "directory" : !devices.ready ? "instance" : !gear ? ""
        : env.restartRequired ? "restart"
        : !env.verified || !toolbox.gearSettings.locationReady ? "Fribbels"
        : env.items.find(row => row.state !== "ready")?.name || (env.ready ? "" : "Fribbels")
    readonly property bool done: !missing && !checking
    property bool skipping: false
    property int attempts: 0
    readonly property string errorTarget: attempts && !checking ? missing : ""
    readonly property string reason: {
        if (devices.checking) return "正在检测 MuMu，请稍候。"
        if (missing === "directory") return "请检测 MuMu 或手动选择安装目录。"
        if (missing === "instance") return "请选择装有国服《第七史诗》的实例。"
        if (checking) return downloads.active ? "正在准备 " + downloads.active + "，请稍候。" : "正在检查配装器和扫描环境。"
        if (done) return gear ? "扫描环境已就绪，接下来核对模拟器和游戏设置。" : "实例已选好，接下来核对游戏设置。"
        if (missing === "restart") return "请重启 Windows，复检后继续引导。"
        if (missing === "Fribbels") return "请选择已有配装器，或查看安装方案。"
        if (missing === "Npcap" && downloads.components.Npcap.phase === "ready") return "请打开 Npcap 安装包并手动安装。"
        return "请检查 " + missing + "，按该行提示处理后复检。"
    }
    readonly property string message: skipping ? "跳过后仍需完成配置才能运行。" : automatic ? automaticText : !confirming ? instructions :
        attempts < 2 ? reason : attempts < 4 ? reason.replace(/[。！]$/, "") + (attempts === 2 ? "哦。" : "哦…")
        : ["还差一点，配置好再点。", "还没好。", "？", "…"][attempts-4]
    function reset() { attempts = 0 }
    onVisibleChanged: { reset(); skipping = false }
    onMissingChanged: reset()
    Connections {
        target: coach.toolbox
        function onDevicesChanged() { coach.reset() }
        function onFribbelsEnvironmentChanged() { if (coach.gear) coach.reset() }
        function onGearSettingsChanged() { if (coach.gear) coach.reset() }
    }
    Connections {
        target: coach.toolbox.fribbelsInstallers
        function onChanged() { if (coach.gear) coach.reset() }
    }
    function verify() {
        if (skipping) { skipping = false; return }
        if (automatic && automaticAction !== "continue") {
            actionRequested(automaticAction)
            return
        }
        if (!confirming) { go(step + 1); return }
        if (checking) return
        if (done && !toolbox.onboardingSetupIssue(guide.settingsOrigin)) {
            guide.finishSetup()
            return
        }
        if (!missing) {
            if (gear) toolbox.checkFribbelsEnvironment()
            return
        }
        attempts = missing === "restart" ? 1 : Math.min(7, attempts+1)
        guide.locateRequested(missing)
        if (theme.animations) feedback.restart()
    }
    property real feedbackOpacity: 1
    NumberAnimation { id: feedback; target: coach; property: "feedbackOpacity"; from: 0.69; to: 1; duration: 245 }
    radius: 16
    border.color: readyHere ? theme.success : theme.line
    color: theme.surface
    implicitHeight: body.implicitHeight + (narrow ? 16 : 36)
    ColumnLayout {
        id: body
        opacity: coach.scrolling ? 0.76 : coach.feedbackOpacity
        Behavior on opacity { enabled: coach.theme.animations; NumberAnimation { duration: 130 } }
        anchors.centerIn: parent
        width: parent.width - (coach.narrow ? 24 : 36)
        spacing: coach.narrow ? 4 : 14
        RowLayout {
            Layout.fillWidth: true
            Image {
                visible: !coach.narrow
                source: "../assets/onboarding/" + (coach.confirming && coach.done ? "welcome" : "setup") + ".png"
                Layout.preferredWidth: 46
                Layout.preferredHeight: 46
                mipmap: true
            }
            Item {
                id: readyCheck
                visible: coach.readyHere && !coach.skipping
                Layout.preferredWidth: 21; Layout.preferredHeight: 21
                Rectangle { anchors.fill: parent; radius: 11; color: Qt.alpha(coach.theme.success,.14) }
                Item {
                    id: checkMask
                    clip: true; width: 21; height: 21
                    Icon { x: 1; y: 1; width: 19; height: 19; name: "check"; color: coach.theme.success }
                }
                onVisibleChanged: if (visible && coach.theme.animations) checkEntry.restart()
                NumberAnimation { id: checkEntry; target: checkMask; property: "width"; from: 0; to: 21; duration: 340 }
            }
            UiText {
                theme: coach.theme
                text: coach.skipping ? "先跳过配置？" : coach.heading
                font.pixelSize: coach.narrow ? 14 : 16
                font.weight: Font.Bold
                color: coach.readyHere ? theme.success : theme.ink
                Layout.fillWidth: !coach.narrow
                wrapMode: Text.Wrap
            }
            UiText {
                theme: coach.theme
                visible: !coach.skipping && !coach.automatic
                text: (coach.step + 1) + " / " + coach.lessons.length
                color: theme.accent
                font.pixelSize: 12
            }
            UiText {
                visible: coach.narrow
                theme: coach.theme
                text: coach.message
                font.pixelSize: 12
                color: theme.muted
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }
        }
        RowLayout {
            visible: !coach.narrow && !coach.automatic
            Layout.fillWidth: true
            Repeater {
                model: coach.lessons.length
                Rectangle {
                    required property int index
                    Layout.fillWidth: true
                    implicitHeight: 5; radius: 2
                    color: index <= coach.step ? coach.theme.accent : coach.theme.raised
                    Behavior on color { enabled: coach.theme.animations; ColorAnimation { duration: 210 } }
                }
            }
        }
        UiText {
            theme: coach.theme
            visible: !coach.narrow
            text: coach.message
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            Layout.minimumHeight: 48
        }
        LoadingProgress {
            theme: coach.theme
            Layout.fillWidth: true
            visible: coach.automatic && coach.automaticAction === "wait" && !coach.skipping
            indeterminate: true
        }
        Flow {
            Layout.fillWidth: true
            spacing: 4
            ActionButton {
                objectName: "guideSetupBack"
                theme: coach.theme
                visible: !coach.automatic && coach.step > 0 && !coach.skipping
                text: "上一步"
                appearance: "link"
                onClicked: coach.go(coach.step - 1)
            }
            ActionButton {
                id: beginSetup
                objectName: "guideStartConfiguration"
                visible: coach.awaitingStart && !coach.skipping
                enabled: !coach.toolbox.busy
                text: "自动配置"
                glyph: "sparkle"
                appearance: "primary"
                theme: coach.theme
                implicitHeight: 38
                onClicked: {
                    if (!coach.awaitingStart) return
                    introduction.restart()
                    coach.started = true
                    coach.actionRequested("start")
                }
                background: Rectangle {
                    radius: 11
                    scale: beginSetup.feedbackScale
                    border.width: beginSetup.visualFocus ? 2 : 0
                    border.color: coach.theme.accentInk
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: beginSetup.down ? coach.theme.accentPressed : coach.theme.accent }
                        GradientStop { position: 1; color: coach.theme.dark ? "#9cdbff" : "#4856bc" }
                    }
                    Rectangle {
                        width: 42
                        height: parent.height - 4
                        y: 2
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: "#00ffffff" }
                            GradientStop { position: .5; color: "#44ffffff" }
                            GradientStop { position: 1; color: "#00ffffff" }
                        }
                        opacity: sweep.running ? Math.sin(Math.PI * sweep.progress) : 0
                        SequentialAnimation {
                            id: sweep
                            property real progress: 0
                            running: beginSetup.visible && coach.theme.animations
                            loops: Animation.Infinite
                            NumberAnimation { target: sweep; property: "progress"; from: 0; to: 1; duration: 1250 }
                            PauseAnimation { duration: 1700 }
                        }
                        x: 5 + (parent.width - width - 10) * sweep.progress
                    }
                }
            }
            ActionButton {
                objectName: "guidePrimary"
                visible: !coach.awaitingStart || coach.skipping
                theme: coach.theme
                text: coach.skipping ? "返回配置" : coach.automatic ? coach.actionLabel : !coach.confirming ? "下一步"
                    : coach.done ? "核对游戏设置" : "配置好了！"
                appearance: "primary"
                enabled: coach.skipping || (coach.automatic ? coach.automaticAction !== "wait" : !coach.confirming || !coach.checking)
                implicitHeight: 36
                onClicked: coach.verify()
            }
            ActionButton {
                theme: coach.theme
                objectName: "guideInstallFribbels"
                visible: coach.automatic && !coach.skipping && coach.automaticAction === "program" && coach.pendingInstall
                text: "帮我安装"
                onClicked: coach.actionRequested("install")
            }
            ActionButton {
                theme: coach.theme
                appearance: "link"
                visible: coach.automatic && !coach.skipping && ["directory","npcap"].includes(coach.automaticAction)
                text: coach.needsDevice ? "重新检测" : "重新检查"
                onClicked: coach.actionRequested(coach.needsDevice ? "discover" : "check")
            }
            ActionButton {
                theme: coach.theme
                visible: !introduction.running && (!coach.confirming || !coach.done || coach.skipping)
                appearance: "link"
                objectName: "guideSetupSecondary"
                text: coach.skipping ? "好的" : "跳过"
                onClicked: {
                    if (coach.skipping) coach.guide.finishSetup()
                    else coach.skipping = true
                }
            }
            ActionButton {
                theme: coach.theme
                visible: (coach.automatic || coach.confirming) && !coach.skipping && !introduction.running
                appearance: "link"
                text: coach.automatic ? "分步教程" : "重看配置教程"
                objectName: "guideReplaySetup"
                onClicked: coach.go(0)
            }
            ActionButton {
                theme: coach.theme
                visible: !coach.automatic && !coach.skipping
                appearance: "link"
                text: "返回自动配置"
                onClicked: coach.toolbox.setOnboardingStep(coach.guide.settingsOrigin, "practiceAuto")
            }
        }
    }
}
