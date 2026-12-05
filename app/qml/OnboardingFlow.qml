import QtQuick

QtObject {
    id: flow
    required property var toolbox
    required property string page
    readonly property bool available: typeof toolbox.setOnboardingStep === "function"
    readonly property var steps: available ? toolbox.onboardingProgress : ({})
    readonly property bool practiceStep: page === "home" || page === "settings"
        || (page === "shop" && stepFor("shop") === "controls")
    readonly property var cue: available && !toolbox.busy ? currentCue() : null
    readonly property bool homeNavigationLocked: page === "home" && cue?.chapter === "home"
    property string settingsOrigin: ""
    property string settingsStage: ""
    property int setupAttempts: 0
    property string setupIssue: ""
    readonly property string setupFeedback: [
        "",
        "还没配置完成。" + setupIssue,
        "还没配置完成哦。" + setupIssue,
        "还没配置完成哦。" + setupIssue.replace(/[。！？]$/, "") + "...",
        "还差一点，配置好再点。", "还没好。", "？", "..."
    ][setupAttempts]
    signal navigateRequested(string destination)

    function stepFor(chapter) {
        return steps[chapter] || ""
    }

    function complete(chapter) {
        if (available && stepFor(chapter) !== "done")
            toolbox.setOnboardingStep(chapter, "done")
    }

    function changingPage(origin, destination) {
        if (!available)
            return
        if (destination === "settings") {
            settingsOrigin = stepFor(origin) === "setup" && ["shop", "gear"].includes(origin) ? origin : ""
            settingsStage = ""
            setupAttempts = 0
            setupIssue = ""
        } else if (origin === "settings") {
            settingsOrigin = ""
        }
    }

    function restart() {
        if (available) {
            toolbox.resetOnboarding()
            navigateRequested("home")
        }
    }

    function finishSetup() {
        const chapter = settingsOrigin
        toolbox.setOnboardingStep(chapter, chapter === "shop" ? "game" : "auto")
        navigateRequested(chapter)
    }

    function act(action, chapter) {
        switch (action) {
        case "settings":
            toolbox.setOnboardingStep(chapter, "setup")
            navigateRequested("settings")
            break
        case "fribbels":
            settingsStage = "program"
            break
        case "fribbelsDependencies":
            settingsStage = "dependencies"
            break
        case "practiceSetup":
            setupAttempts = 0
            setupIssue = ""
            settingsStage = "practice"
            break
        case "verifySetup": {
            const issue = toolbox.onboardingSetupIssue(chapter)
            if (issue) {
                setupAttempts = issue === setupIssue ? Math.min(setupAttempts + 1, 7) : 1
                setupIssue = issue
                return false
            }
            finishSetup()
            break
        }
        case "askSkipSetup":
            settingsStage = "skip"
            break
        case "skipSetup":
            finishSetup()
            break
        case "replaySetup":
            setupAttempts = 0
            setupIssue = ""
            settingsStage = ""
            break
        default:
            toolbox.setOnboardingStep(chapter, action)
        }
    }

    function card(chapter, position, total, target, title, detail, art, primary, action,
                  features = [], image = "", section = "", previous = "") {
        return {chapter, position, total, target, title, detail, art, primary, action, features, image, section, previous}
    }

    function currentCue() {
        switch (page) {
        case "home": return homeCue(stepFor("home"))
        case "shop": return shopCue(stepFor("shop"))
        case "gear": return gearCue(stepFor("gear"))
        case "history":
            return stepFor("history") === "done" ? null : card("history", 1, 1, "historySidebar",
                "在这里回看刷取", toolbox.historyInfo.count > 0
                    ? "左侧点开某次刷取看详情，右侧可以查看累计运势和最近的走势。"
                    : "左边是一局示例。完成刷取后，可以在这里点开每局详情，右侧会显示累计统计和运势走势。",
                "guide", "知道了", "done")
        case "settings": return settingsCue()
        default: return null
        }
    }

    function homeCue(step) {
        switch (step) {
        case "done": return null
        case "shopLocation":
            return card("home", 2, 4, "homeShopButton", "在秘密商店自动刷书签",
                "点击这张卡片进入刷取界面。快刷平均约 3 秒一刷，结束后还能查看运势。",
                "features", "下一个入口", "gearLocation")
        case "gearLocation":
            return card("home", 3, 4, "homeGearButton", "一键获取装备并评分",
                "打开装备评分，就能从 MuMu 获取装备数据，再到百里查看装备分。",
                "features", "下一步", "start")
        case "start":
            return card("home", 4, 4, "latestRunCard", "刷取历史",
                "这张卡片会显示最近一次刷取。从卡片进入刷取历史，还能看每局结果、累计运势和近期走势。",
                "guide", "完成引导", "done")
        default:
            return card("home", 1, 4, "", "欢迎来到灰风工具箱",
                "我带你认一认首页的入口。首次打开秘密商店或装备评分时，还会有各自的引导。想重看时，打开「设置 → 重新查看引导」。",
                "welcome", "看看首页", "shopLocation")
        }
    }

    function gameCard(position, title, detail, image, primary, action, previous) {
        return card("shop", 4, 5, "bookmarkGameRequirements", title, detail,
            "setup", primary, action, [], image, "MuMu 与游戏配置  " + position + " / 6", previous)
    }

    function shopCue(step) {
        switch (step) {
        case "done": return null
        case "why":
            return card("shop", 2, 5, "", "为什么选择 e7灰风工具箱",
                "选好次数就能挂机刷书签，结束后可以回看刷取结果和运势。实际速度会随设备和网络变化。",
                "features", "开始配置", "setup",
                ["快刷平均约 3 秒一刷", "无需手动启动 MuMu", "断网和意外恢复", "运势评价"])
        case "setup":
            return card("shop", 3, 5, "bookmarkSettingsButton", "找到游戏所在的 MuMu 实例",
                "先到工具箱的设备设置确认 MuMu 安装目录，再选中装有国服《第七史诗》的实例。",
                "setup", "前往设置", "settings")
        case "game":
            return gameCard(1, "打开 MuMu 设备设置",
                "这部分约需 3–5 分钟。打开刚选中的 MuMu 实例，点右上角菜单，进入「设备设置」。可以边看图边操作，再回来点下一步。",
                "mumu-menu", "下一步", "gameDisplay", "")
        case "gameDisplay":
            return gameCard(2, "设置分辨率和 DPI",
                "在 MuMu 的「设备设置 → 显示」中，选择 1280 × 720、240 DPI 并保存。碰到重启提示时，按 MuMu 提示重启实例。",
                "mumu-display", "下一步", "gameClickEffects", "game")
        case "gameClickEffects":
            return gameCard(3, "关闭游戏点击效果",
                "确认 MuMu 和游戏都已更新，然后登录国服《第七史诗》。在「游戏设置 → 效果」中关闭「画面点击效果」，避免点击动画干扰识图。",
                "game-click-effects", "下一步", "gameLobbyMode", "gameDisplay")
        case "gameLobbyMode":
            return gameCard(4, "关闭大厅观赏模式",
                "在「游戏设置 → 游戏详细设置」中关闭「大厅观赏模式」，这样工具箱才能使用大厅菜单进入商店。",
                "game-lobby-mode", "下一步", "gameLobbySettings", "gameClickEffects")
        case "gameLobbySettings":
            return gameCard(5, "打开大厅设置",
                "回到游戏主界面，打开右上角菜单，点击菜单底部带齿轮的小房子图标。图中用红框标出了入口。",
                "game-lobby-settings", "下一步", "gameCafe", "gameLobbyMode")
        case "gameCafe":
            return gameCard(6, "把咖啡馆设为大厅",
                "选择「咖啡馆」，再点「设为大厅」。如果咖啡馆已经是当前大厅，可以直接继续。",
                "game-cafe", "看看怎么刷取", "controls", "gameLobbySettings")
        case "controls":
            return card("shop", 5, 5, "bookmarkPlanAndEstimate", "选次数，看看预计收获",
                "选预设次数或自定义次数。旁边会估算书签、奖牌、天空石和金币。快速刷取适合日常使用。准备好后，点卡片底部的「确认刷取」。",
                "guide", "完成引导", "done", [], "", "", "gameCafe")
        default:
            return card("shop", 1, 5, "", "欢迎使用秘密商店",
                "这里可以自动刷新商店，购买誓约书签和神秘奖牌。先看看快刷能帮你做什么。",
                "welcome", "继续", "why")
        }
    }

    function gearCue(step) {
        switch (step) {
        case "done": return null
        case "why":
            return card("gear", 2, 5, "", "为什么选择 e7灰风工具箱",
                "跟着设置准备好环境，之后就能一键获取装备，导出后直接打开百里评分网页。",
                "features", "开始配置", "setup", ["按提示配置", "一键获取装备", "快速导出"])
        case "setup":
            return card("gear", 3, 5, "gearSettingsButton", "准备 MuMu 和 Fribbels",
                "先确认游戏所在的 MuMu 实例，再检查装备扫描需要的 Fribbels、Java、Python 和 Npcap。",
                "setup", "前往设置", "settings")
        case "auto":
            return card("gear", 4, 5, "gearAcquisitionCard", "一键获取装备",
                "点「确认获取装备」开始。扫描期间尽量不要操作 MuMu 和 Fribbels。完成后，工具箱会自动选中新保存的装备文件。",
                "guide", "看看如何评分", "file")
        case "file":
            return card("gear", 5, 5, "gearFileCard", "查看百里装备分",
                "获取完成后，点「打开评分网页」，在百里装备分上传这次生成的 gear.txt，即可查看评分。",
                "guide", "完成引导", "done")
        default:
            return card("gear", 1, 5, "", "欢迎使用装备评分",
                "在这里一键从 MuMu 获取装备，再去百里装备分查看评分。",
                "welcome", "继续", "why")
        }
    }

    function settingsCue() {
        if (!settingsOrigin || stepFor(settingsOrigin) === "done")
            return null
        if (settingsStage === "program")
            return card("gear", 3, 5, "fribbelsProgramControls", "选择 Fribbels 程序",
                "已经装好时，点「选择 Fribbels 程序」找到它的 exe。工具箱找到程序时，也可以点「使用检测到的程序」。尚未安装的话，下一步可以查看怎么安装。",
                "setup", "查看环境检查", "fribbelsDependencies")
        if (settingsStage === "dependencies")
            return card("gear", 3, 5, "fribbelsDependencyRows", "检查四项扫描环境",
                "点「检查环境」看这四项的状态，缺项可用「一键下载并安装」。Npcap 下载后需手动安装。首次配置 Java、Python 或 Npcap 后，请重启 Windows 再复检。",
                "setup", "开始配置", "practiceSetup")
        if (settingsStage === "practice" || settingsStage === "skip")
            return configurationCue()
        return mumuSettingsCue(settingsOrigin, 3, 5,
            settingsOrigin === "shop" ? "开始配置" : "继续配置 Fribbels",
            settingsOrigin === "shop" ? "practiceSetup" : "fribbels")
    }

    function configurationCue() {
        const shop = settingsOrigin === "shop"
        if (settingsStage === "skip") {
            const feature = shop ? "自动刷取" : "一键获取装备"
            return Object.assign(card(settingsOrigin, 3, 5, "", "先跳过配置？",
                    "可以先看后面的引导。之后要使用" + feature + "，还需要回到设置完成配置。",
                    "setup", "返回配置", "practiceSetup"),
                { settingsPanel: true, secondary: "好的", secondaryAction: "skipSetup" })
        }
        return Object.assign(card(settingsOrigin, 3, 5, "", "现在可以动手配置了",
                shop ? "在设置里检测 MuMu、选好游戏实例，完成后点下方按钮确认。"
                    : "在设置里选好 MuMu 实例，完成 Fribbels 环境检查，再点下方按钮确认。",
                "setup", "配置好了！", "verifySetup"),
            { settingsPanel: true, secondary: "跳过", secondaryAction: "askSkipSetup" })
    }

    function mumuSettingsCue(chapter, position, total, primary, action) {
        return card(chapter, position, total, "mumuSettingsCard", "检测 MuMu，再选择实例",
            "点「检测 MuMu 设备」或「刷新实例列表」，工具箱会自动查找 MuMu。找不到时可手动选目录。图中的 #0、#1 各是一台虚拟设备，也就是一个实例。请选择装有国服《第七史诗》的那一台。",
            "setup", primary, action, [], "mumu-device-manager")
    }
}
