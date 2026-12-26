#include "hyprextras.hpp"

#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qhash.h>
#include <qjsonarray.h>
#include <qjsonparseerror.h>
#include <qlocalsocket.h>
#include <qloggingcategory.h>
#include <qqmlengine.h>
#include <qset.h>
#include <qtimer.h>
#include <qvariant.h>

#include <unistd.h>

#include <algorithm>
#include <ranges>
#include <utility>

#include "hyprdevices.hpp"

namespace {

Q_LOGGING_CATEGORY(lcHypr, "aether.services.hypr", QtInfoMsg)

} // namespace

namespace aether::shell::services::hypr {

using Qt::StringLiterals::operator""_s;

HyprExtras::HyprExtras(QObject* parent)
    : QObject(parent)
    , m_socket(nullptr)
    , m_socketValid(false)
    , m_devices(new HyprDevices(this)) {
    const auto his = qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE");
    if (his.isEmpty()) {
        qCWarning(lcHypr) << "$HYPRLAND_INSTANCE_SIGNATURE is unset. Unable to connect to Hyprland socket.";
        return;
    }

    auto hyprDir = u"%1/hypr/%2"_s.arg(qEnvironmentVariable("XDG_RUNTIME_DIR"), his);
    if (!QDir(hyprDir).exists()) {
        hyprDir = u"/tmp/hypr/"_s + his;

        if (!QDir(hyprDir).exists()) {
            qCWarning(lcHypr) << "Hyprland socket directory does not exist. Unable to connect to Hyprland socket.";
            return;
        }
    }

    m_requestSocket = hyprDir + u"/.socket.sock"_s;
    m_eventSocket = hyprDir + u"/.socket2.sock"_s;

    refreshOptions();
    refreshDevices();

    m_socket = new QLocalSocket(this);

    QObject::connect(m_socket, &QLocalSocket::errorOccurred, this, &HyprExtras::socketError);
    QObject::connect(m_socket, &QLocalSocket::stateChanged, this, &HyprExtras::socketStateChanged);
    QObject::connect(m_socket, &QLocalSocket::readyRead, this, &HyprExtras::readEvent);

    connectSocket();
}

QVariantHash HyprExtras::options() const {
    return m_options;
}

HyprDevices* HyprExtras::devices() const {
    return m_devices;
}

void HyprExtras::message(const QString& message) {
    if (message.isEmpty()) {
        return;
    }

    makeRequest(message, [](bool success, const QByteArray& res) {
        if (!success) {
            qCWarning(lcHypr) << "message: request error:" << QString::fromUtf8(res);
        }
    });
}

void HyprExtras::batchMessage(const QStringList& messages) {
    if (messages.isEmpty()) {
        return;
    }

    makeRequest(u"[[BATCH]]"_s + messages.join(u";"_s), [](bool success, const QByteArray& res) {
        if (!success) {
            qCWarning(lcHypr) << "batchMessage: request error:" << QString::fromUtf8(res);
        }
    });
}

void HyprExtras::batchRequest(const QStringList& requests, const QJSValue& callback) {
    if (requests.isEmpty())
        return;

    makeRequest(u"[[BATCH]]"_s + requests.join(u';'), [callback, this](bool success, const QByteArray& res) {
        if (!success) {
            qCWarning(lcHypr) << "batchRequest: request error:" << QString::fromUtf8(res);
            return;
        }

        auto* const engine = qmlEngine(this);
        if (!engine)
            return;

        QJSValueList args;
        const auto replies = QString::fromUtf8(res.trimmed()).split(u"\n\n\n"_s);
        for (const auto& reply : replies) {
            QJsonParseError err{};
            const auto doc = QJsonDocument::fromJson(reply.toUtf8(), &err);
            args << (err.error == QJsonParseError::NoError ? engine->toScriptValue(doc.toVariant())
                                                           : engine->toScriptValue(reply));
        }

        callback.call(args);
    });
}

void HyprExtras::applyOptions(const QVariantHash& options) {
    if (options.isEmpty()) {
        return;
    }

    QString request;
    request.reserve(12 + options.size() * 40);
    request += u"[[BATCH]]"_s;
    for (auto it = options.constBegin(); it != options.constEnd(); ++it) {
        if (!m_usingLua) {
            request += u"keyword "_s + it.key() + u' ' + it.value().toString() + u';';
        } else {
            const auto parts = it.key().split(u':');
            request += u"eval hl.config({ "_s + parts.join(u" = { "_s) + u" = "_s + it.value().toString() +
                       u" }"_s.repeated(parts.size() - 1) + u" });"_s;
        }
    }

    makeRequest(request, [this](bool success, const QByteArray& res) {
        if (success) {
            refreshOptions();
        } else {
            qCWarning(lcHypr) << "applyOptions: request error" << QString::fromUtf8(res);
        }
    });
}

void HyprExtras::refreshOptions() {
    if (!m_optionsRefresh.isNull()) {
        m_optionsRefresh->close();
    }

    m_optionsRefresh = makeRequestJson(u"descriptions"_s, [this](bool success, const QJsonDocument& response) {
        m_optionsRefresh.reset();
        if (!success) {
            return;
        }

        const auto options = response.array();
        bool dirty = false;

        for (const auto& o : std::as_const(options)) {
            const auto obj = o.toObject();
            const auto key = obj.value(u"value"_s).toString();
            const auto value = obj.value(u"data"_s).toObject().value(u"current"_s).toVariant();
            if (m_options.value(key) != value) {
                dirty = true;
                m_options.insert(key, value);
            }
        }

        if (dirty) {
            emit optionsChanged();
        }
    });
}

void HyprExtras::refreshDevices() {
    if (!m_devicesRefresh.isNull()) {
        m_devicesRefresh->close();
    }

    m_devicesRefresh = makeRequestJson(u"devices"_s, [this](bool success, const QJsonDocument& response) {
        m_devicesRefresh.reset();
        if (success) {
            m_devices->updateLastIpcObject(response.object());
        }
    });
}

void HyprExtras::connectSocket() {
    if (!m_socket || m_eventSocket.isEmpty())
        return;
    if (m_socket->state() == QLocalSocket::ConnectedState || m_socket->state() == QLocalSocket::ConnectingState)
        return;
    m_socket->connectToServer(m_eventSocket, QLocalSocket::ReadOnly);
}

void HyprExtras::socketError(QLocalSocket::LocalSocketError error) {
    if (!m_socketValid) {
        qCWarning(lcHypr) << "socketError: unable to connect to Hyprland event socket:" << error;
        QTimer::singleShot(3000, this, [this] {
            connectSocket();
        });
    } else {
        qCWarning(lcHypr) << "socketError: Hyprland event socket error:" << error;
    }
}

void HyprExtras::socketStateChanged(QLocalSocket::LocalSocketState state) {
    if (state == QLocalSocket::UnconnectedState) {
        if (m_socketValid) {
            qCWarning(lcHypr) << "socketStateChanged: Hyprland event socket disconnected, scheduling reconnection...";
        }
        m_socketValid = false;
        QTimer::singleShot(2000, this, [this] {
            connectSocket();
        });
        return;
    }

    m_socketValid = state == QLocalSocket::ConnectedState;
    if (m_socketValid) {
        refreshOptions();
        refreshDevices();
    }
}

void HyprExtras::readEvent() {
    while (true) {
        auto rawEvent = m_socket->readLine();
        if (rawEvent.isEmpty()) {
            break;
        }
        rawEvent.truncate(rawEvent.length() - 1); // Remove trailing \n
        const auto sep = rawEvent.indexOf(">>");
        if (sep < 0) {
            qCWarning(lcHypr) << "readEvent: malformed event (no >> separator):" << rawEvent;
            continue;
        }
        handleEvent(QString::fromUtf8(QByteArrayView(rawEvent.data(), sep)));
    }
}

void HyprExtras::handleEvent(const QString& event) {
    if (event == u"configreloaded"_s) {
        refreshOptions();
    } else if (event == u"activelayout"_s) {
        refreshDevices();
    }
}

HyprExtras::SocketPtr HyprExtras::makeRequestJson(
    const QString& request, const std::function<void(bool, QJsonDocument)>& callback) {
    return makeRequest(u"j/"_s + request, [callback](bool success, const QByteArray& response) {
        QJsonParseError err{};
        const auto doc = QJsonDocument::fromJson(response, &err);
        callback(success && err.error == QJsonParseError::NoError, doc);
    });
}

HyprExtras::SocketPtr HyprExtras::makeRequest(
    const QString& request, const std::function<void(bool, QByteArray)>& callback) {
    if (m_requestSocket.isEmpty()) {
        return {};
    }

    auto socket = SocketPtr::create(this);

    QObject::connect(socket.data(), &QLocalSocket::connected, this, [=, this] {
        QObject::connect(socket.data(), &QLocalSocket::readyRead, this, [socket, callback] {
            auto response = socket->readAll();
            callback(true, std::move(response));
            socket->close();
        });

        socket->write(request.toUtf8());
        socket->flush();
    });

    QObject::connect(socket.data(), &QLocalSocket::errorOccurred, this, [=](QLocalSocket::LocalSocketError err) {
        qCWarning(lcHypr) << "makeRequest: error making request:" << err << "| request:" << request;
        callback(false, {});
        socket->close();
    });

    socket->connectToServer(m_requestSocket);

    return socket;
}

namespace {

QByteArray readProcBytes(const QString& path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return file.readAll();
}

bool readProcStat(qint64 pid, qint64& parentPidOut, quint64& startTimeOut, QString* commOut = nullptr) {
    const auto data = readProcBytes(u"/proc/%1/stat"_s.arg(pid));
    const qsizetype openParen = data.indexOf('(');
    const qsizetype closeParen = data.lastIndexOf(')');
    if (openParen < 0 || closeParen <= openParen || closeParen + 2 >= data.size()) {
        return false;
    }

    if (commOut) {
        *commOut = QString::fromUtf8(data.mid(openParen + 1, closeParen - openParen - 1));
    }

    const auto tail = QString::fromUtf8(data.mid(closeParen + 2));
    const auto parts = tail.split(u' ', Qt::SkipEmptyParts);
    if (parts.size() <= 19) {
        return false;
    }

    bool okPpid = false;
    bool okStart = false;
    parentPidOut = parts.at(1).toLongLong(&okPpid);
    startTimeOut = parts.at(19).toULongLong(&okStart);
    return okPpid && okStart;
}

QString readProcComm(qint64 pid) {
    const auto data = readProcBytes(u"/proc/%1/comm"_s.arg(pid));
    return QString::fromUtf8(data).trimmed();
}

QStringList readProcCmdline(qint64 pid) {
    const auto data = readProcBytes(u"/proc/%1/cmdline"_s.arg(pid));
    if (data.isEmpty()) {
        return {};
    }

    QStringList args;
    const auto rawArgs = data.split('\0');
    args.reserve(rawArgs.size());
    for (const auto& raw : rawArgs) {
        if (!raw.isEmpty()) {
            args.append(QString::fromUtf8(raw));
        }
    }
    return args;
}

QString readCgroupScope(qint64 pid) {
    const auto data = readProcBytes(u"/proc/%1/cgroup"_s.arg(pid));
    if (data.isEmpty()) {
        return {};
    }

    const auto text = QString::fromUtf8(data);
    const auto lines = text.split(u'\n', Qt::SkipEmptyParts);
    for (const auto& line : lines) {
        const qsizetype sep = line.indexOf(u"::"_s);
        if (sep < 0) {
            continue;
        }
        const auto path = line.mid(sep + 2).trimmed();
        const auto leaf = path.mid(path.lastIndexOf(u'/') + 1);
        // Only match dedicated app/window scopes, never shared session or init scopes.
        if (leaf.endsWith(u".scope"_s) && leaf != u"init.scope"_s && !leaf.startsWith(u"session-"_s)) {
            return path;
        }
    }
    return {};
}

QSet<QString> readPipeInodes(qint64 pid) {
    QSet<QString> pipes;
    const QString fdDirPath = u"/proc/%1/fd"_s.arg(pid);
    const QDir fdDir(fdDirPath);
    const auto entries = fdDir.entryList(QDir::AllEntries | QDir::NoDotAndDotDot);
    char buf[256];

    for (const auto& entry : entries) {
        const QByteArray targetPath = (fdDirPath + u'/' + entry).toUtf8();
        const ssize_t len = ::readlink(targetPath.constData(), buf, sizeof(buf) - 1);
        if (len <= 0) {
            continue;
        }
        const QByteArrayView view(buf, static_cast<qsizetype>(len));
        if (view.startsWith("pipe:[")) {
            pipes.insert(QString::fromUtf8(view));
        }
    }
    return pipes;
}

qint64 matchPipeWindow(
    qint64 procPid, const QList<qint64>& orderedPids, QHash<qint64, QSet<QString>>& windowPipesCache) {
    const auto procPipes = readPipeInodes(procPid);
    if (procPipes.isEmpty()) {
        return 0;
    }
    for (const qint64 wpid : orderedPids) {
        auto it = windowPipesCache.find(wpid);
        if (it == windowPipesCache.end()) {
            it = windowPipesCache.insert(wpid, readPipeInodes(wpid));
        }
        for (const auto& pipe : procPipes) {
            if (it.value().contains(pipe)) {
                return wpid;
            }
        }
    }
    return 0;
}

qint64 matchAncestorWindow(qint64 procPid, const QSet<qint64>& targetPids) {
    qint64 currentPid = procPid;
    for (int depth = 0; depth < 32 && currentPid > 1; ++depth) {
        if (targetPids.contains(currentPid)) {
            return currentPid;
        }
        qint64 parentPid = 0;
        quint64 dummyStart = 0;
        if (!readProcStat(currentPid, parentPid, dummyStart) || parentPid <= 1 || parentPid == currentPid) {
            break;
        }
        currentPid = parentPid;
    }
    return 0;
}

qint64 matchScopeWindow(qint64 procPid, const QList<qint64>& orderedPids, const QHash<qint64, QString>& windowScopes) {
    const QString scope = readCgroupScope(procPid);
    if (scope.isEmpty()) {
        return 0;
    }
    for (const qint64 wpid : orderedPids) {
        if (windowScopes.value(wpid) == scope) {
            return wpid;
        }
    }
    return 0;
}

qint64 matchWindowForPid(qint64 procPid, const QList<qint64>& orderedPids, const QSet<qint64>& targetPids,
    const QHash<qint64, QString>& windowScopes, QHash<qint64, QSet<QString>>& windowPipesCache) {
    // 1. Pipe FD match: exact when a terminal keeps a stdout pipe open to notify-send --wait.
    if (const qint64 matched = matchPipeWindow(procPid, orderedPids, windowPipesCache); matched > 0) {
        return matched;
    }

    // 2. PPID ancestor walk.
    if (const qint64 matched = matchAncestorWindow(procPid, targetPids); matched > 0) {
        return matched;
    }

    // 3. Dedicated systemd .scope match (terminals double-fork notify-send inside their app scope).
    return matchScopeWindow(procPid, orderedPids, windowScopes);
}

QList<qint64> toPositivePidList(const QVariantList& values) {
    QList<qint64> pids;
    QSet<qint64> seen;
    for (const auto& value : values) {
        bool ok = false;
        const qint64 pid = value.toLongLong(&ok);
        if (ok && pid > 0 && !seen.contains(pid)) {
            pids.append(pid);
            seen.insert(pid);
        }
    }
    return pids;
}

QSet<qint64> toPositivePidSet(const QVariantList& values) {
    QSet<qint64> pids;
    for (const auto& value : values) {
        bool ok = false;
        const qint64 pid = value.toLongLong(&ok);
        if (ok && pid > 0) {
            pids.insert(pid);
        }
    }
    return pids;
}

QHash<qint64, QString> readWindowScopes(const QList<qint64>& pids) {
    QHash<qint64, QString> scopes;
    for (const qint64 pid : pids) {
        const QString scope = readCgroupScope(pid);
        if (!scope.isEmpty()) {
            scopes.insert(pid, scope);
        }
    }
    return scopes;
}

struct NotifierCandidate {
    qint64 pid = 0;
    int score = 0;
    quint64 startTime = 0;
};

bool readNotifierCandidate(qint64 pid, const QString& appName, const QString& summary, NotifierCandidate& out) {
    const QString comm = readProcComm(pid);
    if (comm != u"notify-send"_s && comm != u"fyi"_s) {
        return false;
    }

    const QStringList args = readProcCmdline(pid);
    if (args.isEmpty()) {
        return false;
    }

    int score = 1;
    if (!summary.isEmpty()) {
        if (args.contains(summary)) {
            score += 10;
        } else if (args.join(u' ').contains(summary)) {
            score += 4;
        } else {
            return false;
        }
    }
    if (!appName.isEmpty() && args.contains(appName)) {
        score += 5;
    }

    qint64 parentPid = 0;
    quint64 startTime = 0;
    if (!readProcStat(pid, parentPid, startTime)) {
        return false;
    }

    out = NotifierCandidate{ .pid = pid, .score = score, .startTime = startTime };
    return true;
}

QList<NotifierCandidate> collectNotifierCandidates(
    const QSet<qint64>& excludedPids, const QString& appName, const QString& summary) {
    QList<NotifierCandidate> candidates;
    const uint uid = static_cast<uint>(::getuid());
    const auto procEntries = QDir(u"/proc"_s).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot);

    for (const auto& info : procEntries) {
        bool ok = false;
        const qint64 pid = info.fileName().toLongLong(&ok);
        if (!ok || pid <= 0 || excludedPids.contains(pid) || info.ownerId() != uid) {
            continue;
        }
        NotifierCandidate candidate;
        if (readNotifierCandidate(pid, appName, summary, candidate)) {
            candidates.append(candidate);
        }
    }
    return candidates;
}

bool processMatchesWanted(qint64 pid, const QString& comm, const QSet<QString>& wanted) {
    if (wanted.contains(comm.toLower())) {
        return true;
    }
    if (comm.size() < 15) {
        return false;
    }
    const auto args = readProcCmdline(pid);
    if (args.isEmpty()) {
        return false;
    }
    const QString exeName = QFileInfo(args.first()).fileName().toLower();
    return wanted.contains(exeName);
}

void collectDescendantProcesses(
    uint uid, const QSet<QString>& wanted, QHash<qint64, qint64>& parentPids, QList<qint64>& matchingProcs) {
    const auto procEntries = QDir(u"/proc"_s).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const auto& info : procEntries) {
        bool ok = false;
        const qint64 pid = info.fileName().toLongLong(&ok);
        if (!ok || pid <= 0 || info.ownerId() != uid) {
            continue;
        }

        qint64 parentPid = 0;
        quint64 dummyStart = 0;
        QString comm;
        if (!readProcStat(pid, parentPid, dummyStart, &comm)) {
            continue;
        }
        parentPids.insert(pid, parentPid);
        if (processMatchesWanted(pid, comm, wanted)) {
            matchingProcs.append(pid);
        }
    }
}

qint64 targetAncestorOf(qint64 procPid, const QSet<qint64>& targetPids, const QHash<qint64, qint64>& parentPids) {
    qint64 currentPid = procPid;
    for (int depth = 0; depth < 32 && currentPid > 1; ++depth) {
        if (targetPids.contains(currentPid)) {
            return currentPid;
        }
        const qint64 parentPid = parentPids.value(currentPid, 0);
        if (parentPid <= 1 || parentPid == currentPid) {
            return 0;
        }
        currentPid = parentPid;
    }
    return 0;
}

} // namespace

// NOLINTNEXTLINE(readability-convert-member-functions-to-static)
QVariantMap HyprExtras::resolveNotificationSource(const QVariantList& windowPids, const QString& appName,
    const QString& summary, qint64 hintPid, const QVariantList& excludedNotifierPids) {
    const auto orderedPids = toPositivePidList(windowPids);
    if (orderedPids.isEmpty()) {
        return {};
    }

    QSet<qint64> targetPids;
    for (const qint64 pid : orderedPids) {
        targetPids.insert(pid);
    }
    const auto excludedPids = toPositivePidSet(excludedNotifierPids);
    const auto windowScopes = readWindowScopes(orderedPids);
    QHash<qint64, QSet<QString>> windowPipesCache;

    if (hintPid > 0) {
        const qint64 matched = matchWindowForPid(hintPid, orderedPids, targetPids, windowScopes, windowPipesCache);
        if (matched > 0) {
            return {
                { u"windowPid"_s, matched },
                { u"notifierPid"_s, 0 },
            };
        }
    }

    auto candidates = collectNotifierCandidates(excludedPids, appName, summary);
    std::ranges::sort(candidates, [](const NotifierCandidate& a, const NotifierCandidate& b) {
        if (a.score != b.score) {
            return a.score > b.score;
        }
        if (a.startTime != b.startTime) {
            return a.startTime > b.startTime;
        }
        return a.pid > b.pid;
    });

    for (const auto& cand : std::as_const(candidates)) {
        const qint64 matched = matchWindowForPid(cand.pid, orderedPids, targetPids, windowScopes, windowPipesCache);
        if (matched > 0) {
            return {
                { u"windowPid"_s, matched },
                { u"notifierPid"_s, cand.pid },
            };
        }
    }

    return {};
}

// NOLINTNEXTLINE(readability-convert-member-functions-to-static)
qint64 HyprExtras::findWindowByDescendantProcess(const QVariantList& windowPids, const QStringList& processNames) {
    const auto orderedPids = toPositivePidList(windowPids);
    QSet<QString> wanted;
    for (const auto& name : processNames) {
        const QString trimmed = name.trimmed().toLower();
        if (!trimmed.isEmpty()) {
            wanted.insert(trimmed);
        }
    }
    if (orderedPids.isEmpty() || wanted.isEmpty()) {
        return 0;
    }

    QSet<qint64> targetPids;
    for (const qint64 pid : orderedPids) {
        targetPids.insert(pid);
    }

    QHash<qint64, qint64> parentPids;
    QList<qint64> matchingProcs;
    collectDescendantProcesses(static_cast<uint>(::getuid()), wanted, parentPids, matchingProcs);

    QSet<qint64> matchedWindows;
    for (const qint64 procPid : std::as_const(matchingProcs)) {
        if (const qint64 matched = targetAncestorOf(procPid, targetPids, parentPids); matched > 0) {
            matchedWindows.insert(matched);
        }
    }

    for (const qint64 wpid : orderedPids) {
        if (matchedWindows.contains(wpid)) {
            return wpid;
        }
    }
    return 0;
}

} // namespace aether::shell::services::hypr
