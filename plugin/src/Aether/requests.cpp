#include "requests.hpp"

#include <qdir.h>
#include <qfileinfo.h>
#include <qjsvalue.h>
#include <qjsvalueiterator.h>
#include <qloggingcategory.h>
#include <qnetworkaccessmanager.h>
#include <qnetworkcookiejar.h>
#include <qnetworkreply.h>
#include <qnetworkrequest.h>
#include <qqmlengine.h>
#include <qsavefile.h>
#include <qvariant.h>

namespace {

Q_LOGGING_CATEGORY(lcRequests, "aether.requests", QtInfoMsg)

} // namespace

namespace aether::shell {

using Qt::StringLiterals::operator""_s;
using Qt::StringLiterals::operator""_ba;

namespace {

QVariantMap responseMetadata(const QNetworkReply* reply) {
    QVariantMap headers;

    for (const auto& [name, value] : reply->rawHeaderPairs()) {
        headers.insert(QString::fromLatin1(name).toLower(), QString::fromLatin1(value));
    }

    return {
        { u"statusCode"_s, reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() },
        { u"headers"_s, headers },
    };
}

void invokeCallback(const QJSValue& callback, const QString& value) {
    if (callback.isCallable())
        callback.call({ value });
}

void reportDownloadError(const QJSValue& onError, const QString& message, const QString& context) {
    if (onError.isCallable())
        onError.call({ message });
    else
        qCWarning(lcRequests) << context << message;
}

bool writeDownload(const QString& destPath, const QByteArray& data) {
    if (data.isEmpty())
        return false;
    const QFileInfo outInfo(destPath);
    QDir().mkpath(outInfo.absolutePath());
    QSaveFile file(destPath);
    return file.open(QIODevice::WriteOnly) && file.write(data) == data.size() && file.commit();
}

} // namespace

Requests::Requests(QObject* parent)
    : QObject(parent)
    , m_manager(new QNetworkAccessManager(this)) {}

void Requests::get(const QUrl& url, const QJSValue& onSuccess, const QJSValue& onError, const QJSValue& headers) const {
    if (!onSuccess.isCallable()) {
        qCWarning(lcRequests) << "get: onSuccess is not callable";
        return;
    }

    QNetworkRequest request(url);
    request.setTransferTimeout(15000);
    // Work around Qt 6.12 HTTP/2 QHttp2Stream::handleHEADERS segfault
    request.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
    request.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    request.setRawHeader("Cache-Control"_ba, "no-cache, no-store"_ba);
    request.setRawHeader("Pragma"_ba, "no-cache"_ba);
    request.setRawHeader("Connection"_ba, "close"_ba);

    if (headers.isObject()) {
        QJSValueIterator it(headers);
        while (it.hasNext()) {
            it.next();
            request.setRawHeader(it.name().toUtf8(), it.value().toString().toUtf8());
        }
    }

    auto* reply = m_manager->get(request);

    QObject::connect(reply, &QNetworkReply::finished, this, [this, reply, onSuccess, onError] {
        // A reply that failed before opening still emits finished; readAll() would warn on it.
        const QString body = reply->isOpen() ? QString::fromUtf8(reply->readAll()) : QString();

        QJSValue metadata;
        if (auto* engine = qmlEngine(this))
            metadata = engine->toScriptValue(responseMetadata(reply));

        if (reply->error() == QNetworkReply::NoError) {
            onSuccess.call({ body, metadata });
        } else if (onError.isCallable()) {
            onError.call({ reply->errorString(), metadata });
        } else {
            qCWarning(lcRequests) << "get: request failed with error" << reply->errorString();
        }

        reply->deleteLater();
    });
}

void Requests::download(
    const QUrl& url, const QString& destPath, const QJSValue& onSuccess, const QJSValue& onError) const {
    if (!url.isValid() || destPath.isEmpty()) {
        reportDownloadError(onError, u"Invalid URL or destination path"_s, u"download:"_s);
        return;
    }

    const QFileInfo fi(destPath);
    if (fi.exists() && fi.size() > 0) {
        invokeCallback(onSuccess, destPath);
        return;
    }

    QNetworkRequest request(url);
    request.setTransferTimeout(15000);
    // Work around Qt 6.12 HTTP/2 QHttp2Stream::handleHEADERS segfault
    request.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    request.setRawHeader("Connection"_ba, "close"_ba);

    auto* reply = m_manager->get(request);

    QObject::connect(reply, &QNetworkReply::finished, this, [reply, destPath, onSuccess, onError] {
        if (reply->error() != QNetworkReply::NoError)
            reportDownloadError(onError, reply->errorString(), u"download: request failed with error"_s);
        else if (writeDownload(destPath, reply->readAll()))
            invokeCallback(onSuccess, destPath);
        else
            reportDownloadError(onError, u"Failed to write downloaded file"_s, u"download: failed to write"_s);

        reply->deleteLater();
    });
}

void Requests::resetCookies() const {
    m_manager->setCookieJar(new QNetworkCookieJar(m_manager));
}

} // namespace aether::shell
