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


def open_all_equipment(bot, timeout=25):
    """只对已确认的大厅和背包发出输入，用连续新帧确认全部装备。"""
    deadline = time.monotonic() + timeout
    next_click = 0.
    previous_action = None
    attempts = 0
    confirmed = False
    while time.monotonic() < deadline:
        bot._check_stop()
        if not bot.snap(deadline=deadline):
            confirmed = False
            bot._pause(.3)
            continue
        page = equipment_page(bot.v)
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
        elif bot.classify_page() == 'lobby':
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
    for item in items:
        if not isinstance(item, dict) or not isinstance(item.get("gear"), str):
            raise GearScanError("装备记录缺少部位，请重新用 Fribbels 导出。")
        if not isinstance(item.get("main"), dict) or not isinstance(item.get("substats"), list):
            raise GearScanError("装备记录缺少属性，请重新用 Fribbels 导出。")
    return len(items)
