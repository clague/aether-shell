import QtQuick
import Quickshell
import Aether.Config
import qs.services
import qs.daemons

Scope {
    Component.onCompleted: {
        // Force certain singletons to load on shell init instead of lazily.
        IdleInhibitor;
        GameMode;
        Notifs;
        Players;
        Brightness;

        if (GlobalConfig.aether.variants.dock === AetherVariant.Op)
            DockPins;

        Displays;
        WorkspaceManager;
        DoctorWatchdog;
        Density;
        Glass;
        Motion;
        AppFonts;
        ClipboardSettings;
        VoiceTyping;
    }
}
