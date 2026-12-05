pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes

Item {
    id: overlay
    required property Theme theme
    required property OnboardingFlow guide
    required property Flickable viewport
    required property Item pageItem
    property bool presentationReady: true
    readonly property string targetName: guide.cue?.target || ""
    readonly property string cueKey: guide.cue
        ? guide.page + "/" + guide.cue.chapter + "/" + guide.cue.action : ""
    property string shownKey: ""
    property Item shownPage
    property OnboardingBubble dialogue: firstBubble
    property string stagedKey: ""
    property Item stagedPage
    property Item stagedTarget
    property OnboardingBubble stagedBubble
    property Item targetItem
    property bool maskShown: false
    property real maskOpacity: maskShown && !settingsPanelActive ? 1 : 0
    property bool scrollingBetweenSteps: false
    property bool nudgeOnPresent: false
    property bool imageExpanded: false
    property int attempts: 0
    property rect hole
    property int side: 0
    property point dialogOrigin
    readonly property real dockHeight: dialogueVisible ? bottomDock(targetItem, dialogue) : 0
    readonly property bool settingsPanelActive: dialogueVisible && dialogue.entry?.settingsPanel === true
    readonly property bool settingsPanelReserved: settingsPanelActive && guide.cue?.settingsPanel === true
    readonly property real settingsRightInset: settingsPanelReserved && width >= 920 ? dialogue.width + 2 * margin : 0
    readonly property real settingsTopInset: settingsPanelReserved && width < 920 ? dialogue.height + 2 * margin : 0
    readonly property var shadePanels: [
        Qt.rect(0, 0, width, hole.y),
        Qt.rect(0, hole.y, hole.x, hole.height),
        Qt.rect(hole.x + hole.width, hole.y, width - hole.x - hole.width, hole.height),
        Qt.rect(0, hole.y + hole.height, width, height - hole.y - hole.height)
    ]
    readonly property bool dialogueVisible: presentationReady && shownKey !== "" && shownPage === pageItem
    readonly property bool canContinue: dialogueVisible && shownKey === cueKey
    readonly property int gap: 17
    readonly property int margin: 13

    objectName: "onboardingOverlay"
    visible: !scrollingBetweenSteps && (maskShown || maskOpacity > 0)

    Behavior on maskOpacity {
        enabled: overlay.theme.animations
        NumberAnimation { duration: 145; easing.type: Easing.OutCubic }
    }

    function findTarget(item, name) {
        if (!item || !name)
            return null
        if (item.objectName === name && item.visible)
            return item
        for (const child of item.children) {
            const match = findTarget(child, name)
            if (match)
                return match
        }
        return null
    }

    function synchronize() {
        if (!cueKey || !presentationReady || !pageItem) {
            settle.stop()
            scrollTween.stop()
            scrollingBetweenSteps = false
            stagedKey = ""
            if (!cueKey && maskShown)
                dismissTimer.restart()
            return
        }
        dismissTimer.stop()
        if (shownKey === cueKey && shownPage === pageItem) {
            measure()
            return
        }
        if (stagedKey === cueKey && stagedPage === pageItem)
            return

        scrollTween.stop()
        scrollingBetweenSteps = false
        imageExpanded = false
        stagedKey = cueKey
        stagedPage = pageItem
        // Keep the current step visible while the next bubble gets its layout.
        stagedBubble = dialogue === firstBubble ? secondBubble : firstBubble
        stagedBubble.entry = guide.cue
        attempts = 0
        settle.restart()
    }

    function resolve() {
        if (!presentationReady || stagedKey !== cueKey || stagedPage !== pageItem)
            return
        stagedTarget = findTarget(pageItem, targetName)
        if (width <= 0 || height <= 0 || stagedBubble.height <= 0
                || (targetName && (!stagedTarget || stagedTarget.width <= 0 || stagedTarget.height <= 0))) {
            if (++attempts < 8)
                settle.restart()
            return
        }
        const scrollY = scrollDestination(stagedTarget, stagedBubble)
        if (Math.abs(viewport.contentY - scrollY) > 1) {
            viewport.cancelFlick()
            if (theme.animations && dialogueVisible && guide.page === "settings") {
                scrollTween.to = scrollY
                scrollingBetweenSteps = true
                scrollTween.start()
                return
            }
            viewport.contentY = scrollY
        }
        present()
    }

    function scrollDestination(item, bubble) {
        const current = viewport.contentY
        if (!item)
            return current
        const top = item.mapToItem(viewport.contentItem, 0, 0).y - 5
        const bottom = top + item.height + 10
        const dock = bottomDock(item, bubble)
        const limit = Math.max(0, viewport.contentHeight - (height - dock))
        if (dock > 0)
            return Math.max(0, Math.min(limit, top - margin))
        if (item.objectName === "fribbelsProgramControls")
            return Math.max(0, Math.min(limit, top - height * .26))
        if (top >= current && bottom <= current + height && placement(cutout(item), bubble).side)
            return current

        const forBelow = Math.max(0, Math.min(limit, top - margin))
        const forAbove = Math.max(0, Math.min(limit, bottom - height + margin))
        if (bottom - forBelow + gap + bubble.height + margin <= height)
            return forBelow
        if (top - forAbove - gap - bubble.height >= margin)
            return forAbove

        return Math.max(0, Math.min(limit, top + Math.min(item.height, height) / 2 - height * .45))
    }

    function present() {
        if (!presentationReady || stagedKey !== cueKey || stagedPage !== pageItem)
            return
        const dock = bottomDock(stagedTarget, stagedBubble)
        const nextHole = cutout(stagedTarget, height - dock)
        if (targetName && nextHole.width <= 0) {
            if (++attempts < 8)
                settle.restart()
            else
                scrollingBetweenSteps = false
            return
        }

        const continuing = dialogueVisible && !scrollingBetweenSteps
        const position = placement(nextHole, stagedBubble, dock)
        stagedBubble.showCue(continuing, guide.page === "settings" || position.side === 3)
        targetItem = stagedTarget
        hole = nextHole
        side = position.side
        dialogOrigin = position.origin
        dialogue = stagedBubble
        shownPage = pageItem
        shownKey = stagedKey
        stagedKey = ""
        maskShown = true
        scrollingBetweenSteps = false
        if (nudgeOnPresent && guide.homeNavigationLocked) {
            nudgeOnPresent = false
            dialogue.nudge()
        }
    }

    function nudge() {
        if (canContinue)
            dialogue.nudge()
        else
            nudgeOnPresent = true
    }

    function bottomDock(item, bubble) {
        if (!item || item.objectName !== "fribbelsDependencyRows")
            return 0
        const requiredHeight = Math.min(item.height, 250) + bubble.height + gap + 2 * margin
        return height < 440 && height < requiredHeight ? bubble.height + 2 * margin : 0
    }

    function cutout(item, clipBottom = viewport.y + viewport.height) {
        if (!item || !item.visible)
            return Qt.rect(0, 0, 0, 0)
        const upper = item.mapToItem(overlay, 0, 0)
        const lower = item.mapToItem(overlay, item.width, item.height)
        const x1 = Math.max(3, Math.min(width - 3, Math.round(upper.x - 5)))
        const y1 = Math.max(viewport.y + 3, Math.min(clipBottom - 3, Math.round(upper.y - 5)))
        const x2 = Math.max(x1, Math.min(width - 3, Math.round(lower.x + 5)))
        const y2 = Math.max(y1, Math.min(clipBottom - 3, Math.round(lower.y + 5)))
        return x2 - x1 > 10 && y2 - y1 > 10
            ? Qt.rect(x1, y1, x2 - x1, y2 - y1) : Qt.rect(0, 0, 0, 0)
    }

    function measure() {
        if (!maskShown || scrollingBetweenSteps || shownPage !== pageItem)
            return
        hole = cutout(targetItem)
        if (!dialogue.entry?.target || hole.width > 0) {
            const position = placement(hole, dialogue, dockHeight)
            side = position.side
            dialogOrigin = position.origin
        } else {
            side = 0
        }
    }

    function placement(box, bubble, dock = 0) {
        const cardWidth = bubble.width
        const cardHeight = bubble.height
        const right = box.x + box.width
        const bottom = box.y + box.height
        const farX = width - cardWidth - margin
        const farY = Math.max(margin, height - cardHeight - margin)
        const nearX = Math.max(margin, Math.min(farX, box.x + (box.width - cardWidth) / 2))
        const nearY = Math.max(margin, Math.min(farY, box.y + (box.height - cardHeight) / 2))
        if (bubble.entry?.settingsPanel)
            return {side: 0, origin: Qt.point(farX, margin)}
        if (dock > 0)
            return {side: 0, origin: Qt.point((width - cardWidth) / 2, farY)}
        if (!box.width)
            return {side: 0, origin: Qt.point((width - cardWidth) / 2, Math.max(margin, (height - cardHeight) / 2))}
        if (right + gap <= farX)
            return {side: 1, origin: Qt.point(right + gap, nearY)}
        if (box.x - gap - cardWidth >= margin)
            return {side: 2, origin: Qt.point(box.x - gap - cardWidth, nearY)}
        if (bottom + gap <= farY)
            return {side: 3, origin: Qt.point(nearX, bottom + gap)}
        if (box.y - gap - cardHeight >= margin)
            return {side: 4, origin: Qt.point(nearX, box.y - gap - cardHeight)}

        const leftSide = box.x > width - right
        const highSide = box.y > height - bottom
        return {side: 0, origin: Qt.point(leftSide ? margin : farX, highSide ? margin : farY)}
    }

    onCueKeyChanged: Qt.callLater(synchronize)
    onPresentationReadyChanged: Qt.callLater(synchronize)
    onPageItemChanged: {
        hole = Qt.rect(0, 0, 0, 0)
        Qt.callLater(synchronize)
    }
    onWidthChanged: Qt.callLater(measure)
    onHeightChanged: Qt.callLater(measure)
    onDockHeightChanged: Qt.callLater(measure)
    onSettingsRightInsetChanged: Qt.callLater(measure)
    onSettingsTopInsetChanged: Qt.callLater(measure)

    Timer {
        id: settle
        interval: 16
        onTriggered: overlay.resolve()
    }
    Timer {
        id: dismissTimer
        interval: 38
        onTriggered: {
            if (overlay.cueKey)
                return
            overlay.imageExpanded = false
            overlay.nudgeOnPresent = false
            overlay.shownKey = ""
            overlay.shownPage = null
            overlay.targetItem = null
            overlay.maskShown = false
        }
    }
    NumberAnimation {
        id: scrollTween
        target: overlay.viewport
        property: "contentY"
        duration: 290
        easing.type: Easing.InOutCubic
        onFinished: overlay.present()
    }
    Connections {
        target: overlay.viewport
        function onContentYChanged() { overlay.measure() }
        function onContentHeightChanged() { Qt.callLater(overlay.measure) }
    }
    Connections {
        target: overlay.targetItem
        function onWidthChanged() { Qt.callLater(overlay.measure) }
        function onHeightChanged() { Qt.callLater(overlay.measure) }
        function onXChanged() { Qt.callLater(overlay.measure) }
        function onYChanged() { Qt.callLater(overlay.measure) }
        function onVisibleChanged() { Qt.callLater(overlay.measure) }
    }

    Repeater {
        model: 4
        Rectangle {
            required property int index
            readonly property rect panel: overlay.shadePanels[index]
            x: panel.x; y: panel.y
            width: panel.width; height: panel.height
            color: Qt.alpha("#10101e", (overlay.theme.dark ? .60 : .47) * overlay.maskOpacity)
            MouseArea {
                anchors.fill: parent
                enabled: overlay.maskShown && !overlay.guide.practiceStep
                acceptedButtons: Qt.AllButtons
                onWheel: wheel => { wheel.accepted = true }
            }
        }
    }

    Rectangle {
        objectName: "onboardingSpotlight"
        visible: overlay.hole.width > 0
        opacity: overlay.maskOpacity
        x: overlay.hole.x; y: overlay.hole.y
        width: overlay.hole.width; height: overlay.hole.height
        radius: 6
        color: "transparent"
        border.width: 2
        border.color: overlay.theme.dark ? "#dcd1ff" : "#9176df"
    }

    Shape {
        id: arrow
        objectName: "onboardingPointer"
        visible: overlay.dialogueVisible && overlay.side !== 0
        opacity: overlay.dialogue.opacity
        transform: Translate {
            x: overlay.dialogue.shakeX
            y: overlay.dialogue.offsetY
        }
        readonly property bool horizontal: overlay.side === 1 || overlay.side === 2
        readonly property real pointerX: Math.max(20, Math.min(overlay.dialogue.width - 20,
            overlay.hole.x + overlay.hole.width / 2 - overlay.dialogue.x))
        readonly property real pointerY: Math.max(20, Math.min(overlay.dialogue.height - 20,
            overlay.hole.y + overlay.hole.height / 2 - overlay.dialogue.y))
        x: horizontal ? (overlay.side === 1 ? overlay.dialogue.x : overlay.dialogue.x + overlay.dialogue.width)
                      : overlay.dialogue.x + pointerX
        y: horizontal ? overlay.dialogue.y + pointerY
                      : (overlay.side === 3 ? overlay.dialogue.y : overlay.dialogue.y + overlay.dialogue.height)
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: 1
            strokeColor: Qt.tint(overlay.theme.line, Qt.alpha(overlay.dialogue.tone, .43))
            fillColor: overlay.dialogue.color
            startX: arrow.horizontal ? 0 : -8
            startY: arrow.horizontal ? -8 : 0
            PathLine {
                x: arrow.horizontal ? (overlay.side === 1 ? -13 : 13) : 0
                y: arrow.horizontal ? 0 : (overlay.side === 3 ? -13 : 13)
            }
            PathLine { x: arrow.horizontal ? 0 : 8; y: arrow.horizontal ? 8 : 0 }
            PathLine { x: arrow.horizontal ? 0 : -8; y: arrow.horizontal ? -8 : 0 }
        }
    }

    component GuideBubble: OnboardingBubble {
        id: guideBubble
        objectName: overlay.dialogue === guideBubble ? "onboardingDialog" : "onboardingStagedDialog"
        theme: overlay.theme
        guide: overlay.guide
        viewportHeight: overlay.height
        x: overlay.dialogOrigin.x
        y: overlay.dialogOrigin.y
        width: Math.min(entry?.target === "fribbelsDependencyRows" && overlay.height < 440 ? 565 : implicitWidth,
                        Math.max(0, overlay.width - 2 * overlay.margin))
        height: implicitHeight
        visible: overlay.dialogueVisible && overlay.dialogue === guideBubble
        enabled: overlay.canContinue && !overlay.imageExpanded
        onHeightChanged: Qt.callLater(overlay.measure)
        onIllustrationRequested: {
            overlay.imageExpanded = true
            closeIllustration.forceActiveFocus(Qt.OtherFocusReason)
        }
    }
    GuideBubble { id: firstBubble }
    GuideBubble { id: secondBubble }

    Rectangle {
        objectName: "guideIllustrationViewer"
        anchors.fill: parent
        visible: overlay.dialogueVisible && overlay.imageExpanded
        color: Qt.tint(overlay.theme.canvas, Qt.alpha("#10101e", overlay.theme.dark ? .66 : .28))

        Shortcut {
            sequence: "Escape"
            enabled: overlay.visible && overlay.imageExpanded
            onActivated: overlay.imageExpanded = false
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onClicked: overlay.imageExpanded = false
            onWheel: wheel => { wheel.accepted = true }
        }
        Image {
            anchors.fill: parent
            anchors.margins: 14
            anchors.topMargin: closeIllustration.height + 20
            source: overlay.imageExpanded ? overlay.dialogue.illustration : ""
            fillMode: Image.PreserveAspectFit
            mipmap: true
        }
        ActionButton {
            id: closeIllustration
            objectName: "closeGuideIllustration"
            theme: overlay.theme
            appearance: "primary"
            text: "关闭大图"
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 12
            implicitHeight: 32
            onClicked: overlay.imageExpanded = false
        }
    }
}
