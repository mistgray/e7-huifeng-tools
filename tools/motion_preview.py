"""Offline motion and shop comparison. No live controller or emulator."""
from pathlib import Path
from tempfile import TemporaryDirectory
import sys

from PySide6.QtCore import QUrl, Slot
from PySide6.QtGui import QGuiApplication, QIcon
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuickControls2 import QQuickStyle

from effects_preview import PreviewToolbox, ROOT, record


class MotionToolbox(PreviewToolbox):
    @Slot(int, int, int, result="QVariantMap")
    def settlement(self, count, books, medals):
        return {**record(count, books, medals, 1), "mode": "simulation", "time": "模拟演示"}


def load(folder):
    model = MotionToolbox(folder)
    engine = QQmlApplicationEngine()
    engine.setInitialProperties({"modelDataSource": model})
    engine.load(QUrl.fromLocalFile(str(ROOT / "tools/motion/Studio.qml")))
    return engine, model


if __name__ == "__main__":
    app = QGuiApplication(sys.argv)
    app.setWindowIcon(QIcon(str(ROOT / "app/assets/merurin.ico")))
    QQuickStyle.setStyle("Basic")
    with TemporaryDirectory(prefix="huifeng-motion-") as folder:
        engine, model = load(Path(folder))
        sys.exit(app.exec() if engine.rootObjects() else 1)
