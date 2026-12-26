import QtQuick
import QtQuick.Layouts
import Quickshell
import Aether.Config
import Aether.I18n
import Aether.Services
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    // Lyrics backends, ordered to match config::LyricsBackend (Auto, Local, LRCLIB, NetEase)
    readonly property list<MenuItem> lyricsItems: [
        MenuItem {
            text: Tr.trCtx("Auto", "lyrics backend")
        },
        MenuItem {
            text: Tr.trCtx("Local", "lyrics backend")
        },
        MenuItem {
            text: "LRCLIB"
        },
        MenuItem {
            text: "NetEase"
        }
    ]

    // GPU types, ordered to match config::GpuType (Auto, Nvidia, Generic, None, Intel).
    // Indexed by ordinal, so a new enumerator must be appended in both places or every entry
    // after the insertion point silently labels the wrong type.
    readonly property list<MenuItem> gpuItems: [
        MenuItem {
            text: Tr.trCtx("Auto", "gpu type")
        },
        MenuItem {
            text: "NVIDIA"
        },
        MenuItem {
            text: Tr.trCtx("Generic", "gpu type")
        },
        MenuItem {
            text: Tr.trCtx("None", "gpu type")
        },
        // MiDnight's Intel probe; ours' ours-to-upstream adaptation duplicates the
        // driver-agnostic path upstream's nvidia-smi path would misdetect.
        MenuItem {
            text: "Intel"
        }
    ]

    title: Tr.tr("Services")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Detected running players, used as default-player options
        Variants {
            id: playerVariants

            model: [...new Set(Players.list.map(p => Players.getIdentity(p)).filter(id => id))]

            MenuItem {
                required property string modelData

                text: modelData
                icon: modelData === GlobalConfig.services.defaultPlayer ? "check" : ""
                activeIcon: "music_note"
            }
        }

        // Notifications
        SectionHeader {
            first: true
            text: Tr.tr("Notifications")
        }

        NavRow {
            first: true
            last: true
            icon: "notifications"
            text: Tr.tr("Notifications")
            subtext: Tr.tr("Notifications, toasts, timeouts")
            onClicked: root.nState.openSubPage(1)
        }

        // Clipboard
        SectionHeader {
            text: Tr.tr("Clipboard")
        }

        NavRow {
            first: true
            last: true
            icon: "content_paste"
            text: Tr.tr("Clipboard")
            subtext: Tr.tr("History, image previews and shortcuts")
            onClicked: root.nState.openSubPage(7)
        }

        // Voice typing
        SectionHeader {
            text: Tr.tr("Voice typing")
        }

        NavRow {
            first: true
            last: true
            icon: "mic"
            text: Tr.tr("Voice typing")
            subtext: Tr.tr("Speech recognition, microphone and floating pill")
            onClicked: root.nState.openSubPage(8)
        }

        // Connections
        SectionHeader {
            text: Tr.tr("Polling")
        }

        StepperRow {
            first: true
            label: Tr.tr("Media refresh")
            // TRANSLATORS: ms is the millisecond unit, leave it untranslated
            subtext: Tr.tr("How often the media position updates (ms)")
            value: GlobalConfig.dashboard.mediaUpdateInterval
            from: 100
            to: 2000
            stepSize: 50
            onMoved: v => GlobalConfig.dashboard.mediaUpdateInterval = v
        }

        StepperRow {
            label: Tr.tr("System stats refresh")
            // TRANSLATORS: CPU and GPU are hardware abbreviations, leave them untranslated
            subtext: Tr.tr("CPU, memory and GPU update interval (seconds)")
            last: true
            value: GlobalConfig.dashboard.resourceUpdateInterval / 1000
            from: 0.5
            to: 10
            stepSize: 0.5
            onMoved: v => GlobalConfig.dashboard.resourceUpdateInterval = Math.round(v * 1000)
        }

        SectionHeader {
            text: Tr.tr("Integrations")
        }

        NavRow {
            icon: "sports_esports"
            text: Tr.tr("Game mode")
            subtext: Tr.tr("Manage how the shell behaves while gaming")
            onClicked: root.nState.openSubPage(2)
        }

        NavRow {
            icon: "chat" // Using chat since discord icon might not be available in Material icons
            text: Tr.tr("Discord Rich Presence")
            subtext: Tr.tr("Broadcast your status to Vesktop")
            onClicked: root.nState.openSubPage(4)
        }

        NavRow {
            icon: "picture_in_picture"
            text: Tr.tr("Picture in Picture")
            subtext: Tr.tr("Configure PiP positioning and focus behavior")
            onClicked: root.nState.openSubPage(5)
        }

        NavRow {
            icon: "near_me"
            text: Tr.tr("Quick Share")
            subtext: Tr.tr("Auto-start and discoverability settings")
            onClicked: root.nState.openSubPage(6)
        }

        // Media & lyrics
        SectionHeader {
            text: Tr.tr("Media & lyrics")
        }

        SelectRow {
            first: true
            label: Tr.tr("Lyrics backend")
            subtext: Tr.tr("Source used to fetch synced lyrics")
            menuItems: root.lyricsItems
            active: root.lyricsItems[Lyrics.preferredBackend] ?? root.lyricsItems[0]
            onSelected: item => Lyrics.preferredBackend = root.lyricsItems.indexOf(item)
        }

        SelectRow {
            last: true
            label: Tr.tr("Default player")
            subtext: Tr.tr("Preferred media player when several are open")
            menuItems: playerVariants.instances
            active: menuItems.find(i => i.text === GlobalConfig.services.defaultPlayer) ?? null
            fallbackIcon: "music_note"
            fallbackText: GlobalConfig.services.defaultPlayer || Tr.trCtx("Auto", "default media player")
            onSelected: item => GlobalConfig.services.defaultPlayer = item.text
        }

        SectionHeader {
            text: Tr.tr("Hardware")
        }

        SelectRow {
            Layout.fillWidth: true
            last: true
            label: Tr.tr("GPU override")
            subtext: Gpu.name ? Tr.tr("Monitoring: %1").arg(Gpu.name) : Tr.tr("Override for GPU type")
            menuOnTop: true
            menuItems: root.gpuItems
            active: root.gpuItems[GlobalConfig.services.gpuType]
            onSelected: item => GlobalConfig.services.gpuType = root.gpuItems.indexOf(item)
        }
    }
}
