#include "links.h"

#include <QRegularExpression>
#include <QUrlQuery>
#include <QUuid>
#include <algorithm>

namespace dc {
namespace {
const auto routeScheme = QStringLiteral("desktop-collections");
const QStringList editorSchemes{QStringLiteral("vscode"), QStringLiteral("vscodium"), QStringLiteral("cursor")};

bool hasControl(const QString &text)
{
    return std::ranges::any_of(text, [](QChar character) {
        return character.category() == QChar::Other_Control || character.category() == QChar::Other_Format;
    });
}

QUrl validateUrl(const QString &value)
{
    QUrl url(value, QUrl::StrictMode);
    if (value.toUtf8().size() > 16384 || !url.isValid() || url.scheme().isEmpty()
        || hasControl(value) || hasControl(QUrl::fromPercentEncoding(value.toUtf8()))) {
        return {};
    }
    return url;
}

bool safeEditorUrl(const QUrl &url)
{
    if (!url.userInfo().isEmpty() || url.port() >= 0 || url.hasQuery() || url.hasFragment()) {
        return false;
    }
    const auto parts = url.path(QUrl::FullyEncoded).split('/', Qt::SkipEmptyParts);
    if (parts.isEmpty()) {
        return false;
    }
    for (const auto &part : parts) {
        const auto decoded = QUrl::fromPercentEncoding(part.toUtf8());
        if (decoded == "." || decoded == ".." || decoded.contains('/') || decoded.contains('\\')) {
            return false;
        }
    }
    if (url.host() == "file") {
        return true;
    }
    if (url.host() == "settings") {
        static const QRegularExpression allowed(QStringLiteral("^[a-zA-Z0-9._-]{1,256}$"));
        return parts.size() == 1 && allowed.match(parts.first()).hasMatch();
    }
    static const QRegularExpression ssh(QStringLiteral("^ssh-remote\\+[a-zA-Z0-9._@:\\[\\]-]{1,255}$"));
    return url.host() == "vscode-remote" && ssh.match(parts.first()).hasMatch();
}

QString browserFamily(const QString &id)
{
    const auto lower = id.toLower();
    for (const auto &family : {"firefox", "chromium", "chrome", "brave", "vivaldi", "opera", "edge"}) {
        const auto part = QLatin1String(family);
        if (lower.contains(part)) {
            return part.toString();
        }
    }
    return QStringLiteral("other");
}

Link explicitRoute(const QUrl &url, const Preferences &preferences, const Inventory &inventory)
{
    const auto pieces = url.path(QUrl::FullyEncoded).split('/');
    const QUuid id(pieces.size() == 2 ? pieces[1] : QString());
    if (url.authority() != "open" || url.hasFragment() || id.isNull()
        || !preferences.routes.contains(id.toString(QUuid::WithoutBraces))) {
        return { .error = QStringLiteral("Unknown application link.") };
    }
    Link link{ .app = preferences.routes.value(id.toString(QUuid::WithoutBraces)), .collection = preferences.active };
    QSet<QString> seen;
    const auto parameters = QUrlQuery(url).queryItems(QUrl::FullyDecoded);
    for (const auto &[name, value] : parameters) {
        if ((name != "collection" && name != "url") || seen.contains(name)) {
            return { .error = QStringLiteral("Invalid application link parameter.") };
        }
        seen.insert(name);
        if (name == "collection") {
            link.collection = value;
        } else {
            link.payload = validateUrl(value);
            if (link.payload.isEmpty() || link.payload.scheme() == routeScheme) {
                return { .error = QStringLiteral("Invalid application link payload.") };
            }
        }
    }
    const auto app = inventory.apps.value(link.app);
    if (!app.canLaunch || app.id == desktopFileId + QStringLiteral(".desktop")
        || !findCollection(preferences, link.collection)) {
        return { .error = QStringLiteral("The link target is unavailable.") };
    }
    if (!link.payload.isEmpty() && preferences.sanitize && !app.schemes.contains(link.payload.scheme())) {
        return { .error = QStringLiteral("The selected application does not declare this URL scheme.") };
    }
    return link;
}
}

QString editorScheme(const Application &app)
{
    for (const auto &scheme : editorSchemes) {
        if (app.schemes.contains(scheme)) {
            return scheme;
        }
    }
    return {};
}

bool isBrowser(const Application &app)
{
    return app.schemes.contains(QStringLiteral("http")) && app.schemes.contains(QStringLiteral("https"))
        && !app.id.startsWith(QLatin1String("chrome-")) && !app.id.startsWith(QLatin1String("msedge-"));
}

Link routeLink(const QString &input, const Preferences &preferences, const Inventory &inventory,
               const QHash<QString, QString> &fallbacks)
{
    const auto url = validateUrl(input);
    if (url.isEmpty()) {
        return { .error = QStringLiteral("Invalid or oversized link.") };
    }
    if (url.scheme() == routeScheme) {
        return explicitRoute(url, preferences, inventory);
    }
    const bool web = url.scheme() == "http" || url.scheme() == "https";
    const bool editor = editorSchemes.contains(url.scheme());
    if ((!web && !editor) || (web && (url.host().isEmpty() || !url.userInfo().isEmpty()))
        || (editor && preferences.sanitize && !safeEditorUrl(url))) {
        return { .error = QStringLiteral("This link format cannot be routed.") };
    }
    const auto *collection = findCollection(preferences, preferences.active);
    const auto preferred = collection ? (web ? collection->browser : collection->editor) : QString();
    QList<QPair<int, Application>> choices;
    for (auto it = inventory.apps.cbegin(); it != inventory.apps.cend(); ++it) {
        const auto &app = it.value();
        if (!app.canLaunch || app.id == desktopFileId + QStringLiteral(".desktop")
            || (web ? !isBrowser(app) : editorScheme(app).isEmpty())) {
            continue;
        }
        const auto rule = preferences.apps.value(app.id);
        int rank = -1;
        if (app.id == preferred) {
            rank = 0;
        } else if (collection && rule.collections.contains(collection->id)) {
            if (editor || preferences.browserFamily == "any" || browserFamily(app.id) == preferences.browserFamily) {
                rank = 1;
            } else if (preferences.browserFallback) {
                rank = 2;
            }
        } else if (editor && rule.quick) {
            rank = 3;
        }
        if (rank < 0 && app.id == fallbacks.value(url.scheme())) {
            rank = 4;
        }
        if (rank >= 0) {
            choices.append({rank, app});
        }
    }
    if (choices.isEmpty()) {
        return { .error = QStringLiteral("Choose a compatible link target in Settings.") };
    }
    std::sort(choices.begin(), choices.end(), [&](const auto &a, const auto &b) {
        if (a.first != b.first) {
            return a.first < b.first;
        }
        const bool aRunning = inventory.windowsForApp.contains(a.second.id);
        const bool bRunning = inventory.windowsForApp.contains(b.second.id);
        return aRunning != bRunning ? aRunning : a.second.id < b.second.id;
    });
    const auto &app = choices.first().second;
    QUrl delivery = url;
    if (editor && !app.schemes.contains(url.scheme())) {
        delivery.setScheme(editorScheme(app));
    }
    return { .app = app.id, .collection = preferences.active, .payload = delivery };
}
}
