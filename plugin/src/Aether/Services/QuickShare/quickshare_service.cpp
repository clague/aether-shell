#include "quickshare_service.hpp"

#include <qdebug.h>
#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qjsonarray.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qsavefile.h>
#include <qstandardpaths.h>
#include <qsysinfo.h>
#include <qtimer.h>

#include <algorithm>

using Qt::StringLiterals::operator""_s;

namespace aether::services {

using Qt::StringLiterals::operator""_s;

namespace {

QString historyPath() {
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/aether/quickshare_history.json"_s;
}

} // namespace

QuickShareService::QuickShareService(QObject* parent)
    : QObject(parent)
    , m_discovery(new QuickShareDiscovery(this))
    , m_bleAdvertiser(new QuickShareBleAdvertiser(this))
    , m_bleScanner(new QuickShareBleScanner(this))
    , m_server(new QTcpServer(this)) {

    connect(m_discovery, &QuickShareDiscovery::deviceFound, this, &QuickShareService::onDeviceFound);
    connect(m_discovery, &QuickShareDiscovery::deviceLost, this, &QuickShareService::onDeviceLost);

    connect(m_bleScanner, &QuickShareBleScanner::deviceFound, this, [this](const QString&, const QByteArray&) {
        m_discovery->triggerTemporaryAdvertising(QSysInfo::machineHostName(), m_server->serverPort());
    });

    connect(m_server, &QTcpServer::newConnection, this, &QuickShareService::onNewConnection);

    loadHistory();
}

QuickShareService::~QuickShareService() {
    saveHistory();
}

bool QuickShareService::isEnabled() const {
    return m_isEnabled;
}

void QuickShareService::setEnabled(bool enabled) {
    if (m_isEnabled == enabled)
        return;

    if (enabled) {
        if (!m_discovery->startDiscovery()) {
            emit errorOccurred(u"Avahi daemon is not running. Please start avahi-daemon to use Quick Share."_s);
            return;
        }
        m_isEnabled = true;
        emit isEnabledChanged();

        if (!m_server->isListening()) {
            m_server->listen(QHostAddress::Any, 0); // Bind to any available port
        }

        m_bleScanner->startScanning();
    } else {
        m_isEnabled = false;
        emit isEnabledChanged();
        m_discovery->stopDiscovery();
        m_bleScanner->stopScanning();
        m_server->close();
        setVisible(false);

        if (m_pendingIncomingConnection) {
            auto* pending = m_pendingIncomingConnection;
            m_pendingIncomingConnection = nullptr;
            pending->abort();
            pending->deleteLater();
        }
        const auto active = m_activeConnections;
        for (auto* conn : active)
            conn->abort();
    }
}

bool QuickShareService::isVisible() const {
    return m_isVisible;
}

void QuickShareService::setVisible(bool visible) {
    if (m_isVisible == visible)
        return;

    if (visible && m_isEnabled) {
        if (!m_discovery->advertise(QSysInfo::machineHostName(), m_server->serverPort())) {
            emit errorOccurred(u"Failed to advertise Quick Share. Avahi daemon might not be running."_s);
            return;
        }
        m_isVisible = true;
        emit isVisibleChanged();
    } else {
        m_isVisible = false;
        emit isVisibleChanged();
        m_discovery->stopAdvertising();
    }
}

QVariantList QuickShareService::nearbyDevices() const {
    QVariantList list;
    for (const auto& dev : m_devices) {
        QVariantMap map;
        map[u"id"_s] = dev.id;
        map[u"name"_s] = dev.name;
        map[u"address"_s] = dev.address;
        list.append(map);
    }
    return list;
}

QVariantList QuickShareService::transferHistory() const {
    return m_transferHistory;
}

void QuickShareService::sendFile(const QString& deviceId, const QString& filePath) {
    auto const it = std::ranges::find_if(m_devices, [&](const QuickShareDevice& d) {
        return d.id == deviceId;
    });
    if (it == m_devices.end())
        return;

    auto* conn = new QuickShareConnection(it->address, it->port, this);
    m_activeConnections.append(conn);

    connect(conn, &QuickShareConnection::transferProgress, this, [this, deviceId](qint64 sent, qint64 total) {
        emit transferProgress(deviceId, sent, total);
    });

    connect(conn, &QuickShareConnection::transferFinished, this, [this, conn, deviceId, filePath](bool success) {
        emit transferFinished(deviceId, success);

        if (success) {
            QVariantMap entry;
            entry[u"fileName"_s] = QFileInfo(filePath).fileName();
            entry[u"filePath"_s] = filePath;
            entry[u"timestamp"_s] = QDateTime::currentSecsSinceEpoch();
            entry[u"direction"_s] = u"sent"_s;
            entry[u"deviceName"_s] = deviceId;
            m_transferHistory.prepend(entry);
            emit transferHistoryChanged();
            saveHistory();
        }

        m_activeConnections.removeOne(conn);
        QTimer::singleShot(2000, conn, &QObject::deleteLater);
    });

    // We send file once handshake completes
    connect(conn, &QuickShareConnection::stateChanged, this, [conn, filePath](QuickShareConnection::State state) {
        if (state == QuickShareConnection::ConnectionAccepted) {
            conn->sendFile(filePath);
        }
    });
}

void QuickShareService::acceptIncomingTransfer() {
    if (m_pendingIncomingConnection) {
        m_pendingIncomingConnection->acceptTransfer();
    }
}

void QuickShareService::rejectIncomingTransfer() {
    auto* conn = m_pendingIncomingConnection;
    if (!conn)
        return;
    conn->rejectTransfer();
    if (m_pendingIncomingConnection == conn) {
        m_pendingIncomingConnection = nullptr;
        conn->deleteLater();
        emit transferFinished(u"incoming"_s, false);
    }
}

void QuickShareService::clearHistory() {
    m_transferHistory.clear();
    emit transferHistoryChanged();
    saveHistory();
}

void QuickShareService::onDeviceFound(const QuickShareDevice& device) {
    if (device.name == QSysInfo::machineHostName())
        return;

    auto const it = std::ranges::find_if(m_devices, [&](const QuickShareDevice& d) {
        return d.id == device.id;
    });
    if (it == m_devices.end()) {
        m_devices.append(device);
        emit nearbyDevicesChanged();
    }
}

void QuickShareService::onDeviceLost(const QString& deviceId) {
    auto const it = std::ranges::find_if(m_devices, [&](const QuickShareDevice& d) {
        return d.id == deviceId;
    });
    if (it != m_devices.end()) {
        m_devices.erase(it);
        emit nearbyDevicesChanged();
    }
}

void QuickShareService::onNewConnection() {
    QTcpSocket* socket = m_server->nextPendingConnection();
    if (!socket)
        return;
    if (m_pendingIncomingConnection) {
        qWarning() << "Ignoring an incoming Quick Share connection while another is pending";
        socket->close();
        socket->deleteLater();
        return;
    }

    auto* conn = new QuickShareConnection(socket, this);
    m_pendingIncomingConnection = conn;

    connect(
        conn, &QuickShareConnection::transferRequested, this, [this, conn](const QString& fileName, qint64 fileSize) {
            emit incomingTransferRequested(
                conn->deviceName().isEmpty() ? u"Nearby Device"_s : conn->deviceName(), fileName, fileSize);
        });
    connect(conn, &QuickShareConnection::pinCodeReady, this, [this](const QString& pinCode) {
        emit incomingTransferPinReady(pinCode);
    });

    connect(conn, &QuickShareConnection::transferFinished, this, [this, conn](bool success) {
        if (success && !conn->incomingSavePath().isEmpty()) {
            const QString filePath = conn->incomingSavePath();
            QVariantMap entry;
            entry[u"fileName"_s] = QFileInfo(filePath).fileName();
            entry[u"filePath"_s] = filePath;
            entry[u"timestamp"_s] = QDateTime::currentSecsSinceEpoch();
            entry[u"direction"_s] = u"received"_s;
            entry[u"deviceName"_s] = conn->deviceName().isEmpty() ? u"Nearby Device"_s : conn->deviceName();
            m_transferHistory.prepend(entry);
            emit transferHistoryChanged();
            saveHistory();
        }
        emit transferFinished(u"incoming"_s, success);

        if (m_pendingIncomingConnection == conn)
            m_pendingIncomingConnection = nullptr;
        conn->deleteLater();
    });
}

void QuickShareService::removeHistoryEntry(int index) {
    if (index >= 0 && index < m_transferHistory.size()) {
        m_transferHistory.removeAt(index);
        emit transferHistoryChanged();
        saveHistory();
    }
}

void QuickShareService::startBleWakeupBroadcast() {
    if (m_bleAdvertiser) {
        m_bleAdvertiser->startAdvertising();
    }
}

void QuickShareService::stopBleWakeupBroadcast() {
    if (m_bleAdvertiser) {
        m_bleAdvertiser->stopAdvertising();
    }
}

void QuickShareService::loadHistory() {
    QFile file(historyPath());
    if (!file.open(QIODevice::ReadOnly)) {
        return;
    }
    QJsonDocument const doc = QJsonDocument::fromJson(file.readAll());
    if (doc.isArray()) {
        m_transferHistory = doc.array().toVariantList();
    }
}

void QuickShareService::saveHistory() {
    const QString path = historyPath();
    if (!QDir().mkpath(QFileInfo(path).absolutePath())) {
        qWarning() << "Could not create Quick Share history directory";
        return;
    }

    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly)) {
        qWarning() << "Could not open Quick Share history for writing";
        return;
    }

    QJsonArray const arr = QJsonArray::fromVariantList(m_transferHistory);
    QJsonDocument const doc(arr);
    file.write(doc.toJson());
    if (!file.commit()) {
        qWarning() << "Could not save Quick Share history";
        return;
    }
    QFile::setPermissions(path, QFileDevice::ReadOwner | QFileDevice::WriteOwner);
}

} // namespace aether::services
