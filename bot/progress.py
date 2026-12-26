"""Task events shared by the device, game and Fribbels workflows."""
from enum import Enum, auto


class Progress(Enum):
    DEVICE_START = auto()
    DEVICE_RETRY = auto()
    ADB_WAIT = auto()
    ADB_RECONNECT = auto()
    GAME_START = auto()
    GAME_RESTART = auto()
    PATCH = auto()
    PATCH_DONE = auto()
    NETWORK_WAIT = auto()
    NETWORK_RETRY = auto()
    SHOP = auto()
    SLOW_RESPONSE = auto()
    FAST_CHECK = auto()
    FAST_RECHECK = auto()
    FAST_VERIFIED = auto()
    FAST_RESUMED = auto()
    FAST_DISABLED = auto()
    SCAN_START = auto()
    SCAN_CLEANUP = auto()


def report(source, event, detail=""):
    callback = getattr(source, "on_progress", None)
    if callback is not None:
        callback(event, detail)
