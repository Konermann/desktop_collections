#include "controller.h"
#include "links.h"

#include <QClipboard>
#include <QDateTime>
#include <QDir>
#include <QGuiApplication>
#include <QIcon>
#include <QLocale>
#include <QScreen>
#include <algorithm>

namespace dc {

QString Controller::activeName() const
{
    const auto *collection = findCollection(prefs, prefs.active);
    return collection ? collection->name : QStringLiteral("No collection");
}

bool Controller::outOfSync() const
{
    const auto *collection = findCollection(prefs, prefs.active);
    return kwin.ready() && collection && !desktopsReached(desktopTargets(*collection, work));
}

QVariantList Controller::collections() const
{
    QVariantList result;
    for (const auto &collection : prefs.collections) {
        QVariantMap assignments;
        for (auto it = collection.desktopsByOutput.cbegin(); it != collection.desktopsByOutput.cend(); ++it) {
            assignments.insert(it.key(), it.value());
        }
        result.append(QVariantMap{{"id", collection.id}, {"name", collection.name}, {"desktop", collection.desktop},
            {"output", collection.output}, {"assignments", assignments}, {"browser", collection.browser},
            {"editor", collection.editor}, {"active", collection.id == prefs.active}});
    }
    return result;
}

QVariantList Controller::desktops() const
{
    QVariantList result;
    for (const auto &desktop : work.desktops) {
        result.append(QVariantMap{{"id", desktop.id}, {"name", desktop.name}});
    }
    return result;
}

QVariantList Controller::outputs() const
{
    QVariantList result;
    for (const auto *screen : QGuiApplication::screens()) {
        const auto id = screen->name();
        const auto desktop = work.visibleDesktops.value(id);
        if (!desktop.isEmpty()) {
            result.append(QVariantMap{{"id", id}, {"name", id}, {"desktop", work.desktopName(desktop)},
                {"desktopId", desktop}, {"scale", work.outputScales.value(id)},
                {"width", screen->geometry().width()}, {"height", screen->geometry().height()},
                {"primary", screen == QGuiApplication::primaryScreen()}});
        }
    }
    return result;
}

QVariantList Controller::apps() const
{
    QList<QVariantMap> sorted;
    for (auto it = running.apps.cbegin(); it != running.apps.cend(); ++it) {
        if (!it->listed && !prefs.apps.contains(it.key()) && !running.windowsForApp.contains(it.key())) {
            continue;
        }
        const auto rule = prefs.apps.value(it.key());
        sorted.append({{"id", it.key()}, {"name", rule.name.isEmpty() ? it->name : rule.name}, {"icon", it->icon},
            {"running", running.windowsForApp.contains(it.key())}, {"launchable", it->canLaunch},
            {"browser", isBrowser(it.value())}, {"editor", !editorScheme(it.value()).isEmpty()}});
    }
    std::sort(sorted.begin(), sorted.end(), [](const auto &a, const auto &b) {
        return QString::localeAwareCompare(a.value("name").toString(), b.value("name").toString()) < 0;
    });
    QVariantList result;
    for (const auto &app : sorted) {
        result.append(app);
    }
    return result;
}

QVariantMap Controller::options() const
{
    return {{"quickMode", int(prefs.quickMode)}, {"groupWindows", prefs.groupWindows}, {"searchAll", prefs.searchAll},
        {"appearance", appearanceName(prefs.appearance)},
        {"applyWhileBrowsing", prefs.applyWhileBrowsing}, {"reopen", prefs.reopen}, {"adaptive", prefs.adaptive},
        {"fit", prefs.fit}, {"track", prefs.track}, {"connectDuplicates", prefs.connectDuplicates},
        {"shortcutsEnabled", prefs.shortcutsEnabled}, {"browserFamily", prefs.browserFamily},
        {"browserFallback", prefs.browserFallback}, {"sanitize", prefs.sanitize},
        {"autoManageDesktops", prefs.autoManageDesktops},
        {"keepRunningInBackground", prefs.keepRunningInBackground},
        {"usageMin", prefs.usageMin},
        {"usageMax", prefs.usageMax}, {"iconMin", prefs.iconMin}, {"iconMax", prefs.iconMax}};
}

QVariantMap Controller::settingsState() const
{
    auto applications = apps();
    QVariantList used;
    const auto dateString = [](qint64 value, const QString &format) {
        return value > 0 ? QLocale().toString(QDateTime::fromMSecsSinceEpoch(value), format) : QString();
    };
    for (auto &row : applications) {
        auto app = row.toMap();
        const auto id = app.value("id").toString();
        const auto rule = appRule(id);
        const auto count = rule.value("usage").toInt();
        if (count > 0) {
            used.append(QVariantMap{{"id", id}, {"name", app.value("name")}, {"count", count},
                {"date", dateString(usage.lastUsed(id), QStringLiteral("d MMM"))}});
        }
        app.insert("rule", rule);
        app.insert("configured", prefs.apps.contains(id));
        row = app;
    }
    std::stable_sort(used.begin(), used.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("count").toInt() > b.toMap().value("count").toInt();
    });
    QVariantList recent;
    const auto today = QDate::currentDate();
    for (int day = -6; day <= 0; ++day) {
        const auto date = today.addDays(day);
        recent.append(QVariantMap{{"name", QLocale().toString(date, QStringLiteral("ddd"))},
            {"date", QLocale().toString(date, QStringLiteral("d MMM"))}, {"count", usage.activity(date)}});
    }
    auto fields = shortcutFields();
    const auto defaults = defaultShortcuts();
    for (auto &field : fields) {
        auto entry = field.toMap();
        entry.insert("default", defaults.value(entry.value("id").toString()));
        field = entry;
    }
    return {{"collections", collections()}, {"desktops", desktops()}, {"outputs", outputs()},
        {"apps", applications}, {"shortcuts", fields}, {"links", appLinks()}, {"options", options()},
        {"active", prefs.active}, {"configPath", configPath()}, {"notice", notice()},
        {"ready", ready()}, {"independent", independentOutputs()}, {"outOfSync", outOfSync()},
        {"usage", QVariantMap{{"total", usage.total()}, {"tracked", usage.tracked()}, {"apps", used},
            {"last", dateString(usage.lastActivation(), QStringLiteral("d MMM yyyy 'at' HH:mm"))}, {"recent", recent}}}};
}

QVariantMap Controller::diagnostics() const
{
    QVariantList windows;
    const auto active = kwin.activeWindow();
    for (const auto &window : running.windows) {
        windows.append(QVariantMap{{"id", window.id}, {"app", running.appForWindow.value(window.id)},
            {"title", window.title}, {"output", window.output}, {"desktops", window.desktops},
            {"activities", QStringList(window.activities.begin(), window.activities.end())},
            {"active", active.id == window.id}, {"movable", window.movable},
            {"sticky", window.sticky}, {"minimized", window.minimized}});
    }
    return {{"ready", kwin.ready()}, {"activity", work.activity}, {"independent", independentOutputs()},
        {"active", active.id}, {"desktops", desktops()}, {"outputs", outputs()}, {"windows", windows},
        {"collection", activeName()}, {"outOfSync", outOfSync()}};
}

void Controller::refreshApplications()
{
    applications.refresh();
}

void Controller::assignApps(const QStringList &apps, const QStringList &collections, bool quick, bool searchOnly)
{
    for (const auto &app : apps) {
        if (!canEditApp(app)) {
            continue;
        }
        auto &rule = prefs.apps[app];
        rule.quick |= quick;
        rule.searchOnly |= searchOnly;
        for (const auto &id : collections) {
            if (findCollection(prefs, id)) {
                rule.collections.insert(id);
            }
        }
    }
    changedPreferences();
}

void Controller::resetOptions()
{
    auto json = preferencesJson(prefs);
    for (const auto &key : {"quickMode", "groupWindows", "searchAll", "applyWhileBrowsing", "reopen",
                           "adaptive", "fit", "track", "connectDuplicates", "autoManageDesktops",
                           "usageMin", "usageMax", "iconMin", "iconMax"}) {
        json.remove(QString::fromLatin1(key));
    }
    prefs = parsePreferences(json);
    changedPreferences();
}

QStringList Controller::orderedOutputIds() const
{
    QStringList result;
    for (const auto *screen : QGuiApplication::screens()) {
        if (work.visibleDesktops.contains(screen->name())) {
            result.append(screen->name());
        }
    }
    return result;
}

void Controller::repairMissingDesktops()
{
    if (work.desktops.isEmpty()) {
        return;
    }
    for (int i = 0; i < prefs.collections.size(); ++i) {
        auto &collection = prefs.collections[i];
        if (!work.hasDesktop(collection.desktop)) {
            collection.desktop = work.desktops[i % work.desktops.size()].id;
        }
        for (auto it = collection.desktopsByOutput.begin(); it != collection.desktopsByOutput.end();) {
            if (!work.hasDesktop(it.value())) {
                it = collection.desktopsByOutput.erase(it);
            } else {
                ++it;
            }
        }
    }
}

void Controller::startDesktopReconciliation(bool resetAssignments, const QString &preferredRemoval,
                                            const QString &addedCollectionId)
{
    if (desktopReconcile) {
        setNotice(QStringLiteral("Virtual desktop reconciliation is already running."));
        return;
    }
    if (!kwin.ready() || kwin.locked()) {
        if (resetAssignments) {
            setNotice(QStringLiteral("Waiting for KWin before managing virtual desktops."));
        }
        return;
    }
    const auto ordered = orderedOutputIds();
    QSet<QString> referenced;
    if (!resetAssignments) {
        for (const auto &collection : prefs.collections) {
            if (!collection.desktop.isEmpty()) {
                referenced.insert(collection.desktop);
            }
            for (const auto &desktop : collection.desktopsByOutput) {
                if (!desktop.isEmpty()) {
                    referenced.insert(desktop);
                }
            }
        }
    }
    const auto plan = planDesktopReconciliation(work, int(prefs.collections.size()), int(ordered.size()),
                                                preferredRemoval, referenced);
    if (plan.additions == 0 && plan.removals.isEmpty()) {
        if (resetAssignments) {
            resetCollectionDesktopAssignments(prefs, work, ordered);
            changedPreferences();
            setNotice(QStringLiteral("Virtual desktops already match %1 collection(s). Desktop assignments were reset.")
                          .arg(prefs.collections.size()));
        }
        return;
    }

    QSet<QString> beforeIds;
    for (const auto &desktop : work.desktops) {
        beforeIds.insert(desktop.id);
    }
    const auto *addedCollection = addedCollectionId.isEmpty() ? nullptr : findCollection(prefs, addedCollectionId);
    int added = 0;
    for (int i = 0; i < plan.additions; ++i) {
        const auto name = (plan.additions == 1 && addedCollection)
            ? addedCollection->name
            : QStringLiteral("Desktop %1").arg(work.desktops.size() + i + 1);
        if (kwin.createDesktop(name, int(work.desktops.size()) + i)) {
            ++added;
        }
    }
    int removed = 0;
    for (const auto &id : plan.removals) {
        if (kwin.removeDesktop(id)) {
            ++removed;
        }
    }
    if (added == 0 && removed == 0) {
        setNotice(QStringLiteral("KWin did not accept the virtual desktop changes."));
        return;
    }
    desktopReconcile = DesktopReconcile{
        .targetCount = int(work.desktops.size()) + added - removed,
        .added = added,
        .removed = removed,
        .resetAssignments = resetAssignments,
        .addedCollectionId = addedCollectionId,
        .beforeDesktopIds = beforeIds
    };
    reconcileTimer.start(2500);
    setNotice(QStringLiteral("Updating KWin virtual desktops…"));
}

void Controller::continueDesktopReconciliation()
{
    if (!desktopReconcile || !kwin.ready()) {
        return;
    }
    if (work.desktops.size() == desktopReconcile->targetCount) {
        finishDesktopReconciliation(false);
    }
}

void Controller::finishDesktopReconciliation(bool timedOut)
{
    if (!desktopReconcile) {
        return;
    }
    reconcileTimer.stop();
    const auto state = *std::exchange(desktopReconcile, std::nullopt);
    const auto ordered = orderedOutputIds();
    if (state.resetAssignments) {
        resetCollectionDesktopAssignments(prefs, work, ordered);
    } else if (!state.addedCollectionId.isEmpty()) {
        QStringList created;
        for (const auto &desktop : work.desktops) {
            if (!state.beforeDesktopIds.contains(desktop.id)) {
                created.append(desktop.id);
            }
        }
        const int idx = collectionIndex(prefs, state.addedCollectionId);
        if (idx >= 0 && !created.isEmpty()) {
            auto &collection = prefs.collections[idx];
            collection.desktop = created.first();
            if (work.independentOutputs && ordered.size() > 1) {
                for (int m = 0; m < ordered.size(); ++m) {
                    collection.desktopsByOutput.insert(ordered[m], created[m % created.size()]);
                }
            }
        }
    }
    repairMissingDesktops();
    preferenceTimer.start(200);
    const auto summary = QStringLiteral("Added %1, removed %2.").arg(state.added).arg(state.removed);
    if (timedOut) {
        setNotice(QStringLiteral("KWin reported %1 virtual desktop(s); expected %2. %3")
                      .arg(work.desktops.size()).arg(state.targetCount).arg(summary));
        rebuild();
    } else if (state.resetAssignments) {
        setNotice(QStringLiteral("Matched %1 virtual desktop(s) to %2 collection(s) and reset assignments. %3")
                      .arg(work.desktops.size()).arg(prefs.collections.size()).arg(summary));
    } else {
        setNotice(QStringLiteral("Matched %1 virtual desktop(s) to %2 collection(s). %3")
                      .arg(work.desktops.size()).arg(prefs.collections.size()).arg(summary));
    }
}

void Controller::refreshDisplays()
{
    kwin.refreshConfig();
    work = kwin.workspace();
    const auto ordered = orderedOutputIds();
    if (work.independentOutputs && ordered.size() > 1 && !work.desktops.isEmpty()) {
        const int collections = int(prefs.collections.size());
        const int desktops = int(work.desktops.size());
        for (int i = 0; i < collections; ++i) {
            auto &collection = prefs.collections[i];
            for (int m = 0; m < ordered.size(); ++m) {
                if (!collection.desktopsByOutput.contains(ordered[m])
                    || !work.hasDesktop(collection.desktopsByOutput.value(ordered[m]))) {
                    const int slot = (m * collections + i) % desktops;
                    collection.desktopsByOutput.insert(ordered[m], work.desktops[slot].id);
                }
            }
        }
    }
    repairMissingDesktops();
    changedPreferences();
    setNotice(QStringLiteral("Displays refreshed."));
}

void Controller::resetDesktopAssignments()
{
    if (work.desktops.isEmpty() || prefs.collections.isEmpty()) {
        return;
    }
    resetCollectionDesktopAssignments(prefs, work, orderedOutputIds());
    changedPreferences();
    setNotice(QStringLiteral("Reset desktop assignments for %1 collection(s).").arg(prefs.collections.size()));
}

void Controller::equalizeDesktops()
{
    kwin.refreshConfig();
    work = kwin.workspace();
    startDesktopReconciliation(true);
}

void Controller::addCollection()
{
    if (prefs.collections.size() >= 64) {
        return;
    }
    QSet<QString> used;
    for (const auto &entry : prefs.collections) {
        used.insert(entry.desktop);
    }
    QString desktop;
    for (const auto &candidate : work.desktops) {
        if (!used.contains(candidate.id)) {
            desktop = candidate.id;
            break;
        }
    }
    if (desktop.isEmpty()) {
        desktop = work.legacyDesktop.isEmpty() && !work.desktops.isEmpty()
            ? work.desktops.first().id : work.legacyDesktop;
    }
    const auto id = newId();
    prefs.collections.append(Collection{ .id = id,
        .name = QStringLiteral("Collection %1").arg(prefs.collections.size() + 1), .desktop = desktop });
    changedPreferences();
    if (prefs.autoManageDesktops) {
        startDesktopReconciliation(false, {}, id);
    }
}

void Controller::removeCollection(const QString &id)
{
    const auto index = collectionIndex(prefs, id);
    if (index >= 0 && prefs.collections.size() > 1) {
        const auto removedDesktop = prefs.collections[index].desktop;
        prefs.collections.removeAt(index);
        for (auto &rule : prefs.apps) {
            rule.collections.remove(id);
        }
        changedPreferences();
        if (prefs.autoManageDesktops) {
            startDesktopReconciliation(false, removedDesktop);
        }
    }
}

void Controller::reorderCollection(const QString &id, int offset)
{
    const auto index = collectionIndex(prefs, id);
    const auto next = index + (offset < 0 ? -1 : 1);
    if (index >= 0 && next >= 0 && next < prefs.collections.size()) {
        prefs.collections.move(index, next);
        changedPreferences();
    }
}

void Controller::editCollection(const QString &id, const QString &field, const QString &value)
{
    const auto index = collectionIndex(prefs, id);
    if (index < 0) {
        return;
    }
    auto &collection = prefs.collections[index];
    if (field == "name" && !value.trimmed().isEmpty()) {
        collection.name = value.trimmed().left(80);
    } else if (field == "desktop" && work.hasDesktop(value)) {
        collection.desktop = value;
    } else if (field == "output" && (value.isEmpty() || work.visibleDesktops.contains(value))) {
        collection.output = value;
    } else if (field == "browser" && (value.isEmpty() || isBrowser(running.apps.value(value)))) {
        collection.browser = value;
    } else if (field == "editor" && (value.isEmpty() || !editorScheme(running.apps.value(value)).isEmpty())) {
        collection.editor = value;
    } else {
        return;
    }
    changedPreferences();
}

void Controller::setOutputDesktop(const QString &id, const QString &output, const QString &desktop)
{
    const auto index = collectionIndex(prefs, id);
    if (index >= 0 && work.visibleDesktops.contains(output) && (desktop.isEmpty() || work.hasDesktop(desktop))) {
        auto &target = prefs.collections[index].desktopsByOutput;
        if (desktop.isEmpty()) {
            target.remove(output);
        } else {
            target.insert(output, desktop);
        }
        changedPreferences();
    }
}

bool Controller::canEditApp(const QString &id) const
{
    return running.apps.contains(id) && !id.isEmpty() && id.size() <= 255 && !id.startsWith(QLatin1String("window:"))
        && (prefs.apps.contains(id) || prefs.apps.size() < 2048);
}

QVariantMap Controller::appRule(const QString &id) const
{
    const auto rule = prefs.apps.value(id);
    QVariantList actions{QVariantMap{{"id", ""}, {"name", "Automatic"}}};
    const auto available = running.apps.value(id).actions;
    for (auto it = available.cbegin(); it != available.cend(); ++it) {
        actions.append(QVariantMap{{"id", it.key()}, {"name", it.value()}});
    }
    return {{"name", rule.name}, {"match", rule.match}, {"quick", rule.quick}, {"searchOnly", rule.searchOnly},
        {"blocked", rule.blocked}, {"perCollection", rule.perCollection}, {"allDesktops", rule.allDesktops},
        {"newWindowAction", rule.newWindowAction}, {"actions", actions}, {"editable", canEditApp(id)},
        {"collections", QStringList(rule.collections.begin(), rule.collections.end())}, {"usage", usage.count(id)}};
}

void Controller::editApp(const QString &id, const QString &field, const QVariant &value)
{
    if (!canEditApp(id)) {
        return;
    }
    auto rule = prefs.apps.value(id);
    if (field == "name") {
        rule.name = value.toString().trimmed().left(100);
    } else if (field == "match" && running.apps.value(id).canLaunch) {
        rule.match = value.toString().trimmed().left(255);
    } else if (field == "newWindowAction" && (value.toString().isEmpty() || running.apps.value(id).actions.contains(value.toString()))) {
        rule.newWindowAction = value.toString();
    } else if (field == "quick") {
        rule.quick = value.toBool();
    } else if (field == "searchOnly") {
        rule.searchOnly = value.toBool();
    } else if (field == "blocked") {
        rule.blocked = value.toBool();
    } else if (field == "perCollection") {
        rule.perCollection = value.toBool();
    } else if (field == "allDesktops") {
        rule.allDesktops = value.toBool();
    } else {
        return;
    }
    prefs.apps.insert(id, rule);
    changedPreferences();
}

void Controller::assignApp(const QString &app, const QString &collection, bool assigned)
{
    if (!canEditApp(app) || !findCollection(prefs, collection)) {
        return;
    }
    if (assigned) {
        prefs.apps[app].collections.insert(collection);
    } else {
        prefs.apps[app].collections.remove(collection);
    }
    changedPreferences();
}

void Controller::setOption(const QString &key, const QVariant &value)
{
    // Round-trip through the same bounds and defaults as persisted settings.
    static const QSet<QString> keys{
        "groupWindows", "searchAll", "applyWhileBrowsing", "reopen", "adaptive", "fit", "track",
        "connectDuplicates", "browserFamily", "browserFallback", "sanitize", "autoManageDesktops",
        "keepRunningInBackground", "usageMin", "usageMax", "iconMin", "iconMax",
        "appearance"
    };
    if (key == "quickMode") {
        prefs.quickMode = static_cast<QuickMode>(std::clamp(value.toInt(), 0, 2));
    } else if (keys.contains(key)) {
        auto json = preferencesJson(prefs);
        json.insert(key, QJsonValue::fromVariant(value));
        prefs = parsePreferences(json);
    } else {
        return;
    }
    changedPreferences();
}

void Controller::changeShortcut(const QString &id, const QString &key, bool force)
{
    const auto result = shortcuts.change(id, key.trimmed(), force, prefs.shortcuts);
    if (result.ok) {
        if (!result.displacedId.isEmpty()) {
            prefs.shortcuts.insert(result.displacedId, QString());
        }
        prefs.shortcuts.insert(id, result.key);
        preferenceTimer.start(200);
        setNotice(QString());
        Q_EMIT settingsChanged();
    }
    Q_EMIT shortcutResult(QVariantMap{
        {"ok", result.ok},
        {"id", result.id},
        {"key", result.key},
        {"error", result.error},
        {"conflictOwner", result.conflictOwner},
        {"conflictAction", result.conflictAction},
        {"canReassign", result.canReassign},
    });
}

void Controller::enableShortcuts(bool enabled)
{
    if (prefs.shortcutsEnabled && enabled) {
        return;
    }
    prefs.shortcutsEnabled = enabled;
    if (enabled) {
        shortcuts.enable(prefs.shortcuts);
    } else {
        shortcuts.disable();
    }
    savePreferences();
    Q_EMIT settingsChanged();
}

void Controller::changedPreferences()
{
    preferenceTimer.start(200);
    rebuild();
}

void Controller::savePreferences()
{
    if (settingsError.isEmpty()) {
        files.save(QStringLiteral("settings.json"), preferencesJson(prefs));
    } else {
        setNotice(settingsError);
    }
}

void Controller::saveUsage()
{
    if (usageError.isEmpty()) {
        files.save(QStringLiteral("usage.json"), usage.json());
    }
}

void Controller::markUsed(const QString &app)
{
    if (prefs.track) {
        usage.record(app);
        usageTimer.start(500);
        Q_EMIT settingsChanged();
    }
}

void Controller::clearUsage(const QString &app)
{
    if (app.isEmpty()) {
        usage.clear();
        usageError.clear();
    } else {
        usage.remove(app);
    }
    saveUsage();
    Q_EMIT settingsChanged();
}

void Controller::setCollectionActive(const QString &id)
{
    if (findCollection(prefs, id) && prefs.active != id) {
        prefs.active = id;
        preferenceTimer.start(200);
        Q_EMIT settingsChanged();
    }
}

void Controller::setNotice(const QString &notice)
{
    if (message != notice) {
        message = notice;
        Q_EMIT noticeChanged();
    }
}

QVariantList Controller::appLinks() const
{
    QVariantList result;
    for (auto it = prefs.routes.cbegin(); it != prefs.routes.cend(); ++it) {
        const auto name = running.apps.value(it.value()).name;
        result.append(QVariantMap{{"id", it.key()}, {"app", it.value()}, {"name", name.isEmpty() ? it.value() : name}});
    }
    return result;
}

void Controller::addLink(const QString &app)
{
    if (running.apps.value(app).canLaunch && !prefs.routes.values().contains(app) && prefs.routes.size() < 256) {
        prefs.routes.insert(newId(), app);
        changedPreferences();
    }
}

void Controller::removeLink(const QString &id)
{
    if (prefs.routes.remove(id)) {
        changedPreferences();
    }
}

void Controller::copyLink(const QString &id)
{
    if (prefs.routes.contains(id)) {
        QGuiApplication::clipboard()->setText(QStringLiteral("desktop-collections://open/") + id);
        setNotice(QStringLiteral("Application link copied."));
    }
}

void Controller::route(const QString &url)
{
    if (url.size() <= 16384 && queuedLinks.size() < 32 && !(kwin.ready() && kwin.locked())) {
        queuedLinks.enqueue(url);
        processLinks();
    }
}

void Controller::processLinks()
{
    if (!ready() || kwin.locked() || visible || operation || queuedLinks.isEmpty()) {
        return;
    }
    const auto url = queuedLinks.dequeue();
    const auto state = readJson(QDir(configPath()).filePath(QStringLiteral("links-state.json")));
    QHash<QString, QString> fallbacks;
    const auto previous = state.object.value("fallbacks").toObject();
    for (auto it = previous.begin(); it != previous.end(); ++it) {
        fallbacks.insert(it.key(), it.value().toString());
    }
    const auto link = routeLink(url, prefs, running, fallbacks);
    if (!link.error.isEmpty()) {
        setNotice(link.error);
        QTimer::singleShot(0, this, &Controller::processLinks);
        return;
    }
    const auto app = running.apps.value(link.app);
    const auto rule = prefs.apps.value(link.app);
    startActivation(Item{ .app = app.id, .name = rule.name.isEmpty() ? app.name : rule.name,
        .collection = link.collection, .perCollection = rule.perCollection }, link.payload, true);
    if (!operation) {
        QTimer::singleShot(0, this, &Controller::processLinks);
    }
}

}
