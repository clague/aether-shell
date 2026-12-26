#include "rootnodes.hpp"

#include <qfile.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qsavefile.h>

namespace aether::shell::state {

using Qt::StringLiterals::operator""_s;

namespace {

QString nameFor(const QString& key) {
    return key.isEmpty() ? u"global"_s : key;
}

void stripLegacyRuntimeKeys(const QString& path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return;
    const auto data = file.readAll();
    file.close();

    QJsonParseError error;
    const auto doc = QJsonDocument::fromJson(data, &error);
    if (error.error != QJsonParseError::NoError || !doc.isObject())
        return;

    auto obj = doc.object();
    if (!obj.contains(u"inhibitIdle"_s) && !obj.contains(u"inhibitingIdleSince"_s))
        return;

    obj.remove(u"inhibitIdle"_s);
    obj.remove(u"inhibitingIdleSince"_s);

    QSaveFile out(path);
    if (!out.open(QIODevice::WriteOnly))
        return;
    out.write(QJsonDocument(obj).toJson());
    out.commit();
}

struct Handler {
    static void migrate(const QString& path) { stripLegacyRuntimeKeys(path); }

    static void loaded(settings::RootNode* layer, const QString& screen) {
        qCDebug(lcState) << "Loaded state for" << nameFor(screen) << "with" << layer->diagnostics().count() << "issues";
    }

    static void loadFailed(const QString& error, const QString& screen) {
        qCWarning(lcState) << "Failed to load state for" << nameFor(screen) << ':' << error;
    }

    static void saveFailed(const QString& error, const QString& screen) {
        qCWarning(lcState) << "Failed to save state for" << nameFor(screen) << ':' << error;
    }
};

} // namespace

PStateRoot::PStateRoot(const QString& path, PStateRoot* fallback, QObject* parent)
    : RootNode(false, path, fallback, parent) {}

RStateRoot::RStateRoot(const QString& path, RStateRoot* fallback, QObject* parent)
    : RootNode(false, path, fallback, parent) {}

SETTINGS_SINGLETON_IMPL(PersistentState, PStateRoot, stateDir(), monitorStateDir(), u"state.json"_s, Handler)
SETTINGS_SINGLETON_IMPL(RuntimeState, RStateRoot, runtimeDir(), monitorRuntimeDir(), u"state.json"_s, Handler)

} // namespace aether::shell::state
