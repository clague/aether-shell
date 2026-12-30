#include "cutils.hpp"

#include <qcryptographichash.h>
#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qfilesystemwatcher.h>
#include <qfontinfo.h>
#include <qimagereader.h>
#include <qjsonarray.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qjsonvalue.h>
#include <qlibraryinfo.h>
#include <qloggingcategory.h>
#include <qmetaobject.h>
#include <qpixmapcache.h>
#include <qpluginloader.h>
#include <qqmlengine.h>
#include <qquickitemgrabresult.h>
#include <qquickwindow.h>
#include <qregularexpression.h>
#include <qsavefile.h>
#include <qsettings.h>
#include <qstandardpaths.h>
#include <qtconcurrentrun.h>
#include <qtenvironmentvariables.h>
#include <qtextstream.h>
#include <qtimer.h>

#include <utility>

#include "util/memory.hpp"
#include "util/metaenum.hpp"

namespace {

Q_LOGGING_CATEGORY(lcCUtils, "aether.cutils", QtInfoMsg)

} // namespace

namespace aether::shell {

using Qt::StringLiterals::operator""_s;

CUtils::CUtils(QQmlEngine* engine, QObject* parent)
    : QObject(parent)
    , m_engine(engine) {}

CUtils* CUtils::create(QQmlEngine* engine, QJSEngine* /*jsEngine*/) {
    return new CUtils(engine, nullptr);
}

void CUtils::dependency(const QVariant& value) {
    Q_UNUSED(value);
}

void CUtils::saveItem(QQuickItem* target, const QUrl& path, const QJSValue& onSaved, const QJSValue& onFailed) {
    saveItemImpl(target, path, QRect(), onSaved, onFailed, false);
}

void CUtils::saveItem(
    QQuickItem* target, const QUrl& path, const QRect& rect, const QJSValue& onSaved, const QJSValue& onFailed) {
    saveItemImpl(target, path, rect, onSaved, onFailed, false);
}

void CUtils::saveItemPixels(
    QQuickItem* target, const QUrl& path, const QRect& rect, const QJSValue& onSaved, const QJSValue& onFailed) {
    saveItemImpl(target, path, rect, onSaved, onFailed, true);
}

void CUtils::saveItemImpl(QQuickItem* target, const QUrl& path, const QRect& rect, const QJSValue& onSaved,
    const QJSValue& onFailed, bool exact) {
    if (!target) {
        qCWarning(lcCUtils) << "saveItem: a target is required";
        return;
    }

    if (!path.isLocalFile()) {
        qCWarning(lcCUtils) << "saveItem:" << path << "is not a local file";
        return;
    }

    if (!target->window()) {
        qCWarning(lcCUtils) << "saveItem: unable to save target" << target << "without a window";
        return;
    }

    const auto scale = target->window()->devicePixelRatio();
    auto scaledRect = rect;
    QSize targetSize;
    if (exact) {
        // grabToImage's target size is in logical pixels and the result is multiplied by the
        // window scale, so ask for the item's size divided by that scale to get one pixel per
        // item pixel. The crop rect is then already in the result's coordinate space.
        targetSize = QSize(qRound(target->width() / scale), qRound(target->height() / scale));
    } else if (rect.isValid() && !qFuzzyCompare(scale + 1.0, 2.0)) {
        scaledRect =
            QRectF(rect.left() * scale, rect.top() * scale, rect.width() * scale, rect.height() * scale).toRect();
    }

    const auto grabResult = exact ? target->grabToImage(targetSize) : target->grabToImage();
    if (!grabResult) {
        qCWarning(lcCUtils) << "saveItem: failed to grab" << target;
        return;
    }

    QObject::connect(
        grabResult.data(), &QQuickItemGrabResult::ready, this,
        [grabResult, scaledRect, path, onSaved, onFailed, this] {
            QtConcurrent::run([image = grabResult->image(), scaledRect, file = path.toLocalFile()] {
                const auto img = scaledRect.isValid() ? image.copy(scaledRect) : image;
                const auto parent = QFileInfo(file).absolutePath();
                return QDir().mkpath(parent) && img.save(file);
            }).then(this, [path, onSaved, onFailed](bool ok) {
                const auto* cb = ok ? &onSaved : &onFailed;
                if (!ok)
                    qCWarning(lcCUtils) << "saveItem: failed to save" << path;

                if (cb->isCallable())
                    cb->call({ path.toLocalFile() });
            });
        },
        Qt::SingleShotConnection);
}

bool CUtils::copyFile(const QUrl& source, const QUrl& target, bool overwrite) {
    if (!source.isLocalFile()) {
        qCWarning(lcCUtils) << "copyFile: source" << source << "is not a local file";
        return false;
    }
    if (!target.isLocalFile()) {
        qCWarning(lcCUtils) << "copyFile: target" << target << "is not a local file";
        return false;
    }

    if (overwrite && QFile::exists(target.toLocalFile()) && !QFile::remove(target.toLocalFile())) {
        qCWarning(lcCUtils) << "copyFile: overwrite was specified but failed to remove" << target.toLocalFile();
        return false;
    }

    return QFile::copy(source.toLocalFile(), target.toLocalFile());
}

bool CUtils::deleteFile(const QUrl& path) {
    if (!path.isLocalFile()) {
        qCWarning(lcCUtils) << "deleteFile: path" << path << "is not a local file";
        return false;
    }

    return QFile::remove(path.toLocalFile());
}

QString CUtils::toLocalFile(const QUrl& url) {
    if (url.scheme() == QStringLiteral("root")) {
        QString path = url.path();
        while (path.startsWith(QLatin1Char('/')))
            path = path.mid(1);
        QString relative = QDir::current().absoluteFilePath(path);
        if (QFile::exists(relative))
            return relative;
        const QString configBase = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
        // aether is the current name; the caelestia fallback keeps a source checkout that has not
        // been renamed yet working.
        for (const QString& dir : { QStringLiteral("/quickshell/aether/"), QStringLiteral("/quickshell/caelestia/") }) {
            const QString candidate = configBase + dir + path;
            if (QFile::exists(candidate))
                return candidate;
        }
        return relative;
    }

    if (!url.isLocalFile()) {
        qCWarning(lcCUtils) << "toLocalFile: given url is not a local file" << url;
        return {};
    }

    return url.toLocalFile();
}

QString CUtils::sha256(const QString& path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        qCWarning(lcCUtils) << "sha256: failed to open" << path;
        return {};
    }

    QCryptographicHash hash(QCryptographicHash::Sha256);
    hash.addData(&file);
    file.close();

    return QString::fromLatin1(hash.result().toHex());
}

QSize CUtils::imageSize(const QString& path) {
    QImageReader reader(path.startsWith(u"file://"_s) ? QUrl(path).toLocalFile() : path);
    reader.setDecideFormatFromContent(true);
    return reader.size();
}

bool CUtils::fileExists(const QString& path) {
    return QFileInfo::exists(path);
}

QString CUtils::readFile(const QString& path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        qCWarning(lcCUtils) << "readFile: failed to open" << path;
        return {};
    }
    return QString::fromUtf8(file.readAll());
}

bool CUtils::writeFile(const QString& path, const QString& content) {
    // Callers write into config directories that need not exist yet -- a fresh home, or a
    // throwaway XDG_CONFIG_HOME in a test run -- and failing the write because of a missing
    // parent would turn "persist this setting" into a silent no-op.
    QDir().mkpath(QFileInfo(path).absolutePath());

    // A temporary plus a rename, not a truncate: a crash or a full disk in the middle used to
    // leave the file short, and hypr-vars.lua is required by Hyprland's own config.
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text)) {
        qCWarning(lcCUtils) << "writeFile: failed to open" << path;
        return false;
    }
    QTextStream out(&file);
    out << content;
    if (!file.commit()) {
        qCWarning(lcCUtils) << "writeFile: failed to commit" << path;
        return false;
    }
    return true;
}

QString CUtils::findExecutable(const QString& name) {
    return QStandardPaths::findExecutable(name);
}

qreal CUtils::clamp(qreal value, qreal min, qreal max) {
    return qBound(min, value, max);
}

QString CUtils::enumToString(QObject* target, const QString& property, const QVariant& value) {
    if (!target) {
        qCWarning(lcCUtils) << "enumToString: a target is required";
        return {};
    }

    const auto* meta = target->metaObject();
    const auto index = meta->indexOfProperty(property.toUtf8().constData());
    if (index < 0) {
        qCWarning(lcCUtils) << "enumToString:" << target << "has no property" << property;
        return {};
    }

    const auto prop = meta->property(index);
    const auto metaEnum = prop.isEnumType() ? prop.enumerator() : util::metaEnumFor(prop.metaType());
    if (!metaEnum.isValid() || metaEnum.is64Bit()) {
        qCWarning(lcCUtils) << "enumToString: property" << property << "of" << target << "is not a supported enum";
        return {};
    }

    const auto val = value.isValid() ? value : prop.read(target);
    const auto* key = util::enumKeyFor(metaEnum, val);
    if (!key) {
        qCWarning(lcCUtils, "enumToString: no enumerator of %s::%s has the value %lld", metaEnum.scope(),
            metaEnum.name(), val.toLongLong());
        return {};
    }

    return QString::fromUtf8(key);
}

namespace {

// DFS over the visual item tree (childItems), returning the first descendant matching the predicate. Unlike
// QObject::findChild, this walks parentItem/childItems relationships so it traverses the QML visual hierarchy.
template <typename Predicate> QQuickItem* findChildDfs(QQuickItem* root, Predicate&& match) {
    const auto children = root->childItems();
    for (QQuickItem* const child : children) {
        if (match(child)) {
            return child;
        }
        if (QQuickItem* const found = findChildDfs(child, match)) {
            return found;
        }
    }
    return nullptr;
}

// DFS over the visual item tree, appending every descendant matching the predicate to out.
template <typename Predicate> void findChildrenDfs(QQuickItem* root, Predicate&& match, QList<QQuickItem*>& out) {
    const auto children = root->childItems();
    for (QQuickItem* const child : children) {
        if (match(child)) {
            out.append(child);
        }
        findChildrenDfs(child, match, out);
    }
}

} // namespace

QQuickItem* CUtils::findChild(QQuickItem* root, const QString& name) {
    if (!root) {
        return nullptr;
    }

    return findChildDfs(root, [&name](const QQuickItem* item) {
        return item->objectName() == name;
    });
}

QList<QQuickItem*> CUtils::findChildren(QQuickItem* root, const QString& name) {
    QList<QQuickItem*> children;
    if (root) {
        findChildrenDfs(
            root,
            [&name](const QQuickItem* item) {
                return item->objectName() == name;
            },
            children);
    }
    return children;
}

QList<QQuickItem*> CUtils::findChildrenMatching(QQuickItem* root, const QString& pattern) {
    QList<QQuickItem*> children;
    if (root) {
        const QRegularExpression re(pattern);
        findChildrenDfs(
            root,
            [&re](const QQuickItem* item) {
                return re.match(item->objectName()).hasMatch();
            },
            children);
    }
    return children;
}

#ifndef AETHER_VERSION
#define AETHER_VERSION ""
#endif

QString CUtils::version() {
    return QStringLiteral(AETHER_VERSION);
}

QStringList CUtils::availableQtStyles() {
    // Fusion and Windows are built into QtWidgets and have no plugin file; everything else is a
    // plugin whose metadata carries the keys Qt matches against. Reading that metadata is what
    // QStyleFactory does, and it saves linking QtWidgets into the shell just to list names.
    QStringList styles{ u"Fusion"_s, u"Windows"_s };

    QStringList dirs{ QLibraryInfo::path(QLibraryInfo::PluginsPath) + u"/styles"_s };
    const QStringList pluginPaths = qEnvironmentVariable("QT_PLUGIN_PATH").split(u':', Qt::SkipEmptyParts);
    for (const QString& root : pluginPaths)
        dirs << root + u"/styles"_s;

    for (const QString& dir : std::as_const(dirs)) {
        const QDir directory(dir);
        const QStringList files = directory.entryList({ u"*.so"_s }, QDir::Files);
        for (const QString& file : files) {
            const QPluginLoader loader(directory.filePath(file));
            const QJsonArray keys = loader.metaData().value(u"MetaData"_s).toObject().value(u"Keys"_s).toArray();
            for (const QJsonValueConstRef key : keys) {
                if (const QString name = key.toString(); !name.isEmpty())
                    styles << name;
            }
        }
    }

    // Two plugins can advertise the same key, and Qt matches style names case-insensitively.
    styles.sort(Qt::CaseInsensitive);
    for (qsizetype i = styles.size() - 1; i > 0; --i) {
        if (styles[i].compare(styles[i - 1], Qt::CaseInsensitive) == 0)
            styles.removeAt(i);
    }

    return styles;
}

QStringList CUtils::availableIconThemes() {
    QStringList themes;
    const QString home = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    const QStringList dirs{ QDir::homePath() + u"/.icons"_s, home + u"/icons"_s, u"/usr/share/icons"_s };

    for (const QString& dir : dirs) {
        const QDir directory(dir);
        const QStringList names = directory.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
        for (const QString& name : names) {
            // An index.theme is what makes a directory a theme rather than a stray folder.
            if (QFileInfo::exists(directory.filePath(name) + u"/index.theme"_s))
                themes << name;
        }
    }

    themes.sort(Qt::CaseInsensitive);
    for (qsizetype i = themes.size() - 1; i > 0; --i) {
        if (themes[i].compare(themes[i - 1], Qt::CaseInsensitive) == 0)
            themes.removeAt(i);
    }
    return themes;
}

QString CUtils::desktopIconTheme() {
    const QString path = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/kdeglobals"_s;
    // [Icons] is a real section, unlike the bare [General] section QSettings maps onto the root.
    const QSettings settings(path, QSettings::IniFormat);
    return settings.value(u"Icons/Theme"_s).toString();
}

QString CUtils::qtConfigIconTheme() {
    const QString path =
        QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/qtengine/config.json"_s;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return {};

    const QJsonDocument document = QJsonDocument::fromJson(file.readAll());
    return document.object().value(u"theme"_s).toObject().value(u"iconTheme"_s).toString();
}

QString CUtils::systemFont(bool fixed) {
    // QFontDatabase::systemFont(FixedFont) answers with the general font when the platform theme
    // has no opinion, so it cannot describe fontconfig's monospace. A generic family name can.
    return QFontInfo(QFont(fixed ? QStringLiteral("monospace") : QStringLiteral("sans-serif"))).family();
}

int CUtils::systemFontSize(bool fixed) {
    return QFontInfo(QFont(fixed ? QStringLiteral("monospace") : QStringLiteral("sans-serif"))).pointSize();
}

QString CUtils::qtVersion() {
    return QStringLiteral(QT_VERSION_STR);
}

// midnight: creates a directory tree (like QDir::mkpath). Needed because QSettings and
// friends do not create missing parent directories on their own.
bool CUtils::mkdirp(const QString& path) {
    return QDir().mkpath(path);
}

void CUtils::trimMemory() {
    if (!m_trimTimer) {
        m_trimTimer = new QTimer(this);
        m_trimTimer->setSingleShot(true);
        m_trimTimer->setInterval(2000);
        QObject::connect(m_trimTimer, &QTimer::timeout, this, [this] {
            if (auto* const engine = m_engine ? m_engine.data() : qmlEngine(this)) {
                engine->collectGarbage();
                engine->trimComponentCache();
            }
            QPixmapCache::clear();
            util::purgeAllocator();
        });
    }
    m_trimTimer->start();
}

void CUtils::watchFile(const QString& path) {
    const QString absPath = QFileInfo(path).absoluteFilePath();
    if (absPath.isEmpty())
        return;

    if (!m_watcher) {
        m_watcher = new QFileSystemWatcher(this);
        QObject::connect(m_watcher, &QFileSystemWatcher::fileChanged, this, [this](const QString& changed) {
            if (QFileInfo::exists(changed) && !m_watcher->files().contains(changed))
                m_watcher->addPath(changed);
            emit watchedFileChanged(changed);
        });
        QObject::connect(m_watcher, &QFileSystemWatcher::directoryChanged, this, [this](const QString& dir) {
            for (const QString& file : std::as_const(m_watchedFiles)) {
                if (QFileInfo(file).absolutePath() != dir)
                    continue;
                if (QFileInfo::exists(file) && !m_watcher->files().contains(file))
                    m_watcher->addPath(file);
                emit watchedFileChanged(file);
            }
        });
    }

    m_watchedFiles.insert(absPath);

    const QString parentDir = QFileInfo(absPath).absolutePath();
    if (QFileInfo::exists(parentDir) && !m_watcher->directories().contains(parentDir))
        m_watcher->addPath(parentDir);
    if (QFileInfo::exists(absPath) && !m_watcher->files().contains(absPath))
        m_watcher->addPath(absPath);
}

} // namespace aether::shell
