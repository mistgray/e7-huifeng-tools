"""Windows entry point with an offline check for the extracted bundle."""
import sys
from pathlib import Path
from tempfile import TemporaryDirectory


def check_bundle():
    from app.__main__ import initialize_score_engine, load_window
    from app.score_recognition import ScoreRecognizer
    from PySide6.QtCore import QTimer
    from PySide6.QtGui import QGuiApplication
    from PySide6.QtQuickControls2 import QQuickStyle
    from PySide6.QtWebEngineCore import QWebEnginePage

    if not initialize_score_engine():
        return 10
    app = QGuiApplication(sys.argv)
    QQuickStyle.setStyle("Basic")
    ScoreRecognizer()
    with TemporaryDirectory() as temp:
        engine, controller = load_window(Path(temp) / "config.json", score_enabled=True)
        if not engine.rootObjects():
            return 11
        page = QWebEnginePage()
        page.loadFinished.connect(lambda ok: page.runJavaScript(
            "document.title", 0, lambda title: app.exit(0 if title == "offline" else 13)
        ) if ok else app.exit(12))
        QTimer.singleShot(20000, lambda: app.exit(14))
        page.setHtml("<title>offline</title>")
        return app.exec()


if __name__ == "__main__":
    if sys.argv[1:] == ["--check-bundle"]:
        sys.exit(check_bundle())
    from app.__main__ import main
    sys.exit(main())
