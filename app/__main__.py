import ctypes
from ctypes import wintypes
import logging
from pathlib import Path
import sys

from PySide6.QtCore import QEvent, QObject, QRectF, QSize, QTimer, QUrl, Qt
from PySide6.QtGui import QGuiApplication, QIcon, QInputDevice, QPainterPath, QRegion
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuick import QQuickWindow
from PySide6.QtQuickControls2 import QQuickStyle

from bot.paths import app_root

from . import __version__
from .console import ConsoleController
from .controller import DemoController
from .equipment import EquipmentController
from .gear_score import GearScorer, initialize_score_engine
from .mumu_overlay import TaskOverlay


APP_DIR = Path(__file__).resolve().parent


class _StopScrollOnPress(QObject):
    def eventFilter(self, window, event):
        # Qt Quick can start a button press on a right-button drag. Keep
        # the press/release pair for context menus, but not drag-only moves.
        if (event.type() == QEvent.Type.MouseMove and event.buttons() == Qt.RightButton
                and event.pointingDevice().type() != QInputDevice.DeviceType.TouchScreen):
            return True
        if (event.type() in (QEvent.Type.MouseButtonPress, QEvent.Type.MouseButtonDblClick)
                and event.button() == Qt.MouseButton.LeftButton
                and event.pointingDevice().type() != QInputDevice.DeviceType.TouchScreen):
            # Stop motion before Qt Quick decides whether to deliver the press.
            window.stopPointerScroll()
        return False


def toolbox_size(available):
    # Leave breathing room where possible, but never exceed the desktop.
    def fit(space, preferred, minimum, margin):
        if space >= preferred:
            return preferred
        return min(space, max(minimum, space - margin))

    return QSize(fit(available.width(), 1060, 640, 24),
                 fit(available.height(), 660, 460, 24))


class _WindowFit(QObject):
    def __init__(self, window):
        super().__init__(window)
        self.window = window
        self.timer = QTimer(self, singleShot=True, interval=120)
        self.timer.timeout.connect(self.apply)
        window.screenChanged.connect(self.watch)
        window.visibilityChanged.connect(self.schedule)
        self.connection = None
        self.watch(window.screen())
        self.apply()

    def watch(self, screen):
        if self.connection is not None:
            QObject.disconnect(self.connection)
            self.connection = None
        if screen:
            self.connection = screen.availableGeometryChanged.connect(self.schedule)
            self.schedule()

    def schedule(self, *_):
        self.timer.start()

    def apply(self):
        window = self.window
        screen = window.screen()
        if not screen or window.windowState() == Qt.WindowState.WindowMinimized:
            return
        area = screen.availableGeometry()
        if area.isEmpty():
            return
        size = toolbox_size(area)
        if window.minimumSize() != size or window.maximumSize() != size:
            window.setMinimumSize(size)
            window.setMaximumSize(size)
            window.resize(size)
        if window.isVisible() and not area.contains(window.geometry()):
            window.setPosition(max(area.x(), min(window.x(), area.right() + 1 - size.width())),
                               max(area.y(), min(window.y(), area.bottom() + 1 - size.height())))


def enable_native_frame(window):
    # Prefer DWM corners and shadow. A custom region can suppress both.
    try:
        dwm = ctypes.windll.dwmapi
        hwnd = wintypes.HWND(window.winId())
        rounded = ctypes.c_int(2)  # DWMWCP_ROUND
        if dwm.DwmSetWindowAttribute(hwnd, 33, ctypes.byref(rounded), ctypes.sizeof(rounded)):
            return False
        margins = (ctypes.c_int * 4)(1, 1, 1, 1)
        return dwm.DwmExtendFrameIntoClientArea(hwnd, ctypes.byref(margins)) == 0
    except (AttributeError, OSError):
        return False


def attach_window_corners(window):
    def update_corners():
        region = QRegion()
        if window.windowState() not in (Qt.WindowState.WindowMaximized, Qt.WindowState.WindowFullScreen):
            path = QPainterPath()
            path.addRoundedRect(QRectF(0, 0, window.width(), window.height()), 10, 10)
            region = QRegion(path.toFillPolygon().toPolygon())
        if window.mask() != region:
            window.setMask(region)

    window.widthChanged.connect(update_corners)
    window.heightChanged.connect(update_corners)
    window.windowStateChanged.connect(update_corners)
    update_corners()


def present_window(window):
    states = window.windowStates()
    if states & Qt.WindowState.WindowMinimized:
        window.setWindowStates(states & ~Qt.WindowState.WindowMinimized)
    if not window.isVisible():
        window.show()
    window.raise_()
    window.requestActivate()
    if QGuiApplication.platformName() != "windows":
        return

    user32 = ctypes.windll.user32
    handle = window.winId()
    get_foreground = user32.GetForegroundWindow
    get_foreground.restype = wintypes.HWND
    if get_foreground() == handle:
        return

    set_position = user32.SetWindowPos
    set_position.argtypes = [wintypes.HWND, wintypes.HWND, *([ctypes.c_int] * 4), wintypes.UINT]
    set_position.restype = wintypes.BOOL
    # Windows can block keyboard activation by a background process. Bring the
    # window above regular windows without keeping it permanently on top.
    flags = 0x0213  # SWP_NOOWNERZORDER | SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE
    if not window.flags() & Qt.WindowType.WindowStaysOnTopHint:
        if set_position(handle, -1, 0, 0, 0, 0, flags):  # HWND_TOPMOST
            set_position(handle, -2, 0, 0, 0, 0, flags)  # HWND_NOTOPMOST
    window.alert(3000)


def load_window(config_path, *, console=None, score_enabled=False):
    QQuickWindow.setDefaultAlphaBuffer(True)
    engine = QQmlApplicationEngine()
    controller = DemoController(config_path, engine, console=console)
    equipment = EquipmentController(engine, data_root=config_path.parent / "data")
    scorer = GearScorer(config_path.parent / "data", controller.console, engine, available=score_enabled)
    controller.gearExportReady.connect(equipment.acceptExport)

    def start_after_export(export):
        if not scorer.start(export) and controller.busy:
            detail = "装备已导出，可以用本次导出的文件重试评分。"
            controller.update_gear_scoring({"phase": "failed", "detail": detail})
            controller.report_scoring_failure(detail)

    controller.gearScoreRequested.connect(start_after_export)
    controller.gearScoreCancelRequested.connect(scorer.cancel)
    scorer.changed.connect(lambda: controller.update_gear_scoring(scorer.state))
    scorer.attentionRequested.connect(controller.report_scoring_failure)
    scorer.importer.imported.connect(equipment.prepareGearFolder)
    controller.scoreFilesChanged.connect(scorer.refreshResult)
    controller.equipmentFilesChanged.connect(equipment.refreshSelection)
    initial = {"toolbox": controller, "equipment": equipment, "gearScorer": scorer}
    screen = QGuiApplication.primaryScreen()
    if screen is not None:
        size = toolbox_size(screen.availableGeometry())
        initial.update(width=size.width(), height=size.height())
    engine.setInitialProperties(initial)
    engine.load(QUrl.fromLocalFile(str(APP_DIR / "qml" / "Main.qml")))
    if engine.rootObjects():
        window = engine.rootObjects()[0]
        _WindowFit(window)
        window.installEventFilter(_StopScrollOnPress(window))
        window.taskPresentationRequested.connect(lambda: present_window(window))
        if QGuiApplication.platformName() == "windows":
            if not enable_native_frame(window):
                attach_window_corners(window)
            try:
                TaskOverlay(engine, controller, window)
            except (AttributeError, OSError):
                logging.warning("当前 Windows 环境无法启用运行小窗。", exc_info=True)
        window.show()
        QTimer.singleShot(0, equipment, equipment.prepareGearFolder)
    return engine, controller


def main():
    score_enabled = initialize_score_engine()
    application = QGuiApplication(sys.argv)
    application.setApplicationName("e7灰风工具箱")
    application.setApplicationVersion(__version__)
    application.setWindowIcon(QIcon(str(APP_DIR / "assets" / "merurin.ico")))
    QQuickStyle.setStyle("Basic")
    root = app_root()
    console = ConsoleController(root / "data", application)
    with console.capture_application_logs():
        engine, controller = load_window(root / "config.json", console=console, score_enabled=score_enabled)
        windows = engine.rootObjects()
        if not windows:
            return 1
        window = windows[0]
        QTimer.singleShot(0, window, lambda: present_window(window))
        QTimer.singleShot(0, controller, controller.checkFribbelsEnvironment)

        def refresh_motion(state):
            if state == Qt.ApplicationState.ApplicationActive:
                controller.refreshMotion()

        application.applicationStateChanged.connect(refresh_motion)
        return application.exec()


if __name__ == "__main__":
    sys.exit(main())
