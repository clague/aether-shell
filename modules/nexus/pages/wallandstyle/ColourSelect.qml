import QtQuick
import QtQuick.Layouts
import Quickshell
import Aether.Config
import Aether.I18n
import qs.components.controls
import qs.services
import qs.modules.launcher.services
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property list<var> variantData: [
        {
            name: "vibrant",
            label: Tr.tr("Vibrant")
        },
        {
            name: "tonalspot",
            label: Tr.tr("Tonal Spot")
        },
        {
            name: "expressive",
            label: Tr.tr("Expressive")
        },
        {
            name: "fidelity",
            label: Tr.tr("Fidelity")
        },
        {
            name: "content",
            label: Tr.tr("Content")
        },
        {
            name: "fruitsalad",
            label: Tr.tr("Fruit Salad")
        },
        {
            name: "rainbow",
            label: Tr.tr("Rainbow")
        },
        {
            name: "neutral",
            label: Tr.tr("Neutral")
        },
        {
            name: "monochrome",
            label: Tr.tr("Monochrome")
        }
    ]

    // `aether scheme list` gives one entry per scheme + flavour, with the modes that scheme
    // actually ships. Every selector below is driven by it, so a row is greyed exactly when the
    // choice cannot take effect: catppuccin latte has no dark mode, and only dynamic has
    // variants.
    //
    // The loops stay inside these bindings on purpose. A helper function called from a binding
    // was evaluated once, before `Schemes.list` arrived, and never again -- every row then
    // claimed the scheme had a single option.
    readonly property var schemeNames: {
        const names = [];
        for (const entry of Schemes.list) {
            if (!names.includes(entry.name))
                names.push(entry.name);
        }
        return names.sort((a, b) => String(a).localeCompare(String(b)));
    }

    readonly property var flavours: {
        const out = [];
        for (const entry of Schemes.list) {
            if (entry.name === Colours.scheme && !out.includes(entry.flavour))
                out.push(entry.flavour);
        }
        return out;
    }

    readonly property var modes: {
        const out = [];
        for (const entry of Schemes.list) {
            if (entry.name !== Colours.scheme || entry.flavour !== Colours.flavour)
                continue;
            for (const mode of entry.modes ?? []) {
                if (!out.includes(mode))
                    out.push(mode);
            }
        }
        return out;
    }

    readonly property bool isDynamic: Colours.scheme === "dynamic"
    // Smart colour scheme re-derives the variant and the mode from the wallpaper on every
    // change, so both are read-only while it is on.
    readonly property bool autoDerived: GlobalConfig.services.smartScheme && root.isDynamic

    readonly property string modeLabel: Colours.light ? Tr.tr("Light") : Tr.tr("Dark")
    readonly property string variantLabel: {
        for (const variant of root.variantData) {
            if (variant.name === Colours.variant)
                return variant.label;
        }
        return Colours.variant;
    }

    title: Tr.tr("Colours")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Variants {
            id: schemeItems

            model: root.schemeNames

            MenuItem {
                required property var modelData

                text: modelData
                onClicked: {
                    // Keep the current flavour when the new scheme has it, else take the first
                    // one it does have, so the two rows can never disagree.
                    const target = String(modelData);
                    const same = Schemes.list.find(e => e.name === target && e.flavour === Colours.flavour);
                    const first = Schemes.list.find(e => e.name === target);
                    const flavour = same ? Colours.flavour : first ? first.flavour : "";
                    if (flavour)
                        Quickshell.execDetached([Quickshell.shellPath("bin/aether"), "scheme", "set", "-n", target, "-f", flavour]);
                }
            }
        }

        Variants {
            id: flavourItems

            model: root.flavours

            MenuItem {
                required property var modelData

                text: modelData
                onClicked: Quickshell.execDetached([Quickshell.shellPath("bin/aether"), "scheme", "set", "-f", modelData])
            }
        }

        Variants {
            id: variantItems

            model: root.variantData

            MenuItem {
                required property var modelData

                text: modelData.label
                onClicked: Quickshell.execDetached([Quickshell.shellPath("bin/aether"), "scheme", "set", "-v", modelData.name])
            }
        }

        Variants {
            id: modeItems

            model: root.modes

            MenuItem {
                required property var modelData

                text: modelData === "light" ? Tr.tr("Light") : Tr.tr("Dark")
                onClicked: Quickshell.execDetached([Quickshell.shellPath("bin/aether"), "scheme", "set", "-m", modelData])
            }
        }

        SectionHeader {
            first: true
            text: Tr.tr("General")
        }

        ToggleRow {
            first: true
            last: true
            Layout.fillWidth: true
            text: Tr.tr("Smart colour scheme")
            subtext: Tr.tr("Derive theme mode and variant from the wallpaper")
            checked: GlobalConfig.services.smartScheme
            onToggled: {
                GlobalConfig.services.smartScheme = checked;
                // Smart mode derives the variant and the mode from the wallpaper, and only
                // applying a wallpaper does that. Re-apply the current one so the switch does
                // something now instead of at the next wallpaper change.
                if (Wallpapers.actualCurrent)
                    Quickshell.execDetached([Quickshell.shellPath("bin/aether"), "wallpaper", "-f", Wallpapers.actualCurrent, ...(checked ? [] : ["--no-smart"])]);
            }
        }

        SectionHeader {
            text: Tr.tr("Scheme")
        }

        SelectRow {
            first: true
            label: Tr.tr("Colour Scheme")
            subtext: Tr.tr("Base palette. Dynamic is computed from the wallpaper")
            menuItems: schemeItems.instances
            valueText: Colours.scheme
            active: {
                for (let i = 0; i < menuItems.length; i++) {
                    if (menuItems[i].text === Colours.scheme)
                        return menuItems[i];
                }
                return null;
            }
            fallbackText: Colours.scheme
        }

        SelectRow {
            label: Tr.tr("Variant")
            subtext: !root.isDynamic ? Tr.tr("Only the dynamic scheme has variants") : root.autoDerived ? Tr.tr("Smart colour scheme picks this from the wallpaper") : Tr.tr("How the palette is spread from the seed colour")
            disabled: !root.isDynamic || root.autoDerived
            menuItems: variantItems.instances
            valueText: root.variantLabel
            active: {
                let label = "";
                for (const variant of root.variantData) {
                    if (variant.name === Colours.variant) {
                        label = variant.label;
                        break;
                    }
                }
                if (!label)
                    return null;
                for (let i = 0; i < menuItems.length; i++) {
                    if (menuItems[i].text === label)
                        return menuItems[i];
                }
                return null;
            }
            fallbackText: Colours.variant
        }

        SelectRow {
            label: Tr.tr("Flavour")
            subtext: root.flavours.length <= 1 ? Tr.tr("This scheme ships a single flavour") : Tr.tr("The scheme's own presets")
            disabled: root.flavours.length <= 1
            menuItems: flavourItems.instances
            valueText: Colours.flavour
            active: {
                for (let i = 0; i < menuItems.length; i++) {
                    if (menuItems[i].text === Colours.flavour)
                        return menuItems[i];
                }
                return null;
            }
            fallbackText: Colours.flavour
        }

        SelectRow {
            last: true
            label: Tr.tr("Mode")
            subtext: root.modes.length <= 1 ? Tr.tr("This flavour ships a single mode") : root.autoDerived ? Tr.tr("Smart colour scheme picks this from the wallpaper") : Tr.tr("Light or dark")
            disabled: root.modes.length <= 1 || root.autoDerived
            menuItems: modeItems.instances
            valueText: root.modeLabel
            active: {
                for (let i = 0; i < menuItems.length; i++) {
                    if (menuItems[i].text === root.modeLabel)
                        return menuItems[i];
                }
                return null;
            }
            fallbackText: root.modeLabel
        }
    }
}
