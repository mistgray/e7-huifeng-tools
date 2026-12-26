"""Follow the active task window on Windows without taking input."""

from concurrent.futures import ThreadPoolExecutor
import ctypes
from ctypes import wintypes
from dataclasses import dataclass
import json
import logging
from pathlib import Path
from time import monotonic

from PySide6.QtCore import QObject, QTimer, QUrl, Slot
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlComponent, QQmlEngine

from bot.fribbels import GearScanStage
from bot.mumu import installation_files, MuMuError, run_manager


FIRST_SHOW_DELAY = .28
GEAR_FIRST_SHOW_DELAY = .45
MUMU_FOREGROUND_RETRY = .8
MUMU_FOREGROUND_ATTEMPTS = 3


@dataclass(frozen=True)
class InstanceWindow:
    main: int
    render: int
    pid: int


@dataclass
class MuMuForegroundRequest:
    identity: tuple
    attempts: int = 0
    retry_at: float = 0.
    confirmed_attempt: int = -1
    reported_failure: bool = False


def parse_instance_window(output, index):
    def handle(value):
        try:
            if isinstance(value, str):
                value = int(value, 16)
            if type(value) is int and 0 < value <= ctypes.c_size_t(-1).value:
                return value
        except ValueError:
            pass
        return 0

    try:
        reply, _ = json.JSONDecoder().raw_decode(output[output.index("{"):])
        if reply.get("error_code") not in (None, 0, "0"):
            return None
        info = reply.get(str(index), reply)
        if str(info.get("index", index if str(index) in reply else "")) != str(index):
            return None
        if info.get("error_code") not in (None, 0, "0"):
            return None
        main = handle(info.get("main_wnd"))
        render = handle(info.get("render_wnd"))
        pid = int(info.get("pid") or 0)
        if main and 0 < pid <= 0xffffffff:
            return InstanceWindow(main, render, pid)
    except (AttributeError, TypeError, ValueError):
        pass
    return None


def query_instance_window(directory, index):
    try:
        manager, _ = installation_files(directory)
        output = run_manager(manager, ["info", "-v", str(index)], 2, lambda _: None)
        return parse_instance_window(output, index)
    except (MuMuError, OSError):
        return None


def overlay_geometry(view, work_area, scale, desired_size, running, *, panel_base_size=None):
    left, top, right, bottom = view
    work_left, work_top, work_right, work_bottom = work_area
    view_width, view_height = right - left, bottom - top
    margin = round(8 * scale)
    x = max(left + round(view_width * .05), work_left + margin)
    y = max(top + round(view_height * .125), work_top + margin)
    # In the shop the left column ends before the item list. At startup the bubble is shorter.
    room_right = min(left + round(view_width * (.35 if running else .55)), work_right - margin)
    room_height = min(bottom, work_bottom) - margin - y
    width = min(round(desired_size[0] * scale), room_right - x)
    height = round(desired_size[1] * scale)
    if panel_base_size is not None:
        base_width, base_height = (dimension * scale for dimension in panel_base_size)
        zoom = max(1., min(width / base_width, room_height / base_height))
        width = min(width, round(base_width * zoom))
        height = min(height, round(base_height * zoom))
    if width < round(205 * scale) or height > room_height:
        return None
    return x, y, width, height


def outside_geometry(view, work_area, scale, desired_size):
    left, top, right, _bottom = view
    work_left, work_top, work_right, work_bottom = work_area
    gap = round(8 * scale)
    width, height = (round(dimension * scale) for dimension in desired_size)
    if height + 2 * gap > work_bottom - work_top:
        return None
    y = min(max(top + gap, work_top + gap), work_bottom - height - gap)
    right_x = max(right + gap, work_left + gap)
    left_x = min(left - width - gap, work_right - width - gap)
    if right_x + width <= work_right - gap:
        return right_x, y, width, height
    if left_x >= work_left + gap:
        return left_x, y, width, height
    return None


def result_capture_bounds(view, scale):
    left, top, right, bottom = view
    center_x, center_y = (left + right) // 2, (top + bottom) // 2
    # Keep a margin around the area read by FribbelsControl.ScanResultArea.
    return (center_x - round(180 * scale), center_y - round(200 * scale),
            center_x + round(180 * scale), center_y + round(260 * scale))


def overlaps(bounds, protected):
    x, y, width, height = bounds
    left, top, right, bottom = protected
    return x < right and x + width > left and y < bottom and y + height > top


def inside_corner(view, work, scale, size, protected, *, usable=None):
    left, top, right, bottom = view
    work_left, work_top, work_right, work_bottom = work
    gap = round(8 * scale)
    width, height = (round(dimension * scale) for dimension in size)
    x_min, x_max = max(left, work_left) + gap, min(right, work_right) - gap - width
    y = max(top + round(48 * scale), work_top + gap)
    if x_min > x_max or y + height > min(bottom, work_bottom) - gap:
        return None
    for top_edge in (y, min(bottom, work_bottom) - gap - height):
        for x in (x_max, x_min):
            bounds = x, top_edge, width, height
            if not overlaps(bounds, protected) and (usable is None or usable(bounds)):
                return bounds
    return None


class _MonitorInfo(ctypes.Structure):
    _fields_ = [
        ("size", wintypes.DWORD), ("monitor", wintypes.RECT),
        ("work", wintypes.RECT), ("flags", wintypes.DWORD),
    ]


class WindowsOverlay:
    def __init__(self):
        user32 = ctypes.windll.user32
        hwnd, rect_pointer = wintypes.HWND, ctypes.POINTER(wintypes.RECT)
        point_pointer = ctypes.POINTER(wintypes.POINT)

        def bind(name, result, *arguments):
            method = getattr(user32, name)
            method.argtypes = arguments
            method.restype = result
            return method

        self._pid = bind("GetWindowThreadProcessId", wintypes.DWORD, hwnd, ctypes.POINTER(wintypes.DWORD))
        self._foreground = bind("GetForegroundWindow", hwnd)
        self._ancestor = bind("GetAncestor", hwnd, hwnd, wintypes.UINT)
        self._visible = bind("IsWindowVisible", wintypes.BOOL, hwnd)
        self._minimized = bind("IsIconic", wintypes.BOOL, hwnd)
        self._show = bind("ShowWindow", wintypes.BOOL, hwnd, ctypes.c_int)
        self._restore = bind("ShowWindowAsync", wintypes.BOOL, hwnd, ctypes.c_int)
        self._activate = bind("SetForegroundWindow", wintypes.BOOL, hwnd)
        self._post = bind("PostMessageW", wintypes.BOOL, hwnd, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM)
        self._bring_to_top = bind("BringWindowToTop", wintypes.BOOL, hwnd)
        self._attach = bind("AttachThreadInput", wintypes.BOOL, wintypes.DWORD, wintypes.DWORD, wintypes.BOOL)
        self._thread = ctypes.windll.kernel32.GetCurrentThreadId
        self._thread.restype = wintypes.DWORD
        self._client = bind("GetClientRect", wintypes.BOOL, hwnd, rect_pointer)
        self._window_rect = bind("GetWindowRect", wintypes.BOOL, hwnd, rect_pointer)
        self._window_at = bind("WindowFromPoint", hwnd, wintypes.POINT)
        self._window_dpi = bind("GetDpiForWindow", wintypes.UINT, hwnd)
        self._screen_point = bind("ClientToScreen", wintypes.BOOL, hwnd, point_pointer)
        self._monitor = bind("MonitorFromPoint", wintypes.HMONITOR, wintypes.POINT, wintypes.DWORD)
        self._window_monitor = bind("MonitorFromWindow", wintypes.HMONITOR, hwnd, wintypes.DWORD)
        self._monitor_info = bind("GetMonitorInfoW", wintypes.BOOL, wintypes.HMONITOR, ctypes.POINTER(_MonitorInfo))
        self._place = bind("SetWindowPos", wintypes.BOOL, hwnd, hwnd,
                           ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, wintypes.UINT)
        self._scale = ctypes.windll.shcore.GetScaleFactorForMonitor
        self._scale.argtypes = (wintypes.HMONITOR, ctypes.POINTER(ctypes.c_int))
        self._scale.restype = ctypes.c_long

    def owns(self, window):
        pid = wintypes.DWORD()
        return bool(self._pid(window.main, ctypes.byref(pid)) and pid.value == window.pid
                    and self._ancestor(window.main, 2) == window.main)  # GA_ROOT

    def active(self, window):
        foreground = self._foreground()
        if not foreground or not self._visible(window.main) or self._minimized(window.main):
            return False
        root = self._ancestor(foreground, 2)  # GA_ROOT
        return root == window.main or bool(window.render and root == self._ancestor(window.render, 2)
                                           and self._ancestor(root, 3) == window.main)  # GA_ROOTOWNER

    def can_present(self, window):
        return self.owns(window) and self._visible(window.main)

    def request_close(self, window):
        return self.owns(window) and self._post(window.main, 0x0010, 0, 0)  # WM_CLOSE

    def show_in_foreground(self, window):
        if self.active(window):
            return
        if self._minimized(window.main):
            self._restore(window.main, 9)  # SW_RESTORE
        if self._activate(window.main):
            return
        foreground = self._foreground()
        foreground_thread = self._pid(foreground, None) if foreground else 0
        thread = self._thread()
        attached = (foreground_thread and foreground_thread != thread
                    and self._attach(thread, foreground_thread, True))
        try:
            self._bring_to_top(window.main)
            if not self.active(window) and not self._activate(window.main):
                self._place(window.main, 0, 0, 0, 0, 0, 0x4213)  # HWND_TOP, async, keep size and position
        finally:
            if attached:
                self._attach(thread, foreground_thread, False)

    def uses_render_window(self, window):
        return bool(window.render and self._ancestor(window.render, 2) == window.main
                    and self._visible(window.render))

    def client_rect(self, handle):
        rect, origin = wintypes.RECT(), wintypes.POINT()
        if (self._client(handle, ctypes.byref(rect))
                and self._screen_point(handle, ctypes.byref(origin))):
            if rect.right > 0 and rect.bottom > 0:
                return origin.x, origin.y, origin.x + rect.right, origin.y + rect.bottom
        return None

    def geometry(self, window, size, running, *, panel_base_size=None):
        view = self.client_rect(window.render) if self.uses_render_window(window) else None
        view = view or self.client_rect(window.main)
        if view is None:
            return None
        left, top, right, bottom = view
        anchor = wintypes.POINT(left + round((right - left) * .05), top + round((bottom - top) * .125))
        monitor = self._monitor(anchor, 2)  # MONITOR_DEFAULTTONEAREST
        work, scale = self._work_area(monitor)
        if work is None:
            return None
        return overlay_geometry(view, work, scale, size, running, panel_base_size=panel_base_size)

    def window_frame(self, window):
        rect = wintypes.RECT()
        if window is None or not self._window_rect(window.main, ctypes.byref(rect)):
            return None
        return rect.left, rect.top, rect.right, rect.bottom

    def protected_area(self, window, view):
        return result_capture_bounds(view, max(96, self._window_dpi(window.main)) / 96)

    def fribbels_geometry(self, window, size, *, cover=None):
        if not self.can_present(window) or self._minimized(window.main):
            return None
        view = self.window_frame(window)
        if view is None:
            return None
        work, scale = self._work_area(self._window_monitor(window.main, 2))
        if work is None:
            return None
        protected = self.protected_area(window, view)
        if cover is None:
            return outside_geometry(view, work, scale, size) or inside_corner(view, work, scale, size, protected)
        covered = self.window_frame(cover)
        if covered is None:
            return None

        def usable(bounds):
            return not overlaps(bounds, covered) and self._exposes_corner(window, bounds)

        return inside_corner(view, work, scale, size, protected, usable=usable)

    def _exposes_corner(self, window, bounds):
        x, y, width, height = bounds
        right, bottom = x + width - 1, y + height - 1
        points = ((x, y), (right, y), (x, bottom), (right, bottom), (x + width // 2, y + height // 2))
        return all(self._ancestor(self._window_at(wintypes.POINT(px, py)), 2) == window.main for px, py in points)

    def _work_area(self, monitor):
        info = _MonitorInfo(size=ctypes.sizeof(_MonitorInfo))
        if not self._monitor_info(monitor, ctypes.byref(info)):
            return None, 1
        scale = ctypes.c_int(100)
        if self._scale(monitor, ctypes.byref(scale)) or scale.value <= 0:
            scale.value = 100
        work = info.work.left, info.work.top, info.work.right, info.work.bottom
        return work, scale.value / 100

    def place(self, handle, bounds):
        return self._place(handle, -1, *bounds, 0x0210)  # TOPMOST, NOACTIVATE, NOOWNERZORDER

    def minimize(self, handle):
        if self._visible(handle) and not self._minimized(handle):
            self._show(handle, 7)  # SW_SHOWMINNOACTIVE


class TaskOverlay(QObject):
    def __init__(self, engine, toolbox, main_window):
        super().__init__(engine)
        self._engine = engine
        self._toolbox = toolbox
        self._main_window = main_window
        self._native = WindowsOverlay()
        self._pool = ThreadPoolExecutor(max_workers=1, thread_name_prefix="mumu-window")
        self._mode = None
        self._target = None
        self._match = None
        self._pending = None
        self._probe_after = 0.
        self._bounds = None
        self._shown_this_run = False
        self._first_show_at = None
        self._qml_failed = False
        self._gear_stage = 0
        self._gear_anchor = None
        self._fribbels = None
        self._mumu_presentation = None
        self.window = None
        self._timer = QTimer(self, interval=90)
        self._timer.timeout.connect(self._track)
        toolbox.bookmarkStarted.connect(self._start_bookmarks)
        toolbox.gearStarted.connect(self._start_gear)
        toolbox.gearWindowCloseRequested.connect(self._close_gear_window)
        toolbox.runChanged.connect(self._run_changed)
        QGuiApplication.instance().aboutToQuit.connect(self.shutdown)

    @Slot(str, int)
    def _start_bookmarks(self, directory, index):
        self._start("bookmarks", directory, index)

    @Slot(str, int)
    def _start_gear(self, directory, index):
        self._start("equipment", directory, index)

    @Slot(str, int)
    def _close_gear_window(self, handle, pid):
        window = InstanceWindow(int(handle), 0, pid)
        if self._native.request_close(window):
            self._toolbox.console.append("装备获取", "已请求正常关闭本次任务的 Fribbels 窗口。")

    def _start(self, mode, directory, index):
        self._hide()
        self._mode = mode
        self._target = (directory, index) if directory and index >= 0 else None
        self._match = None
        self._gear_stage = 0
        self._fribbels = None
        self._mumu_presentation = None
        self._probe_after = 0.
        self._shown_this_run = False
        self._first_show_at = None
        if self.window is not None:
            self.window.setProperty("gearMode", mode == "equipment")
        self._timer.start()
        self._track()

    @Slot()
    def _run_changed(self):
        if self._mode is None:
            return
        if not self._toolbox.busy:
            self._end()
        elif self._mode == "equipment":
            gear = self._toolbox.gearScan
            # Cleanup may begin before the worker advances past the game step.
            self._gear_stage = GearScanStage.SAVING if gear.get("cleaningUp") else gear["step"]
            if self._fribbels is None and gear.get("fribbelsWindow"):
                self._fribbels = InstanceWindow(int(gear["fribbelsWindow"]), 0, gear["fribbelsPid"])
            self._track()

    def _end(self):
        self._mode = self._target = self._match = self._fribbels = None
        self._timer.stop()
        self._hide()

    @Slot()
    def shutdown(self):
        self._end()
        self._pool.shutdown(wait=False, cancel_futures=True)
        if self.window is not None:
            self.window.deleteLater()
            self.window = None

    def _hide(self):
        if self.window is not None and self.window.isVisible():
            self.window.hide()
        self._bounds = None
        if self._gear_anchor is not None:
            self._gear_anchor = self._first_show_at = None

    def _read_window(self):
        if self._target is None:
            return
        if self._match is not None and not self._native.owns(self._match):
            self._match = None
        if self._pending is not None:
            target, future = self._pending
            if not future.done():
                return
            self._pending = None
            match = future.result()
            if target is self._target and match is not None and self._native.owns(match):
                self._match = match
        # MuMu may create its render surface later than its main window.
        if ((self._match is None or not self._native.uses_render_window(self._match))
                and monotonic() >= self._probe_after):
            self._probe_after = monotonic() + (3. if self._match else 1.2)
            self._pending = (self._target, self._pool.submit(query_instance_window, *self._target))

    def _load_window(self):
        url = QUrl.fromLocalFile(str(Path(__file__).resolve().parent / "qml" / "BookmarkOverlay.qml"))
        self._component = QQmlComponent(self._engine, url, self)
        self.window = self._component.createWithInitialProperties({
            "toolbox": self._toolbox, "gearMode": self._mode == "equipment",
        })
        if self.window is None:
            logging.warning("无法加载运行小窗。%s", self._component.errorString())
            self._qml_failed = True
        else:
            QQmlEngine.setObjectOwnership(self.window, QQmlEngine.ObjectOwnership.CppOwnership)

    def _track(self):
        equipment = self._mode == "equipment"
        if equipment:
            target, cover = self._equipment_target()
        else:
            self._read_window()
            if not self._shown_this_run and self._toolbox.phase == "running" and self._toolbox.run.get("deviceReady"):
                self._present_mumu()
            target = self._match if self._is_active(self._match) else None
        if target is None:
            self._hide()
            return
        if self.window is None:
            if not self._qml_failed:
                self._load_window()
            if self.window is None:
                return
        running = self.window.property("running")
        size = self.window.property("preferredWidth"), self.window.property("preferredHeight")
        if equipment:
            bounds = self._native.fribbels_geometry(target, size, cover=cover)
        else:
            panel_base_size = None
            if running:
                panel_base_size = self.window.property("panelBaseWidth"), self.window.property("panelBaseHeight")
            bounds = self._native.geometry(target, size, running, panel_base_size=panel_base_size)
        if bounds is None:
            self._hide()
            return
        if equipment and not self._shown_this_run and not self._gear_target_settled(target):
            return
        if bounds != self._bounds:
            if not self._native.place(self.window.winId(), bounds):
                self._hide()
                return
            self._bounds = bounds
        if not self.window.isVisible():
            if not self._shown_this_run:
                if not equipment:
                    now = monotonic()
                    if self._first_show_at is None:
                        self._native.minimize(self._main_window.winId())
                        self._first_show_at = now + FIRST_SHOW_DELAY
                        return
                    if now < self._first_show_at:
                        return
                self._shown_this_run = True
                if self._toolbox.animationsEnabled:
                    self.window.setProperty("entrancePending", True)
            self.window.show()

    def _equipment_target(self):
        stopping = self._toolbox.phase == "stopping"
        if not stopping and GearScanStage.STARTING_SCAN <= self._gear_stage < GearScanStage.SAVING:
            self._read_window()
        if not stopping and GearScanStage.OPENING_GAME <= self._gear_stage <= GearScanStage.OPENING_EQUIPMENT:
            self._present_mumu()
        if self._is_active(self._fribbels):
            return self._fribbels, None
        if self._fribbels is not None and self._is_active(self._match):
            return self._fribbels, self._match
        return None, None

    def _present_mumu(self):
        if self._match is None or not self._native.can_present(self._match):
            return
        identity = self._match.main, self._match.pid
        label = "启动游戏" if self._mode == "equipment" else "开始刷取"
        request = self._mumu_presentation
        if request is None or request.identity != identity:
            request = self._mumu_presentation = MuMuForegroundRequest(identity)
        if self._native.active(self._match):
            if request.confirmed_attempt != request.attempts:
                request.confirmed_attempt = request.attempts
                self._toolbox.log_task_window(f"{label}：已确认 MuMu 在前台。")
            return
        if request.confirmed_attempt >= 0 and not self._is_active(self._fribbels):
            return  # After a successful handoff, respect a switch to an unrelated app.
        now = monotonic()
        if now < request.retry_at:
            return
        if request.attempts >= MUMU_FOREGROUND_ATTEMPTS:
            if not request.reported_failure:
                request.reported_failure = True
                self._toolbox.log_task_window(f"{label}：未能确认 MuMu 切到前台。")
            return
        request.attempts += 1
        request.retry_at = now + MUMU_FOREGROUND_RETRY
        self._toolbox.log_task_window(f"{label}：尝试将 MuMu 切到前台（第 {request.attempts}/{MUMU_FOREGROUND_ATTEMPTS} 次）。")
        self._native.show_in_foreground(self._match)

    def _gear_target_settled(self, target):
        anchor = target.main, target.pid
        now = monotonic()
        if self._gear_anchor != anchor:
            self._hide()
            self._gear_anchor = anchor
            self._first_show_at = now + GEAR_FIRST_SHOW_DELAY
        return now >= self._first_show_at

    def _is_active(self, target):
        return target is not None and self._native.owns(target) and self._native.active(target)
