#pragma once

#include <qobject.h>
#include <qsavefile.h>
#include <qtcpsocket.h>

#include <memory>

#include "QuickShareCrypto.hpp"
#include "wire_format.pb.h"

class QTimer;

namespace aether::services {

class QuickShareConnection : public QObject {
    Q_OBJECT

public:
    enum State : quint8 {
        Disconnected,
        Connecting,
        OfflineFrameExchange,
        Ukey2Handshake,
        PostHandshake,
        PairedKeyExchange,
        ConnectionAccepted,
        Transferring,
    };

    explicit QuickShareConnection(QTcpSocket* socket, QObject* parent = nullptr);
    explicit QuickShareConnection(const QString& host, int port, QObject* parent = nullptr);
    ~QuickShareConnection() override;

    void sendFile(const QString& filePath);
    void acceptTransfer();
    void rejectTransfer();
    void abort();

    [[nodiscard]] QString incomingFileName() const { return m_incomingFileName; }

    [[nodiscard]] QString incomingSavePath() const { return m_incomingSavePath; }

    [[nodiscard]] QString deviceName() const { return m_deviceName; }

signals:
    void stateChanged(State newState);
    void transferRequested(const QString& fileName, qint64 fileSize);
    void pinCodeReady(const QString& pinCode);
    void transferProgress(qint64 bytesSent, qint64 bytesTotal);
    void transferFinished(bool success);

private slots:
    void onReadyRead();
    void onDisconnected();
    void onError(QAbstractSocket::SocketError socketError);

private:
    void handleOfflineFrame(const QByteArray& data);
    void handleUkey2(const QByteArray& data);
    void handlePostHandshake(const QByteArray& data);
    void handleEncryptedFrame(const QByteArray& data);
    void handlePayloadTransfer(const QByteArray& plaintext);
    void sendOutgoingFile();
    void handleSharingFrame(const sharing::nearby::Frame& frame);
    void handleIncomingFileChunk(const QByteArray& chunkBody, qint64 offset, qint32 flags);
    void cancelIncomingFile();
    void finishTransfer(bool success);
    void startTimeout();

    QByteArray wrapInSecureMessage(const QByteArray& offlineFrameData);
    QByteArray unwrapSecureMessage(const QByteArray& secureMessageData);
    void sendEncryptedSharingFrame(sharing::nearby::V1Frame::FrameType type);
    void sendEncryptedSharingFrame(const sharing::nearby::Frame& frame);
    void encryptAndSendOfflineFrameBytes(const QByteArray& offlineFrameData);

    QTcpSocket* m_socket;
    State m_state = Disconnected;
    QTimer* m_timeout = nullptr;
    bool m_finished = false;
    int m_sendSeq = 1;
    int m_recvSeq = 0;
    bool m_hasRecvSeq = false;
    QuickShareCrypto m_crypto;
    QByteArray m_buffer;

    QString m_incomingFileName;
    qint64 m_incomingFileSize = 0;
    QString m_deviceName;

    qint64 m_outgoingFilePayloadId = 0;
    QString m_outgoingFilePath;
    qint64 m_outgoingFileSize = 0;

    QMap<qint64, QByteArray> m_payloadBuffers;
    QMap<qint64, qint64> m_payloadTotalSizes;
    bool m_incomingRequested = false;

    std::unique_ptr<QSaveFile> m_incomingFile;
    QString m_incomingSavePath;
    bool m_incomingReserved = false;
    qint64 m_incomingBytes = 0;
    bool m_fileTransferActive = false;
};

} // namespace aether::services
