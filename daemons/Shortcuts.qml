import QtQuick
import Quickshell
import Quickshell.Io
import Aether
import Aether.Config // qmllint disable unused-imports
import qs.components.misc
import qs.services

Scope {
    id: root

    property bool launcherInterrupted
    readonly property bool hasFullscreen: Hypr.hasFullscreenWindow(Hypr.focusedMonitor)

    function toggleLauncher(mode: string): void {
        if (mode === "")
            return;
        const visibilities = Visibilities.getForActive();
        if (!visibilities)
            return;
        if (visibilities.launcher) {
            visibilities.launcher = false;
            Visibilities.launcherInitialSearch = "";
            return;
        }
        if (root.hasFullscreen)
            return;
        Visibilities.launcherInitialSearch = `${GlobalConfig.launcher.actionPrefix}${mode} `;
        visibilities.launcher = true;
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "nexus"
        description: "Open nexus"
        onPressed: NexusTarget.createWindow()
    }

    // The mouse's back/forward buttons only reach Qt for some device codes; the compositor
    // routes the rest here (see hypr/hyprland/keybinds.lua).
    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "nexusBack"
        description: "Settings: go back"
        onPressed: NexusTarget.state?.goBack()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "nexusForward"
        description: "Settings: go forward"
        onPressed: NexusTarget.state?.goForward()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "showall"
        description: "Toggle launcher, dashboard and osd"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const v = ShellState.forActive();
            if (!v)
                return;

            // Read the current state once and assign one panel at a time. Chaining them
            // (v.launcher = v.dashboard = ...) fires each change handler while the other
            // properties still hold their old values, and those handlers switch panels back
            // off, so the set of panels that end up open depends on the assignment order.
            const open = !(v.launcher || v.dashboard || v.osd || v.utilities);

            // One property at a time rather than a chain: each change runs the drawer handlers
            // (ScreenState's own exclusivity, Interactions' shortcut flags) while the other
            // properties still hold their old values.
            if (open) {
                v.dashboard = true;
                v.utilities = true;
                v.osd = true;
                v.launcher = true;
            } else {
                v.launcher = false;
                v.dashboard = false;
                v.utilities = false;
                v.osd = false;
            }
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "dashboard"
        description: "Toggle dashboard"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            if (!screenState)
                return;
            screenState.dashboard = !screenState.dashboard;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "session"
        description: "Toggle session menu"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            if (!screenState)
                return;
            screenState.session = !screenState.session;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcher"
        description: "Toggle launcher"
        onPressed: root.launcherInterrupted = false
        onReleased: {
            if (!root.launcherInterrupted && !root.hasFullscreen) {
                const screenState = ShellState.forActive();
                if (!screenState)
                    return;
                screenState.launcher = !screenState.launcher;
            }
            root.launcherInterrupted = false;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcherInterrupt"
        description: "Interrupt launcher keybind"
        onPressed: root.launcherInterrupted = true
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "sidebar"
        description: "Toggle sidebar"
        onPressed: {
            if (root.hasFullscreen || !Config.sidebar.enabled)
                return;
            const screenState = ShellState.forActive();
            if (!screenState)
                return;
            Visibilities.initialSidebarTab = "notifications";
            screenState.sidebar = !screenState.sidebar;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "aiAssistant"
        description: "Toggle AI Assistant"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const visibilities = Visibilities.getForActive();
            if (!visibilities)
                return;
            Visibilities.initialSidebarTab = "ai";
            visibilities.sidebar = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "utilities"
        description: "Toggle utilities"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            if (!screenState)
                return;
            screenState.utilities = !screenState.utilities;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "emoji"
        description: "Open emoji picker"
        onPressed: root.toggleLauncher("emoji")
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "clipboard"
        description: "Toggle clipboard manager"
        onPressed: {
            const screenState = ShellState.forActive();
            if (!screenState)
                return;
            screenState.clipboard = !screenState.clipboard;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "windowSwitcher"
        description: "Open window switcher"
        onPressed: root.toggleLauncher("windows")
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "wallpaper"
        description: "Open wallpaper picker"
        onPressed: root.toggleLauncher("wallpaper")
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "keybinds"
        description: "Open keybinds list"
        onPressed: root.toggleLauncher("keybinds")
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "workspaceOverview"
        description: "Toggle workspace overview"
        onPressed: {
            if (root.hasFullscreen || !GlobalConfig.aether.features.overview)
                return;
            const screenState = ShellState.forActive();
            if (!screenState)
                return;
            // The two implementations of aether.variants.overview keep their own visibility:
            // MiDnight's is a panel in modules/drawers driven by workspaceDrawer, OP's is a
            // separate Scope with its own per-screen flag. One shortcut, whichever is selected.
            if (GlobalConfig.aether.variants.overview === AetherVariant.Op)
                screenState.overview = !screenState.overview;
            else
                screenState.workspaceDrawer = !screenState.workspaceDrawer;
        }
    }

    IpcHandler {
        function toggle(drawer: string): void {
            // Checked in this order so the warning is about the drawer name. Going through
            // list() first conflated "no active screen" with "no such drawer", and reported
            // the latter for the former.
            const screenState = ShellState.forActive();
            if (!screenState)
                return;
            if (typeof screenState[drawer] !== "boolean") {
                console.warn(lc, `Drawer "${drawer}" does not exist`);
                return;
            }
            if (root.hasFullscreen && ["launcher", "session", "dashboard"].includes(drawer))
                return;
            if (drawer === "workspaceDrawer" && !GlobalConfig.aether.features.overview)
                return;
            screenState[drawer] = !screenState[drawer];
        }

        function toggleTab(drawer: string, tab: string): void {
            if (list().split("\n").includes(drawer)) {
                if (root.hasFullscreen && ["launcher", "session", "dashboard"].includes(drawer))
                    return;
                if (drawer === "sidebar" && tab !== "") {
                    Visibilities.initialSidebarTab = tab;
                    const visibilities = Visibilities.getForActive();
                    if (!visibilities)
                        return;
                    visibilities.sidebar = true;
                    return;
                }
                const visibilities = Visibilities.getForActive();
                if (!visibilities)
                    return;
                visibilities[drawer] = !visibilities[drawer];
            } else {
                console.warn(lc, `Drawer "${drawer}" does not exist`);
            }
        }

        function list(): string {
            const screenState = ShellState.forActive();
            if (!screenState)
                return "";
            return Object.keys(screenState).filter(k => typeof screenState[k] === "boolean").join("\n");
        }

        function isOpen(drawer: string): string {
            const screenState = ShellState.forActive();
            if (!screenState)
                return "unknown";
            if (typeof screenState[drawer] !== "boolean")
                return "unknown";
            return screenState[drawer] ? "1" : "0";
        }

        target: "drawers"
    }

    IpcHandler {
        function open(): void {
            NexusTarget.createWindow();
        }

        function openPage(page: int): void {
            NexusTarget.openPage(page);
        }

        function openPageAt(page: int, sub: int, row: string): void {
            NexusTarget.openPageAt(page, sub, row);
        }

        target: "nexus"
    }

    IpcHandler {
        function openEmoji(): void {
            root.toggleLauncher("emoji");
        }

        function openClipboard(): void {
            root.toggleLauncher("clipboard");
        }

        target: "launcher"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "voicetype"
        description: "Toggle voice typing"
        onPressed: VoiceTyping.toggle()
    }

    IpcHandler {
        function toggle(): void {
            VoiceTyping.toggle();
        }

        function start(): void {
            VoiceTyping.start();
        }

        function pause(): void {
            VoiceTyping.pause();
        }

        function resume(): void {
            VoiceTyping.resume();
        }

        function cancel(): void {
            VoiceTyping.cancel();
        }

        function finish(): void {
            VoiceTyping.finish();
        }

        target: "voicetype"
    }

    IpcHandler {
        function info(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Info);
        }

        function success(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Success);
        }

        function warn(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Warning);
        }

        function error(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Error);
        }

        target: "toaster"
    }

    LoggingCategory {
        id: lc

        name: "aether.qml.shortcuts"
        defaultLogLevel: LoggingCategory.Info
    }
}
