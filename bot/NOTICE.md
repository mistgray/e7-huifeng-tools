# 刷取核心来源

刷取核心、基础识别模板和项目根目录的 `point_2026.lua` 源自旧版 e7 书签助手提交 `6d08d044be37fbb8106931014451c2095c6fe4a5`。游戏内小更新处理源自此提交之后的旧工作区改动，包含 `bot.py`、`title.py` 和五张 `templates/patch_*.png`。本项目在 `app/` 对接桌面窗口、任务状态和历史展示。[旧版核心 MIT 许可](LICENSE)

旧版在起步阶段参考了 [boluokk/e7Helper](https://github.com/boluokk/e7Helper)，后期用 [Ricardo1503449/E7auto](https://github.com/Ricardo1503449/E7auto) 对照少量流程判断与验证方法。识别点位、颜色和模板依据国服游戏画面校准。游戏素材权利归相应权利人。

界面的书签、奖牌、天空石和金币图标沿用旧版的 `gui/icons` 素材。

一键装备评分归本项目维护。最初的 Fribbels 操作脚本、Python 扫描流程和四张 `templates/gear_*.png` 来自旧工作区的一键百里分预览。本项目接入独立输出目录、停止检查和共用的装备校验，并继续维护 Fribbels 状态读取。
