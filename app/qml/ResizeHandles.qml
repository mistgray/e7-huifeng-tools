import QtQuick

Item {
    id: handles
    required property Window owner
    readonly property int grip: 5
    visible: owner.visibility === Window.Windowed
    z: 20

    Repeater {
        model: [
            { edges: Qt.LeftEdge, cursor: Qt.SizeHorCursor, x: 0, y: handles.grip,
              w: handles.grip, h: handles.height - handles.grip * 2 },
            { edges: Qt.RightEdge, cursor: Qt.SizeHorCursor, x: handles.width - handles.grip, y: handles.grip,
              w: handles.grip, h: handles.height - handles.grip * 2 },
            { edges: Qt.TopEdge, cursor: Qt.SizeVerCursor, x: handles.grip, y: 0,
              w: handles.width - handles.grip * 2, h: handles.grip },
            { edges: Qt.BottomEdge, cursor: Qt.SizeVerCursor, x: handles.grip, y: handles.height - handles.grip,
              w: handles.width - handles.grip * 2, h: handles.grip },
            { edges: Qt.TopEdge | Qt.LeftEdge, cursor: Qt.SizeFDiagCursor, x: 0, y: 0,
              w: handles.grip, h: handles.grip },
            { edges: Qt.TopEdge | Qt.RightEdge, cursor: Qt.SizeBDiagCursor, x: handles.width - handles.grip, y: 0,
              w: handles.grip, h: handles.grip },
            { edges: Qt.BottomEdge | Qt.LeftEdge, cursor: Qt.SizeBDiagCursor, x: 0, y: handles.height - handles.grip,
              w: handles.grip, h: handles.grip },
            { edges: Qt.BottomEdge | Qt.RightEdge, cursor: Qt.SizeFDiagCursor,
              x: handles.width - handles.grip, y: handles.height - handles.grip,
              w: handles.grip, h: handles.grip }
        ]
        delegate: MouseArea {
            required property var modelData
            property point pressPoint
            property rect pressBounds
            x: modelData.x
            y: modelData.y
            width: modelData.w
            height: modelData.h
            cursorShape: modelData.cursor
            onPressed: mouse => {
                const owner = handles.owner
                pressPoint = mapToGlobal(mouse.x, mouse.y)
                pressBounds = Qt.rect(owner.x, owner.y, owner.width, owner.height)
            }
            onPositionChanged: mouse => {
                if (!pressed)
                    return
                const owner = handles.owner
                const now = mapToGlobal(mouse.x, mouse.y)
                const dx = now.x - pressPoint.x
                const dy = now.y - pressPoint.y
                const edges = modelData.edges
                if (edges & Qt.LeftEdge) {
                    owner.width = Math.max(owner.minimumWidth, pressBounds.width - dx)
                    owner.x = pressBounds.x + pressBounds.width - owner.width
                } else if (edges & Qt.RightEdge) {
                    owner.width = Math.max(owner.minimumWidth, pressBounds.width + dx)
                }
                if (edges & Qt.TopEdge) {
                    owner.height = Math.max(owner.minimumHeight, pressBounds.height - dy)
                    owner.y = pressBounds.y + pressBounds.height - owner.height
                } else if (edges & Qt.BottomEdge) {
                    owner.height = Math.max(owner.minimumHeight, pressBounds.height + dy)
                }
            }
        }
    }
}
