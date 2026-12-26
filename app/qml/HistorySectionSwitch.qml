import QtQuick
import QtQuick.Layouts

RowLayout {
    id: tabs
    required property Theme theme
    required property string section
    property bool scoresAvailable: true
    signal requested(string section, bool keyboardFocus)
    spacing: 2

    ActionButton {
        id: bookmarks
        objectName: "bookmarkHistoryTab"
        theme: tabs.theme
        appearance: "segment"
        text: "刷取记录"
        selected: tabs.section === "bookmarks"
        onClicked: if (!selected) tabs.requested("bookmarks", visualFocus)
    }
    ActionButton {
        id: scores
        objectName: "gearScoreHistoryTab"
        theme: tabs.theme
        appearance: "segment"
        text: "装备评分"
        visible: tabs.scoresAvailable
        selected: tabs.section === "scores"
        onClicked: if (!selected) tabs.requested("scores", visualFocus)
    }

    function focusActive() {
        const button = section === "scores" ? scores : bookmarks
        button.forceActiveFocus(Qt.TabFocusReason)
    }
}
