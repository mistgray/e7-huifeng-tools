import QtQuick

DragHandler {
    id: handler
    required property var folderPanel
    required property string key
    required property string label
    property bool folder: false
    target: null
    enabled: folderPanel.organizing && !folderPanel.selectionActive

    onActiveChanged: {
        if (active)
            folderPanel.beginDrag(key, label, folder, centroid.scenePosition)
    }
    onActiveTranslationChanged: if (active) folderPanel.trackDrag(centroid.scenePosition)
    onGrabChanged: (transition, point) => {
        if (transition === PointerDevice.UngrabExclusive && folderPanel.dragKey === key) {
            folderPanel.trackDrag(point.scenePosition)
            folderPanel.finishDrag()
        } else if (transition === PointerDevice.CancelGrabExclusive && folderPanel.dragKey === key) {
            folderPanel.cancelDrag()
        }
    }
}
