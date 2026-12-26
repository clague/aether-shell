pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland as Wayland
import Quickshell.Services.UPower
import Aether.Config
import Aether.Services
import qs.services

Scope {
    id: root

    readonly property bool hasPlayer: Players.list.some(p => p.isPlaying)
    readonly property bool isCharging: !UPower.onBattery
    readonly property bool enabled: {
        if (GlobalConfig.general.idle.inhibitWhenAudio && hasPlayer)
            return false;
        if (GlobalConfig.general.idle.inhibitWhenCharging && isCharging)
            return false;
        return true;
    }

    function handleIdleAction(action: var): void {
        if (!action)
            return;

        if (action === "lock") {
            if (!IdleInhibitor.preventLock)
                SessionManager.lockRequested();
        } else if (action === "unlock") {
            SessionManager.unlockRequested();
        } else if (action === "dpms off") {
            if (!IdleInhibitor.preventSleep)
                Hypr.dispatch(Hypr.usingLua ? 'hl.dsp.dpms({ action = "disable" })' : action);
        } else if (action === "dpms on") {
            Hypr.dispatch(Hypr.usingLua ? 'hl.dsp.dpms({ action = "enable" })' : action);
        } else if (typeof action === "string") {
            Hypr.dispatch(Hypr.usingLua && ["dpms off", "dpms on"].includes(action) ? `hl.dsp.dpms({ action = "${action === "dpms off" ? "disable" : "enable"}" })` : action);
        } else if (!IdleInhibitor.preventSleep && !SessionManager.exec(action)) {
            Quickshell.execDetached(action);
        }
    }

    Connections {
        function onAboutToSleep(): void {
            if (GlobalConfig.general.idle.lockBeforeSleep)
                SessionManager.lockRequested();
        }

        target: SessionManager
    }

    Variants {
        model: GlobalConfig.general.idle.timeouts.values

        Wayland.IdleMonitor {
            required property var modelData

            enabled: {
                if (!root.enabled || !(modelData.enabled ?? true))
                    return false;
                if (modelData.inhibitWhenAudio && root.hasPlayer)
                    return false;
                if (modelData.inhibitWhenCharging && root.isCharging)
                    return false;
                return true;
            }
            timeout: modelData.timeout
            respectInhibitors: modelData.respectInhibitors ?? true
            onIsIdleChanged: root.handleIdleAction(isIdle ? modelData.idleAction : modelData.returnAction)
        }
    }
}
