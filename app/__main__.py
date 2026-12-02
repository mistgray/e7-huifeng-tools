import ctypes
from ctypes import wintypes
from pathlib import Path
import sys

from PySide6.QtCore import QRectF, QUrl, Qt
from PySide6.QtGui import QGuiApplication, QIcon, QPainterPath, QRegion
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuickControls2 import QQuickStyle

from . import __version__
from .controller import DemoController
from .equipment import EquipmentController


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
    if QGuiApplication.platformName() != "windows" or window.isActive():
        return

    user32 = ctypes.windll.user32
    set_position = user32.SetWindowPos
    set_position.argtypes = [wintypes.HWND, wintypes.HWND, *([ctypes.c_int] * 4), wintypes.UINT]
    set_position.restype = wintypes.BOOL
    handle = window.winId()
    # Windows can block keyboard activation by a background process. Bring the
    # window above regular windows without keeping it permanently on top.
    flags = 0x0213  # SWP_NOOWNERZORDER | SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE
    if not window.flags() & Qt.WindowType.WindowStaysOnTopHint:
        if set_position(handle, -1, 0, 0, 0, 0, flags):  # HWND_TOPMOST
            set_position(handle, -2, 0, 0, 0, 0, flags)  # HWND_NOTOPMOST
    window.alert(3000)


def load_window(config_path):
    engine = QQmlApplicationEngine()
    controller = DemoController(config_path, engine)
    equipment = EquipmentController(engine)
    controller.gearExportReady.connect(equipment.chooseFile)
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
        window.completionPresentationRequested.connect(lambda: present_window(window))
        if QGuiApplication.platformName() == "windows":
            attach_window_corners(window)
        window.show()
    return engine, controller


def main():
    application = QGuiApplication(sys.argv)
    application.setApplicationName("e7灰风工具箱")
    application.setApplicationVersion(__version__)
    application.setWindowIcon(QIcon(str(APP_DIR / "assets" / "merurin.ico")))
    QQuickStyle.setStyle("Basic")
    engine, controller = load_window(APP_DIR.parent / "config.json")
    if not engine.rootObjects():
        return 1

    def refresh_motion(state):
        if state == Qt.ApplicationState.ApplicationActive:
            controller.refreshMotion()

    application.applicationStateChanged.connect(refresh_motion)
    return application.exec()


if __name__ == "__main__":
    sys.exit(main())
