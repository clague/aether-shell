#pragma once

#include "settings/objectnode.hpp"
#include "common.hpp"
#include "enums.hpp"

namespace aether::shell::config {

using Qt::StringLiterals::operator""_s;

// One boolean per feature that costs something when it is on: an extra window, a video
// decoder, a poll loop. Everything else is always available and has no flag.
//
// A flag is a plain setting now. There is no preset layer: the default below is what a fresh
// install gets, and the switch on the feature's own settings page is the only way to change it.
//
// Everything here is global: a feature flag per monitor is meaningless.
class AetherFeatures : public settings::ObjectNode {
    CONFIG_NODE(AetherFeatures, settings::ObjectNode)

    //   overview       separate drawer/overlay per screen
    //   videoWallpaper a video decoder per animated wallpaper
    //   badApple       one transparent fullscreen layer per screen
    //   hotspot        nmcli every 10s
    //   btAgent        a background pairing process
    CONFIG_GLOBAL_PROPERTY(bool, overview, true)
    CONFIG_GLOBAL_PROPERTY(bool, videoWallpaper, true)
    CONFIG_GLOBAL_PROPERTY(bool, badApple, false)
    CONFIG_GLOBAL_PROPERTY(bool, hotspot, true)
    CONFIG_GLOBAL_PROPERTY(bool, btAgent, true)
};

// The four components both forks genuinely implement. Capped at ~6 entries (D4): growth
// past that means the design is drifting back toward the implementation registry that was
// deliberately rejected.
class AetherVariants : public settings::ObjectNode {
    CONFIG_NODE(AetherVariants, settings::ObjectNode)

    // OP's popout is the one non-Midnight default. It was the old recommended preset's value.
    CONFIG_GLOBAL_ENUM_PROPERTY(AetherVariant, audioPopout, AetherVariant::Op)

    // Added in Phase 7. The component audit originally recorded four dual sites; Overview is a
    // fifth -- MiDnight ships modules/drawers/WorkspaceOverview.qml and OP ships
    // modules/overview/, two designs of the same thing (T44).
    CONFIG_GLOBAL_ENUM_PROPERTY(AetherVariant, overview, AetherVariant::Midnight)

    // MiDnight's dock is a bar section (bar.dock), OP's a separate auto-hiding panel
    // (dock.*). Same purpose, different objects, and wanting both at once is redundant UI.
    CONFIG_GLOBAL_ENUM_PROPERTY(AetherVariant, dock, AetherVariant::Midnight)

    // MiDnight's clipboard view is a mode of the launcher; OP's is a standalone modal.
    // Default to the launcher panel, with the native window available per-user.
    CONFIG_GLOBAL_ENUM_PROPERTY(AetherVariant, clipboard, AetherVariant::Midnight)
};

// Window screenshots are presented with a frame. Follow the compositor by default; the
// values below only apply when followWm is false.
class AetherWindowFrame : public settings::ObjectNode {
    CONFIG_NODE(AetherWindowFrame, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, followWm, true)
    CONFIG_GLOBAL_PROPERTY(int, rounding, 12)
    CONFIG_GLOBAL_PROPERTY(int, borderSize, 1)
    CONFIG_GLOBAL_PROPERTY(QString, borderColor, u"rgba(0, 0, 0, 0.22)"_s)
    CONFIG_GLOBAL_PROPERTY(bool, shadowEnabled, true)
    CONFIG_GLOBAL_PROPERTY(int, shadowRange, 24)
    CONFIG_GLOBAL_PROPERTY(int, shadowPower, 4)
    CONFIG_GLOBAL_PROPERTY(int, shadowOffsetX, 0)
    CONFIG_GLOBAL_PROPERTY(int, shadowOffsetY, 10)
    CONFIG_GLOBAL_PROPERTY(QString, shadowColor, u"rgba(0, 0, 0, 0.35)"_s)
};

// Text recognition in the screenshot editor runs locally with tesseract (optional). The
// translation step is an online API; google needs no key, deepl and libretranslate do.
class AetherScreenshotEditor : public settings::ObjectNode {
    CONFIG_NODE(AetherScreenshotEditor, settings::ObjectNode)

    // Text recognition: local (tesseract), a vision model through the AI assistant's active
    // provider, or OCR.space. The online services are opt-in because they see the capture.
    CONFIG_GLOBAL_PROPERTY(QString, ocrProvider, u"local"_s)
    CONFIG_GLOBAL_PROPERTY(QString, ocrApiKey, u""_s)
    CONFIG_GLOBAL_PROPERTY(QString, ocrUrl, u""_s)
    CONFIG_GLOBAL_PROPERTY(QString, ocrLanguage, u""_s)
    CONFIG_GLOBAL_PROPERTY(QString, ocrModel, u""_s)

    CONFIG_GLOBAL_PROPERTY(QString, translateProvider, u"google"_s)
    CONFIG_GLOBAL_PROPERTY(QString, translateTarget, u"zh-CN"_s)
    CONFIG_GLOBAL_PROPERTY(QString, translateApiKey, u""_s)
    // Empty means the provider's own endpoint.
    CONFIG_GLOBAL_PROPERTY(QString, translateUrl, u""_s)
};

class AetherConfig : public settings::ObjectNode {
    CONFIG_NODE(AetherConfig, settings::ObjectNode)

    CONFIG_GLOBAL_SUBOBJECT(AetherFeatures, features)
    CONFIG_GLOBAL_SUBOBJECT(AetherVariants, variants)
    CONFIG_GLOBAL_SUBOBJECT(AetherWindowFrame, windowFrame)
    CONFIG_GLOBAL_SUBOBJECT(AetherScreenshotEditor, screenshotEditor)
};

} // namespace aether::shell::config
