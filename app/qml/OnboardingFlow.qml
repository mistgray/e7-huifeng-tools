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
    readonly property bool configuring: page === "settings" && !!settingsOrigin && stepFor(settingsOrigin) !== "done"
    signal navigateRequested(string destination)
    signal locateRequested(string target)

    function replay(chapter) {
        toolbox.replayChapter(chapter)
        navigateRequested(chapter)
    }

    function stepFor(chapter) {
        const step = steps[chapter] || ""
        return step.startsWith("practice") ? "practice" : step
    }

    function complete(chapter) {
        if (available && stepFor(chapter) !== "done")
            toolbox.setOnboardingStep(chapter, "done")
    }

    function changingPage(origin, destination) {
        if (!available)
            return
        if (destination === "settings") {
            settingsOrigin = ["setup", "practice"].includes(stepFor(origin)) && ["shop", "gear"].includes(origin) ? origin : ""
            if (settingsOrigin && stepFor(settingsOrigin) !== "practice")
                toolbox.setOnboardingStep(settingsOrigin, "practiceAuto")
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
        toolbox.setOnboardingStep(chapter, "game")
        navigateRequested(chapter)
    }

    function act(action, chapter) {
        switch (action) {
        case "gameFinished":
            toolbox.setOnboardingStep("gameTutorial", "done")
            toolbox.setOnboardingStep(chapter, chapter === "shop" ? "controls" : "auto")
            break
        case "settings":
            if (stepFor(chapter) !== "practice")
                toolbox.setOnboardingStep(chapter, "setup")
            navigateRequested("settings")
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
        if ((page === "shop" || page === "gear") && stepFor(page).startsWith("game"))
            return gameCue(stepFor(page))
        switch (page) {
        case "home": return homeCue(stepFor("home"))
        case "shop": return shopCue(stepFor("shop"))
        case "gear": return gearCue(stepFor("gear"))
        case "history":
            switch (stepFor("history")) {
            case "done": return null
            case "summary": return card("history", 2, 2, "historyOverviewScroll",
                "看累计结果和阶段运势", "右侧汇总选中的记录。向下看走势图，每个点代表一局结束时的运势。上方可选择是否计入模拟和异常记录。",
                "guide", "知道了", "done")
            default: return card("history", 1, 2, "historySidebar",
                "在这里回看刷取", (toolbox.historyInfo.count ? "" : "左边这局是示例，不计入统计。")
                    + "点一局查看结算，点「…」可以置顶、多选或删除记录。",
                "guide", "看看运势", "summary")
            }
        case "scoreHistory":
            switch (stepFor("scoreHistory")) {
            case "done": return null
            case "overview": return card("scoreHistory", 2, 3, "gearScoreHistoryOverview",
                "用基准看装备提升", "在一条旧记录的「…」里选为基准，再点「评分总览」，就能对比最新分数和六维变化。下方的走势图可以查看历次评分。",
                "guide", "如何导入旧记录", "import")
            case "import": return card("scoreHistory", 3, 3, "openScoreImport",
                "带上以前的评分", "可以导入百里评分图或 Gear 文件，也能一次选一个文件夹。导入时核对日期，给图片加前缀就能区分不同账号。",
                "guide", "完成引导", "done")
            default: return card("scoreHistory", 1, 3, "gearScoreHistorySidebar",
                "找回每一次评分", "评分完成后，记录会出现在左边。点一条查看原图和分数，点「…」可以编辑、多选或删除。标注「示例」的内容不会保存。",
                "guide", "看看评分总览", "overview")
            }
        case "settings": return null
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
                "打开装备评分，就能从 MuMu 获取装备数据，并在工具箱里查看百里评分图。",
                "features", "下一步", "start")
        case "start":
            return card("home", 4, 4, "latestRunCard", "刷取历史",
                "这张卡片会显示最近一次刷取。从卡片进入刷取历史，还能看每局结果、累计运势和近期走势。",
                "guide", "完成引导", "done")
        default:
            return card("home", 1, 4, "", "欢迎来到灰风工具箱",
                "首次打开秘密商店或装备评分，点「自动配置」就能让工具箱帮你找设备、检查环境。想重看引导，打开「设置 → 查看使用引导」。",
                "welcome", "看看首页", "shopLocation")
        }
    }

    function gameCue(step) {
        const gear = page === "gear"
        const count = gear ? 6 : 5
        const target = gear ? "gearAcquisitionCard" : "bookmarkGameRequirements"
        function lesson(position, title, detail, image, next, previous) {
            return card(page, 4, count, target, title, detail, "setup",
                position === 5 ? (gear ? "看看如何获取装备" : "看看怎么刷取") : "下一步",
                next, [], image, "MuMu 与游戏设置  " + position + " / 5", previous)
        }
        switch (step) {
        case "game": {
            const seen = steps.gameTutorial === "done"
            return Object.assign(card(page, 4, count, target,
                "核对 MuMu 与游戏设置",
                seen ? "如果仍使用同一个实例且设置没变，可以直接继续。换过实例或改过设置，建议重新核对。"
                     : "刷书签和获取装备共用这套设置。首次核对约需 3–5 分钟，已设置过这台实例可以跳过。",
                "setup", seen ? "重新查看教程" : "开始设置", "gameMenu"), {
                warning: "请确认分辨率为 1280 × 720、240 DPI，使用咖啡馆大厅并关闭大厅观赏模式，否则可能无法识别游戏画面。",
                waitSeconds: seen ? 0 : 5, skipGame: true, gameSeen: seen
            })
        }
        case "gameMenu":
            return lesson(1, "打开 MuMu 设备设置", "打开刚选中的 MuMu 实例，点右上角菜单，进入「设备设置」。",
                "mumu-menu", "gameDisplay", "")
        case "gameDisplay":
            return lesson(2, "设置分辨率和 DPI", "在「设备设置 → 显示」中选择 1280 × 720、240 DPI 并保存。如提示重启，请重启实例。",
                "mumu-display", "gameLobbyMode", "gameMenu")
        case "gameLobbyMode":
            return lesson(3, "关闭大厅观赏模式", "确认 MuMu 和游戏已更新，登录国服《第七史诗》。在「游戏设置 → 游戏详细设置」中关闭「大厅观赏模式」，避免静置后大厅菜单隐藏。",
                "game-lobby-mode", "gameLobbySettings", "gameDisplay")
        case "gameLobbySettings":
            return lesson(4, "打开大厅设置", "回到游戏主界面，打开右上角菜单，点击菜单底部带齿轮的小房子图标。图中用红框标出了入口。",
                "game-lobby-settings", "gameCafe", "gameLobbyMode")
        case "gameCafe":
            return lesson(5, "把咖啡馆设为大厅", "选择「咖啡馆」，再点「设为大厅」。如果咖啡馆已经是当前大厅，可以直接继续。",
                "game-cafe", "gameFinished", "gameLobbySettings")
        }
    }

    function shopCue(step) {
        switch (step) {
        case "done": return null
        case "why":
            return card("shop", 2, 5, "", "为什么选择 e7灰风工具箱",
                "工具箱能自动启动游戏、刷新商店并购买书签和奖牌。遇到断网时会尝试恢复，结束后还能回看运势。",
                "features", "前往配置", "settings",
                ["配置简单", "快刷平均约 3 秒一刷", "自动启动 MuMu", "断网和意外恢复", "运势评价"])
        case "practice":
            return card(page, 3, 5, "",
                "继续上次配置", "回到设置页，继续自动配置或查看分步教程。", "setup", "继续配置", "settings")
        case "setup":
            return card("shop", 3, 5, "bookmarkSettingsButton", "找到游戏所在的 MuMu 实例",
                "先到工具箱的设备设置确认 MuMu 安装目录，再选中装有国服《第七史诗》的实例。",
                "setup", "前往设置", "settings")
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
            return card("gear", 2, 6, "", "为什么选择 e7灰风工具箱",
                "工具箱能用 Fribbels 配装器自动获取装备，提交给百里评分并保存原图，方便以后对比装备提升。",
                "features", "前往配置", "settings", ["配置简单", "一键获取评分", "自动保存原图"])
        case "practice":
            return card(page, 3, 6, "",
                "继续上次配置", "回到设置页，继续自动配置或查看分步教程。", "setup", "继续配置", "settings")
        case "setup":
            return card("gear", 3, 6, "gearAcquisitionCard", "认识 Fribbels 配装器",
                "从游戏获取百里分时，需要先用配装器导出装备。工具箱可以自动完成这一步。已有配装器可以直接用，已有 gear.txt 可直接选文件评分。",
                "setup", "前往设置", "settings")
        case "auto":
            return card("gear", 5, 6, "gearAcquisitionCard", "一键获取评分",
                "点击卡片，在弹窗里选择获取并评分，或仅导出装备。扫描期间尽量不要操作 MuMu 和 Fribbels，评分图会自动保存在本机。",
                "guide", "看看已有文件怎么用", "file", [], "", "", "gameCafe")
        case "file":
            return card("gear", 6, 6, "gearFileCard", "用已有装备文件评分",
                "如果手头已有 Fribbels 导出的 gear.txt，点「选择文件评分」即可直接评分。在「文件操作」中也能打开百里网页。",
                "guide", "完成引导", "done")
        default:
            return card("gear", 1, 6, "", "欢迎使用装备评分",
                "在这里一键从 MuMu 获取装备并生成百里评分，也可以使用已有的装备导出。",
                "welcome", "继续", "why")
        }
    }

}
