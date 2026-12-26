#include "sessionmanager.hpp"

#include <qdbusconnection.h>
#include <qdbuserror.h>
#include <qdbusmessage.h>
#include <qdbuspendingcall.h>
#include <qdbuspendingreply.h>
#include <qdbusreply.h>
#include <qloggingcategory.h>
#include <qprocess.h>

#include <utility>

#include "core/toaster.hpp"
#include "util/i18n.hpp"

namespace {

Q_LOGGING_CATEGORY(lcSessionManager, "aether.services.sessionmanager", QtInfoMsg)

} // namespace

namespace aether::shell::services {

using Qt::StringLiterals::operator""_s;
using util::i18n::mark;

namespace {

const QString k_loginService = u"org.freedesktop.login1"_s;
const QString k_loginPath = u"/org/freedesktop/login1"_s;
const QString k_loginIface = u"org.freedesktop.login1.Manager"_s;
const QString k_sessionIface = u"org.freedesktop.login1.Session"_s;

} // namespace

SessionManager::SessionManager(QObject* parent)
    : QObject(parent) {
    auto bus = getSystemBus();
    if (!bus)
        return;

    bool ok = bus->connect(
        k_loginService, k_loginPath, k_loginIface, u"PrepareForSleep"_s, this, SLOT(handlePrepareForSleep(bool)));
    if (!ok)
        qCWarning(lcSessionManager) << "Failed to connect to PrepareForSleep signal:" << bus->lastError().message();

    auto sessionMsg = QDBusMessage::createMethodCall(k_loginService, k_loginPath, k_loginIface, u"GetSession"_s);
    sessionMsg.setArguments({ u"auto"_s });
    const QDBusReply<QDBusObjectPath> sessionReply = bus->call(sessionMsg);
    if (!sessionReply.isValid()) {
        qCWarning(lcSessionManager) << "Failed to get session path:" << sessionReply.error().message();
        return;
    }
    m_sessionPath = sessionReply.value().path();

    ok = bus->connect(k_loginService, m_sessionPath, k_sessionIface, u"Lock"_s, this, SLOT(handleLockRequested()));
    if (!ok)
        qCWarning(lcSessionManager) << "Failed to connect to Lock signal:" << bus->lastError().message();

    ok = bus->connect(k_loginService, m_sessionPath, k_sessionIface, u"Unlock"_s, this, SLOT(handleUnlockRequested()));
    if (!ok)
        qCWarning(lcSessionManager) << "Failed to connect to Unlock signal:" << bus->lastError().message();
}

bool SessionManager::locked() const {
    return m_locked;
}

void SessionManager::setLocked(bool locked) {
    if (m_locked == locked)
        return;

    m_locked = locked;
    emit lockedChanged();
}

bool SessionManager::lidInhibited() const {
    return m_lidInhibitorFd.isValid();
}

void SessionManager::setLidInhibited(bool inhibit) {
    if (inhibit == m_lidInhibitorFd.isValid())
        return;

    if (inhibit) {
        if (auto fd = acquireInhibitor(u"handle-lid-switch:sleep:idle"_s, u"Keep awake with lid closed"_s, u"block"_s);
            fd && fd->isValid()) {
            m_lidInhibitorFd = std::move(*fd);
            emit lidInhibitedChanged();
        }
    } else {
        m_lidInhibitorFd = QDBusUnixFileDescriptor();
        emit lidInhibitedChanged();
    }
}

bool SessionManager::exec(const QStringList& command) {
    if (command.isEmpty()) {
        return false;
    }

    static const QHash<QString, void (SessionManager::*)()> k_cmds = {
        { u"logout"_s, &SessionManager::logout },
        { u"suspend"_s, &SessionManager::suspend },
        { u"suspendthenhibernate"_s, &SessionManager::suspendThenHibernate },
        { u"hibernate"_s, &SessionManager::hibernate },
        { u"poweroff"_s, &SessionManager::poweroff },
        { u"reboot"_s, &SessionManager::reboot },
    };

    auto cmd = command.first();
    // Alias systemctl and loginctl to raw dbus calls (only match exact command)
    if ((cmd == u"systemctl"_s || cmd == u"loginctl"_s) && command.size() == 2)
        cmd = command.at(1);
    if (cmd == u"loginctl"_s && command.size() == 3 && command.at(1) == u"terminate-user"_s && command.at(2).isEmpty())
        cmd = u"logout"_s; // Manual alias `loginctl terminate-user ''` -> logout

    // Normalise command
    cmd = cmd.remove(u'-').remove(u'_').toLower();

    const auto methodPtr = k_cmds.value(cmd, nullptr);
    if (methodPtr) {
        (this->*methodPtr)();
        return true;
    }

    return false;
}

void SessionManager::logout() {
    // SDDM 0.21's X11 greeter often fails to come back when a Wayland session is
    // terminated through logind: the greeter's X server keeps the stale VT and the
    // next greeter has no input. uwsm stops the whole session envelope and hands the
    // VT back cleanly; fall back to login1 when the session is not uwsm-managed.
    if (qEnvironmentVariableIsSet("UWSM_WAIT_VARNAMES")) {
        if (QProcess::startDetached(u"uwsm"_s, QStringList{ u"stop"_s })) {
            qCInfo(lcSessionManager) << "Logging out through uwsm";
            return;
        }
        qCWarning(lcSessionManager) << "uwsm stop failed to start; falling back to login1";
    }

    callSession(u"Terminate"_s);
}

void SessionManager::suspend() {
    callManager(u"Suspend"_s);
}

void SessionManager::suspendThenHibernate() {
    if (queryHibernateAvailable()) {
        callManager(u"SuspendThenHibernate"_s);
    } else {
        // Fall back to suspend when no hibernate
        qCInfo(lcSessionManager) << "SuspendThenHibernate unavailable, falling back to suspend";
        callManager(u"Suspend"_s);
    }
}

void SessionManager::hibernate() {
    if (queryHibernateAvailable()) {
        callManager(u"Hibernate"_s);
    } else {
        qCWarning(lcSessionManager) << "Hibernate unavailable, ignoring hibernate request";

        Toaster::instance()->toast(mark(u"Hibernate failed"_s), mark(u"Enable hibernation to use this feature."_s),
            u"warning"_s, Toast::Type::Warning);
    }
}

void SessionManager::poweroff() {
    callManager(u"PowerOff"_s);
}

void SessionManager::reboot() {
    callManager(u"Reboot"_s);
}

std::optional<QDBusConnection> SessionManager::getSystemBus() {
    auto bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        qCWarning(lcSessionManager) << "Failed to connect to system bus:" << bus.lastError().message();
        return std::nullopt;
    }
    return bus;
}

bool SessionManager::queryHibernateAvailable() {
    auto bus = getSystemBus();
    if (!bus)
        return false;

    const auto hibernateMsg =
        QDBusMessage::createMethodCall(k_loginService, k_loginPath, k_loginIface, u"CanHibernate"_s);
    const QDBusReply<QString> hibernateReply = bus->call(hibernateMsg);
    if (!hibernateReply.isValid()) {
        qCWarning(lcSessionManager) << "Failed to query hibernate support:" << hibernateReply.error().message();
    } else {
        const auto state = hibernateReply.value();
        return state == u"yes"_s || state == u"challenge"_s;
    }

    return false;
}

void SessionManager::call(const QString& path, const QString& iface, const QString& method, const QVariantList& args) {
    auto bus = getSystemBus();
    if (!bus)
        return;

    auto msg = QDBusMessage::createMethodCall(k_loginService, path, iface, method);
    msg.setArguments(args);

    const auto* watcher = new QDBusPendingCallWatcher(bus->asyncCall(msg), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [method](QDBusPendingCallWatcher* self) {
        const QDBusPendingReply<> reply = *self;
        if (reply.isError())
            qCWarning(lcSessionManager) << "Call to" << method << "failed:" << reply.error().message();
        self->deleteLater();
    });
    // The watcher is parented to `this` and calls deleteLater on itself, neither of which
    // the analyzer models, so it reports a leak at end of scope. That is why this sits
    // immediately above the closing brace rather than next to the `new`: the diagnostic is
    // reported there. Anything inserted between the two detaches it silently (trap T24).
    // NOLINTNEXTLINE(clang-analyzer-cplusplus.NewDeleteLeaks)
}

std::optional<QDBusUnixFileDescriptor> SessionManager::acquireInhibitor(
    const QString& what, const QString& why, const QString& mode) {
    auto bus = getSystemBus();
    if (!bus)
        return std::nullopt;

    auto msg = QDBusMessage::createMethodCall(k_loginService, k_loginPath, k_loginIface, u"Inhibit"_s);
    msg.setArguments({ what, u"aether"_s, why, mode });

    const QDBusReply<QDBusUnixFileDescriptor> reply = bus->call(msg);
    if (!reply.isValid()) {
        qCWarning(lcSessionManager) << "Failed to acquire" << mode << "inhibitor for" << what << ":"
                                    << reply.error().message();
        return std::nullopt;
    }

    return reply.value();
}

void SessionManager::callManager(const QString& method) {
    call(k_loginPath, k_loginIface, method, { /* interactive = */ true });
}

void SessionManager::callSession(const QString& method) {
    if (m_sessionPath.isEmpty()) {
        qCWarning(lcSessionManager) << "Cannot call" << method << "- no session path";
        return;
    }

    call(m_sessionPath, k_sessionIface, method);
}

void SessionManager::handlePrepareForSleep(bool sleep) {
    if (sleep) {
        emit aboutToSleep();
    } else {
        emit resumed();
    }
}

void SessionManager::handleLockRequested() {
    emit lockRequested();
}

void SessionManager::handleUnlockRequested() {
    emit unlockRequested();
}

} // namespace aether::shell::services
