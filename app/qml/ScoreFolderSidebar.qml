import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: shelf
    required property Theme theme
    required property var state
    property bool selectionActive: false
    property bool organizing: false
    property string dragKey: ""
    property string dragLabel: ""
    property bool draggingFolder: false
    property string dropKey: ""
    property bool dropAfter: false
    property point dragScene
    property var folders: []
    readonly property string activeFolder: state.activeFolder || ""
    visible: folders.length > 0
    spacing: 4
    signal folderRequested(string key)
    signal newRequested()
    signal prefixRequested()
    signal renameRequested(var folder)
    signal recordDropped(string key, string target)
    signal folderDropped(string key, string target, bool after)

    Component.onCompleted: refreshFolders()
    onStateChanged: refreshFolders()

    onVisibleChanged: {
        if (!visible) {
            organizing = false
            cancelDrag()
        }
    }
    onSelectionActiveChanged: if (selectionActive) cancelDrag()

    function refreshFolders() {
        const updated = state.folders || []
        if (JSON.stringify(folders) !== JSON.stringify(updated))
            folders = updated
    }

    function contains(item, scene) {
        const p = item.mapFromItem(null, scene.x, scene.y)
        return p.x >= 0 && p.x < item.width && p.y >= 0 && p.y < item.height
    }
    function beginDrag(key, label, folder, scene) {
        dragKey = key
        dragLabel = label
        draggingFolder = folder
        trackDrag(scene)
    }
    function trackDrag(scene) {
        if (!dragKey)
            return
        dragScene = scene
        dropKey = ""
        if (!draggingFolder && contains(unfiled, scene)) {
            dropKey = "unfiled"
        } else if (contains(foldersView, scene)) {
            const local = foldersView.contentItem.mapFromItem(null, scene.x, scene.y)
            const index = foldersView.indexAt(local.x, local.y)
            const item = foldersView.itemAtIndex(index)
            if (item && item.folder.id !== dragKey) {
                dropKey = item.folder.id
                dropAfter = local.y > item.y + item.height / 2
            }
        }
    }
    function cancelDrag() {
        dragKey = ""
        dropKey = ""
    }
    function finishDrag() {
        const key = dragKey
        const target = dropKey
        const after = dropAfter
        const movingFolder = draggingFolder
        cancelDrag()
        if (!target)
            return
        if (movingFolder)
            folderDropped(key, target, after)
        else
            recordDropped(key, target === "unfiled" ? "" : target)
    }

    RowLayout {
        Layout.fillWidth: true
        ActionButton {
            objectName: "showAllScoreFolders"
            theme: shelf.theme
            appearance: "segment"
            text: "全部"
            selected: !shelf.activeFolder
            Layout.fillWidth: true
            implicitHeight: 31
            onClicked: shelf.folderRequested("")
        }
        ActionButton {
            id: unfiled
            objectName: "showUnfiledScores"
            theme: shelf.theme
            appearance: "segment"
            text: "未归类"
            selected: shelf.activeFolder === "unfiled" || shelf.dropKey === "unfiled"
            Layout.fillWidth: true
            implicitHeight: 31
            onClicked: shelf.folderRequested("unfiled")
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 3
        UiText {
            theme: shelf.theme
            text: "文件夹"
            color: theme.muted
            font.pixelSize: 12
            Layout.fillWidth: true
        }
        ActionButton {
            objectName: "manageScoreFolders"
            theme: shelf.theme
            appearance: "link"
            text: shelf.organizing ? "完成整理" : "管理"
            enabled: !shelf.selectionActive
            implicitHeight: 25
            onClicked: {
                shelf.organizing = !shelf.organizing
                shelf.cancelDrag()
            }
        }
    }
    RowLayout {
        visible: shelf.organizing && !shelf.selectionActive
        Layout.fillWidth: true
        ActionButton {
            objectName: "addScoreFolder"
            theme: shelf.theme
            appearance: "link"
            text: "新建"
            implicitHeight: 25
            onClicked: shelf.newRequested()
        }
        ActionButton {
            objectName: "organizeScoreFoldersByPrefix"
            theme: shelf.theme
            appearance: "link"
            text: "按前缀整理"
            implicitHeight: 25
            onClicked: shelf.prefixRequested()
        }
        Item { Layout.fillWidth: true }
    }
    ListView {
        id: foldersView
        objectName: "scoreFolders"
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(98, count * 33)
        clip: true
        model: shelf.folders
        boundsBehavior: Flickable.StopAtBounds
        acceptedButtons: shelf.organizing ? Qt.NoButton : Qt.LeftButton
        onContentYChanged: if (shelf.dragKey) shelf.trackDrag(shelf.dragScene)
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        delegate: Item {
            id: folderRow
            required property var modelData
            readonly property var folder: modelData
            readonly property bool dropHere: shelf.dropKey === folder.id
            readonly property bool active: shelf.activeFolder === folder.id
            objectName: "scoreFolder_" + folder.id
            width: foldersView.width - (foldersView.contentHeight > foldersView.height ? 7 : 0)
            height: 33

            Rectangle {
                anchors.fill: parent
                anchors.bottomMargin: 2
                radius: 7
                color: folderRow.active || (folderRow.dropHere && !shelf.draggingFolder) ? shelf.theme.wash : "transparent"
                border.color: openButton.visualFocus ? shelf.theme.accent : "transparent"
            }
            AbstractButton {
                id: openButton
                objectName: "openScoreFolder_" + folderRow.folder.id
                anchors.fill: parent
                anchors.rightMargin: renameButton.visible ? renameButton.width : 0
                focusPolicy: Qt.StrongFocus
                Accessible.name: folderRow.folder.name + "，" + folderRow.folder.count + " 条评分记录"
                onClicked: shelf.folderRequested(folderRow.folder.id)
                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 6
                    anchors.rightMargin: 5
                    spacing: 5
                    Icon { name: "folder"; color: shelf.theme.accent; Layout.preferredWidth: 14; Layout.preferredHeight: 14 }
                    UiText {
                        theme: shelf.theme
                        text: folderRow.folder.name
                        font.pixelSize: 12
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    UiText {
                        theme: shelf.theme
                        text: folderRow.folder.count
                        color: theme.muted
                        font.pixelSize: 11
                    }
                }
                ScoreFolderDrag {
                    folderPanel: shelf
                    key: folderRow.folder.id
                    label: folderRow.folder.name
                    folder: true
                }
            }
            ActionButton {
                id: renameButton
                objectName: "renameScoreFolder_" + folderRow.folder.id
                visible: shelf.organizing && !shelf.selectionActive
                theme: shelf.theme
                appearance: "link"
                glyph: "more"
                padding: 0
                width: 26
                height: 31
                anchors.right: parent.right
                Accessible.name: "编辑文件夹 " + folderRow.folder.name
                onClicked: shelf.renameRequested(folderRow.folder)
            }
            Rectangle {
                visible: folderRow.dropHere && shelf.draggingFolder
                width: parent.width
                height: 2
                y: shelf.dropAfter ? parent.height - height : 0
                radius: 1
                color: shelf.theme.accent
            }
        }
    }
}
