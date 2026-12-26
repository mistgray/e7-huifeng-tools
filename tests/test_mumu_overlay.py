import unittest
from types import SimpleNamespace
from unittest.mock import Mock, patch

from app.mumu_overlay import (InstanceWindow, TaskOverlay, WindowsOverlay, inside_corner, outside_geometry,
                              overlaps, overlay_geometry, parse_instance_window, result_capture_bounds)
from bot.fribbels import GearScanStage


class OverlayInstanceTests(unittest.TestCase):
    def test_accepts_the_requested_instances_hexadecimal_window_handles(self):
        output = 'message\n{"index":"3","pid":1234,"main_wnd":"00100120","render_wnd":"0x00200204"}\n'
        self.assertEqual(parse_instance_window(output, 3), InstanceWindow(0x100120, 0x200204, 1234))
        self.assertIsNone(parse_instance_window(output, 1))

    def test_rejects_an_unidentified_or_unavailable_main_window(self):
        self.assertIsNone(parse_instance_window('{"pid":99,"main_wnd":"111"}', 1))
        self.assertIsNone(parse_instance_window('{"index":"1","pid":99,"main_wnd":"0"}', 1))
        self.assertIsNone(parse_instance_window('{"error_code":12,"index":"1","pid":99,"main_wnd":"111"}', 1))
        self.assertEqual(parse_instance_window('{"1":{"pid":99,"main_wnd":12,"render_wnd":"--"}}', 1),
                         InstanceWindow(12, 0, 99))


class OverlayForegroundTests(unittest.TestCase):
    def test_cleanup_cancels_mumu_focus_before_worker_finishes(self):
        overlay = SimpleNamespace(
            _mode="equipment", _match=InstanceWindow(30, 0, 10), _fribbels=InstanceWindow(10, 0, 5),
            _toolbox=SimpleNamespace(phase="running", busy=True, gearScan={
                "step": GearScanStage.OPENING_EQUIPMENT, "cleaningUp": True}),
            _track=Mock(), _is_active=Mock(return_value=True), _read_window=Mock(), _present_mumu=Mock(),
        )
        TaskOverlay._run_changed(overlay)
        TaskOverlay._equipment_target(overlay)
        overlay._present_mumu.assert_not_called()

    def test_close_request_checks_the_window_owner_before_sending(self):
        window = InstanceWindow(42, 0, 123)
        native = SimpleNamespace(owns=Mock(return_value=False), _post=Mock(return_value=True))
        self.assertFalse(WindowsOverlay.request_close(native, window))
        native._post.assert_not_called()
        native.owns.return_value = True
        self.assertTrue(WindowsOverlay.request_close(native, window))
        native._post.assert_called_once_with(window.main, 0x0010, 0, 0)

    def test_bookmark_focus_is_requested_only_when_the_startup_device_is_ready(self):
        mumu = InstanceWindow(30, 0, 10)
        overlay = SimpleNamespace(
            _mode="bookmarks", _match=mumu, _shown_this_run=False,
            _toolbox=SimpleNamespace(phase="running", run={"deviceReady": False}),
            _read_window=Mock(), _is_active=Mock(return_value=False), _present_mumu=Mock(), _hide=Mock(),
        )
        TaskOverlay._track(overlay)
        overlay._present_mumu.assert_not_called()
        overlay._toolbox.run["deviceReady"] = True
        TaskOverlay._track(overlay)
        overlay._present_mumu.assert_called_once_with()
        overlay._shown_this_run = True
        TaskOverlay._track(overlay)
        overlay._present_mumu.assert_called_once_with()

    def test_gear_keeps_fribbels_as_the_anchor_and_only_presents_mumu_for_the_game(self):
        fribbels, mumu = InstanceWindow(10, 0, 5), InstanceWindow(30, 0, 10)
        overlay = SimpleNamespace(
            _match=mumu, _fribbels=fribbels, _gear_stage=GearScanStage.STARTING_SCAN,
            _toolbox=SimpleNamespace(phase='running'), _is_active=Mock(side_effect=lambda window: window == mumu),
            _read_window=Mock(), _present_mumu=Mock(),
        )
        self.assertEqual(TaskOverlay._equipment_target(overlay), (fribbels, mumu))
        overlay._present_mumu.assert_not_called()
        overlay._gear_stage = GearScanStage.OPENING_GAME
        self.assertEqual(TaskOverlay._equipment_target(overlay), (fribbels, mumu))
        overlay._present_mumu.assert_called_once_with()
        overlay._gear_stage = GearScanStage.SAVING + 1
        self.assertEqual(TaskOverlay._equipment_target(overlay), (fribbels, mumu))
        overlay._present_mumu.assert_called_once_with()

    def test_game_startup_can_recover_after_fribbels_returns_to_the_foreground(self):
        native = Mock()
        native.can_present.return_value = True
        native.active.return_value = True
        overlay = SimpleNamespace(
            _mode="equipment", _match=InstanceWindow(30, 0, 10), _fribbels=InstanceWindow(10, 0, 5),
            _gear_stage=GearScanStage.OPENING_GAME,
            _mumu_presentation=None, _native=native, _toolbox=Mock(), _is_active=Mock(return_value=True),
        )
        TaskOverlay._present_mumu(overlay)
        native.show_in_foreground.assert_not_called()

        native.active.return_value = False
        with patch('app.mumu_overlay.monotonic', side_effect=[10., 10.1, 11.]):
            TaskOverlay._present_mumu(overlay)
            TaskOverlay._present_mumu(overlay)
            self.assertEqual(native.show_in_foreground.call_count, 1)
            TaskOverlay._present_mumu(overlay)
        self.assertEqual(native.show_in_foreground.call_count, 2)


class OverlayGeometryTests(unittest.TestCase):
    def test_anchor_uses_scaled_size_and_the_render_area_on_secondary_display(self):
        self.assertEqual(
            overlay_geometry((-1570, 50, 30, 950), (-1920, 0, 0, 1040), 1.25, (248, 148), True),
            (-1490, 162, 310, 185),
        )

    def test_small_or_offscreen_shop_regions_do_not_cover_the_product_list(self):
        work = (0, 0, 1920, 1040)
        self.assertIsNone(overlay_geometry((0, 0, 640, 360), work, 1, (248, 148), True))
        self.assertEqual(overlay_geometry((0, 0, 640, 360), work, 1, (248, 48), False), (32, 45, 248, 48))
        self.assertIsNone(overlay_geometry((-1100, 0, 180, 720), work, 1, (248, 148), True))

    def test_larger_shop_panel_scales_down_to_fit_the_available_space(self):
        work = (0, 0, 1920, 1040)
        size, base = (310, 235), (248, 188)
        self.assertEqual(overlay_geometry((0, 0, 1280, 720), work, 1, size, True, panel_base_size=base),
                         (64, 90, 310, 235))
        self.assertEqual(overlay_geometry((0, 0, 720, 480), work, 1, size, True, panel_base_size=base),
                         (36, 60, 216, 188))
        self.assertEqual(overlay_geometry((0, 0, 1280, 240), work, 1, size, True, panel_base_size=base),
                         (64, 30, 266, 202))

    def test_fribbels_overlay_stays_outside_the_window_or_hides(self):
        work = (0, 0, 1920, 1040)
        size = (248, 56)
        self.assertEqual(outside_geometry((100, 40, 1450, 850), work, 1.25, size), (1460, 50, 310, 70))
        self.assertEqual(outside_geometry((500, 40, 1850, 850), work, 1.25, size), (180, 50, 310, 70))
        self.assertIsNone(outside_geometry((0, 0, 1920, 1040), work, 1, size))

    def test_maximized_fribbels_uses_an_inner_corner_outside_the_result_capture(self):
        work = (0, 0, 1920, 1040)
        frame = (-8, -8, 1928, 1048)
        size = (248, 56)
        protected = result_capture_bounds(frame, 1.25)
        self.assertIsNone(outside_geometry(frame, work, 1.25, size))
        placement = inside_corner(frame, work, 1.25, size, protected)
        self.assertEqual(placement, (1600, 52, 310, 70))
        self.assertFalse(overlaps(placement, protected))

    def test_gear_corner_hides_when_both_corners_cover_result_pixels(self):
        view = (20, 20, 420, 320)
        protected = result_capture_bounds(view, 1)
        self.assertIsNone(inside_corner(view, view, 1, (248, 56), protected))

    def test_background_fribbels_uses_the_uncovered_corner_or_hides(self):
        view = (0, 0, 1920, 1040)
        protected = result_capture_bounds(view, 1)
        size = (248, 56)
        cover = (1000, 0, 1920, 800)
        bounds = inside_corner(view, view, 1, size, protected, usable=lambda rect: not overlaps(rect, cover))
        self.assertEqual(bounds, (8, 48, 248, 56))
        cover = (0, 32, 1920, 880)
        bounds = inside_corner(view, view, 1, size, protected, usable=lambda rect: not overlaps(rect, cover))
        self.assertEqual(bounds, (1664, 976, 248, 56))
        self.assertFalse(overlaps(bounds, protected))
        self.assertIsNone(inside_corner(view, view, 1, size, protected, usable=lambda _: False))
