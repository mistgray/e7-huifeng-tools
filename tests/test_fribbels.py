import json
import os
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory
from threading import Event
import unittest
from unittest.mock import patch

from bot.bot import BotStopped
from bot.fribbels import FribbelsScanner, GearExportPending, GearExportUnavailable, scan_equipment
from bot.gear_scan import GearScanError
from bot.mumu import MuMuError


class FribbelsScannerTests(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.exe = self.root / 'FribbelsE7Optimizer.exe'
        self.exe.touch()

    @unittest.skipUnless(os.name == 'nt' and shutil.which('powershell.exe'), 'Windows PowerShell is required')
    def test_command_reads_long_utf8_script_and_logs_foreground_without_changing_result(self):
        folder = self.root / 'bot'
        folder.mkdir()
        script = '# 辅助功能测试\n' * 5000 + """
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
[Console]::Out.WriteLine('foreground:1')
[Console]::Out.WriteLine('导入控件读取成功')
"""
        (folder / 'fribbels_uia.ps1').write_text(script, encoding='utf-8')
        messages = []
        scanner = FribbelsScanner(self.exe, Event(), messages.append)
        with patch('bot.fribbels.resource_root', return_value=self.root):
            self.assertEqual(scanner._command('prepare'), '导入控件读取成功')
        self.assertEqual(messages, ['Fribbels 预检阶段尝试切到前台（第 1/3 次）'])

    @unittest.skipUnless(os.name == 'nt' and shutil.which('powershell.exe'), 'Windows PowerShell is required')
    def test_closed_window_exit_code_is_nonresumable(self):
        folder = self.root / 'bot'
        folder.mkdir()
        (folder / 'fribbels_uia.ps1').write_text("""
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
[Console]::Out.WriteLine('原扫描对应的 Fribbels 窗口已关闭。')
exit 2
""", encoding='utf-8')
        scanner = FribbelsScanner(self.exe, Event())
        scanner.stop_requested = True
        with (patch('bot.fribbels.resource_root', return_value=self.root),
              self.assertRaisesRegex(GearExportUnavailable, '窗口已关闭')):
            scanner.export(self.root / 'gear.txt', resume=True)

    @unittest.skipUnless(os.name == 'nt' and shutil.which('powershell.exe'), 'Windows PowerShell is required')
    def test_visual_radio_detects_selected_dot_at_shifted_bounds(self):
        folder = self.root / 'bot'
        folder.mkdir()
        source = Path(__file__).resolve().parents[1] / 'bot' / 'fribbels_accessibility.cs'
        shutil.copyfile(source, folder / source.name)
        (folder / 'fribbels_uia.ps1').write_text(r"""
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName Accessibility,System.Drawing
Add-Type -Path $env:E7_FRIBBELS_ACCESSIBILITY -ReferencedAssemblies Accessibility,System.Drawing
$findDot = [FribbelsControl].GetMethod('FindBlueRadioDot', [Reflection.BindingFlags]'NonPublic,Static')
$image = [Drawing.Bitmap]::new(13, 28)
$graphics = [Drawing.Graphics]::FromImage($image)
$accent = [Drawing.Color]::FromArgb(0, 117, 255)
$outline = [Drawing.Pen]::new($accent)
$fill = [Drawing.SolidBrush]::new($accent)
try {
    $graphics.Clear([Drawing.Color]::White)
    $graphics.DrawEllipse($outline, 0, 12, 12, 12)
    if ($null -ne $findDot.Invoke($null, @($image, 2))) { throw 'An outline is not a selected dot' }
    $graphics.FillEllipse($fill, 2, 14, 9, 9)
    if ($null -eq $findDot.Invoke($null, @($image, 2))) { throw 'The shifted selected dot was missed' }
    $graphics.Clear([Drawing.Color]::White)
    $graphics.DrawEllipse([Drawing.Pens]::Gray, 0, 12, 12, 12)
    if ($null -ne $findDot.Invoke($null, @($image, 2))) { throw 'The unchecked radio was recognized as selected' }
    [Console]::Out.WriteLine('radio checks passed')
} finally {
    $fill.Dispose()
    $outline.Dispose()
    $graphics.Dispose()
    $image.Dispose()
}
""", encoding='utf-8')
        scanner = FribbelsScanner(self.exe, Event())
        with patch('bot.fribbels.resource_root', return_value=self.root):
            self.assertEqual(scanner._command('prepare'), 'radio checks passed')

    def test_start_rejected_before_click_leaves_existing_scan_alone(self):
        scanner = FribbelsScanner(self.exe, Event())
        with patch.object(scanner, '_command', side_effect=GearScanError('already scanning')) as command:
            with self.assertRaises(GearScanError):
                scanner.start()
            scanner.cancel()
        self.assertEqual([call.args[0] for call in command.call_args_list], ['start'])

    def test_start_interrupted_after_click_can_finish_its_own_scan(self):
        scanner = FribbelsScanner(self.exe, Event())

        def interrupted(action, marker=None, **kwargs):
            if action == 'start':
                marker.write_text('639000000000000000\n4321:639000000010000000', encoding='ascii')
                raise GearScanError('cancelled')
            self.assertEqual(scanner.scan_requested_after, '639000000000000000')
            self.assertEqual(scanner.scan_process, '4321:639000000010000000')
            return 'stopped'

        with (patch.dict(scanner._finished_processes, clear=True),
              patch.object(scanner, '_command', side_effect=interrupted) as command):
            with self.assertRaises(GearScanError):
                scanner.start()
            scanner.cancel()
            scanner.cancel()
            self.assertEqual(scanner._finished_processes[self.exe], '4321:639000000010000000')
        self.assertEqual([call.args[0] for call in command.call_args_list], ['start', 'cancel'])

    def test_export_waits_once_then_explicit_resume_collects_same_result(self):
        scanner = FribbelsScanner(self.exe, Event())
        target = self.root / 'gear.txt'

        def finish(action, path, *, stop_receipt, **_kwargs):
            if action == 'export':
                stop_receipt.touch()
                raise GearScanError('save window unavailable')
            self.assertTrue(scanner.stop_requested)
            path.write_text(json.dumps({'items': [{'gear': 'Weapon', 'main': {}, 'substats': []}]}), encoding='utf-8')

        with patch.object(scanner, '_command', side_effect=finish) as command:
            with self.assertRaisesRegex(GearScanError, 'save window unavailable'):
                scanner.export(target)
            command.assert_called_once()
            self.assertEqual(scanner.export(target, resume=True), 1)
        self.assertEqual([call.args[0] for call in command.call_args_list], ['export', 'collect'])

    def test_result_timeout_preserves_scan_with_no_extra_cleanup_wait(self):
        with (patch('bot.fribbels.Device') as device,
              patch('bot.fribbels.FribbelsScanner') as scanner,
              patch('bot.fribbels.BookmarkBot'), patch('bot.fribbels.open_all_equipment')):
            device.return_value.shell.return_value = 'E7_GAME_CLOSED'
            scanner.return_value.export.side_effect = GearScanError('result wait expired')
            scanner.return_value.scanning = True
            with self.assertRaisesRegex(GearExportPending, 'result wait expired') as caught:
                scan_equipment({}, self.exe, Event(), lambda _: None, output_directory=self.root)
        self.assertEqual(caught.exception.pending.directory, self.root)
        self.assertIs(caught.exception.pending.scanner, scanner.return_value)
        scanner.return_value.export.assert_called_once()
        scanner.return_value.cancel.assert_not_called()

    def test_cancelled_export_does_not_try_to_collect_again(self):
        stop = Event()
        scanner = FribbelsScanner(self.exe, stop)

        def cancelled(*_args, **_kwargs):
            stop.set()
            raise GearScanError('cancelled')

        with patch.object(scanner, '_command', side_effect=cancelled) as command:
            with self.assertRaisesRegex(GearScanError, 'cancelled'):
                scanner.export(self.root / 'gear.txt')
        command.assert_called_once()

    def test_cancel_after_interrupted_export_observes_previous_stop(self):
        stop = Event()
        scanner = FribbelsScanner(self.exe, stop)
        scanner.scanning = True

        def finish(action, _path, *, cleanup, stop_receipt):
            if action == 'export':
                stop_receipt.touch()
                stop.set()
                raise GearScanError('cancelled')
            self.assertTrue(cleanup)
            self.assertTrue(scanner.stop_requested)
            return 'result-retained'

        with patch.object(scanner, '_command', side_effect=finish) as command:
            with self.assertRaisesRegex(GearScanError, 'cancelled'):
                scanner.export(self.root / 'gear.txt')
            self.assertIn('结果保留', scanner.cancel())
            self.assertIsNone(scanner.cancel())
        self.assertEqual([call.args[0] for call in command.call_args_list], ['export', 'cancel'])

    def test_invalid_mumu_device_fails_before_opening_fribbels(self):
        failure = MuMuError('所选 MuMu 设备不存在', '请选择 MuMu 设备')
        with (patch('bot.fribbels.Device', side_effect=failure),
              patch('bot.fribbels.FribbelsScanner') as scanner):
            with self.assertRaisesRegex(MuMuError, '所选 MuMu 设备不存在'):
                scan_equipment({'mumu_index': -1}, self.exe, Event(), lambda _: None)
        scanner.assert_not_called()

    def test_prepare_failure_leaves_game_running(self):
        failure = GearScanError('未能确认 Fribbels 的「全部」装备选项已选中')
        with (patch('bot.fribbels.Device') as device,
              patch('bot.fribbels.FribbelsScanner') as scanner):
            scanner.return_value.prepare.side_effect = failure
            scanner.return_value.scanning = False
            with self.assertRaisesRegex(GearScanError, '未能确认'):
                scan_equipment({}, self.exe, Event(), lambda _: None)
        device.return_value.shell.assert_not_called()
        scanner.return_value.start.assert_not_called()

    def test_stop_during_connection_never_closes_the_game(self):
        stop = Event()

        def wait_for_adb():
            stop.set()
            return True

        def check():
            if stop.is_set():
                raise BotStopped()

        with (patch('bot.fribbels.Device') as device,
              patch('bot.fribbels.FribbelsScanner') as scanner,
              patch('bot.fribbels.BookmarkBot') as bot):
            device.return_value.wait_for_adb.side_effect = wait_for_adb
            scanner.return_value.scanning = False
            bot.return_value._check_stop.side_effect = check
            with self.assertRaises(BotStopped):
                scan_equipment({}, self.exe, stop, lambda _: None, output_directory=self.root)
        device.return_value.shell.assert_not_called()
        device.return_value.close.assert_called_once()
        scanner.return_value.start.assert_not_called()

    def test_cancel_failure_reports_the_unconfirmed_state_and_closes_device(self):
        stop = Event()
        messages = []

        def interrupted():
            stop.set()
            raise BotStopped()

        with (patch('bot.fribbels.Device') as device,
              patch('bot.fribbels.FribbelsScanner') as scanner,
              patch('bot.fribbels.BookmarkBot')):
            device.return_value.shell.return_value = 'E7_GAME_CLOSED'
            scanner.return_value.scanning = True
            scanner.return_value.start.side_effect = interrupted
            scanner.return_value.cancel.side_effect = GearScanError('未读到停止或解析状态。')
            with self.assertRaisesRegex(BotStopped, '已取消装备获取。Fribbels 收尾未确认。未读到停止或解析状态。'):
                scan_equipment({}, self.exe, stop, messages.append)
        self.assertTrue(any('正在收尾' in message for message in messages))
        device.return_value.close.assert_called_once()


if __name__ == '__main__':
    unittest.main()
