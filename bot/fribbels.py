"""通过 Windows UI Automation 操作已安装的 Fribbels。"""
import base64
from dataclasses import dataclass
from enum import IntEnum
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time
from uuid import uuid4

from .progress import Progress, report
from .bot import BookmarkBot, BotStopped
from .device import Device, GAME_PKG
from .gear_scan import GearScanError, gear_count, open_all_equipment
from .paths import data_dir, points_file, resource_root
from .process import ProcessCancelled, run_captured


FRIBBELS_CANCEL_TIMEOUT = 15


class GearScanStage(IntEnum):
    PREPARING = 1
    STARTING_SCAN = 2
    OPENING_GAME = 3
    OPENING_EQUIPMENT = 4
    SAVING = 5


class GearExportPending(GearScanError):
    def __init__(self, pending, detail):
        super().__init__(detail)
        self.pending = pending


class GearExportUnavailable(GearScanError):
    """Fribbels no longer has a recoverable result for this scan."""


@dataclass(frozen=True)
class PendingGearExport:
    scanner: 'FribbelsScanner'
    directory: Path

    def save(self, stop_event, log, *, resume=False):
        if stop_event.is_set():
            raise BotStopped('已取消装备导出。')
        self.scanner.stop_event = stop_event
        staged = self.directory / 'gear.partial.txt'
        result = self.directory / 'gear.txt'
        if result.is_file():
            count = gear_count(result)
        else:
            count = self.scanner.export(staged, resume=resume)
            staged.replace(result)
        log('已保存 gear.txt，共 %d 件装备' % count)
        return result, count


class FribbelsScanner:
    _finished_processes = {}

    def __init__(self, executable, stop_event, log=print):
        self.executable = Path(executable).resolve()
        if not self.executable.is_file():
            raise GearScanError('找不到 Fribbels 程序，请重新选择。')
        self.stop_event = stop_event
        self.log = log
        self.scanning = False
        self.start_confirmed = False
        self.stop_requested = False
        self.window = ''
        self.window_pid = 0
        self.scan_requested_after = ''
        self.scan_process = ''

    def _command(self, action, result=None, *, cleanup=False, stop_receipt=None):
        resource_directory = resource_root() / 'bot'
        # Pass a short command and read UTF-8 explicitly for Windows PowerShell 5.1.
        loader = '& ([ScriptBlock]::Create([IO.File]::ReadAllText($env:E7_FRIBBELS_SCRIPT, [Text.Encoding]::UTF8)))'
        command = base64.b64encode(loader.encode('utf-16-le')).decode('ascii')
        env = {**os.environ, 'E7_FRIBBELS_EXE': str(self.executable),
               'E7_FRIBBELS_ACTION': action, 'E7_FRIBBELS_RESULT': str(result or ''),
               'E7_FRIBBELS_WINDOW': self.window,
               'E7_FRIBBELS_SCRIPT': str(resource_directory / 'fribbels_uia.ps1'),
               'E7_FRIBBELS_START_CONFIRMED': '1' if self.start_confirmed else '',
               'E7_FRIBBELS_SCAN_REQUESTED_AFTER': self.scan_requested_after,
               'E7_FRIBBELS_SCAN_PROCESS': self.scan_process,
               'E7_FRIBBELS_FINISHED_PROCESS': self._finished_processes.get(self.executable, ''),
               'E7_FRIBBELS_STOP_REQUESTED': '1' if self.stop_requested else '',
               'E7_FRIBBELS_STOP_RECEIPT': str(stop_receipt or ''),
               'E7_FRIBBELS_ACCESSIBILITY': str(resource_directory / 'fribbels_accessibility.cs')}
        flags = subprocess.CREATE_NO_WINDOW if os.name == 'nt' else 0
        timeout = {'prepare': 95, 'cancel': FRIBBELS_CANCEL_TIMEOUT}.get(action, 80)
        try:
            completed = run_captured(
                ['powershell.exe', '-NoProfile', '-NonInteractive', '-EncodedCommand', command],
                timeout=timeout, stop_event=None if cleanup else self.stop_event,
                env=env, stderr=subprocess.DEVNULL, creationflags=flags,
            )
        except ProcessCancelled as error:
            raise GearScanError('已取消装备扫描。') from error
        except subprocess.TimeoutExpired as error:
            message = 'Fribbels 收尾等待超时，请查看导入页。' if cleanup else '等待 Fribbels 超时，请查看导入页面。'
            raise GearScanError(message) from error
        details = []
        stage = {'prepare': '预检', 'start': '开始扫描', 'cancel': '停止扫描',
                 'export': '保存装备', 'collect': '续导出'}.get(action)
        for line in completed.stdout.decode('utf-8', 'replace').splitlines():
            if stage and re.fullmatch(r'foreground:[1-3]', line):
                self.log(f'Fribbels {stage}阶段尝试切到前台（第 {line[-1]}/3 次）')
            elif action == 'start' and line == 'equipment-filter-unconfirmed':
                self.log('[!] 未确认 Fribbels 已选中「全部」，按当前装备筛选继续。')
            else:
                details.append(line)
        details = '\n'.join(details).strip()
        if completed.returncode == 2 and action in ('collect', 'export'):
            raise GearExportUnavailable(details or '本次装备结果已无法继续导出。')
        if completed.returncode:
            raise GearScanError(details or 'Fribbels 操作失败，请查看导入页面。')
        return details

    def prepare(self):
        window, _, details = self._command('prepare').partition('|')
        source, _, pid = details.partition('|')
        if not window.isdecimal():
            raise GearScanError('未找到可用的 Fribbels 导入窗口。')
        self.window = window
        self.window_pid = int(pid) if pid.isdecimal() else 0
        return source

    def start(self):
        self.start_confirmed = False
        self.stop_requested = False
        self.scan_requested_after = ''
        self.scan_process = ''
        with tempfile.TemporaryDirectory(prefix='e7-fribbels-') as directory:
            marker = Path(directory) / 'start-requested'
            try:
                confirmation = self._command('start', marker)
                self.start_confirmed = True
                return confirmation
            finally:
                self.scanning = marker.is_file()
                if self.scanning:
                    receipt = marker.read_text(encoding='ascii', errors='ignore').splitlines()
                    if receipt and receipt[0].isdecimal():
                        self.scan_requested_after = receipt[0]
                    if len(receipt) > 1 and re.fullmatch(r'[0-9]+:[0-9]+', receipt[1]):
                        self.scan_process = receipt[1]

    def _finish_scan(self, action, path=None):
        with tempfile.TemporaryDirectory(prefix='e7-fribbels-') as directory:
            receipt = Path(directory) / 'stop-requested'
            try:
                return self._command(action, path, cleanup=action == 'cancel', stop_receipt=receipt)
            finally:
                self.stop_requested = self.stop_requested or receipt.is_file()

    def export(self, path, *, resume=False):
        existing = resume and path.is_file()
        if not existing:
            self._finish_scan('collect' if resume and self.stop_requested else 'export', path)
        try:
            count = gear_count(path)
        except GearScanError as error:
            if not existing or path.name != "gear.partial.txt" or isinstance(error.__cause__, OSError):
                raise
            # Keep the invalid file for diagnosis. Save-Export refuses to overwrite it.
            path.rename(path.with_name(f"gear.invalid-{uuid4().hex}.txt"))
            self._finish_scan('collect', path)
            count = gear_count(path)
        self.scanning = False
        if self.scan_process:
            self._finished_processes[self.executable] = self.scan_process
        return count

    def cancel(self):
        if not self.scanning:
            return None
        status = self._finish_scan('cancel')
        summaries = {
            'result-retained': 'Fribbels 已停止扫描，本次结果保留在导入页。',
            'parsing': 'Fribbels 已停止扫描，仍在解析装备。结果可在导入页查看。',
            'stopped': '已确认 Fribbels 停止扫描。',
        }
        if status not in summaries:
            raise GearScanError('Fribbels 未返回可确认的收尾状态，请查看导入页。')
        if status == 'stopped' and self.scan_process:
            self._finished_processes[self.executable] = self.scan_process
        self.scanning = False
        return summaries[status]


def scan_equipment(config, executable, stop_event, log, *, progress=None, on_progress=None, fribbels_ready=None,
                   output_directory=None):
    progress = progress or (lambda _stage: None)
    if stop_event.is_set():
        raise BotStopped('已取消装备获取。')
    progress(GearScanStage.PREPARING)
    log('正在检查 MuMu 设备配置')
    device = Device(index=config.get('mumu_index'), mumu_dir=config.get('mumu_dir') or None,
                    log=log, stop_event=stop_event, interruptible_adb=True)
    device.on_progress = on_progress
    scanner = None
    needs_cleanup = True
    try:
        scanner = FribbelsScanner(executable, stop_event, log)
        log('正在准备 Fribbels，已打开的实例会先正常退出再重新启动')
        window_source = scanner.prepare()
        if window_source in ('opened', 'restarted'):
            action = '重新启动' if window_source == 'restarted' else '启动'
            log(f'已由工具箱{action} Fribbels，启用完整辅助功能并关闭原生窗口遮挡检测')
        directory = Path(output_directory) if output_directory is not None else (
            data_dir() / 'equipment' / (time.strftime('%Y%m%d-%H%M%S') + '-' + uuid4().hex[:8])
        )
        bot = BookmarkBot(
            device, str(points_file()), cfg={"save_dir": str(directory / "diagnostics")}, log=log
        )
        bot.on_progress = on_progress
        bot._check_stop()
        progress(GearScanStage.STARTING_SCAN)
        if fribbels_ready is not None:
            fribbels_ready(scanner)
        if not device.is_running() and not device.launch():
            bot._check_stop()
            raise GearScanError('MuMu 未能启动。')
        bot._check_stop()
        if not device.wait_for_adb():
            bot._check_stop()
            raise GearScanError('MuMu 已启动，但 ADB 在等待时间内仍未就绪。请查看本次日志。')
        bot._check_stop()
        device.check_game_installation()
        bot._check_stop()
        if 'E7_GAME_CLOSED' not in device.shell('am force-stop %s && echo E7_GAME_CLOSED' % GAME_PKG):
            bot._check_stop()
            raise GearScanError('无法关闭第七史诗来准备扫描。')
        report(device, Progress.SCAN_START)
        log('正在启动 Fribbels 扫描')
        confirmation = scanner.start()
        if confirmation == 'scanner-process':
            log('已通过本次启动的 Fribbels 扫描进程确认开始扫描')
        elif confirmation == 'accessible-text':
            log('已通过 Fribbels 的辅助文本接口确认开始扫描')
        bot._check_stop()
        progress(GearScanStage.OPENING_GAME)
        log('正在启动第七史诗并进入大厅')
        if not device.launch_game(timeout=90):
            bot._check_stop()
            raise GearScanError('等待第七史诗启动超时。')
        device.start_fast_capture()
        if not bot._wait_game_boot():
            raise GearScanError('启动流程未能进入游戏大厅。')
        progress(GearScanStage.OPENING_EQUIPMENT)
        try:
            open_all_equipment(bot)
        except GearScanError as error:
            bot.finish_diagnostics("failed", str(error))
            raise
        bot._check_stop()
        progress(GearScanStage.SAVING)
        directory.mkdir(parents=True, exist_ok=True)
        log('已到达全部装备页，等待 Fribbels 输出装备文件')
        pending = PendingGearExport(scanner, directory)
        try:
            return pending.save(stop_event, log)
        except GearExportUnavailable:
            needs_cleanup = False
            raise
        except (GearScanError, OSError) as error:
            if not stop_event.is_set() or scanner.stop_requested:
                needs_cleanup = False
                raise GearExportPending(pending, str(error)) from error
            raise
    finally:
        try:
            if scanner is not None and scanner.scanning and needs_cleanup:
                detail = f'正在收尾 Fribbels 扫描，最多等待 {FRIBBELS_CANCEL_TIMEOUT} 秒'
                report(device, Progress.SCAN_CLEANUP, detail)
                log(detail)
                try:
                    summary = scanner.cancel()
                except (GearScanError, OSError) as error:
                    summary = 'Fribbels 收尾未确认。%s' % error
                if stop_event.is_set():
                    raise BotStopped('已取消装备获取。%s' % summary)
                log(summary)
        finally:
            try:
                device.close()
            except Exception as error:
                log("释放 MuMu 截图接口失败。%s" % error)
