import QtQuick

Timer {
    property int secondsRemaining: 0
    property double endsAt: 0
    signal elapsed()

    interval: 100
    repeat: true

    function prepare(seconds) {
        stop()
        secondsRemaining = seconds
    }

    function begin() {
        if (secondsRemaining > 0) {
            endsAt = Date.now() + secondsRemaining * 1000
            start()
        }
    }

    onTriggered: {
        secondsRemaining = Math.max(0, Math.ceil((endsAt - Date.now()) / 1000))
        if (secondsRemaining === 0) {
            stop()
            elapsed()
        }
    }
}
