#include "migrate.hpp"

#include <qfile.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qsavefile.h>

namespace aether::shell::config {

using Qt::StringLiterals::operator""_s;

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
    bool changed = false;

    if (obj.value(u"lock"_s).isObject()) {
        auto lock = obj.value(u"lock"_s).toObject();
        const auto moveKey = [&lock, &changed](const QString& from, const QString& to) {
            if (!lock.contains(from))
                return;
            if (!lock.contains(to))
                lock.insert(to, lock.value(from));
            lock.remove(from);
            changed = true;
        };

        moveKey(u"enableHowdy"_s, u"enableFaceAuth"_s);
        moveKey(u"maxHowdyTries"_s, u"maxFaceAuthTries"_s);
        moveKey(u"triggerHowdyOnWake"_s, u"triggerFaceAuthOnWake"_s);
        if (changed)
            obj.insert(u"lock"_s, lock);
    }

    if (obj.value(u"utilities"_s).isObject()) {
        auto utilities = obj.value(u"utilities"_s).toObject();
        if (utilities.value(u"gameMode"_s).isObject()) {
            auto gm = utilities.value(u"gameMode"_s).toObject();
            const QStringList legacyKeys = {
                u"disableHyprlandAnimations"_s,
                u"disableHyprlandBlur"_s,
                u"disableHyprlandGaps"_s,
                u"disableHyprlandShadows"_s,
                u"disableWindowTransparency"_s,
            };
            bool hasLegacy = false;
            for (const auto& key : legacyKeys)
                hasLegacy = hasLegacy || gm.contains(key);

            if (hasLegacy) {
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
                if (gm.value(u"options"_s).isObject()) {
                    const auto existing = gm.value(u"options"_s).toObject();
                    for (auto it = existing.begin(); it != existing.end(); ++it)
                        options.insert(it.key(), it.value());
                }

                const auto applyGroup = [&gm, &options](const QString& legacyKey,
                                            std::initializer_list<std::pair<QString, int>> entries) {
                    const bool enabled = gm.value(legacyKey).toBool(true);
                    for (const auto& [key, value] : entries) {
                        if (enabled)
                            options.insert(key, value);
                        else
                            options.remove(key);
                    }
                };
                applyGroup(u"disableHyprlandAnimations"_s, { { u"animations:enabled"_s, 0 } });
                applyGroup(u"disableHyprlandBlur"_s, { { u"decoration:blur:enabled"_s, 0 } });
                applyGroup(u"disableHyprlandShadows"_s, { { u"decoration:shadow:enabled"_s, 0 } });
                applyGroup(u"disableHyprlandGaps"_s, {
                                                         { u"general:gaps_in"_s, 0 },
                                                         { u"general:gaps_out"_s, 0 },
                                                         { u"general:border_size"_s, 1 },
                                                         { u"decoration:rounding"_s, 0 },
                                                     });
                applyGroup(u"disableWindowTransparency"_s, {
                                                               { u"decoration:active_opacity"_s, 1 },
                                                               { u"decoration:inactive_opacity"_s, 1 },
                                                               { u"decoration:fullscreen_opacity"_s, 1 },
                                                           });

                for (const auto& key : legacyKeys)
                    gm.remove(key);
                gm.insert(u"options"_s, options);
                utilities.insert(u"gameMode"_s, gm);
                obj.insert(u"utilities"_s, utilities);
                changed = true;
            }
        }
    }

    if (!changed)
        return false;

    QSaveFile out(path);
    if (!out.open(QIODevice::WriteOnly))
        return false;
    out.write(QJsonDocument(obj).toJson());
    return out.commit();
}

} // namespace aether::shell::config
