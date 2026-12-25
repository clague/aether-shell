#include "QuickShareConnection.hpp"

#include <qloggingcategory.h>

#include "filepaths.hpp"

namespace {

Q_LOGGING_CATEGORY(lcQuickShareConn, "aether.quickshare.connection", QtInfoMsg)

} // namespace

#include <qdebug.h>
#include <qdir.h>
#include <qendian.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qmimedatabase.h>
#include <qmimetype.h>
#include <qrandom.h>
#include <qsysinfo.h>
#include <qtimer.h>

#include <openssl/crypto.h>
#include <openssl/hmac.h>
#include <openssl/rand.h>

#include <string>

#include "device_to_device_messages.pb.h"
#include "offline_wire_formats.pb.h"
#include "securegcm.pb.h"
#include "securemessage.pb.h"
#include "ukey.pb.h"
#include "wire_format.pb.h"

using Qt::StringLiterals::operator""_s;

namespace aether::services {

using Qt::StringLiterals::operator""_s;

namespace {

constexpr quint32 k_maxFrameSize = 4 * 1024 * 1024;
constexpr qsizetype k_maxPayloadBytes = 4LL * 1024 * 1024;
constexpr int k_maxPayloadBuffers = 4;

void writeLengthPrefixed(QTcpSocket* socket, const QByteArray& data) {
    uint32_t length = qToBigEndian(static_cast<uint32_t>(data.size()));
    socket->write(reinterpret_cast<const char*>(&length), 4);
    socket->write(data);
}

// One PAYLOAD_TRANSFER frame carrying a file chunk. The data chunks and the final empty
// chunk differed only in offset, body and flags -- every other field was written out twice,
// verbatim, forty lines apart. `flags` is a bit set in which 1 means LAST_CHUNK.
// `flags` is qint32 rather than an unsigned type because that is what the generated
// set_flags takes; anything wider trips -Wsign-conversion, which CI builds with -Werror.
QByteArray fileChunkFrame(qint64 payloadId, qint64 totalSize, const std::string& fileName, qint64 offset,
    const QByteArray& body, qint32 flags) {
    location::nearby::connections::PayloadTransferFrame transfer;

    auto* header = transfer.mutable_payload_header();
    header->set_id(payloadId);
    header->set_type(location::nearby::connections::PayloadTransferFrame::PayloadHeader::FILE);
    header->set_total_size(totalSize);
    header->set_is_sensitive(false);
    header->set_file_name(fileName);

    transfer.set_packet_type(location::nearby::connections::PayloadTransferFrame::DATA);
    auto* chunk = transfer.mutable_payload_chunk();
    chunk->set_offset(offset);
    chunk->set_flags(flags);
    chunk->set_body(body.constData(), static_cast<size_t>(body.size()));

    location::nearby::connections::OfflineFrame offline;
    offline.set_version(location::nearby::connections::OfflineFrame::V1);
    auto* v1 = offline.mutable_v1();
    v1->set_type(location::nearby::connections::V1Frame::PAYLOAD_TRANSFER);
    *v1->mutable_payload_transfer() = transfer;

    QByteArray out(static_cast<qsizetype>(offline.ByteSizeLong()), '\0');
    if (!offline.SerializeToArray(out.data(), static_cast<int>(out.size()))) {
        qCWarning(lcQuickShareConn, "Failed to serialise a file chunk frame");
        return {};
    }
    return out;
}

QByteArray disconnectionFrame() {
    location::nearby::connections::OfflineFrame offline;
    offline.set_version(location::nearby::connections::OfflineFrame::V1);
    auto* v1 = offline.mutable_v1();
    v1->set_type(location::nearby::connections::V1Frame::DISCONNECTION);
    v1->mutable_disconnection(); // present but empty, which is the whole message

    QByteArray out(static_cast<qsizetype>(offline.ByteSizeLong()), '\0');
    if (!offline.SerializeToArray(out.data(), static_cast<int>(out.size()))) {
        qCWarning(lcQuickShareConn, "Failed to serialise a disconnection frame");
        return {};
    }
    return out;
}

} // namespace

QuickShareConnection::QuickShareConnection(QTcpSocket* socket, QObject* parent)
    : QObject(parent)
    , m_socket(socket)
    , m_state(OfflineFrameExchange) {
    m_crypto.initServer();

    connect(m_socket, &QTcpSocket::readyRead, this, &QuickShareConnection::onReadyRead);
    connect(m_socket, &QTcpSocket::disconnected, this, &QuickShareConnection::onDisconnected);
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    connect(m_socket, &QTcpSocket::errorOccurred, this, &QuickShareConnection::onError);
#else
    connect(m_socket, QOverload<QAbstractSocket::SocketError>::of(&QTcpSocket::error), this,
        &QuickShareConnection::onError);
#endif

    startTimeout();
}

QuickShareConnection::QuickShareConnection(const QString& host, int port, QObject* parent)
    : QObject(parent)
    , m_socket(new QTcpSocket(this))
    , m_state(Connecting) {
    m_crypto.initClient();

    connect(m_socket, &QTcpSocket::readyRead, this, &QuickShareConnection::onReadyRead);
    connect(m_socket, &QTcpSocket::disconnected, this, &QuickShareConnection::onDisconnected);
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    connect(m_socket, &QTcpSocket::errorOccurred, this, &QuickShareConnection::onError);
#else
    connect(m_socket, QOverload<QAbstractSocket::SocketError>::of(&QTcpSocket::error), this,
        &QuickShareConnection::onError);
#endif

    connect(m_socket, &QTcpSocket::connected, this, [this] {
        m_state = OfflineFrameExchange;
        emit stateChanged(m_state);

        location::nearby::connections::OfflineFrame frame;
        frame.set_version(location::nearby::connections::OfflineFrame::V1);
        auto* v1 = frame.mutable_v1();
        v1->set_type(location::nearby::connections::V1Frame::CONNECTION_REQUEST);
        auto* req = v1->mutable_connection_request();
        req->set_endpoint_id("ABCD");
        QString hostname = QSysInfo::machineHostName();
        if (hostname.isEmpty())
            hostname = u"AetherClient"_s;
        req->set_endpoint_name(hostname.toStdString());

        QByteArray endpointInfo;
        endpointInfo.append(static_cast<char>(0x3u << 1u)); // Laptop
        for (int i = 0; i < 16; i++) {
            endpointInfo.append(static_cast<char>(QRandomGenerator::global()->generate()));
        }
        QString deviceName = QSysInfo::machineHostName();
        if (deviceName.isEmpty())
            deviceName = u"AetherClient"_s;
        QByteArray nameBytes = deviceName.toUtf8();
        if (nameBytes.length() > 255)
            nameBytes.truncate(255);
        endpointInfo.append(static_cast<char>(nameBytes.length()));
        endpointInfo.append(nameBytes);

        req->set_endpoint_info(endpointInfo.constData(), endpointInfo.size());
        QByteArray request;
        request.resize(static_cast<qsizetype>(frame.ByteSizeLong()));
        (void)frame.SerializeToArray(request.data(), static_cast<int>(request.size()));

        writeLengthPrefixed(m_socket, request);

        m_state = Ukey2Handshake;
        writeLengthPrefixed(m_socket, m_crypto.generateClientInit());
    });

    m_socket->connectToHost(host, static_cast<quint16>(port));
    startTimeout();
}

QuickShareConnection::~QuickShareConnection() {
    if (m_socket->isOpen()) {
        m_socket->close();
    }
}

void QuickShareConnection::sendFile(const QString& filePath) {
    if (m_state != ConnectionAccepted)
        return;

    QFileInfo const fileInfo(filePath);
    if (!fileInfo.exists()) {
        qWarning() << u"QuickShareConnection: File to send does not exist:"_s << filePath;
        finishTransfer(false);
        return;
    }

    m_state = Transferring;
    emit stateChanged(m_state);
    if (m_timeout)
        m_timeout->stop();

    sharing::nearby::Frame frame;
    frame.set_version(sharing::nearby::Frame::V1);
    auto* v1 = frame.mutable_v1();
    v1->set_type(sharing::nearby::V1Frame::INTRODUCTION);

    auto* intro = v1->mutable_introduction();
    auto* fileMeta = intro->add_file_metadata();
    fileMeta->set_name(fileInfo.fileName().toStdString());

    QMimeDatabase const db;
    QMimeType const mimeType = db.mimeTypeForFile(fileInfo);
    QString mimeString = mimeType.name();
    if (mimeString.isEmpty())
        mimeString = u"application/octet-stream"_s;

    fileMeta->set_mime_type(mimeString.toStdString());
    if (mimeString.startsWith(u"image/"_s)) {
        fileMeta->set_type(sharing::nearby::FileMetadata::IMAGE);
    } else if (mimeString.startsWith(u"video/"_s)) {
        fileMeta->set_type(sharing::nearby::FileMetadata::VIDEO);
    } else if (mimeString.startsWith(u"audio/"_s)) {
        fileMeta->set_type(sharing::nearby::FileMetadata::AUDIO);
    } else {
        fileMeta->set_type(sharing::nearby::FileMetadata::UNKNOWN);
    }

    fileMeta->set_size(fileInfo.size());

    auto filePayloadId = static_cast<qint64>(QRandomGenerator::global()->generate64());
    filePayloadId = qAbs(filePayloadId);
    fileMeta->set_payload_id(filePayloadId);
    fileMeta->set_id(filePayloadId);

    m_outgoingFilePayloadId = filePayloadId;
    m_outgoingFilePath = filePath;
    m_outgoingFileSize = fileInfo.size();

    sendEncryptedSharingFrame(frame);
}

void QuickShareConnection::sendEncryptedSharingFrame(sharing::nearby::V1Frame::FrameType type) {
    sharing::nearby::Frame frame;
    frame.set_version(sharing::nearby::Frame::V1);
    auto* v1 = frame.mutable_v1();
    v1->set_type(type);

    if (type == sharing::nearby::V1Frame::PAIRED_KEY_RESULT) {
        v1->mutable_paired_key_result()->set_status(sharing::nearby::PairedKeyResultFrame::UNABLE);
    } else if (type == sharing::nearby::V1Frame::PAIRED_KEY_ENCRYPTION) {
        QByteArray secretIdHash(6, 0);
        QByteArray signedData(72, 0);
        RAND_bytes(reinterpret_cast<unsigned char*>(secretIdHash.data()), 6);
        RAND_bytes(reinterpret_cast<unsigned char*>(signedData.data()), 72);
        v1->mutable_paired_key_encryption()->set_secret_id_hash(secretIdHash.constData(), 6);
        v1->mutable_paired_key_encryption()->set_signed_data(signedData.constData(), 72);
    } else if (type == sharing::nearby::V1Frame::RESPONSE) {
        v1->mutable_connection_response()->set_status(sharing::nearby::ConnectionResponseFrame::ACCEPT);
    }

    sendEncryptedSharingFrame(frame);
}

void QuickShareConnection::sendEncryptedSharingFrame(const sharing::nearby::Frame& frame) {
    QByteArray frameData;
    frameData.resize(static_cast<qsizetype>(frame.ByteSizeLong()));
    (void)frame.SerializeToArray(frameData.data(), static_cast<int>(frameData.size()));

    auto const payloadId = static_cast<qint64>(QRandomGenerator::global()->generate64());
    qint64 const bodySize = frameData.size();

    location::nearby::connections::PayloadTransferFrame ptf1;
    auto* header1 = ptf1.mutable_payload_header();
    header1->set_id(payloadId);
    header1->set_type(location::nearby::connections::PayloadTransferFrame::PayloadHeader::BYTES);
    header1->set_total_size(bodySize);
    header1->set_is_sensitive(false);
    ptf1.set_packet_type(location::nearby::connections::PayloadTransferFrame::DATA);
    auto* chunk1 = ptf1.mutable_payload_chunk();
    chunk1->set_offset(0);
    chunk1->set_flags(0);
    chunk1->set_body(frameData.constData(), frameData.size());

    location::nearby::connections::OfflineFrame offline1;
    offline1.set_version(location::nearby::connections::OfflineFrame::V1);
    auto* v1a = offline1.mutable_v1();
    v1a->set_type(location::nearby::connections::V1Frame::PAYLOAD_TRANSFER);
    *v1a->mutable_payload_transfer() = std::move(ptf1);

    QByteArray out1;
    out1.resize(static_cast<qsizetype>(offline1.ByteSizeLong()));
    (void)offline1.SerializeToArray(out1.data(), static_cast<int>(out1.size()));
    encryptAndSendOfflineFrameBytes(out1);

    location::nearby::connections::PayloadTransferFrame ptf2;
    auto* header2 = ptf2.mutable_payload_header();
    header2->set_id(payloadId);
    header2->set_type(location::nearby::connections::PayloadTransferFrame::PayloadHeader::BYTES);
    header2->set_total_size(bodySize);
    header2->set_is_sensitive(false);
    ptf2.set_packet_type(location::nearby::connections::PayloadTransferFrame::DATA);
    auto* chunk2 = ptf2.mutable_payload_chunk();
    chunk2->set_offset(bodySize);
    chunk2->set_flags(1);
    chunk2->set_body("");

    location::nearby::connections::OfflineFrame offline2;
    offline2.set_version(location::nearby::connections::OfflineFrame::V1);
    auto* v1b = offline2.mutable_v1();
    v1b->set_type(location::nearby::connections::V1Frame::PAYLOAD_TRANSFER);
    *v1b->mutable_payload_transfer() = std::move(ptf2);

    QByteArray out2;
    out2.resize(static_cast<qsizetype>(offline2.ByteSizeLong()));
    (void)offline2.SerializeToArray(out2.data(), static_cast<int>(out2.size()));
    encryptAndSendOfflineFrameBytes(out2);
}

void QuickShareConnection::encryptAndSendOfflineFrameBytes(const QByteArray& offlineFrameData) {
    writeLengthPrefixed(m_socket, wrapInSecureMessage(offlineFrameData));
}

void QuickShareConnection::acceptTransfer() {
    if (m_state != ConnectionAccepted || !m_incomingRequested)
        return;

    sendEncryptedSharingFrame(sharing::nearby::V1Frame::RESPONSE);
    m_state = Transferring;
    emit stateChanged(m_state);
    if (m_timeout)
        m_timeout->stop();
}

void QuickShareConnection::rejectTransfer() {
    if (m_state != ConnectionAccepted)
        return;

    m_incomingRequested = false;

    sharing::nearby::Frame frame;
    frame.set_version(sharing::nearby::Frame::V1);
    auto* v1s = frame.mutable_v1();
    v1s->set_type(sharing::nearby::V1Frame::RESPONSE);
    auto* respS = v1s->mutable_connection_response();
    respS->set_status(sharing::nearby::ConnectionResponseFrame::REJECT);
    sendEncryptedSharingFrame(frame);

    finishTransfer(false);
}

void QuickShareConnection::abort() {
    cancelIncomingFile();
    finishTransfer(false);
    if (m_socket && m_socket->isOpen())
        m_socket->close();
}

void QuickShareConnection::onReadyRead() {
    m_buffer.append(m_socket->readAll());

    while (m_buffer.size() >= 4) {
        uint32_t length;
        memcpy(&length, m_buffer.constData(), 4);
        length = qFromBigEndian(length);

        if (length > k_maxFrameSize) {
            qCWarning(lcQuickShareConn) << "Refusing inbound frame larger than" << k_maxFrameSize;
            m_buffer.clear();
            m_socket->close();
            return;
        }

        const qsizetype frameSize = 4 + static_cast<qsizetype>(length);
        if (m_buffer.size() < frameSize)
            break;

        QByteArray const frameData = m_buffer.mid(4, static_cast<qsizetype>(length));
        m_buffer.remove(0, frameSize);

        switch (m_state) {
        case OfflineFrameExchange:
            handleOfflineFrame(frameData);
            break;
        case Ukey2Handshake:
            handleUkey2(frameData);
            break;
        case PostHandshake:
            handlePostHandshake(frameData);
            break;
        case PairedKeyExchange:
        case ConnectionAccepted:
        case Transferring:
            handleEncryptedFrame(frameData);
            break;
        default:
            break;
        }
    }
}

void QuickShareConnection::handleOfflineFrame(const QByteArray& data) {
    location::nearby::connections::OfflineFrame frame;
    if (!frame.ParseFromArray(data.constData(), static_cast<int>(data.size()))) {
        qWarning() << u"QuickShareConnection: Failed to parse initial OfflineFrame"_s;
        return;
    }

    if (frame.has_v1() && frame.v1().has_connection_request()) {
        const auto& req = frame.v1().connection_request();
        if (req.has_endpoint_info()) {
            const auto& info = req.endpoint_info();
            if (info.size() >= 18) {
                const auto visibility = (static_cast<unsigned int>(static_cast<unsigned char>(info[0])) >> 3u) & 0x1u;
                if (visibility == 0) {
                    // info is a protobuf std::string, so stay in its size type for the
                    // bounds check and convert once at the QString boundary.
                    const size_t nameLen = static_cast<unsigned int>(static_cast<unsigned char>(info[17]));
                    if (nameLen > 0 && info.size() >= 18 + nameLen) {
                        m_deviceName = QString::fromUtf8(info.data() + 18, static_cast<qsizetype>(nameLen));
                    }
                }
            }
        }
        if (m_deviceName.isEmpty() && req.has_endpoint_name()) {
            m_deviceName =
                QString::fromUtf8(req.endpoint_name().data(), static_cast<qsizetype>(req.endpoint_name().size()));
        }
    }

    m_state = Ukey2Handshake;
    emit stateChanged(m_state);
}

void QuickShareConnection::handleUkey2(const QByteArray& data) {
    if (!m_crypto.isHandshakeComplete()) {
        securegcm::Ukey2Message msg;
        if (msg.ParseFromArray(data.constData(), static_cast<int>(data.size()))) {
            if (msg.message_type() == securegcm::Ukey2Message::CLIENT_INIT) {
                QByteArray const serverInit = m_crypto.processClientInit(data);
                if (serverInit.isEmpty()) {
                    qCWarning(lcQuickShareConn, "m_crypto.processClientInit failed");
                    m_socket->close();
                    return;
                }
                writeLengthPrefixed(m_socket, serverInit);
            } else if (msg.message_type() == securegcm::Ukey2Message::SERVER_INIT) {
                if (m_crypto.processServerInit(data).isEmpty()) {
                    qCWarning(lcQuickShareConn, "processServerInit failed");
                    m_socket->close();
                    return;
                }
                QByteArray const clientFinished = m_crypto.generateClientFinished();
                writeLengthPrefixed(m_socket, clientFinished);

                location::nearby::connections::OfflineFrame respFrame;
                respFrame.set_version(location::nearby::connections::OfflineFrame::V1);
                auto* v1 = respFrame.mutable_v1();
                v1->set_type(location::nearby::connections::V1Frame::CONNECTION_RESPONSE);
                auto* resp = v1->mutable_connection_response();
                resp->set_response(location::nearby::connections::ConnectionResponseFrame::ACCEPT);
                resp->mutable_os_info()->set_type(location::nearby::connections::OsInfo::LINUX);

                QByteArray responseData;
                responseData.resize(static_cast<qsizetype>(respFrame.ByteSizeLong()));
                (void)respFrame.SerializeToArray(responseData.data(), static_cast<int>(responseData.size()));

                writeLengthPrefixed(m_socket, responseData);

                m_state = PostHandshake;
                emit stateChanged(m_state);
            } else if (msg.message_type() == securegcm::Ukey2Message::CLIENT_FINISH) {
                if (!m_crypto.processClientFinished(data)) {
                    qWarning() << u"QuickShareConnection: m_crypto.processClientFinished failed!"_s;
                    m_socket->close();
                    return;
                }
                m_state = PostHandshake;
                emit stateChanged(m_state);
                QString const pin = m_crypto.pinCode();
                emit pinCodeReady(pin);
            }
        } else {
            qWarning() << u"QuickShareConnection: Failed to parse Ukey2Message!"_s;
        }
    } else {
        qWarning() << u"QuickShareConnection: Received Ukey2 message but handshake is already complete!"_s;
    }
}

void QuickShareConnection::handlePostHandshake(const QByteArray& data) {
    location::nearby::connections::OfflineFrame frame;
    if (!frame.ParseFromArray(data.constData(), static_cast<int>(data.size()))) {
        qWarning() << u"QuickShareConnection: Failed to parse plaintext CONNECTION_RESPONSE"_s;
        return;
    }

    // If we are the Server (receiver), we must send our CONNECTION_RESPONSE now.
    // If we are the Client (sender), we already sent it immediately after CLIENT_FINISH.
    if (!m_crypto.isClient()) {
        location::nearby::connections::OfflineFrame respFrame;
        respFrame.set_version(location::nearby::connections::OfflineFrame::V1);
        auto* v1 = respFrame.mutable_v1();
        v1->set_type(location::nearby::connections::V1Frame::CONNECTION_RESPONSE);
        auto* resp = v1->mutable_connection_response();
        resp->set_response(location::nearby::connections::ConnectionResponseFrame::ACCEPT);
        resp->mutable_os_info()->set_type(location::nearby::connections::OsInfo::LINUX);

        QByteArray responseData;
        responseData.resize(static_cast<qsizetype>(respFrame.ByteSizeLong()));
        (void)respFrame.SerializeToArray(responseData.data(), static_cast<int>(responseData.size()));
        writeLengthPrefixed(m_socket, responseData);
    }

    sendEncryptedSharingFrame(sharing::nearby::V1Frame::PAIRED_KEY_ENCRYPTION);

    m_state = PairedKeyExchange;
    emit stateChanged(m_state);
}

QByteArray QuickShareConnection::wrapInSecureMessage(const QByteArray& offlineFrameData) {
    securegcm::DeviceToDeviceMessage d2dMsg;
    d2dMsg.set_message(offlineFrameData.constData(), offlineFrameData.size());
    d2dMsg.set_sequence_number(m_sendSeq++);

    QByteArray d2dData;
    d2dData.resize(static_cast<qsizetype>(d2dMsg.ByteSizeLong()));
    (void)d2dMsg.SerializeToArray(d2dData.data(), static_cast<int>(d2dData.size()));

    QByteArray iv;
    iv.resize(16);
    RAND_bytes(reinterpret_cast<unsigned char*>(iv.data()), 16);

    EVP_CIPHER_CTX* ctx = EVP_CIPHER_CTX_new();
    EVP_EncryptInit_ex(ctx, EVP_aes_256_cbc(), nullptr,
        reinterpret_cast<const unsigned char*>(m_crypto.encodeKey().constData()),
        reinterpret_cast<const unsigned char*>(iv.constData()));

    QByteArray ciphertext;
    ciphertext.resize(d2dData.size() + EVP_CIPHER_block_size(EVP_aes_256_cbc()));
    int len1 = 0;
    int len2 = 0;
    EVP_EncryptUpdate(ctx, reinterpret_cast<unsigned char*>(ciphertext.data()), &len1,
        reinterpret_cast<const unsigned char*>(d2dData.constData()), static_cast<int>(d2dData.size()));
    EVP_EncryptFinal_ex(ctx, reinterpret_cast<unsigned char*>(ciphertext.data()) + len1, &len2);
    EVP_CIPHER_CTX_free(ctx);
    ciphertext.resize(len1 + len2);

    securemessage::Header header;
    header.set_signature_scheme(securemessage::HMAC_SHA256);
    header.set_encryption_scheme(securemessage::AES_256_CBC);
    header.set_iv(iv.constData(), iv.size());

    securegcm::GcmMetadata metadata;
    metadata.set_type(securegcm::DEVICE_TO_DEVICE_MESSAGE);
    metadata.set_version(1);
    QByteArray metadataBytes;
    metadataBytes.resize(static_cast<qsizetype>(metadata.ByteSizeLong()));
    (void)metadata.SerializeToArray(metadataBytes.data(), static_cast<int>(metadataBytes.size()));
    header.set_public_metadata(metadataBytes.constData(), metadataBytes.size());

    securemessage::HeaderAndBody headerAndBody;
    *headerAndBody.mutable_header() = std::move(header);
    headerAndBody.set_body(ciphertext.constData(), ciphertext.size());

    QByteArray headerAndBodyBytes;
    headerAndBodyBytes.resize(static_cast<qsizetype>(headerAndBody.ByteSizeLong()));
    (void)headerAndBody.SerializeToArray(headerAndBodyBytes.data(), static_cast<int>(headerAndBodyBytes.size()));

    unsigned char hmacResult[32];
    unsigned int hmacLen = 0;
    HMAC(EVP_sha256(), m_crypto.hmacEncodeKey().constData(), static_cast<int>(m_crypto.hmacEncodeKey().size()),
        reinterpret_cast<const unsigned char*>(headerAndBodyBytes.constData()),
        static_cast<size_t>(headerAndBodyBytes.size()), hmacResult, &hmacLen);

    securemessage::SecureMessage secMsg;
    secMsg.set_header_and_body(headerAndBodyBytes.constData(), headerAndBodyBytes.size());
    secMsg.set_signature(hmacResult, hmacLen);

    QByteArray out;
    out.resize(static_cast<qsizetype>(secMsg.ByteSizeLong()));
    (void)secMsg.SerializeToArray(out.data(), static_cast<int>(out.size()));
    return out;
}

QByteArray QuickShareConnection::unwrapSecureMessage(const QByteArray& secureMessageData) {
    securemessage::SecureMessage secMsg;
    if (!secMsg.ParseFromArray(secureMessageData.constData(), static_cast<int>(secureMessageData.size()))) {
        qWarning() << "QuickShareConnection: Failed to parse SecureMessage";
        return {};
    }

    const QByteArray headerAndBodyBytes(
        secMsg.header_and_body().data(), static_cast<qsizetype>(secMsg.header_and_body().size()));

    unsigned char hmacResult[32];
    unsigned int hmacLen = 0;
    HMAC(EVP_sha256(), m_crypto.hmacDecodeKey().constData(), static_cast<int>(m_crypto.hmacDecodeKey().size()),
        reinterpret_cast<const unsigned char*>(headerAndBodyBytes.constData()),
        static_cast<size_t>(headerAndBodyBytes.size()), hmacResult, &hmacLen);

    if (static_cast<size_t>(hmacLen) != secMsg.signature().size() ||
        CRYPTO_memcmp(hmacResult, secMsg.signature().data(), hmacLen) != 0) {
        qWarning() << "QuickShareConnection: HMAC verification failed";
        return {};
    }

    securemessage::HeaderAndBody headerAndBody;
    if (!headerAndBody.ParseFromArray(headerAndBodyBytes.constData(), static_cast<int>(headerAndBodyBytes.size()))) {
        qWarning() << "QuickShareConnection: Failed to parse HeaderAndBody";
        return {};
    }

    const auto& header = headerAndBody.header();
    QByteArray const iv(header.iv().data(), static_cast<qsizetype>(header.iv().size()));
    QByteArray const ciphertext(headerAndBody.body().data(), static_cast<qsizetype>(headerAndBody.body().size()));
    if (iv.size() != 16 || ciphertext.isEmpty() || ciphertext.size() % EVP_CIPHER_block_size(EVP_aes_256_cbc()) != 0) {
        qWarning() << "QuickShareConnection: Malformed encrypted frame IV or ciphertext size";
        return {};
    }

    EVP_CIPHER_CTX* ctx = EVP_CIPHER_CTX_new();
    if (!ctx) {
        qWarning() << "QuickShareConnection: Could not allocate the decryption context";
        return {};
    }
    EVP_DecryptInit_ex(ctx, EVP_aes_256_cbc(), nullptr,
        reinterpret_cast<const unsigned char*>(m_crypto.decodeKey().constData()),
        reinterpret_cast<const unsigned char*>(iv.constData()));

    QByteArray plaintext;
    plaintext.resize(ciphertext.size() + EVP_CIPHER_block_size(EVP_aes_256_cbc()));
    int len1 = 0;
    int len2 = 0;
    EVP_DecryptUpdate(ctx, reinterpret_cast<unsigned char*>(plaintext.data()), &len1,
        reinterpret_cast<const unsigned char*>(ciphertext.constData()), static_cast<int>(ciphertext.size()));
    EVP_DecryptFinal_ex(ctx, reinterpret_cast<unsigned char*>(plaintext.data()) + len1, &len2);
    EVP_CIPHER_CTX_free(ctx);
    plaintext.resize(len1 + len2);

    securegcm::DeviceToDeviceMessage d2dMsg;
    if (!d2dMsg.ParseFromArray(plaintext.constData(), static_cast<int>(plaintext.size()))) {
        qWarning() << "QuickShareConnection: Failed to parse DeviceToDeviceMessage";
        return {};
    }
    if (!d2dMsg.has_sequence_number() || (m_hasRecvSeq && d2dMsg.sequence_number() <= m_recvSeq)) {
        qWarning() << "QuickShareConnection: Unexpected DeviceToDeviceMessage sequence number";
        return {};
    }
    m_hasRecvSeq = true;
    m_recvSeq = d2dMsg.sequence_number();

    // Not a braced init list: protobuf's size() is size_t and QByteArray's is qsizetype,
    // and braces make that narrowing an error rather than a conversion.
    // NOLINTNEXTLINE(modernize-return-braced-init-list)
    return QByteArray(d2dMsg.message().data(), static_cast<qsizetype>(d2dMsg.message().size()));
}

void QuickShareConnection::handleEncryptedFrame(const QByteArray& data) {
    if (m_finished)
        return;

    QByteArray const plaintext = unwrapSecureMessage(data);
    if (plaintext.isEmpty()) {
        qWarning() << u"QuickShareConnection: Failed to unwrap encrypted frame"_s;
        return;
    }

    location::nearby::connections::OfflineFrame offlineFrame;
    if (!offlineFrame.ParseFromArray(plaintext.constData(), static_cast<int>(plaintext.size()))) {
        qWarning() << u"QuickShareConnection: Failed to parse OfflineFrame from decrypted data"_s;
        return;
    }

    const auto& v1 = offlineFrame.v1();
    if (v1.has_payload_transfer()) {
        handlePayloadTransfer(plaintext);
    } else if (v1.type() == location::nearby::connections::V1Frame::DISCONNECTION) {
        finishTransfer(false);
    }
    // Everything else, KEEP_ALIVE included, needs no action.
}

// Streams m_outgoingFilePath to the peer: 1 MiB data chunks, then an empty chunk with
// LAST_CHUNK set, then a disconnection. Lifted verbatim out of handlePayloadTransfer's
// RESPONSE/ACCEPT case, where it sat eight levels deep and was most of that function's
// cognitive complexity of 70.
void QuickShareConnection::sendOutgoingFile() {
    if (m_finished)
        return;

    QFile file(m_outgoingFilePath);
    if (!file.open(QIODevice::ReadOnly)) {
        qCWarning(lcQuickShareConn, "Failed to open the file to send");
        finishTransfer(false);
        return;
    }

    // A frame that failed to serialise is not sent at all: a truncated one on the wire is
    // worse than a missing one, and the builder has already said what went wrong.
    const auto send = [this](const QByteArray& frame) {
        if (!frame.isEmpty())
            encryptAndSendOfflineFrameBytes(frame);
    };

    const std::string fileName = QFileInfo(m_outgoingFilePath).fileName().toStdString();
    constexpr qint64 k_chunkSize = 1024LL * 1024;
    qint64 offset = 0;

    while (!file.atEnd()) {
        const QByteArray data = file.read(k_chunkSize);
        send(fileChunkFrame(m_outgoingFilePayloadId, m_outgoingFileSize, fileName, offset, data, 0));
        offset += data.size();
        emit transferProgress(offset, m_outgoingFileSize);
    }
    file.close();

    send(fileChunkFrame(m_outgoingFilePayloadId, m_outgoingFileSize, fileName, m_outgoingFileSize, {}, 1));
    send(disconnectionFrame());
    finishTransfer(true);
}

void QuickShareConnection::handlePayloadTransfer(const QByteArray& plaintext) {
    location::nearby::connections::OfflineFrame offlineFrame;
    if (!offlineFrame.ParseFromArray(plaintext.constData(), static_cast<int>(plaintext.size())))
        return;

    const auto& payloadTransfer = offlineFrame.v1().payload_transfer();
    const auto& payloadHeader = payloadTransfer.payload_header();
    const auto& payloadChunk = payloadTransfer.payload_chunk();

    qint64 const payloadId = payloadHeader.id();
    QByteArray const chunkBody(payloadChunk.body().data(), static_cast<qsizetype>(payloadChunk.body().size()));

    if (payloadHeader.type() == location::nearby::connections::PayloadTransferFrame::PayloadHeader::FILE) {
        if (!m_incomingRequested || m_state != Transferring) {
            qCWarning(lcQuickShareConn) << "Ignoring unrequested incoming file payload";
            return;
        }
        handleIncomingFileChunk(chunkBody, payloadChunk.offset(), payloadChunk.flags());
        return;
    }

    const qint64 totalSize = payloadHeader.total_size();
    if (!m_payloadBuffers.contains(payloadId)) {
        if (m_payloadBuffers.size() >= k_maxPayloadBuffers || totalSize < 0 || totalSize > k_maxPayloadBytes) {
            qCWarning(lcQuickShareConn) << "Refusing oversized or too many BYTES payloads";
            m_socket->close();
            return;
        }
        m_payloadBuffers[payloadId] = QByteArray();
        m_payloadTotalSizes[payloadId] = totalSize;
    }

    QByteArray& buffer = m_payloadBuffers[payloadId];
    if (payloadChunk.offset() != buffer.size())
        return;

    const qint64 declaredSize = m_payloadTotalSizes.value(payloadId, -1);
    if (buffer.size() + chunkBody.size() > k_maxPayloadBytes ||
        (declaredSize > 0 && buffer.size() + chunkBody.size() > declaredSize)) {
        qCWarning(lcQuickShareConn) << "Refusing oversized BYTES payload";
        m_payloadBuffers.remove(payloadId);
        m_payloadTotalSizes.remove(payloadId);
        m_socket->close();
        return;
    }

    if (!chunkBody.isEmpty()) {
        buffer.append(chunkBody);
    }

    if ((static_cast<unsigned>(payloadChunk.flags()) & 0x1u) == 1) {
        const QByteArray& complete = buffer;
        sharing::nearby::Frame frame;
        if (!complete.isEmpty() && frame.ParseFromArray(complete.constData(), static_cast<int>(complete.size())))
            handleSharingFrame(frame);
        m_payloadBuffers.remove(payloadId);
        m_payloadTotalSizes.remove(payloadId);
    }
}

// A complete BYTES payload is a sharing::nearby::Frame -- the control channel that carries
// the key exchange, the file introduction and the accept/reject. Unknown types are ignored
// on purpose: the protocol carries more of them than this implementation handles.
void QuickShareConnection::handleSharingFrame(const sharing::nearby::Frame& frame) {
    switch (frame.v1().type()) {
    case sharing::nearby::V1Frame::PAIRED_KEY_ENCRYPTION:
        sendEncryptedSharingFrame(sharing::nearby::V1Frame::PAIRED_KEY_RESULT);
        break;

    case sharing::nearby::V1Frame::PAIRED_KEY_RESULT:
        if (m_state != ConnectionAccepted) {
            m_state = ConnectionAccepted;
            emit stateChanged(m_state);
        }
        break;

    case sharing::nearby::V1Frame::INTRODUCTION: {
        const auto& intro = frame.v1().introduction();
        if (intro.file_metadata_size() > 0) {
            const auto& fileMeta = intro.file_metadata(0);
            // Only the last component: the rest of the path is chosen here, not by the peer.
            m_incomingFileName = QFileInfo(QString::fromStdString(fileMeta.name())).fileName();
            if (m_incomingFileName.isEmpty())
                m_incomingFileName = u"download"_s;
            m_incomingFileSize = fileMeta.size();
            m_incomingRequested = true;
            emit transferRequested(m_incomingFileName, m_incomingFileSize);
        }
        break;
    }

    case sharing::nearby::V1Frame::RESPONSE:
        // An accept with nothing queued to send is not a failure -- it is the incoming
        // transfer case, where the peer is accepting our connection and the file arrives
        // as payload chunks. So only a rejection finishes the transfer here.
        if (frame.v1().connection_response().status() != sharing::nearby::ConnectionResponseFrame::ACCEPT) {
            finishTransfer(false);
        } else if (!m_finished && !m_outgoingFilePath.isEmpty()) {
            sendOutgoingFile();
        }
        break;

    default:
        break;
    }
}

namespace {

// A phone-to-desktop transfer is normally a photo or a document. This cap is only here to stop
// a peer from filling the disk; it is not a product limit.
constexpr qint64 k_maxIncomingFileSize = 4LL * 1024 * 1024 * 1024;

} // namespace

void QuickShareConnection::cancelIncomingFile() {
    m_incomingRequested = false;
    if (m_incomingFile) {
        m_incomingFile->cancelWriting();
        m_incomingFile = nullptr;
    }
    if (m_incomingReserved) {
        QFile::remove(m_incomingSavePath);
        m_incomingReserved = false;
        m_incomingSavePath.clear();
    }
    m_incomingBytes = 0;
    m_fileTransferActive = false;
}

// Streams an incoming FILE payload straight to disk. Chunks that do not start exactly where the
// last one ended are dropped rather than reordered, as before. The file is written through
// QSaveFile, so a partial transfer never appears under its final name.
void QuickShareConnection::handleIncomingFileChunk(const QByteArray& chunkBody, qint64 offset, qint32 flags) {
    if (!m_fileTransferActive) {
        m_fileTransferActive = true;
        m_incomingBytes = 0;

        if (m_incomingFileSize > k_maxIncomingFileSize) {
            qCWarning(lcQuickShareConn) << "Refusing incoming file larger than" << k_maxIncomingFileSize;
            cancelIncomingFile();
            finishTransfer(false);
            return;
        }

        const QString downloads = QDir::homePath() + u"/Downloads"_s;
        if (!QDir().mkpath(downloads)) {
            qCWarning(lcQuickShareConn) << "Failed to create" << downloads;
            cancelIncomingFile();
            finishTransfer(false);
            return;
        }

        // QSaveFile does not offer create-new, so reserve the name with QFile::NewOnly. Two
        // simultaneous transfers with the same peer name then get different files instead of
        // one replacing the other at commit time.
        bool reserved = false;
        for (int attempt = 0; attempt < 100 && !reserved; ++attempt) {
            m_incomingSavePath = uniquePath(downloads, m_incomingFileName);
            QFile guard(m_incomingSavePath);
            if (guard.open(QIODevice::WriteOnly | QIODevice::NewOnly)) {
                guard.close();
                reserved = true;
            }
        }
        if (!reserved) {
            qCWarning(lcQuickShareConn) << "Failed to reserve a name in" << downloads;
            cancelIncomingFile();
            finishTransfer(false);
            return;
        }
        m_incomingReserved = true;

        m_incomingFile = std::make_unique<QSaveFile>(m_incomingSavePath);
        if (!m_incomingFile->open(QIODevice::WriteOnly)) {
            qCWarning(lcQuickShareConn) << "Failed to open" << m_incomingSavePath;
            cancelIncomingFile();
            finishTransfer(false);
            return;
        }
    }

    if (offset != m_incomingBytes)
        return;

    if (!chunkBody.isEmpty()) {
        if (m_incomingFile->write(chunkBody) != chunkBody.size() ||
            m_incomingBytes + chunkBody.size() > k_maxIncomingFileSize) {
            qCWarning(lcQuickShareConn) << "Failed to write incoming file";
            cancelIncomingFile();
            finishTransfer(false);
            return;
        }
        m_incomingBytes += chunkBody.size();
    }

    emit transferProgress(m_incomingBytes, m_incomingFileSize);

    if ((static_cast<unsigned>(flags) & 0x1u) != 1)
        return;

    const bool saved = m_incomingFile->commit();
    if (!saved)
        qCWarning(lcQuickShareConn) << "Failed to commit incoming file" << m_incomingSavePath;
    m_incomingFile = nullptr;
    if (saved) {
        m_incomingReserved = false;
    } else {
        cancelIncomingFile();
    }
    m_incomingRequested = false;
    m_incomingBytes = 0;
    m_fileTransferActive = false;
    finishTransfer(saved);
}

void QuickShareConnection::onDisconnected() {
    m_state = Disconnected;
    m_payloadBuffers.clear();
    m_payloadTotalSizes.clear();
    cancelIncomingFile();
    emit stateChanged(m_state);
    finishTransfer(false);
}

void QuickShareConnection::onError(QAbstractSocket::SocketError socketError) {
    Q_UNUSED(socketError);
    qWarning() << u"QuickShareConnection error:"_s << m_socket->errorString();
    // A failed transfer never reaches the completion branch that drops these; the connection
    // object may stay alive for the service's teardown delay.
    m_payloadBuffers.clear();
    m_payloadTotalSizes.clear();
    cancelIncomingFile();
    finishTransfer(false);
}

void QuickShareConnection::finishTransfer(bool success) {
    if (m_finished)
        return;
    m_finished = true;
    if (m_timeout)
        m_timeout->stop();
    emit transferFinished(success);
}

void QuickShareConnection::startTimeout() {
    m_timeout = new QTimer(this);
    m_timeout->setSingleShot(true);
    m_timeout->setInterval(120000);
    connect(m_timeout, &QTimer::timeout, this, [this] {
        if (m_finished)
            return;
        qCWarning(lcQuickShareConn, "Quick Share connection timed out");
        cancelIncomingFile();
        finishTransfer(false);
        if (m_socket && m_socket->isOpen())
            m_socket->close();
    });
    m_timeout->start();
}

} // namespace aether::services
