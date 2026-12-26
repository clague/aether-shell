.pragma library

// Pure pause decision for services/WallpaperPauser.qml.
// A monitor pauses when its active workspace (or visible special workspace)
// has windows, so another monitor's workspace does not pause this wallpaper.

function reasonForMonitor(activeToplevels, specialToplevels, pauseOnWindowOverlap, hasFullscreen) {
    if (hasFullscreen)
        return "Fullscreen window";
    if (pauseOnWindowOverlap) {
        const count = (activeToplevels?.length ?? 0) + (specialToplevels?.length ?? 0);
        if (count > 0)
            return `${count} window(s) on workspace`;
    }
    return "";
}
