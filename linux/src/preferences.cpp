#include "preferences.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QSaveFile>
#include <QUuid>
#include <algorithm>
#include <limits>

namespace dc {
namespace {
constexpr auto fileLimit = 1024 * 1024;
constexpr auto maxUsage = 256;

QString textField(const QJsonObject &object, const QString &name, int size = 255)
{
    return object.value(name).toString().left(size);
}

QHash<QString, QString> strings(const QJsonObject &object, int limit = 512)
{
    QHash<QString, QString> result;
    for (auto it = object.begin(); it != object.end() && result.size() < limit; ++it) {
        if (it.key().size() <= 255 && it.value().isString()) {
            result.insert(it.key(), it.value().toString().left(255));
        }
    }
    return result;
}

QJsonObject objectFrom(const QHash<QString, QString> &list)
{
    QJsonObject object;
    for (auto it = list.cbegin(); it != list.cend(); ++it) {
        object.insert(it.key(), it.value());
    }
    return object;
}
}

QString normalizeShortcutText(const QString &raw)
{
    const auto trimmed = raw.trimmed();
    if (trimmed.isEmpty()) {
        return {};
    }
    QStringList tokens;
    QString current;
    for (int i = 0; i < trimmed.size(); ++i) {
        const QChar ch = trimmed.at(i);
        if (ch == QLatin1Char('+')) {
            const auto part = current.trimmed();
            if (!part.isEmpty()) {
                tokens.append(part);
                current.clear();
            } else if (!tokens.isEmpty() && i == trimmed.size() - 1) {
                tokens.append(QStringLiteral("+"));
                current.clear();
            } else {
                return trimmed;
            }
        } else {
            current.append(ch);
        }
    }
    if (!current.trimmed().isEmpty()) {
        tokens.append(current.trimmed());
    }
    if (tokens.isEmpty()) {
        return {};
    }

    bool meta = false;
    bool ctrl = false;
    bool alt = false;
    bool shift = false;
    QStringList keys;
    for (const auto &token : tokens) {
        const auto lower = token.toLower();
        if (lower == QLatin1String("meta") || lower == QLatin1String("super")
            || lower == QLatin1String("win") || lower == QLatin1String("windows")
            || lower == QLatin1String("mod4") || lower == QLatin1String("cmd")
            || lower == QLatin1String("command")) {
            meta = true;
        } else if (lower == QLatin1String("ctrl") || lower == QLatin1String("control")
                   || lower == QLatin1String("ctl")) {
            ctrl = true;
        } else if (lower == QLatin1String("alt") || lower == QLatin1String("option")
                   || lower == QLatin1String("opt")) {
            alt = true;
        } else if (lower == QLatin1String("shift")) {
            shift = true;
        } else {
            QString key = token;
            if (lower == QLatin1String("plus")) key = QStringLiteral("+");
            else if (lower == QLatin1String("minus")) key = QStringLiteral("-");
            else if (lower == QLatin1String("enter") || lower == QLatin1String("return")) key = QStringLiteral("Return");
            else if (lower == QLatin1String("tab")) key = QStringLiteral("Tab");
            else if (lower == QLatin1String("backtab")) key = QStringLiteral("Backtab");
            else if (lower == QLatin1String("space") || lower == QLatin1String("spacebar")) key = QStringLiteral("Space");
            else if (lower == QLatin1String("backspace") || lower == QLatin1String("bs")) key = QStringLiteral("Backspace");
            else if (lower == QLatin1String("del") || lower == QLatin1String("delete")) key = QStringLiteral("Delete");
            else if (lower == QLatin1String("ins") || lower == QLatin1String("insert")) key = QStringLiteral("Insert");
            else if (lower == QLatin1String("esc") || lower == QLatin1String("escape")) key = QStringLiteral("Esc");
            else if (lower == QLatin1String("pgup") || lower == QLatin1String("pageup") || lower == QLatin1String("prior")) key = QStringLiteral("PgUp");
            else if (lower == QLatin1String("pgdown") || lower == QLatin1String("pagedown") || lower == QLatin1String("next")) key = QStringLiteral("PgDown");
            else if (lower == QLatin1String("home")) key = QStringLiteral("Home");
            else if (lower == QLatin1String("end")) key = QStringLiteral("End");
            else if (lower == QLatin1String("left")) key = QStringLiteral("Left");
            else if (lower == QLatin1String("right")) key = QStringLiteral("Right");
            else if (lower == QLatin1String("up")) key = QStringLiteral("Up");
            else if (lower == QLatin1String("down")) key = QStringLiteral("Down");
            else if (lower == QLatin1String("print") || lower == QLatin1String("prtsc") || lower == QLatin1String("printscreen")) key = QStringLiteral("Print");
            else if (lower == QLatin1String("pause")) key = QStringLiteral("Pause");
            else if (lower.startsWith(QLatin1Char('f')) && lower.size() <= 3) {
                bool ok = false;
                const int num = lower.mid(1).toInt(&ok);
                if (ok && num >= 1 && num <= 24) {
                    key = QStringLiteral("F%1").arg(num);
                }
            } else if (key.size() == 1 && key.at(0).isLetter()) {
                const auto upper = key.toUpper();
                if (upper.size() == 1) {
                    key = upper;
                }
            }
            keys.append(key);
        }
    }
    if (keys.size() != 1) {
        return trimmed;
    }
    QStringList result;
    if (meta) result.append(QStringLiteral("Meta"));
    if (ctrl) result.append(QStringLiteral("Ctrl"));
    if (alt) result.append(QStringLiteral("Alt"));
    if (shift) result.append(QStringLiteral("Shift"));
    result.append(keys.first());
    return result.join(QLatin1Char('+'));
}

QHash<QString, QString> defaultShortcuts()
{
    QHash<QString, QString> result{
        {QStringLiteral("switcher"), QStringLiteral("Meta+Tab")},
        {QStringLiteral("previous"), QStringLiteral("Meta+Ctrl+F5")},
        {QStringLiteral("next"), QStringLiteral("Meta+Ctrl+F6")},
        {QStringLiteral("restore"), QStringLiteral("Meta+Ctrl+Home")},
        {QStringLiteral("settings"), QStringLiteral("Meta+Ctrl+Up")}
    };
    for (int i = 1; i <= 10; ++i) {
        result.insert(QStringLiteral("collection-%1").arg(i), QStringLiteral("Meta+Ctrl+%1").arg(i % 10));
    }
    return result;
}

ReadJson readJson(const QString &path)
{
    QFile file(path);
    if (!file.exists()) {
        return {};
    }
    if (!file.open(QIODevice::ReadOnly) || file.size() > fileLimit) {
        return { {}, QStringLiteral("Could not read %1.").arg(QFileInfo(path).fileName()) };
    }
    const auto document = QJsonDocument::fromJson(file.read(fileLimit + 1));
    if (!document.isObject()) {
        return { {}, QStringLiteral("%1 is invalid. The existing file is preserved.").arg(QFileInfo(path).fileName()) };
    }
    return { document.object(), {} };
}

QString appearanceName(Appearance appearance)
{
    switch (appearance) {
    case Appearance::Light: return QStringLiteral("light");
    case Appearance::Dark: return QStringLiteral("dark");
    case Appearance::System: return QStringLiteral("system");
    }
    return QStringLiteral("system");
}

Preferences parsePreferences(const QJsonObject &object)
{
    Preferences result;
    result.shortcuts = defaultShortcuts();
    const auto savedShortcuts = strings(object.value("shortcuts").toObject());
    for (auto it = result.shortcuts.begin(); it != result.shortcuts.end(); ++it) {
        it.value() = normalizeShortcutText(savedShortcuts.value(it.key(), it.value()));
    }
    result.active = textField(object, "active");
    const auto mode = textField(object, "quickMode");
    result.quickMode = mode == "hidden" ? QuickMode::Hidden : mode == "merged" ? QuickMode::Merged : QuickMode::Separate;
    const auto appearance = object.value("appearance").toString();
    if (appearance == QStringLiteral("light")) {
        result.appearance = Appearance::Light;
    } else if (appearance == QStringLiteral("dark")) {
        result.appearance = Appearance::Dark;
    }
    result.browserFamily = object.value("browserFamily").toString("any").left(32);
    result.groupWindows = object.value("groupWindows").toBool();
    result.searchAll = object.value("searchAll").toBool(true);
    result.applyWhileBrowsing = object.value("applyWhileBrowsing").toBool();
    result.reopen = object.value("reopen").toBool(true);
    result.adaptive = object.value("adaptive").toBool(true);
    result.fit = object.value("fit").toBool(true);
    result.track = object.value("track").toBool(true);
    result.connectDuplicates = object.value("connectDuplicates").toBool(true);
    result.shortcutsEnabled = object.value("shortcutsEnabled").toBool();
    result.browserFallback = object.value("browserFallback").toBool(true);
    result.sanitize = object.value("sanitize").toBool(true);
    result.autoManageDesktops = object.value("autoManageDesktops").toBool(true);
    result.keepRunningInBackground = object.value("keepRunningInBackground").toBool(true);
    result.usageMin = std::clamp(object.value("usageMin").toDouble(0.8), 0.55, 1.0);
    result.usageMax = std::clamp(object.value("usageMax").toDouble(1.25), 1.0, 1.5);
    result.iconMin = std::clamp(object.value("iconMin").toInt(32), 20, 64);
    result.iconMax = std::clamp(object.value("iconMax").toInt(56), result.iconMin, 80);

    QSet<QString> ids;
    for (const auto &value : object.value("collections").toArray()) {
        if (result.collections.size() >= 64) {
            break;
        }
        const auto item = value.toObject();
        auto id = textField(item, "id");
        if (id.isEmpty() || id.startsWith('@') || ids.contains(id)) {
            continue;
        }
        ids.insert(id);
        auto name = textField(item, "name", 80).trimmed();
        result.collections.append(Collection{
            .id = id, .name = name.isEmpty() ? QStringLiteral("Collection") : name,
            .desktop = textField(item, "desktop"), .output = textField(item, "output"),
            .desktopsByOutput = strings(item.value("outputs").toObject(), 64),
            .browser = textField(item, "browser"), .editor = textField(item, "editor")
        });
    }
    const auto apps = object.value("apps").toObject();
    for (auto it = apps.begin(); it != apps.end() && result.apps.size() < 2048; ++it) {
        if (it.key().isEmpty() || it.key().size() > 255 || it.key().startsWith(QLatin1String("window:"))) {
            continue;
        }
        const auto item = it.value().toObject();
        AppRule rule{
            .name = textField(item, "name", 100), .match = textField(item, "match"),
            .newWindowAction = textField(item, "newWindowAction"),
            .quick = item.value("quick").toBool(), .searchOnly = item.value("searchOnly").toBool(),
            .blocked = item.value("blocked").toBool(), .perCollection = item.value("perCollection").toBool(),
            .allDesktops = item.value("allDesktops").toBool()
        };
        for (const auto &id : item.value("collections").toArray()) {
            if (ids.contains(id.toString())) {
                rule.collections.insert(id.toString());
            }
        }
        result.apps.insert(it.key(), rule);
    }
    const auto routes = strings(object.value("routes").toObject(), 256);
    for (auto it = routes.cbegin(); it != routes.cend(); ++it) {
        if (QUuid id(it.key()); !id.isNull() && it.value().endsWith(QLatin1String(".desktop"))) {
            result.routes.insert(id.toString(QUuid::WithoutBraces), it.value());
        }
    }
    return result;
}

QJsonObject preferencesJson(const Preferences &settings)
{
    QJsonArray collections;
    for (const auto &collection : settings.collections) {
        collections.append(QJsonObject{
            {"id", collection.id}, {"name", collection.name}, {"desktop", collection.desktop},
            {"output", collection.output}, {"outputs", objectFrom(collection.desktopsByOutput)},
            {"browser", collection.browser}, {"editor", collection.editor}
        });
    }
    QJsonObject apps;
    for (auto it = settings.apps.cbegin(); it != settings.apps.cend(); ++it) {
        const auto &rule = it.value();
        QStringList ids(rule.collections.begin(), rule.collections.end());
        ids.sort();
        apps.insert(it.key(), QJsonObject{
            {"collections", QJsonArray::fromStringList(ids)}, {"name", rule.name},
            {"match", rule.match}, {"newWindowAction", rule.newWindowAction}, {"quick", rule.quick},
            {"searchOnly", rule.searchOnly}, {"blocked", rule.blocked},
            {"perCollection", rule.perCollection}, {"allDesktops", rule.allDesktops}
        });
    }
    return {
        {"version", 1}, {"collections", collections}, {"active", settings.active}, {"apps", apps},
        {"quickMode", settings.quickMode == QuickMode::Hidden ? "hidden" : settings.quickMode == QuickMode::Merged ? "merged" : "separate"},
        {"appearance", appearanceName(settings.appearance)},
        {"groupWindows", settings.groupWindows}, {"searchAll", settings.searchAll},
        {"applyWhileBrowsing", settings.applyWhileBrowsing}, {"reopen", settings.reopen},
        {"adaptive", settings.adaptive}, {"fit", settings.fit}, {"track", settings.track},
        {"connectDuplicates", settings.connectDuplicates}, {"shortcutsEnabled", settings.shortcutsEnabled},
        {"browserFamily", settings.browserFamily}, {"browserFallback", settings.browserFallback}, {"sanitize", settings.sanitize},
        {"autoManageDesktops", settings.autoManageDesktops}, {"keepRunningInBackground", settings.keepRunningInBackground},
        {"usageMin", settings.usageMin}, {"usageMax", settings.usageMax}, {"iconMin", settings.iconMin}, {"iconMax", settings.iconMax},
        {"shortcuts", objectFrom(settings.shortcuts)}, {"routes", objectFrom(settings.routes)}
    };
}

LocalFiles::LocalFiles(const QString &directory, QObject *parent) : QObject(parent), path(directory)
{
    writer.setMaxThreadCount(1);
}

LocalFiles::~LocalFiles()
{
    writer.waitForDone();
}

void LocalFiles::save(const QString &name, const QJsonObject &object)
{
    writer.start([this, name, object] {
        QSaveFile file(QDir(path).filePath(name));
        const auto bytes = QJsonDocument(object).toJson();
        if (bytes.size() > fileLimit || !QDir().mkpath(path) || !file.open(QIODevice::WriteOnly)
            || !file.setPermissions(QFile::ReadOwner | QFile::WriteOwner)
            || file.write(bytes) != bytes.size() || !file.commit()) {
            Q_EMIT failure(QStringLiteral("Could not save %1.").arg(name));
        }
    });
}

void Usage::load(const QJsonObject &object)
{
    salt = textField(object, "salt", 40);
    if (QUuid(salt).isNull()) {
        clear();
        return;
    }
    counts.clear();
    timestamps.clear();
    days.clear();
    activations = 0;
    const auto saved = object.value("counts").toObject();
    const auto times = object.value("lastUsed").toObject();
    for (auto it = saved.begin(); it != saved.end() && counts.size() < maxUsage; ++it) {
        if (it.key().size() == 64 && it.value().toInt() > 0) {
            counts.insert(it.key(), std::min(it.value().toInt(), 999));
            activations += counts.value(it.key());
            if (const auto time = times.value(it.key()).toInteger(); time > 0) {
                timestamps.insert(it.key(), time);
            }
        }
    }
    activations = std::max(0, object.value("activations").toInt(activations));
    last = std::max<qint64>(0, object.value("lastActivation").toInteger());
    const auto history = object.value("days").toObject();
    const auto today = QDate::currentDate();
    for (auto it = history.begin(); it != history.end(); ++it) {
        const auto day = QDate::fromString(it.key(), Qt::ISODate);
        if (day.isValid() && day >= today.addDays(-30) && day <= today && it.value().toInt() > 0) {
            days.insert(day, it.value().toInt());
        }
    }
}

QJsonObject Usage::json() const
{
    QJsonObject saved;
    QJsonObject times;
    QJsonObject history;
    for (auto it = counts.cbegin(); it != counts.cend(); ++it) {
        saved.insert(it.key(), it.value());
        if (const auto time = timestamps.value(it.key()); time > 0) {
            times.insert(it.key(), time);
        }
    }
    for (auto it = days.cbegin(); it != days.cend(); ++it) {
        history.insert(it.key().toString(Qt::ISODate), it.value());
    }
    return {{"salt", salt}, {"counts", saved}, {"lastUsed", times}, {"days", history},
        {"lastActivation", last}, {"activations", activations}};
}

QString Usage::key(const QString &app) const
{
    return QString::fromLatin1(QCryptographicHash::hash((salt + app).toUtf8(), QCryptographicHash::Sha256).toHex());
}

int Usage::count(const QString &app) const
{
    return counts.value(key(app));
}

qint64 Usage::lastUsed(const QString &app) const
{
    return timestamps.value(key(app));
}

int Usage::maximum() const
{
    return counts.isEmpty() ? 0 : *std::max_element(counts.cbegin(), counts.cend());
}

void Usage::record(const QString &app)
{
    if (app.isEmpty() || app.startsWith(QLatin1String("window:"))) {
        return;
    }
    const auto identifier = key(app);
    const auto date = QDate::currentDate();
    last = QDateTime::currentMSecsSinceEpoch();
    timestamps.insert(identifier, last);
    if (activations < std::numeric_limits<int>::max()) {
        ++activations;
    }
    auto &today = days[date];
    if (today < std::numeric_limits<int>::max()) {
        ++today;
    }
    days.removeIf([date](const QHash<QDate, int>::iterator &entry) {
        return entry.key() < date.addDays(-30) || entry.key() > date;
    });
    if (++counts[identifier] >= 1000) {
        for (auto &count : counts) {
            count = std::max(1, count / 2);
        }
    }
    if (counts.size() > maxUsage) {
        auto weakest = counts.begin();
        for (auto it = counts.begin(); it != counts.end(); ++it) {
            if (it.value() < weakest.value() || (it.value() == weakest.value() && it.key() > weakest.key())) {
                weakest = it;
            }
        }
        timestamps.remove(weakest.key());
        counts.erase(weakest);
    }
}

void Usage::clear()
{
    salt = QUuid::createUuid().toString(QUuid::WithoutBraces);
    counts.clear();
    timestamps.clear();
    days.clear();
    last = 0;
    activations = 0;
}

void Usage::remove(const QString &app)
{
    counts.remove(key(app));
    timestamps.remove(key(app));
}

}
