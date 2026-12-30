pragma ComponentBehavior: Bound

//@ pragma Env QS_CRASHREPORT_URL=https://github.com/clague/aether-shell/issues/new?template=crash.yml
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QS_DROP_EXPENSIVE_FONTS=1
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded
//@ pragma DefaultEnv QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQml
import Quickshell
import Quickshell.Services.SystemTray
import Aether.Config
import qs.services
import qs.utils
import qs.modules
import qs.modules.areapicker
import qs.modules.background
import qs.modules.clipboard
import qs.modules.displays // qmllint disable unused-imports
import qs.modules.drawers
import qs.modules.lock
import qs.modules.polkit
import qs.modules.quicknote
import qs.modules.screenshoteditor
import qs.modules.shimeji // qmllint disable unused-imports
import qs.modules.windowinfo // qmllint disable unused-imports
import qs.daemons

ShellRoot {
    id: root

    // Force service initialization
    property var _arpcInit: GlobalConfig.services.arpcEnabled ? Qt.createQmlObject(`
        import QtQuick
        import qs.services.cold

        QtObject {
            readonly property var service: DiscordRPC
        }`, root, "DiscordRPCInit.qml") : null

    property var _vpnInit: GlobalConfig.utilities.vpn.enabled ? Qt.createQmlObject(`
        import QtQuick
        import qs.services.cold

        QtObject {
            readonly property var service: VPN
        }`, root, "VPNInit.qml") : null

    property var _gameModeInit: GameMode

    property var _pipInit: PipManager

    property var _systemTrayInit: SystemTray

    settings.watchFiles: true

    Component.onCompleted: {
        // Force certain singletons to load on shell init instead of lazily
        Notifs;
        Players;
        Brightness;

        // MiDnight's calendar needs its events fetched once at startup.
        PastafarianCalendar.reload();
    }

    Binding {
        target: ShellState
        property: "shellRoot"
        value: root
    }

    GSFLoader {}
    ServiceLoader {}

    // Modules
    Background {}

    Loader {
        active: GlobalConfig.background.desktopLyrics.enabled && GlobalConfig.background.desktopLyrics.overlay

        source: active ? "modules/background/DesktopLyricsOverlay.qml" : ""
    }
    Loader {
        active: GlobalConfig.aether.features.badApple && BadApplePlayer.shouldPlay

        source: active ? "modules/background/BadAppleOverlay.qml" : ""
    }

    Drawers {}

    // OP's overview, the second implementation of aether.variants.overview. Unlike MiDnight's
    // -- which is a panel inside modules/drawers and woven into the alias, region and
    // deform-matrix graph there (T1) -- this one is a self-contained Scope with its own
    // per-screen visibility, so hosting it is a Loader and nothing else.
    //
    // Both are gated on aether.features.overview, which is the on/off switch; the variant only
    // decides which of the two that switch opens.
    Loader {
        active: GlobalConfig.aether.features.overview && GlobalConfig.aether.variants.overview === AetherVariant.Op

        source: active ? "modules/overview/Overview.qml" : ""
    }
    AreaPicker {}
    ScreenshotEditor {}
    // OP's scratchpad overlay. Its window is lazy per screen; ScreenState.quicknote decides
    // whether it opens.
    Loader {
        active: true

        sourceComponent: QuickNote {}
    }

    ClipboardManager {}

    Loader {
        active: Displays.pending

        source: active ? "modules/displays/DisplayConfirm.qml" : ""
    }
    Loader {
        active: Displays.chooser !== null

        source: active ? "modules/displays/DisplayChooser.qml" : ""
    }
    Loader {
        active: Displays.profileToApply !== null

        source: active ? "modules/displays/DisplayProfileAsk.qml" : ""
    }
    Loader {
        active: GlobalConfig.lock.enabled
        sourceComponent: Lock {}
    }

    PolkitModule {}

    Variants {
        model: Quickshell.screens

        Item {
            id: shimejiHost

            required property ShellScreen modelData

            readonly property bool shouldLoad: (GlobalConfig.shimeji?.enabled ?? false) && (GlobalConfig.shimeji?.directory.length ?? 0) > 0 && !Strings.testRegexList(GlobalConfig.shimeji?.excludedScreens ?? [], modelData.name)
            property var window: null
            property var component: null

            function loadWindow(): void {
                if (!component)
                    component = Qt.createComponent("modules/shimeji/Shimeji.qml");
                if (component.status !== Component.Ready) {
                    console.warn("Failed to load shimeji:", component.errorString());
                    return;
                }
                window = component.createObject(shimejiHost, {
                    modelData: shimejiHost.modelData,
                    shimejiCount: GlobalConfig.shimeji?.count ?? 1
                });
                window.shimejiCount = Qt.binding(() => GlobalConfig.shimeji?.count ?? 1);
            }

            function sync(): void {
                if (shouldLoad && !window)
                    loadWindow();
                else if (!shouldLoad && window) {
                    window.destroy();
                    window = null;
                }
            }

            Component.onCompleted: sync()

            onShouldLoadChanged: sync()
        }
    }

    // Daemons
    Shortcuts {}
    BatteryMonitor {}
    IdleMonitors {}

    BluetoothReconnect {}
}
