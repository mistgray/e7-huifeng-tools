"""准备 Fribbels 扫描所需的全部装备画面，以及读取装备导出。"""
import json
import time
from pathlib import Path


class GearScanError(Exception):
    """装备扫描无法继续，需要查看游戏或 Fribbels。"""


def equipment_page(vision):
    image = vision.img
    if image is None or image.size != (1280, 720):
        return None
    if not vision.find_template('gear_bag_title', (58, 10, 128, 56), thresh=.90):
        return None
    if not vision.find_template('gear_equipment_selected', (18, 155, 109, 224), thresh=.92):
        return 'backpack'
    if not vision.find_template('gear_all_selected', (148, 92, 216, 142), thresh=.90):
        return 'equipment'
    return 'all_equipment'


def _dimmed_lobby(vision):
    """A dimmed menu and the backpack behind a late login notice."""
    if vision.img is None or vision.img.size != (1280, 720):
        return False
    pixels = (vision.color_at(x, y) for x, y in ((1230, 35), (1235, 45), (1247, 35), (1240, 45)))
    if sum(1 for r, g, b in pixels if 35 <= b < 165 and b > g > r and b - r >= 18) < 3:
        return False
    return vision.find_template('gear_lobby_backpack', (995, 4, 1100, 62), thresh=.88) is not None


def open_all_equipment(bot, timeout=25):
    """只对已确认的大厅和背包发出输入，用连续新帧确认全部装备。"""
    deadline = time.monotonic() + timeout
    next_click = 0.
    previous_action = None
    attempts = 0
    confirmed = False
    reached_bag = False
    notice_since = None
    notices = 0
    last_page = None
    while time.monotonic() < deadline:
        bot._check_stop()
        if not bot.snap(deadline=deadline):
            confirmed = False
            notice_since = None
            bot._pause(.3)
            continue
        page = equipment_page(bot.v)
        if page:
            reached_bag = True
        else:
            page = bot.classify_page()
        if page != last_page:
            bot.log(f'[装备] 打开背包阶段画面：{page}')
            last_page = page
        if not reached_bag and page == 'unknown' and _dimmed_lobby(bot.v):
            now = time.monotonic()
            if notice_since is None:
                notice_since = now
            elif now - notice_since >= 1 and now >= next_click:
                if notices >= 3:
                    raise GearScanError('大厅弹窗仍未关闭，请在 MuMu 中查看当前提示。')
                notices += 1
                bot._nav_input(f'大厅被弹窗遮挡，尝试点击左下角关闭，第 {notices}/3 次', '通用通知_关闭')
                next_click = time.monotonic() + 1.5
                notice_since = None
            bot._pause(.3)
            continue
        notice_since = None
        if page == 'all_equipment':
            if confirmed:
                bot.log('[装备] 已确认全部装备页')
                return
            confirmed = True
            bot._pause(.35)
            continue
        confirmed = False
        if page == 'backpack':
            action, position = '切到装备页', (54, 191)
        elif page == 'equipment':
            action, position = '选择全部装备', (182, 117)
        elif page == 'lobby':
            action = '打开背包'
            position = bot.v.find_template('gear_lobby_backpack', (995, 4, 1100, 62), thresh=.88)
        else:
            position = None
        if position is not None and (action != previous_action or time.monotonic() >= next_click):
            attempts = attempts + 1 if action == previous_action else 1
            if attempts > 3:
                raise GearScanError('无法%s，请在 MuMu 中检查当前画面。' % action)
            bot._nav_input(action, action, position=position)
            previous_action = action
            next_click = time.monotonic() + 2
        bot._pause(.3)
    raise GearScanError('未确认全部装备页，请在 MuMu 中检查背包。')


def fribbels_save_directory(documents):
    default = Path(documents) / 'FribbelsOptimizerSaves'
    try:
        settings = json.loads((default / 'settings.ini').read_text(encoding='utf-8-sig'))
        custom = settings.get('settingDefaultPath') if isinstance(settings, dict) else None
        if isinstance(custom, str) and Path(custom).is_absolute() and Path(custom).is_dir():
            return Path(custom)
    except (OSError, ValueError, RecursionError):
        pass
    return default


def gear_count(path):
    try:
        with Path(path).open(encoding="utf-8-sig") as stream:
            export = json.load(stream)
    except (OSError, ValueError, RecursionError) as error:
        raise GearScanError("无法读取文件，请选择 Fribbels 导出的装备文件。") from error
    return validate_gear_export(export)


def validate_gear_export(export):
    items = export.get('items') if isinstance(export, dict) else None
    if not isinstance(items, list) or not items:
        raise GearScanError("文件里没有可读取的装备，请检查导出内容。")
    invalid = {"gear": 0, "main": 0, "substats": 0}
    bad_rows = 0
    for item in items:
        row = item if isinstance(item, dict) else {}
        fields = [name for name, kind in (("gear", str), ("main", dict), ("substats", list))
                  if not isinstance(row.get(name), kind)]
        if fields:
            bad_rows += 1
            for name in fields:
                invalid[name] += 1
    if bad_rows:
        reason = "缺少部位" if invalid["gear"] else "缺少属性"
        counts = "、".join(f"{key} {n} 件" for key, n in invalid.items() if n)
        raise GearScanError(f"共 {len(items)} 件装备，其中 {bad_rows} 件{reason}或格式异常"
                            f"（{counts}）。请重新用 Fribbels 导出。")
    return len(items)
