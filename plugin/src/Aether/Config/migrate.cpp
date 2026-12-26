#include "migrate.hpp"

#include <qfile.h>
#include <qjsonarray.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qsavefile.h>

#include <algorithm>
#include <initializer_list>
#include <utility>

namespace aether::shell::config {

using Qt::StringLiterals::operator""_s;

namespace {

bool renameKey(QJsonObject& node, const QString& from, const QString& to) {
    if (!node.contains(from))
        return false;

    if (!node.contains(to))
        node.insert(to, node.value(from));
    node.remove(from);
    return true;
}

bool migrateLockKeys(QJsonObject& obj) {
    if (!obj.value(u"lock"_s).isObject())
        return false;

    auto lock = obj.value(u"lock"_s).toObject();
    bool changed = renameKey(lock, u"enableHowdy"_s, u"enableFaceAuth"_s);
    changed = renameKey(lock, u"maxHowdyTries"_s, u"maxFaceAuthTries"_s) || changed;
    changed = renameKey(lock, u"triggerHowdyOnWake"_s, u"triggerFaceAuthOnWake"_s) || changed;
    if (changed)
        obj.insert(u"lock"_s, lock);
    return changed;
}

void mergeObject(QJsonObject& target, const QJsonValue& source) {
    if (!source.isObject())
        return;

    const auto object = source.toObject();
    for (auto it = object.begin(); it != object.end(); ++it)
        target.insert(it.key(), it.value());
}

void applyOptionGroup(QJsonObject& options, const QJsonObject& gameMode, const QString& legacyKey,
    std::initializer_list<std::pair<QString, int>> entries) {
    const bool enabled = gameMode.value(legacyKey).toBool(true);
    for (const auto& [key, value] : entries) {
        if (enabled)
            options.insert(key, value);
        else
            options.remove(key);
    }
}

bool migrateGameModeKeys(QJsonObject& obj) {
    if (!obj.value(u"utilities"_s).isObject())
        return false;

    auto utilities = obj.value(u"utilities"_s).toObject();
    if (!utilities.value(u"gameMode"_s).isObject())
        return false;

    auto gm = utilities.value(u"gameMode"_s).toObject();
    const QStringList legacyKeys = {
        u"disableHyprlandAnimations"_s,
        u"disableHyprlandBlur"_s,
        u"disableHyprlandGaps"_s,
        u"disableHyprlandShadows"_s,
        u"disableWindowTransparency"_s,
    };
    if (!std::ranges::any_of(legacyKeys, [&gm](const QString& key) {
            return gm.contains(key);
        }))
        return false;

    QJsonObject options{
        { u"animations:enabled"_s, 0 },
        { u"decoration:shadow:enabled"_s, 0 },
        { u"decoration:blur:enabled"_s, 0 },
        { u"general:gaps_in"_s, 0 },
        { u"general:gaps_out"_s, 0 },
        { u"general:border_size"_s, 1 },
        { u"decoration:rounding"_s, 0 },
        { u"decoration:active_opacity"_s, 1 },
        { u"decoration:inactive_opacity"_s, 1 },
        { u"decoration:fullscreen_opacity"_s, 1 },
        { u"general:allow_tearing"_s, 1 },
    };
    mergeObject(options, gm.value(u"options"_s));

    applyOptionGroup(options, gm, u"disableHyprlandAnimations"_s, { { u"animations:enabled"_s, 0 } });
    applyOptionGroup(options, gm, u"disableHyprlandBlur"_s, { { u"decoration:blur:enabled"_s, 0 } });
    applyOptionGroup(options, gm, u"disableHyprlandShadows"_s, { { u"decoration:shadow:enabled"_s, 0 } });
    applyOptionGroup(options, gm, u"disableHyprlandGaps"_s,
        {
            { u"general:gaps_in"_s, 0 },
            { u"general:gaps_out"_s, 0 },
            { u"general:border_size"_s, 1 },
            { u"decoration:rounding"_s, 0 },
        });
    applyOptionGroup(options, gm, u"disableWindowTransparency"_s,
        {
            { u"decoration:active_opacity"_s, 1 },
            { u"decoration:inactive_opacity"_s, 1 },
            { u"decoration:fullscreen_opacity"_s, 1 },
        });

    for (const auto& key : legacyKeys)
        gm.remove(key);
    gm.insert(u"options"_s, options);
    utilities.insert(u"gameMode"_s, gm);
    obj.insert(u"utilities"_s, utilities);
    return true;
}

} // namespace

bool migrateLegacyFeatureBlock(const QString& path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return false;

    const auto data = file.readAll();
    file.close();

    QJsonParseError error;
    const auto doc = QJsonDocument::fromJson(data, &error);
    if (error.error != QJsonParseError::NoError || !doc.isObject())
        return false;

    auto obj = doc.object();
    if (!obj.contains(u"hybrid"_s))
        return false;

    // Keep the pre-rename file once. If it cannot be written, do not rewrite the original:
    // losing the old key is worse than skipping the migration.
    const QString backup = path + u".pre-aether"_s;
    if (!QFile::exists(backup) && !QFile::copy(path, backup))
        return false;

    if (!obj.contains(u"aether"_s))
        obj.insert(u"aether"_s, obj.value(u"hybrid"_s));
    obj.remove(u"hybrid"_s);

    QSaveFile out(path);
    if (!out.open(QIODevice::WriteOnly))
        return false;
    out.write(QJsonDocument(obj).toJson());
    return out.commit();
}

bool migrateLegacyConfigKeys(const QString& path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return false;

    const auto data = file.readAll();
    file.close();

    QJsonParseError error;
    const auto doc = QJsonDocument::fromJson(data, &error);
    if (error.error != QJsonParseError::NoError || !doc.isObject())
        return false;

    auto obj = doc.object();
    bool changed = migrateLockKeys(obj);
    changed = migrateGameModeKeys(obj) || changed;
    if (!changed)
        return false;

    QSaveFile out(path);
    if (!out.open(QIODevice::WriteOnly))
        return false;
    out.write(QJsonDocument(obj).toJson());
    return out.commit();
}

} // namespace aether::shell::config
