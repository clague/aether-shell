// Pure-function checks for services/wallpaperpause.js.
// Run by tools/verify.sh: QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qml tests/wallpaper-pause.qml
import QtQuick
import "../services/wallpaperpause.js" as WallpaperPause

Item {
    id: root

    property bool failed: false

    function check(name, got, want) {
        if (JSON.stringify(got) !== JSON.stringify(want)) {
            console.error("wallpaper-pause: " + name + " got " + JSON.stringify(got) + ", want " + JSON.stringify(want));
            root.failed = true;
        }
    }

    Component.onCompleted: {
        try {
            check("empty workspace stays playing", WallpaperPause.reasonForMonitor([], [], true, false), "");
            check("fullscreen pauses", WallpaperPause.reasonForMonitor([], [], false, true), "Fullscreen window");
            check("active workspace windows pause", WallpaperPause.reasonForMonitor([
                {},
                {}
            ], [], true, false), "2 window(s) on workspace");
            check("special workspace windows pause", WallpaperPause.reasonForMonitor([], [
                {}
            ], true, false), "1 window(s) on workspace");
            check("overlap disabled ignores windows", WallpaperPause.reasonForMonitor([
                {}
            ], [], false, false), "");
        } catch (e) {
            console.error("wallpaper-pause: " + e);
            root.failed = true;
        }
        console.log(root.failed ? "wallpaper-pause: FAILED" : "wallpaper-pause: PASS");
        Qt.exit(root.failed ? 1 : 0);
    }
}
