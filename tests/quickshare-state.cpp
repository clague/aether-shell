// Drives two QuickShareConnection objects through a real loopback handshake and one file
// transfer. The sender sends a disconnection after the last chunk; the receiver must emit
// transferFinished(true) exactly once and must not turn that disconnection into a second
// success or a false failure.
#include <qbytearray.h>
#include <qcoreapplication.h>
#include <qdir.h>
#include <qfile.h>
#include <qtcpserver.h>
#include <qtcpsocket.h>
#include <qtemporarydir.h>
#include <qtimer.h>

#include <cstdio>

#include "QuickShare/QuickShareConnection.cpp" // NOLINT(bugprone-suspicious-include)

using aether::services::QuickShareConnection;

namespace {

int failures = 0;

void check(bool ok, const char* what) {
    if (!ok) {
        std::printf("  FAIL: %s\n", what);
        ++failures;
    }
}

} // namespace

int main(int argc, char** argv) {
    QTemporaryDir home;
    if (!home.isValid()) {
        std::printf("FAIL: no temporary home\n");
        return 1;
    }
    qputenv("HOME", home.path().toUtf8());
    QCoreApplication app(argc, argv);

    QFile source(QDir(home.path()).filePath("send-me.txt"));
    if (!source.open(QIODevice::WriteOnly) || source.write("quick share test payload") < 0) {
        std::printf("FAIL: cannot write test file\n");
        return 1;
    }
    source.close();

    QTcpServer server;
    if (!server.listen(QHostAddress::LocalHost, 0)) {
        std::printf("FAIL: server did not listen\n");
        return 1;
    }

    int clientFinished = 0;
    int clientSuccess = 0;
    int serverFinished = 0;
    int serverSuccess = 0;
    bool sentFile = false;

    QuickShareConnection client(QStringLiteral("127.0.0.1"), server.serverPort(), &app);

    QObject::connect(&server, &QTcpServer::newConnection, &app, [&] {
        QTcpSocket* socket = server.nextPendingConnection();
        auto* serverConn = new QuickShareConnection(socket, &app);
        QObject::connect(
            serverConn, &QuickShareConnection::transferRequested, serverConn, [serverConn](const QString&, qint64) {
                serverConn->acceptTransfer();
            });
        QObject::connect(serverConn, &QuickShareConnection::transferFinished, &app, [&](bool success) {
            ++serverFinished;
            if (success)
                ++serverSuccess;
        });
    });

    QObject::connect(&client, &QuickShareConnection::stateChanged, &app, [&](QuickShareConnection::State state) {
        if (state == QuickShareConnection::ConnectionAccepted && !sentFile) {
            sentFile = true;
            client.sendFile(source.fileName());
        }
    });
    QObject::connect(&client, &QuickShareConnection::transferFinished, &app, [&](bool success) {
        ++clientFinished;
        if (success)
            ++clientSuccess;
    });

    QTimer timeout;
    timeout.setSingleShot(true);
    timeout.setInterval(8000);
    QObject::connect(&timeout, &QTimer::timeout, &app, [&] {
        std::printf("  FAIL: transfer timed out (client=%d server=%d)\n", clientFinished, serverFinished);
        ++failures;
        app.quit();
    });
    timeout.start();

    QTimer finishTimer;
    finishTimer.setSingleShot(true);
    finishTimer.setInterval(300);
    QObject::connect(&finishTimer, &QTimer::timeout, &app, &QCoreApplication::quit);

    QTimer poll;
    poll.setInterval(50);
    QObject::connect(&poll, &QTimer::timeout, &app, [&] {
        if (clientFinished > 0 && serverFinished > 0) {
            poll.stop();
            timeout.stop();
            finishTimer.start();
        }
    });
    poll.start();

    app.exec();

    check(sentFile, "handshake reached ConnectionAccepted");
    check(clientFinished == 1, "client finished once");
    check(clientSuccess == 1, "client reported success");
    check(serverFinished == 1, "receiver finished once");
    check(serverSuccess == 1, "receiver reported success");
    check(QFile::exists(QDir(home.path()).filePath("Downloads/send-me.txt")),
        "receiver saved the file under HOME/Downloads");

    std::printf("%s: %d failure(s)\n", failures ? "FAIL" : "PASS", failures);
    return failures ? 1 : 0;
}
