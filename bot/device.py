# -*- coding: utf-8 -*-
"""
device.py —— 设备层: MuMu 模拟器控制 + adb 自愈

职责:
    - 启动/关闭/重启模拟器 (MuMuManager)
    - adb 连接管理 (带自愈: 掉线自动重建)
    - 截图 (screencap)
    - 点击(带随机抖动) / 滑动 / 按键
    - 设备等待与停止请求协调

设计要点 (来自实测教训):
    1. 截图成功直接使用；失败后检查连接，按需重连
    2. 使用独立 adb server 端口, 避免与 MuMu 自带 adb 抢 5037
    3. 点击坐标加 ±3~8px 抖动, 消除像素级重合特征
    4. 重连等待可被停止请求打断；游戏动作等待由核心管理
"""

import os
import io
import json
import random
import re
import subprocess
import time
from pathlib import Path
from .progress import Progress, report
from .mumu import MuMuError, installation_files, read_instances, run_manager
from .process import ProcessCancelled, run_captured
from .timing import measured

ADB_SERVER_PORT = "5039"

# windowed exe 里子进程会各弹一个临时控制台 (2026-09-15 用户反馈) → 统一压制
_NO_WINDOW = subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0

GAME_PKG = "com.zlongame.cn.epicseven"
MUMU_LAUNCH_COMMAND_TIMEOUT = 10
MUMU_STATE_QUERY_TIMEOUT = 3
MUMU_PROCESS_START_GRACE = 15
MUMU_STATUS_UNAVAILABLE_TIMEOUT = 15
ADB_RECOVERY_TIMEOUT = 30
ADB_PROBE_TIMEOUT = 3
ADB_CAPTURE_TIMEOUT = 30
ADB_CAPTURE_COMMAND_TIMEOUT = 10
GAME_START_COMMAND_TIMEOUT = 10
_FOCUS_PACKAGE = re.compile(rb"(?m)^\s*mCurrentFocus\s*[=:]\s*Window\{[^\r\n]*?\s([\w.]+\.[\w.]+)/")


def rand_sleep(lo, hi):
    """随机睡眠 (秒)。所有等待都用这个, 不要用 time.sleep 的固定值。"""
    time.sleep(random.uniform(lo, hi))


class Device:
    """MuMu 模拟器设备封装。"""

    def __init__(self, index=None, mumu_dir=None, jitter=6, log=print, *, stop_event=None, interruptible_adb=False):
        self.jitter = jitter
        self.log = log
        self.stop_event = stop_event
        self._interruptible_adb = interruptible_adb
        self.mgr, self.adb_path = installation_files(mumu_dir)
        self.index = self._select_index(index)
        self.log("[device] 已选择 MuMu 实例 %d" % self.index)
        self.serial = None
        self._png_fallback_notified = False
        self._adb_env = dict(os.environ)
        self._adb_env["ANDROID_ADB_SERVER_PORT"] = ADB_SERVER_PORT
        self._native_capture = None
        self._fast_capture_attempted = False
        self._fast_capture_retry_at = 0.
        self._fast_capture_unavailable = False
        self.capture_generation = 0

    # -------------------------------------------------- 定位与实例管理

    def _select_index(self, requested):
        indices = [index for index, _ in read_instances(self._run_mgr)]
        if requested is None and len(indices) == 1:
            return indices[0]
        if type(requested) is int and requested in indices:
            return requested
        available = "、".join(map(str, sorted(indices)))
        if requested is None:
            message = "找到多个 MuMu 设备（%s），请在助手的设置中选择刷取设备。" % available
        else:
            message = "所选 MuMu 设备不存在，可用编号：%s。请在助手的设置中重新选择。" % available
        raise MuMuError(message, "请选择 MuMu 设备")

    def _run_mgr(self, args, timeout=90):
        stop_event = self.stop_event if args[0] == "info" or args[-1] == "launch" else None
        return run_manager(self.mgr, args, timeout, self.log, stop_event=stop_event)

    def instance_info(self, timeout=90):
        out = self._run_mgr(["info", "-v", str(self.index)], timeout=timeout)
        s = out.find("{")
        if s < 0:
            return {}
        try:
            info, _ = json.JSONDecoder().raw_decode(out[s:])
        except ValueError:
            return {}
        return info if isinstance(info, dict) and info.get("error_code") in (None, 0, "0") else {}

    def is_running(self):
        for _ in range(2):
            if self._stop_requested():
                return False
            started = self.instance_info(timeout=MUMU_STATE_QUERY_TIMEOUT).get("is_android_started")
            if type(started) is bool:
                return started
        return False

    def launch(self, timeout=240):
        deadline = time.monotonic() + timeout
        for attempt in range(2):
            if self._stop_requested():
                return False
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                break
            if not attempt:
                report(self, Progress.DEVICE_START)
                self.log("[device] 启动 MuMu 实例 %d ..." % self.index)
            self._run_mgr(["control", "-v", str(self.index), "launch"],
                          timeout=min(MUMU_LAUNCH_COMMAND_TIMEOUT, remaining))
            try:
                return self._wait_for_android_start(deadline)
            except MuMuError as error:
                if attempt or error.status not in ("MuMu 启动中断", "MuMu 未启动"):
                    raise
                report(self, Progress.DEVICE_RETRY)
                self.log("[device] 正在重试启动 MuMu 实例 %d（1/1） · %s" % (self.index, error.status))
        raise MuMuError("等待 MuMu 安卓启动超时，请检查所选实例。", "MuMu 启动超时")

    def _wait_for_android_start(self, deadline):
        start_grace = time.monotonic() + MUMU_PROCESS_START_GRACE
        last_status = time.monotonic()
        saw_process = False
        stopped_reports = 0
        while not self._stop_requested():
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                break
            info = self.instance_info(timeout=min(MUMU_STATE_QUERY_TIMEOUT, remaining))
            if self._stop_requested():
                return False
            now = time.monotonic()
            android_started = info.get("is_android_started")
            if android_started is True:
                self.log("[device] 模拟器已启动")
                return True
            process_started = info.get("is_process_started")
            if android_started is False or type(process_started) is bool:
                last_status = now
            elif now - last_status >= MUMU_STATUS_UNAVAILABLE_TIMEOUT:
                raise MuMuError("连续无法读取 MuMu 实例状态，请检查多开管理器。", "无法读取启动状态")
            if process_started is True:
                saw_process = True
            stopped_reports = stopped_reports + 1 if process_started is False else 0
            if stopped_reports >= 2 and saw_process:
                raise MuMuError("MuMu 实例在安卓就绪前已关闭。", "MuMu 启动中断")
            if stopped_reports >= 2 and now >= start_grace:
                raise MuMuError("MuMu 实例没有进入启动状态，请检查多开管理器。", "MuMu 未启动")
            if self._stop_sleep(max(0, min(1, deadline - now))):
                return False
        if self._stop_requested():
            return False
        raise MuMuError("等待 MuMu 安卓启动超时，请检查所选实例。", "MuMu 启动超时")

    def restart(self):
        self.log("[device] 重启模拟器 ...")
        self._run_mgr(["control", -1 if False else "-v", str(self.index), "restart"], timeout=240)
        for _ in range(60):
            time.sleep(6)
            if self.is_running():
                return True
        return False

    def port(self, timeout=90, *, fallback=None):
        info = self.instance_info(timeout=timeout)
        try:
            port = int(info.get("adb_port") or 0)
        except (TypeError, ValueError):
            port = 0
        return port if 0 < port <= 65535 else fallback or (16384 + 32 * self.index)

    # -------------------------------------------------- adb 连接 (自愈)

    def _adb_result(self, args, timeout=40, *, interruptible=False):
        """保留命令成功状态与原始输出，供截图失败时判断后续动作。"""
        if not self.adb_path:
            raise RuntimeError("adb.exe 不存在")
        command = [str(self.adb_path)] + args
        options = {"stderr": subprocess.STDOUT, "env": self._adb_env, "creationflags": _NO_WINDOW}
        try:
            if interruptible or self._interruptible_adb:
                p = run_captured(command, timeout=timeout, stop_event=self.stop_event, **options)
            else:
                p = subprocess.run(command, stdout=subprocess.PIPE, timeout=timeout, **options)
            return p.returncode == 0, p.stdout
        except (subprocess.TimeoutExpired, ProcessCancelled):
            return False, b""

    def _remaining(self, deadline):
        return 0 if self._stop_requested() else max(0, deadline - time.monotonic())

    def _adb_before(self, args, deadline, limit=ADB_PROBE_TIMEOUT):
        timeout = min(limit, self._remaining(deadline))
        if timeout <= 0:
            return False, b""
        ok, output = self._adb_result(args, timeout=timeout, interruptible=True)
        return (ok, output) if self._remaining(deadline) else (False, b"")

    def connect(self):
        """建立并验证所选实例的 ADB 连接。"""
        return self.wait_for_adb()

    def _device_state(self, output):
        for line in output.splitlines():
            columns = line.split()
            if len(columns) >= 2 and columns[0] == self.serial:
                return columns[1]
        return "未列出"

    @measured("operations", "connection")
    def wait_for_adb(self, timeout=ADB_RECOVERY_TIMEOUT):
        """进任务前等选定实例能执行 ADB 命令，期间保留其他实例的连接。"""
        return self._wait_for_adb(time.monotonic() + timeout)

    def _wait_for_adb(self, deadline):
        server_ready = False
        last_failure = None
        report(self, Progress.ADB_WAIT)
        self.log("[device] 正在等待 MuMu ADB 就绪（实例 %d）" % self.index)

        def run(args):
            ok, output = self._adb_before(args, deadline)
            return ok, output.decode("utf-8", "replace").strip()

        while self._remaining(deadline):
            if not server_ready:
                server_ready, reply = run(["start-server"])
            if server_ready:
                remaining = self._remaining(deadline)
                if remaining <= 0:
                    break
                self.serial = "127.0.0.1:%d" % self.port(timeout=min(ADB_PROBE_TIMEOUT, remaining))
                _, reply = run(["connect", self.serial])
                _, devices = run(["devices"])
                state = self._device_state(devices)
                if state == "device" and self._alive(deadline=deadline):
                    self.log("[device] MuMu ADB 已就绪（%s）" % self.serial)
                    return True
                failure = "%s，设备状态=%s，连接返回=%s" % (
                    self.serial, state, " ".join(reply.split())[:200] or "无返回",
                )
                if state == "device":
                    failure += "，执行命令尚未成功"
            else:
                failure = "ADB 服务尚未启动，返回=%s" % (" ".join(reply.split())[:200] or "无返回")
            if self._stop_requested():
                return False
            if failure != last_failure:
                self.log("[device] ADB 尚未就绪（%s）" % failure)
                last_failure = failure
            if self._stop_sleep(min(1, self._remaining(deadline))):
                return False
        if not self._stop_requested():
            self.log("[device] 等待 MuMu ADB 就绪超时")
        return False

    @measured("operations", "connection")
    def heal(self, *, deadline=None):
        """在共享时限内最多三次重连所选实例。"""
        deadline = self._recovery_deadline(deadline)
        if not self._remaining(deadline):
            return False
        if not self.serial:
            return self._wait_for_adb(deadline)
        report(self, Progress.ADB_RECONNECT)
        self.log("[device] 正在重新连接模拟器 ...")
        for attempt in range(3):
            if attempt and self._stop_sleep(min(1, self._remaining(deadline))):
                return False
            remaining = self._remaining(deadline)
            if not remaining:
                break
            previous_port = int(self.serial.rsplit(":", 1)[1])
            port = self.port(timeout=min(ADB_PROBE_TIMEOUT, remaining), fallback=previous_port)
            self.serial = "127.0.0.1:%d" % port
            self._adb_before(["disconnect", self.serial], deadline)
            self._adb_before(["connect", self.serial], deadline)
            if self._alive(deadline=deadline):
                self.log("[device] 模拟器连接已恢复")
                return True
            if not self._remaining(deadline):
                break
        if not self._stop_requested():
            label = "重连超时" if not self._remaining(deadline) else "重连 3 轮未成功"
            self.log("[device] " + label)
        return False

    def _alive(self, *, deadline=None):
        if not self.serial:
            return False
        if deadline is None:
            deadline = time.monotonic() + ADB_PROBE_TIMEOUT
        success, output = self._adb_before(["-s", self.serial, "shell", "echo ok"], deadline)
        return success and any(line.strip() == b"ok" for line in output.splitlines())

    def _recovery_deadline(self, deadline):
        limit = time.monotonic() + ADB_RECOVERY_TIMEOUT
        return limit if deadline is None else min(limit, deadline)

    def _ensure(self, *, deadline=None):
        """确保连接可用, 不可用则自愈。"""
        deadline = self._recovery_deadline(deadline)
        if self._alive(deadline=deadline):
            return True
        return self.heal(deadline=deadline)

    # -------------------------------------------------- 基础操作

    @property
    def fast_capture_active(self):
        return getattr(self, "_native_capture", None) is not None

    def start_fast_capture(self, retry=False):
        """在刷取线程启用；失败后由核心在安全边界显式重试。"""
        if self._stop_requested():
            return False
        if self.fast_capture_active:
            return True
        if getattr(self, "_fast_capture_unavailable", False):
            return False
        if time.monotonic() < getattr(self, "_fast_capture_retry_at", 0.):
            return False
        if getattr(self, "_fast_capture_attempted", False) and not retry:
            return False
        self._fast_capture_attempted = True
        capture = None
        try:
            from .capture import MuMuCapture
            capture = MuMuCapture(self.mgr.parent, self.index, GAME_PKG)
            image = capture.read()
            if image.size != (1280, 720):
                raise RuntimeError("快速刷取需要 1280×720 分辨率")
            if self._stop_requested():
                capture.close()
                return False
            self._native_capture = capture
            self.capture_generation = getattr(self, "capture_generation", 0) + 1
            self._fast_capture_retry_at = 0.
            self.log("[device] 已启用 MuMu 原生截图")
            return True
        except Exception as error:
            if capture is not None:
                capture.close()
            from .capture import CaptureUnavailable
            self._fast_capture_unavailable = isinstance(error, CaptureUnavailable)
            self._fast_capture_retry_at = time.monotonic() + 30
            self.log("[device] MuMu 原生截图不可用，使用 ADB 截图: %s" % error)
            return False

    def close(self):
        """由设备使用线程收尾；重复调用不会重复释放。"""
        capture = getattr(self, "_native_capture", None)
        self._native_capture = None
        if capture is not None:
            self.capture_generation = getattr(self, "capture_generation", 0) + 1
            capture.close()

    def screenshot(self, *, deadline=None):
        if self._stop_requested() or (deadline is not None and not self._remaining(deadline)):
            return None
        if self.fast_capture_active:
            try:
                image = self._native_capture.read()
                if image.size != (1280, 720):
                    raise RuntimeError("快速截图分辨率改变")
                return None if self._stop_requested() else image
            except Exception as error:
                self.close()
                self._fast_capture_retry_at = time.monotonic() + 30
                self.log("[device] MuMu 原生截图中断，改用 ADB 截图: %s" % error)
        return self._screenshot_adb(deadline=deadline)

    def _screenshot_adb(self, *, deadline=None):
        """截图, 返回 PIL Image (RGB) 或 None。
        已连接时直接读取 raw；失败后才检查连接，按需重连或尝试 PNG。
        raw、重连与最多三次 PNG 共用时限。"""
        limit = time.monotonic() + ADB_CAPTURE_TIMEOUT
        deadline = limit if deadline is None else min(limit, deadline)
        if not self._remaining(deadline):
            return None
        recovery_used = False

        def reconnect():
            nonlocal recovery_used
            if not self._remaining(deadline) or recovery_used:
                return False
            recovery_used = True
            return self.heal(deadline=deadline) and bool(self._remaining(deadline))

        def grab(*flags):
            success, data = self._adb_before(["-s", self.serial, "exec-out", "screencap", *flags],
                                             deadline, limit=ADB_CAPTURE_COMMAND_TIMEOUT)
            return data if success else b""

        def read_raw():
            return self._parse_raw_screencap(grab())

        if not self.serial and not reconnect():
            return None

        img = read_raw()
        if img is not None:
            return img
        if not self._remaining(deadline):
            return None
        if not self._alive(deadline=deadline):
            if not reconnect():
                return None
            # 重连成功后给直接取图一次机会，不再重复开启重连流程。
            img = read_raw()
            if img is not None:
                return img
            if not self._alive(deadline=deadline):
                return None

        if not self._remaining(deadline):
            return None
        if not getattr(self, "_png_fallback_notified", False):
            self.log("[device] 直接截图未成功, 尝试 PNG 截图")
            self._png_fallback_notified = True
        for attempt in range(3):
            if not self._remaining(deadline):
                return None
            img = self._parse_png_screencap(grab("-p"))
            if img is not None:
                return img
            if not self._remaining(deadline):
                return None
            # 已无剩余读取机会时不再做没有后续用途的重连。
            if attempt == 2:
                break
            if not self._alive(deadline=deadline) and not reconnect():
                return None
        self.log("[device] PNG 截图未成功, 本次截图结束")
        return None

    @staticmethod
    def _parse_png_screencap(data):
        """校验、解码 PNG；格式错误视为本次取图失败。"""
        from PIL import Image
        signature = b"\x89PNG\r\n\x1a\n"
        if not data.startswith(signature):
            data = data.replace(b"\r\n", b"\n")
        if not data.startswith(signature):
            return None
        try:
            with Image.open(io.BytesIO(data)) as image:
                return image.convert("RGB")
        except (OSError, ValueError, EOFError):
            return None

    @staticmethod
    def _parse_raw_screencap(raw):
        """解析 exec-out screencap 的 raw 输出 (16 字节头 + RGBA 像素)。
        头部: [0:4]=w, [4:8]=h, [8:12]=format(RGBA_8888=1), [12:16]=colorspace。
        字节序: 内存 RGBA (R,G,B,A)。解析失败返回 None (调用方回退 PNG)。"""
        if not raw or len(raw) < 20:
            return None
        w = int.from_bytes(raw[0:4], "little")
        h = int.from_bytes(raw[4:8], "little")
        if not (200 <= w <= 4096 and 200 <= h <= 4096):
            return None
        need = 16 + w * h * 4
        if len(raw) < need:
            return None
        import numpy as np
        from PIL import Image
        px = np.frombuffer(raw[16:need], dtype=np.uint8).reshape(h, w, 4)
        rgb = px[:, :, :3].copy()          # RGBA 字节序即 R,G,B,A (已与 PNG 实测比对校准)
        return Image.fromarray(rgb, "RGB")

    @measured("operations", "input")
    def tap(self, x, y, jitter=None):
        """点击 (带随机抖动)。"""
        if self._stop_requested() or not self._ensure() or self._stop_requested():
            return False
        j = self.jitter if jitter is None else jitter
        dx = random.randint(-j, j) if j else 0
        dy = random.randint(-j, j) if j else 0
        success, _ = self._adb_result(["-s", self.serial, "shell",
                                      "input tap %d %d" % (x + dx, y + dy)], timeout=30)
        return success

    @measured("operations", "input")
    def swipe(self, x1, y1, x2, y2, ms=350):
        if self._stop_requested() or not self._ensure() or self._stop_requested():
            return False
        success, _ = self._adb_result(["-s", self.serial, "shell",
                                       "input swipe %d %d %d %d %d" % (x1, y1, x2, y2, ms)], timeout=30)
        return success

    @measured("operations", "input")
    def back(self):
        if self._stop_requested() or not self._ensure() or self._stop_requested():
            return False
        success, _ = self._adb_result(["-s", self.serial, "shell", "input", "keyevent", "KEYCODE_BACK"], timeout=30)
        return success

    def shell(self, cmd, timeout=40):
        deadline = time.monotonic() + timeout
        if not self._ensure(deadline=deadline):
            return ""
        ok, output = self._adb_before(["-s", self.serial, "shell", cmd], deadline, limit=timeout)
        return output.decode("utf-8", "replace") if ok else ""

    # -------------------------------------------------- 应用控制

    def check_game_installation(self):
        """A failed ADB query is not proof of absence."""
        for _ in range(2):
            if self._stop_requested():
                return
            output = self.shell("pm list packages %s && echo E7_QUERY_DONE" % GAME_PKG, timeout=4)
            lines = [line.strip() for line in output.splitlines() if line.strip()]
            if "package:" + GAME_PKG in lines:
                return
            if lines and lines[-1] == "E7_QUERY_DONE" and all(
                    line.startswith("package:") for line in lines[:-1]):
                raise MuMuError(
                    f"MuMu 实例 {self.index} 未安装国服《第七史诗》。请在「设置 → MuMu 模拟器」更换实例，或先安装游戏。",
                    "未安装游戏")
        if not self._stop_requested():
            raise MuMuError("无法通过 ADB 确认游戏安装状态，请检查 MuMu 实例连接后重试。", "连接失败")

    def launch_game(self, pkg=GAME_PKG, wait_load=True, *, timeout=120):
        """先确认前台状态，启动命令与随后等前台共用时限。"""
        deadline = time.monotonic() + timeout
        sent = False
        foreground = None
        while self._remaining(deadline):
            foreground = self.foreground_package(deadline=deadline)
            if foreground == pkg and self._remaining(deadline):
                return True
            if foreground is None:
                break  # ADB 核对和所选实例的恢复均已失败。
            if foreground and not sent and self._remaining(deadline):
                self.log("[boot] 游戏未在前台，正在启动第七史诗")
                sent = True
                command = "monkey -p %s -c android.intent.category.LAUNCHER 1" % pkg
                ok, _ = self._adb_before(["-s", self.serial, "shell", command], deadline,
                                         limit=GAME_START_COMMAND_TIMEOUT)
                if not wait_load:
                    return ok
                # 无法确认命令结果时也先看前台，避免重复发送已执行的启动命令。
                continue
            if self._stop_sleep(min(self._remaining(deadline), random.uniform(2, 4))):
                return False
        if self._stop_requested():
            return False
        if foreground is None:
            raise MuMuError("启动第七史诗时未能确认 MuMu ADB 连接，请检查所选实例。", "连接失败")
        if not foreground and not sent:
            raise MuMuError("MuMu ADB 已连接，但未能确认前台应用。请检查模拟器画面。", "无法确认游戏前台")
        raise MuMuError("等待第七史诗进入前台超时，请检查模拟器中的游戏状态。", "游戏启动超时")

    def foreground_package(self, *, deadline=None):
        """返回包名；空串表示状态不明，None 表示 ADB 未就绪。"""
        if deadline is None:
            deadline = time.monotonic() + ADB_RECOVERY_TIMEOUT
        if not self._ensure(deadline=deadline):
            return None
        command = "dumpsys window 2>/dev/null | grep mCurrentFocus"
        ok, output = self._adb_before(["-s", self.serial, "shell", command], deadline)
        match = _FOCUS_PACKAGE.search(output) if ok else None
        return match[1].decode("ascii") if match else ""

    def _stop_requested(self):
        ev = getattr(self, "stop_event", None)
        return ev is not None and ev.is_set()

    def _stop_sleep(self, seconds):
        """可中断 sleep: stop_event 置位时立即返回 True (否则睡满 seconds)。"""
        ev = self.stop_event
        if ev is None:
            time.sleep(seconds)
            return False
        return ev.wait(seconds)

    def wait_foreground(self, pkg, timeout=120):
        deadline = time.monotonic() + timeout
        while self._remaining(deadline):
            foreground = self.foreground_package(deadline=deadline)
            if foreground == pkg:
                return bool(self._remaining(deadline))
            remaining = self._remaining(deadline)
            if remaining <= 0 or self._stop_sleep(min(remaining, random.uniform(2, 4))):
                break
        return False
