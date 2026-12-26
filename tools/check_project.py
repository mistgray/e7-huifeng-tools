"""Run offline QML smoke checks and focused or full Python tests."""

import argparse
from io import BytesIO
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import monotonic


ROOT = Path(__file__).resolve().parents[1]
QML = ROOT / "app" / "qml"


def check_ui():
    from unittest.mock import patch
    from PIL import Image
    from PySide6.QtCore import QEvent, QMetaObject, QObject, QPointF, QRect, QSize, Qt, QUrl
    from PySide6.QtGui import QGuiApplication
    from PySide6.QtQml import QQmlComponent, QQmlEngine
    from PySide6.QtQuick import QQuickWindow
    from PySide6.QtTest import QTest

    from app.__main__ import _WindowFit, load_window
    from app.controller import DemoController
    from app.gear_score import GearScorer
    from app.score_recognition import RECOGNITION_VERSION

    app = QGuiApplication([])
    probe = QQuickWindow()
    fit = _WindowFit(probe)
    for available, expected in (
        ((1920, 1040), (1060, 660)),
        ((1024, 574), (1000, 550)),
        ((640, 460), (640, 460)),
        ((1280, 720), (1060, 660)),
    ):
        with patch.object(probe.screen(), "availableGeometry", return_value=QRect(0, 0, *available)):
            fit.apply()
            assert probe.minimumSize() == probe.maximumSize() == probe.size() == QSize(*expected)
    probe.deleteLater()
    app.sendPostedEvents(None, QEvent.Type.DeferredDelete)
    engine = QQmlEngine()
    components = sorted(QML.glob("*.qml"))
    for path in components:
        component = QQmlComponent(engine, QUrl.fromLocalFile(str(path)))
        if not component.isReady():
            raise RuntimeError("\n".join(error.toString() for error in component.errors()))

    def visible_control(item, name):
        if item.objectName() == name and item.isVisible():
            return item
        for child in item.childItems():
            if (match := visible_control(child, name)) is not None:
                return match
        return None

    def wait_until(check, label):
        deadline = monotonic() + 5
        while monotonic() < deadline:
            if value := check():
                return value
            QTest.qWait(15)
        raise AssertionError(label)

    with TemporaryDirectory() as location:
        root = Path(location)
        controller = DemoController(root / "config.json")
        scorer = GearScorer(root / "data", controller.console)
        for index in (1, 2):
            with BytesIO() as image:
                Image.new("RGB", (40, 54), (index, 50, 100)).save(image, "PNG")
                scorer.history.archive.save(image.getvalue(), {
                    "scoreDate": "2026-04-01", "displayTime": f"2026-04-01 · 0{index}", "sequence": index,
                    "scores": {"values": {"total": 400}, "recognized": True,
                               "recognitionVersion": RECOGNITION_VERSION},
                })
        with BytesIO() as image:
            Image.new("RGB", (40, 54), "green").save(image, "PNG")
            scorer.history.archive.save(image.getvalue(), {
                "createdAt": "2026-05-20T09:00:00+08:00", "displayTime": "2026-05-20 09:00",
                "gearDataAt": "2026-05-20T09:00:00+08:00", "itemCount": 123,
                "scores": {"values": {}, "candidates": {"total": 1720}, "recognized": True,
                           "recognitionVersion": RECOGNITION_VERSION},
            })
        candidate = root / "untitled.png"
        Image.new("RGB", (40, 54), "blue").save(candidate)
        engine.rootContext().setContextProperty("testToolbox", controller)
        engine.rootContext().setContextProperty("testScorer", scorer)
        engine.rootContext().setContextProperty("testImage", QUrl.fromLocalFile(str(candidate)))
        component = QQmlComponent(engine)
        component.setData(b"""import QtQuick
import QtQuick.Controls
ApplicationWindow {
    id: frame
    width: 1060; height: 660; visible: true
    property bool scoring: true
    property bool configuring: false
    OnboardingFlow { id: flow; toolbox: testToolbox; page: "settings" }
    SetupCoach { id: setupCoach; guide: flow; theme: colors; visible: flow.configuring; width: 330 }
    Loader {
        active: frame.configuring
        sourceComponent: SettingsPage {
            width: 830; theme: colors; toolbox: testToolbox
            coach: setupCoach; guide: flow
        }
    }
    Theme { id: colors; dark: false; animations: false }
    GearScoreHistoryPage {
        anchors.fill: parent; visible: frame.scoring && !frame.configuring; viewportHeight: frame.height
        theme: colors; toolbox: testToolbox; history: testScorer.history
        onBookmarksRequested: frame.scoring = false
        onImportRequested: { imports.start(); imports.selectSource(testImage, false) }
    }
    HistoryPage {
        anchors.fill: parent; visible: !frame.scoring; viewportHeight: frame.height
        theme: colors; toolbox: testToolbox
        onScoresRequested: frame.scoring = true
    }
    ScoreImportDialog { id: imports; theme: colors; toolbox: testToolbox; scorer: testScorer }
}
""", QUrl.fromLocalFile(str(QML / "SmokeFixture.qml")))
        window = component.create()
        if not isinstance(window, QQuickWindow):
            raise RuntimeError("\n".join(error.toString() for error in component.errors()))

        def click(name):
            def find():
                item = visible_control(window.contentItem(), name) or window.findChild(QObject, name)
                return item if item is not None and item.property("visible") and item.property("enabled") else None

            button = wait_until(find, f"Missing visible QML control: {name}")
            if not QMetaObject.invokeMethod(button, "click"):
                raise AssertionError(f"Could not click {name}")
            QTest.qWait(25)

        try:
            window.setProperty("configuring", True)
            controller._fribbels_environment = {"items": [
                {"name": "Java", "state": "warning", "status": "missing",
                 "detail": "missing", "needsDownload": True},
            ]}
            controller._fribbels_verified = True
            controller.fribbelsEnvironmentChanged.emit()
            with patch.object(controller.fribbelsInstallers, "download_many") as install:
                click("downloadMissingFribbelsButton")
                click("cancelInstallPlan")
                install.assert_not_called()
                click("downloadMissingFribbelsButton")
                click("acceptInstallPlan")
                install.assert_called_once_with(["Java"])
            window.setProperty("configuring", False)
            page = window.findChild(QObject, "gearScoreHistoryPage")
            click("reviewGearScores")
            option = window.findChild(QObject, "saveGearScoreCandidates")
            assert option.property("visible") and not option.property("checked")
            page.setProperty("editGearTime", "2026-05-10 13:00")
            click("saveGearScoreFields")
            saved = scorer.history.state["records"][0]
            assert saved["gearTime"] == "2026-05-10 13:00"
            assert saved["scores"]["candidates"] == {"total": 1720}
            assert len(scorer.history.state["points"]) == 2
            click("reviewGearScores")
            option.setProperty("checked", True)
            click("saveGearScoreFields")
            assert len(scorer.history.state["points"]) == 3
            click("reviewGearScores")
            click("restoreGearScores")
            assert len(scorer.history.state["points"]) == 3
            click("saveGearScoreFields")
            restored = scorer.history.state["records"][0]
            assert restored["gearTime"] == saved["gearTime"]
            assert restored["scores"]["candidates"] == {"total": 1720}
            assert not restored["scores"]["edited"] and len(scorer.history.state["points"]) == 2
            page.select("")
            QTest.qWait(50)
            marker = visible_control(window.contentItem(), "scoreTrendMarker0")
            assert marker is not None
            QTest.mouseClick(window, Qt.LeftButton, Qt.NoModifier, marker.mapToScene(QPointF(10, 10)).toPoint())
            click("scorePointOption0")
            assert page.property("selectedKey") == scorer.history.state["points"][0]["id"]
            page.select("")
            click("bookmarkHistoryTab")
            assert not window.property("scoring")
            click("gearScoreHistoryTab")
            assert window.property("scoring")
            click("gearScoreRecordMore0")
            click("selectManyGearScoreRecords")
            click("deleteSelectedHistoryRecords")
            assert controller._cleanup_plan.summary()["scoreCount"] == 1
            dialog = window.findChild(QObject, "cleanupConfirmationDialog")
            assert dialog is not None and dialog.property("visible")
            QMetaObject.invokeMethod(dialog, "close")
            click("openScoreImport")
            wait_until(lambda: scorer.importer.state["phase"] == "preview", "Import preview did not finish")
            click("toggleAllScoreImports")
            assert not visible_control(window.contentItem(), "confirmLocalScoreImport").isEnabled()
            click("toggleAllScoreImports")
            click("confirmLocalScoreImport")
            assert scorer.importer.state["phase"] == "preview"
            assert visible_control(window.contentItem(), "scoreImportError").property("text")
        finally:
            window.close()
            engine.deleteLater()
            app.sendPostedEvents(None, QEvent.Type.DeferredDelete)
    # Exercise the actual application shell with an isolated, unconfigured profile.
    with TemporaryDirectory() as location:
        engine, controller = load_window(Path(location) / "config.json", score_enabled=True)
        window = engine.rootObjects()[0]
        try:
            for chapter in ("home", "shop", "history"):
                controller.setOnboardingStep(chapter, "done")
            controller.setHistoryIncludeSimulations(True)
            wait_until(lambda: window.property("opening") == 1, "Startup did not finish")
            assert visible_control(window.contentItem(), "latestRunCard")
            theme_button = visible_control(window.contentItem(), "themeToggleButton")
            QTest.mouseMove(window, theme_button.mapToScene(theme_button.boundingRect().center()).toPoint())
            label = wait_until(lambda: visible_control(window.contentItem(), "appHintText"), "Theme hint missing")
            old_color = label.property("color")
            click("themeToggleButton")
            wait_until(lambda: label.property("color") != old_color, "Hint did not follow toolbox theme")
            click("themeToggleButton")
            QTest.mouseMove(window, QPointF(120, 120).toPoint())
            # Check actual geometry, including scale, on consecutive and reversed trips.
            loader = window.findChild(QObject, "pageLoader")
            order = ["home", "shop", "gear", "history", "console", "settings"]
            for chapter in ("gear", "shop"):
                controller.setOnboardingStep(chapter, "done")
            for destination in ("shop", "gear", "history", "console", "settings", "home",
                                "gear", "home", "shop", "history", "shop", "history", "home"):
                origin = window.property("page")
                sign = 1 if order.index(destination) > order.index(origin) else -1
                window.showPage(destination, False, origin == "home")
                for x in (0, loader.width() / 2, loader.width()):
                    dx = loader.mapToItem(loader.parentItem(), QPointF(x, 0)).x() - loader.x() - x
                    assert sign * dx > 0, (origin, destination, x, dx)
                QTest.qWait(45)
            QTest.qWait(350)
            for chapter, lessons in (("shop", ["practiceDirectory", "practiceInstance"]),
                                     ("gear", ["practiceIntro", "practiceProgram",
                                               "practiceEnvironment", "practiceInstall"])):
                controller.setOnboardingStep(chapter, "why")
                window.showPage(chapter, False, False)
                with patch("app.controller.DeviceQuery") as query, patch("app.controller.FribbelsEnvironmentCheck") as check:
                    click("guidePrimary")
                    QTest.qWait(80)
                    assert window.property("page") == "settings"
                    assert not visible_control(window.contentItem(), "onboardingOverlay")
                    coach = wait_until(lambda: visible_control(window.contentItem(), "setupCoach"), "No setup coach")
                    loader = window.findChild(QObject, "pageLoader")
                    assert coach.property("awaitingStart")
                    query.assert_not_called()
                    check.assert_not_called()
                    click("guideStartConfiguration")
                    query.return_value.start.assert_called_once()
                    assert check.call_count == int(chapter == "gear")
                    assert coach.property("automaticAction") == "wait"
                    query.return_value.result = {"error": "not found", "locationMissing": True}
                    controller._devices_ready()
                    wait_until(lambda: coach.property("automaticAction") == "directory", "Missing MuMu guidance")
                    with patch("app.controller.installation_files"):
                        controller.discoverDevices()
                        query.return_value.result = {"directory": location, "choices": [
                            {"index": 1, "label": "A"}, {"index": 2, "label": "B"}]}
                        controller._devices_ready()
                        assert controller.deviceInfo["selected"] == -1
                        assert coach.property("automaticAction") == "instance"
                        controller.discoverDevices()
                        query.return_value.result = {"directory": location, "choices": [{"index": 0, "label": "Test"}]}
                        controller._devices_ready()
                        assert controller.deviceInfo["selected"] == 0
                        if chapter == "gear":
                            scan = check.return_value
                            scan.cached_installers = None
                            scan.stop_event.is_set.return_value = False
                            scan.result = {"items": [{"name": "Fribbels", "state": "warning",
                                                    "needsDownload": True, "detail": "missing", "status": "missing"}]}
                            controller._fribbels_environment_ready()
                            assert coach.property("automaticAction") == "program"
                            if loader.property("entry") < 1:
                                assert not coach.property("scrolling")
                            with patch.object(controller.fribbelsInstallers, "download_many") as download:
                                click("guideInstallFribbels")
                                click("cancelInstallPlan")
                                download.assert_not_called()
                            exe = Path(location) / "FribbelsE7Optimizer.exe"
                            exe.touch()
                            controller.chooseFribbels(QUrl.fromLocalFile(str(exe)))
                            scan.result = {"checkedExecutable": str(exe), "items": [
                                {"name": name, "state": "ready", "status": "ready", "detail": "ok"}
                                for name in ("Fribbels", "Java", "Python", "Npcap")]}
                            scan.result["items"][-1].update(state="warning", needsDownload=True)
                            controller._fribbels_environment_ready()
                            assert coach.property("automaticAction") == "install"
                            controller.checkFribbelsEnvironment()
                            scan.result["items"][-1].update(state="ready", needsDownload=False)
                            controller._fribbels_environment_ready()
                        assert coach.property("automaticAction") == "continue"
                        controller.discoverDevices()
                        query.return_value.result = {"error": "not found", "locationMissing": True}
                        controller._devices_ready()
                    click("guideReplaySetup")
                assert coach and coach.property("lesson") == "practice"
                assert visible_control(window.contentItem(), "deviceExample")
                for lesson in lessons + ["practiceConfirm"]:
                    click("guidePrimary")
                    assert coach.property("lesson") == lesson
                click("guidePrimary")
                assert coach.property("errorTarget") == "directory"
                click("guideSetupBack")
                window.showPage("home", False, False)
                window.showPage(chapter, False, False)
                window.showPage("settings", False, False)
                QTest.qWait(80)
                assert coach.property("lesson") == lessons[-1]
                click("guidePrimary")
                click("guideReplaySetup")
                assert coach.property("lesson") == "practice"
                assert visible_control(window.contentItem(), "deviceExample")
                click("guideSetupSecondary")
                click("guideSetupSecondary")
                assert controller.onboardingProgress[chapter] == "game"
                skip = wait_until(lambda: visible_control(window.contentItem(), "guideSkipGame"), "Game setup missing")
                if chapter == "gear":
                    assert skip.isEnabled() and skip.property("appearance") == "primary"
                    assert visible_control(window.contentItem(), "onboardingDialog").property("gameSeen")
                    click("guideSkipGame")
                    assert controller.onboardingProgress[chapter] == "auto"
                    click("guidePrevious")
                    assert controller.onboardingProgress[chapter] == "gameCafe"
                    click("guidePrimary")
                    assert controller.onboardingProgress[chapter] == "auto"
                else:
                    assert not skip.isEnabled()
                    QTest.qWait(500)
                    click("guidePrimary")
                    for step in ("gameMenu", "gameDisplay", "gameLobbyMode", "gameLobbySettings", "gameCafe"):
                        assert controller.onboardingProgress[chapter] == step
                        click("guidePrimary")
                    assert controller.onboardingProgress[chapter] == "controls"
                    assert controller.onboardingProgress["gameTutorial"] == "done"
                controller.setOnboardingStep(chapter, "done")
                window.showPage("home", False, False)
            window.showPage("settings", False, False)
            click("restartOnboarding")
            menu = window.findChild(QObject, "guideMenu")
            assert menu.property("expanded")
            click("restartOnboarding")
            assert not menu.property("expanded")
            QTest.qWait(160)
            click("restartOnboarding")
            QTest.keyClick(window, Qt.Key_Escape)
            wait_until(lambda: not menu.property("expanded"), "Escape did not close the guide menu")
            QTest.qWait(160)
            click("restartOnboarding")
            QTest.mouseClick(window, Qt.LeftButton, Qt.NoModifier, QPointF(340, 150).toPoint())
            wait_until(lambda: not menu.property("expanded"), "Outside click did not close the guide menu")
            QTest.qWait(160)
            click("restartOnboarding")
            click("replayScoreHistory")
            assert window.property("historySection") == "scores"
            assert visible_control(window.contentItem(), "scoreHistoryExample")
            for step in ("overview", "import", "done"):
                click("guidePrimary")
                assert controller.onboardingProgress.get("scoreHistory") == step, (step, controller.onboardingProgress)
            controller.replayChapter("history")
            window.showHistorySection("bookmarks", False)
            for step in ("summary", "done"):
                click("guidePrimary")
                assert controller.onboardingProgress.get("history") == step
            window.showPage("gear", False, False)
            controller._pending_gear_export = object()
            controller._phase, controller._run_mode = "finished", "equipment"
            controller._gear_state.update(outcome="pending", detail="等候扫描结果", status="装备导出待继续")
            controller.runChanged.emit()
            click("dismissGearExportButton")
            assert controller.gearScan["canResume"]
            click("confirmLeaveGearExport")
            assert not controller.gearScan["canResume"] and controller.phase == "idle"
            assert not visible_control(window.contentItem(), "resumeGearExportButton")
            controller._phase = "finished"
            controller._gear_state.update(outcome="failed", detail="扫描失败", status="未能获取装备")
            controller.runChanged.emit()
            assert visible_control(window.contentItem(), "gearScanDetail")
            click("dismissGearFailureButton")
            assert controller.phase == "idle" and not controller.gearScan["detail"]
            assert not visible_control(window.contentItem(), "gearScanDetail")
            if window.property("gearScorer").available:
                gear = Path(location) / "sample.txt"
                gear.write_text('{"items":[{"gear":"Weapon","main":{},"substats":[]}]}', encoding="utf-8")
                window.property("equipment").chooseFile(QUrl.fromLocalFile(str(gear)))
                QTest.qWait(100)
                click("toggleGearFileOptions")
                viewport = visible_control(window.contentItem(), "contentScroller")
                copy = visible_control(window.contentItem(), "copyGearPathButton")
                QTest.qWait(450)
                wait_until(lambda: copy.mapToItem(viewport, QPointF(0, copy.height())).y() <= viewport.height(),
                           "Expanded Gear actions were not scrolled into view")
                click("toggleGearFileOptions")
            controller.cleanupSucceeded.emit("已删除所选记录")
            wait_until(lambda: visible_control(window.contentItem(), "cleanupNotice"), "No deletion feedback")
            window.showPage("settings", False, False)
            window.findChild(QObject, "fixedSettingsHeading").resetRequested.emit()
            click("confirmSetupReset")
            assert window.property("page") == "home" and controller.onboardingProgress == {}
            for chapter in ("home", "shop", "history"):
                controller.setOnboardingStep(chapter, "done")
            click("homeShopButton")
            QTest.qWait(400)
            option = visible_control(window.contentItem(), "refreshOption50")
            pos = option.mapToScene(option.boundingRect().center()).toPoint()
            end = pos + QPointF(3, 1).toPoint()
            for button, expected in [(Qt.RightButton, 100), (Qt.LeftButton, 50)]:
                QTest.mousePress(window, button, Qt.NoModifier, pos)
                QTest.mouseMove(window, end, 40)
                assert option.property("down") == (button == Qt.LeftButton)
                QTest.mouseRelease(window, button, Qt.NoModifier, end)
                assert window.property("plannedRefreshes") == expected
            assert window.property("plannedRefreshes") == 50
            assert not visible_control(window.contentItem(), "openBookmarkConfirmation").isEnabled()
            click("startRunButton")
            click("skipSimulationButton")
            wait_until(lambda: controller.phase == "finished", "Simulation did not settle")
            assert len(controller.history) == 1 and controller.latestResult["refreshes"] == 30
            window.showRecord(controller.latestResult, -1)
            wait_until(lambda: visible_control(window.contentItem(), "settlementRatingPanel"),
                       "Missing settlement dial")
            assert visible_control(window.contentItem(), "settlementRefreshes")
        finally:
            window.close()
            engine.deleteLater()
            app.sendPostedEvents(None, QEvent.Type.DeferredDelete)
    print(f"QML: {len(components)} components, dashboard, simulation, settlement, installation consent, history tabs, deletion preview and import validation passed.", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--quick", action="store_true", help="Run the QML check and device/storage tests.")
    args = parser.parse_args()
    sys.path.insert(0, str(ROOT))
    os.environ["QT_QPA_PLATFORM"] = "offscreen"
    os.environ.setdefault("QT_QUICK_BACKEND", "software")
    check_ui()
    patterns = ("test_device.py", "test_storage.py") if args.quick else ("test*.py",)
    for pattern in patterns:
        result = subprocess.run([sys.executable, "-B", "-m", "unittest", "discover", "-s", "tests", "-p", pattern], cwd=ROOT)
        if result.returncode:
            return result.returncode
    return 0


if __name__ == "__main__":
    sys.exit(main())
