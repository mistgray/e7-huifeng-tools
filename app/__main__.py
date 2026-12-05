import ctypes
from ctypes import wintypes
import logging
from pathlib import Path
import sys

from PySide6.QtCore import QRectF, QTimer, QUrl, Qt
from PySide6.QtGui import QGuiApplication, QIcon, QPainterPath, QRegion
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuickControls2 import QQuickStyle

from bot.paths import app_root

from . import __version__
from .console import ConsoleController
from .controller import DemoController
from .equipment import EquipmentController
from .mumu_overlay import TaskOverlay


APP_DIR = Path(__file__).resolve().parent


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


def load_window(config_path, *, console=None):
    engine = QQmlApplicationEngine()
    controller = DemoController(config_path, engine, console=console)
    equipment = EquipmentController(engine, data_root=config_path.parent / "data")
    controller.gearExportReady.connect(equipment.acceptExport)
    initial = {"toolbox": controller, "equipment": equipment}
    screen = QGuiApplication.primaryScreen()
    if screen is not None:
        available = screen.availableGeometry()
        initial["width"] = min(1060, max(640, available.width() - 48))
        initial["height"] = min(660, max(460, available.height() - 64))
    engine.setInitialProperties(initial)
    engine.load(QUrl.fromLocalFile(str(APP_DIR / "qml" / "Main.qml")))
    if engine.rootObjects():
        window = engine.rootObjects()[0]
        window.taskPresentationRequested.connect(lambda: present_window(window))
        if QGuiApplication.platformName() == "windows":
            attach_window_corners(window)
            try:
                TaskOverlay(engine, controller, window)
            except (AttributeError, OSError):
                logging.warning("当前 Windows 环境无法启用运行小窗。", exc_info=True)
        window.show()
        QTimer.singleShot(0, equipment, equipment.prepareGearFolder)
    return engine, controller


def main():
    application = QGuiApplication(sys.argv)
    application.setApplicationName("e7灰风工具箱")
    application.setApplicationVersion(__version__)
    application.setWindowIcon(QIcon(str(APP_DIR / "assets" / "merurin.ico")))
    QQuickStyle.setStyle("Basic")
    root = app_root()
    console = ConsoleController(root / "data", application)
    with console.capture_application_logs():
        engine, controller = load_window(root / "config.json", console=console)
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
