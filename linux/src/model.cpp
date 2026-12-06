#include "model.h"

#include <QCollator>
#include <QRegularExpression>
#include <algorithm>
#include <cmath>

namespace dc {
namespace {
QString identity(QString value)
{
    if (value.endsWith(QLatin1String(".desktop"))) {
        value.chop(8);
    }
    return value.trimmed().toCaseFolded().left(255);
}

QString folded(const QString &text)
{
    static const QRegularExpression marks(QStringLiteral("\\p{M}+"));
    return text.normalized(QString::NormalizationForm_D)
        .toCaseFolded().remove(marks).trimmed();
}

QString displayName(const Application &app, const AppRule &rule)
{
    return rule.name.isEmpty() ? app.name : rule.name;
}

QString locationText(const Window &window, const Workspace &workspace)
{
    QStringList locales;
    if (window.sticky) {
        locales << QStringLiteral("All Desktops");
    } else {
        for (const auto &id : window.desktops) {
            locales << workspace.desktopName(id);
        }
    }
    const auto desktop = locales.isEmpty() ? QStringLiteral("Desktop unknown") : locales.join(QStringLiteral(", "));
    return window.output.isEmpty() ? desktop : desktop + QStringLiteral(" · ") + window.output;
}

bool onActivity(const Window &window, const Workspace &workspace)
{
    return workspace.activity.isEmpty() || window.activities.isEmpty() || window.activities.contains(workspace.activity);
}

QList<Item> groupedItems(const Application &app, const AppRule &rule, const Collection &collection,
                         const Workspace &workspace, const Inventory &inventory, bool onlyLocal, bool groupWindows)
{
    const auto ids = inventory.windowsForApp.value(app.id);
    QList<const Window *> local;
    QList<const Window *> remote;
    for (const auto &id : ids) {
        const auto window = inventory.windows.constFind(id);
        (localWindow(window.value(), collection, workspace) ? local : remote).append(&window.value());
    }

    Item item{
        .key = app.id, .app = app.id, .name = displayName(app, rule), .icon = app.icon,
        .collection = collection.id, .running = !ids.isEmpty(), .perCollection = rule.perCollection,
        .allDesktops = rule.allDesktops, .canLaunch = app.canLaunch, .quick = rule.quick
    };
    if (onlyLocal || rule.perCollection) {
        remote.clear();
    }
    local.append(remote);
    if (local.isEmpty()) {
        return onlyLocal ? QList<Item>{} : QList<Item>{item};
    }

    QList<Item> items;
    for (const auto *window : local) {
        Item result = item;
        if (groupWindows) {
            result.key += QChar(0x1f) + window->id;
        }
        result.window = window->id;
        result.title = window->title;
        result.location = locationText(*window, workspace);
        result.local = localWindow(*window, collection, workspace);
        const auto desktop = targetDesktop(collection, workspace, window->output);
        result.canMove = window->movable && !result.local && workspace.hasDesktop(desktop);
        result.allDesktops = rule.allDesktops || window->sticky;
        if (!result.local && workspace.hasDesktop(desktop)) {
            result.suggested = workspace.desktopName(desktop);
        }
        if (result.icon.isEmpty()) {
            result.icon = window->icon;
        }
        items.append(result);
        if (!groupWindows) {
            break;
        }
    }
    return items;
}
}

QString Workspace::desktopName(const QString &id) const
{
    const auto found = std::ranges::find(desktops, id, &Desktop::id);
    return found == desktops.end() ? QStringLiteral("Desktop unavailable") : found->name;
}

bool Workspace::hasDesktop(const QString &id) const
{
    return !id.isEmpty() && std::ranges::any_of(desktops, [&](const Desktop &desktop) { return desktop.id == id; });
}

QString Item::token() const
{
    return key + QChar(0x1e) + window + QChar(0x1e) + collection;
}

QString resolveApp(const Window &window, const QHash<QString, Application> &entries,
                   const QHash<QString, AppRule> &rules)
{
    const auto app = identity(window.appId);
    const auto resource = identity(window.resourceName);
    const auto matches = [&](const QString &value) { return !value.isEmpty() && (value == app || value == resource); };
    QStringList overrides;
    for (auto it = rules.cbegin(); it != rules.cend(); ++it) {
        if (entries.contains(it.key()) && matches(identity(it->match))) {
            overrides.append(it.key());
        }
    }
    if (overrides.size() == 1) {
        return overrides.first();
    }
    QString exact = window.appId;
    if (!exact.endsWith(QLatin1String(".desktop"))) {
        exact += QStringLiteral(".desktop");
    }
    if (entries.contains(exact)) {
        return exact;
    }

    QStringList aliases;
    for (auto it = entries.cbegin(); it != entries.cend(); ++it) {
        if (matches(identity(it->id)) || matches(identity(it->startupClass))) {
            aliases.append(it.key());
        }
    }
    if (aliases.size() == 1 && overrides.isEmpty()) {
        return aliases.first();
    }
    if (app.isEmpty() && resource.isEmpty()) {
        return QStringLiteral("window:") + window.id;
    }
    return QStringLiteral("kwin:") + (app.isEmpty() ? resource : app);
}

Inventory inventory(const QHash<QString, Application> &entries, const QHash<QString, Window> &windows,
                    const Preferences &preferences, const Workspace &workspace)
{
    Inventory result;
    result.apps = entries;
    result.windows = windows;
    QList<const Window *> ordered;
    for (auto it = windows.cbegin(); it != windows.cend(); ++it) {
        if (onActivity(it.value(), workspace)) {
            ordered.append(&it.value());
        }
    }
    std::sort(ordered.begin(), ordered.end(), [](const Window *a, const Window *b) {
        if (a->focusOrder != b->focusOrder) {
            return a->focusOrder > b->focusOrder;
        }
        return a->id < b->id;
    });
    for (const auto *window : ordered) {
        const auto id = resolveApp(*window, entries, preferences.apps);
        result.appForWindow.insert(window->id, id);
        result.windowsForApp[id].append(window->id);
        if (!result.apps.contains(id)) {
            QString name = window->appId.isEmpty() ? window->resourceName : window->appId;
            if (name.isEmpty()) {
                name = window->title.isEmpty() ? QStringLiteral("Window") : window->title;
            }
            result.apps.insert(id, Application{ .id = id, .name = name, .icon = window->icon });
        }
    }
    for (auto it = preferences.apps.cbegin(); it != preferences.apps.cend(); ++it) {
        if (!result.apps.contains(it.key())) {
            result.apps.insert(it.key(), Application{ .id = it.key(), .name = it.key() });
        }
    }
    return result;
}

const Collection *findCollection(const Preferences &preferences, const QString &id)
{
    const auto found = std::ranges::find(preferences.collections, id, &Collection::id);
    return found == preferences.collections.end() ? nullptr : &*found;
}

int collectionIndex(const Preferences &preferences, const QString &id)
{
    const auto found = std::ranges::find(preferences.collections, id, &Collection::id);
    return found == preferences.collections.end() ? -1 : int(found - preferences.collections.begin());
}

QString targetDesktop(const Collection &collection, const Workspace &workspace, const QString &output)
{
    return workspace.independentOutputs ? collection.desktopsByOutput.value(output, collection.desktop) : collection.desktop;
}

bool localWindow(const Window &window, const Collection &collection, const Workspace &workspace)
{
    const auto target = targetDesktop(collection, workspace, window.output);
    return window.sticky || (!target.isEmpty() && window.desktops.contains(target));
}

QHash<QString, QString> desktopTargets(const Collection &collection, const Workspace &workspace)
{
    auto targets = workspace.visibleDesktops;
    for (auto it = targets.begin(); it != targets.end(); ++it) {
        it.value() = targetDesktop(collection, workspace, it.key());
    }
    if (targets.isEmpty() && !workspace.legacyDesktop.isEmpty()) {
        targets.insert(QString(), collection.desktop);
    }
    return targets;
}

QString matchingCollection(const Preferences &preferences, const Workspace &workspace)
{
    for (const auto &collection : preferences.collections) {
        const auto targets = desktopTargets(collection, workspace);
        if ((!workspace.visibleDesktops.isEmpty() && targets == workspace.visibleDesktops)
            || (workspace.visibleDesktops.isEmpty() && collection.desktop == workspace.legacyDesktop)) {
            return collection.id;
        }
    }
    return preferences.collections.isEmpty() ? QString() : preferences.collections.first().id;
}

SwitcherModel buildModel(const Preferences &preferences, const Workspace &workspace, const Inventory &inventory)
{
    SwitcherModel model{ .quickMode = preferences.quickMode, .searchAll = preferences.searchAll };
    QSet<QString> collectionIds;
    for (const auto &collection : preferences.collections) {
        collectionIds.insert(collection.id);
    }
    QCollator collator;
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    collator.setNumericMode(true);
    const auto sorted = [&](QList<Item> &items) {
        std::sort(items.begin(), items.end(), [&](const Item &a, const Item &b) {
            const auto names = collator.compare(a.name, b.name);
            if (names != 0) {
                return names < 0;
            }
            const auto titles = collator.compare(a.title, b.title);
            return titles != 0 ? titles < 0 : a.key < b.key;
        });
    };
    for (const auto &collection : preferences.collections) {
        Row row{ .id = collection.id, .name = collection.name };
        auto &quick = model.quick[collection.id];
        auto &search = model.searchOnly[collection.id];
        for (auto it = inventory.apps.cbegin(); it != inventory.apps.cend(); ++it) {
            const auto &app = it.value();
            const auto rule = preferences.apps.value(app.id);
            if (rule.blocked || app.id == desktopFileId + QStringLiteral(".desktop")) {
                continue;
            }
            const bool running = inventory.windowsForApp.contains(app.id);
            const bool assigned = rule.collections.contains(collection.id);
            const bool unknown = !rule.quick && !rule.searchOnly && !rule.collections.intersects(collectionIds);
            const bool keepUnknown = unknown && running && collection.id == preferences.collections.first().id;
            const auto collect = [&](const Collection &target, bool onlyLocal = false) {
                return groupedItems(app, rule, target, workspace, inventory, onlyLocal, preferences.groupWindows);
            };
            if (rule.quick) {
                quick.append(collect(collection));
            }
            if (rule.searchOnly) {
                auto searchCollection = &collection;
                const auto localItems = collect(collection, true);
                if (localItems.isEmpty() && !rule.allDesktops) {
                    const auto remote = std::ranges::find_if(preferences.collections, [&](const Collection &other) {
                        return !collect(other, true).isEmpty();
                    });
                    if (remote != preferences.collections.end()) {
                        searchCollection = &*remote;
                    }
                }
                search.append(collect(*searchCollection));
            }
            const bool merge = rule.quick && !rule.perCollection && preferences.quickMode == QuickMode::Merged;
            if (assigned || keepUnknown || merge || (rule.allDesktops && running)) {
                row.items.append(collect(collection));
            } else if (running && (!rule.quick || rule.perCollection || rule.searchOnly)) {
                auto items = collect(collection, true);
                for (auto &item : items) {
                    const auto window = inventory.windows.value(item.window);
                    for (const auto &assignedCollection : preferences.collections) {
                        if (!rule.collections.contains(assignedCollection.id)
                            || localWindow(window, assignedCollection, workspace)) {
                            continue;
                        }
                        const auto desktop = targetDesktop(assignedCollection, workspace, window.output);
                        if (!workspace.hasDesktop(desktop)) {
                            continue;
                        }
                        item.suggested = workspace.desktopName(desktop);
                        item.moveCollection = assignedCollection.id;
                        item.canMove = window.movable;
                        break;
                    }
                }
                row.items.append(items);
            }
        }
        sorted(row.items);
        sorted(quick);
        sorted(search);
        model.rows.append(row);
    }
    return model;
}

int searchRank(const QString &text, const QString &query)
{
    const auto name = folded(text);
    const auto term = folded(query);
    if (name.startsWith(term)) {
        return 0;
    }
    static const QRegularExpression separators(QStringLiteral("[^\\p{L}\\p{N}]+"));
    for (const auto &word : name.split(separators, Qt::SkipEmptyParts)) {
        if (word.startsWith(term)) {
            return 1;
        }
    }
    if (name.contains(term)) {
        return 2;
    }
    qsizetype i = 0;
    for (const auto character : name) {
        if (character == term[i] && ++i == term.size()) {
            return 3;
        }
    }
    return -1;
}

const Row *SwitcherModel::row(const QString &id) const
{
    const auto found = std::ranges::find(rows, id, &Row::id);
    return found == rows.end() ? nullptr : &*found;
}

QList<Item> SwitcherModel::items(const QString &rowId, const QString &base, const QString &query) const
{
    const auto *selected = row(rowId);
    auto candidates = rowId == quickRow ? quick.value(base) : selected ? selected->items : QList<Item>{};
    if (query.trimmed().isEmpty()) {
        return candidates;
    }
    candidates.append(quick.value(base));
    candidates.append(searchOnly.value(base));
    if (searchAll) {
        for (const auto &other : rows) {
            if (other.id != base) {
                candidates.append(other.items);
            }
        }
    }
    QList<QPair<int, Item>> matches;
    QSet<QString> seen;
    for (const auto &item : candidates) {
        if (seen.contains(item.key)) {
            continue;
        }
        seen.insert(item.key);
        int rank = searchRank(item.name, query);
        if (rank < 0 && !item.title.isEmpty()) {
            const auto titleRank = searchRank(item.title, query);
            if (titleRank >= 0) {
                rank = 4 + titleRank;
            }
        }
        if (rank >= 0) {
            matches.append({rank, item});
        }
    }
    std::stable_sort(matches.begin(), matches.end(), [](const auto &a, const auto &b) { return a.first < b.first; });
    QList<Item> result;
    for (const auto &match : matches) {
        result.append(match.second);
    }
    return result;
}

QList<QString> SwitcherModel::visibleRows(const QString &rowId, const QString &base) const
{
    QList<QString> ids;
    if (quickMode == QuickMode::Separate && !quick.value(base).isEmpty()) {
        ids.append(quickRow);
    }
    if (rowId == quickRow) {
        if (!base.isEmpty()) {
            ids.append(base);
        }
        return ids;
    }
    const auto found = std::ranges::find(rows, rowId, &Row::id);
    if (found == rows.end()) {
        return ids;
    }
    const auto index = found - rows.begin();
    if (rows.size() > 1) {
        ids.append(rows[(index + rows.size() - 1) % rows.size()].id);
    }
    ids.append(rowId);
    if (rows.size() > 2) {
        ids.append(rows[(index + 1) % rows.size()].id);
    }
    return ids;
}

void Selection::open(const SwitcherModel &model, const QString &collection)
{
    row = base = collection;
    query.clear();
    remembered.clear();
    selected.reset();
    refresh(model);
    select(0);
}

void Selection::refresh(const SwitcherModel &model)
{
    items = model.items(row, base, query);
    index = -1;
    if (selected) {
        const auto found = std::ranges::find(items, selected->key, &Item::key);
        if (found != items.end()) {
            index = int(found - items.begin());
            if (found->token() == selected->token()) {
                selected = *found;
            }
        }
    }
}

void Selection::selectRow(const SwitcherModel &model, const QString &id)
{
    if (id == row || (id != quickRow && !model.row(id))) {
        return;
    }
    if (id == quickRow && (model.quickMode != QuickMode::Separate || model.quick.value(base).isEmpty())) {
        return;
    }
    row = id;
    if (row != quickRow) {
        base = row;
    }
    selected.reset();
    refresh(model);
    const auto rememberedItem = std::ranges::find(items, remembered.value(row), &Item::key);
    select(query.isEmpty() && rememberedItem != items.end() ? int(rememberedItem - items.begin()) : 0);
}

void Selection::search(const SwitcherModel &model, const QString &text)
{
    query = text;
    selected.reset();
    refresh(model);
    const auto rememberedItem = std::ranges::find(items, remembered.value(row), &Item::key);
    select(query.isEmpty() && rememberedItem != items.end() ? int(rememberedItem - items.begin()) : 0);
}

bool Selection::select(int position)
{
    if (position < 0 || position >= items.size()) {
        return false;
    }
    index = position;
    selected = items[position];
    if (query.isEmpty()) {
        remembered.insert(row, selected->key);
    }
    return true;
}

bool Selection::advance(int offset)
{
    if (items.isEmpty()) {
        return false;
    }
    if (index < 0) {
        return select(offset < 0 ? int(items.size()) - 1 : 0);
    }
    return select((index + offset + int(items.size())) % int(items.size()));
}

Activation resolveActivation(const Item &item, const Preferences &preferences,
                             const Workspace &workspace, const Inventory &inventory, bool allowBlocked)
{
    if (!allowBlocked && preferences.apps.value(item.app).blocked) {
        return { .error = QStringLiteral("This application is hidden.") };
    }
    if (!item.window.isEmpty()) {
        if (inventory.appForWindow.value(item.window) != item.app) {
            return { .error = QStringLiteral("That window is no longer available. Choose another item.") };
        }
        return { .kind = ActivationKind::Focus, .window = item.window };
    }
    const auto *collection = findCollection(preferences, item.collection);
    if (!collection) {
        return { .error = QStringLiteral("That collection is no longer available.") };
    }
    const auto windows = inventory.windowsForApp.value(item.app);
    for (const auto &id : windows) {
        if (localWindow(inventory.windows[id], *collection, workspace)) {
            return { .kind = ActivationKind::Focus, .window = id };
        }
    }
    if (!windows.isEmpty() && !item.perCollection) {
        return { .kind = ActivationKind::Focus, .window = windows.first() };
    }
    if (!inventory.apps.value(item.app).canLaunch) {
        return { .error = QStringLiteral("This application has no launchable desktop entry.") };
    }
    return { .kind = item.perCollection && !windows.isEmpty() ? ActivationKind::NewWindow : ActivationKind::Launch };
}

DesktopReconciliationPlan planDesktopReconciliation(const Workspace &workspace, int collectionCount, int outputCount,
                                                    const QString &preferredRemovalDesktop,
                                                    const QSet<QString> &referencedDesktops)
{
    const int outputs = workspace.independentOutputs ? std::max(1, outputCount) : 1;
    const int target = std::clamp(std::max(1, collectionCount) * outputs, 1, 20);
    DesktopReconciliationPlan plan{ .targetCount = target };
    const int current = int(workspace.desktops.size());
    if (current < target) {
        plan.additions = target - current;
        return plan;
    }
    const int needed = current - target;
    if (needed <= 0 || current <= 1) {
        return plan;
    }

    QSet<QString> active;
    for (auto it = workspace.visibleDesktops.cbegin(); it != workspace.visibleDesktops.cend(); ++it) {
        if (!it.value().isEmpty()) {
            active.insert(it.value());
        }
    }
    if (!workspace.legacyDesktop.isEmpty()) {
        active.insert(workspace.legacyDesktop);
    }

    QStringList candidates;
    const auto addCandidate = [&](const QString &id) {
        if (!id.isEmpty() && workspace.hasDesktop(id) && !candidates.contains(id)) {
            candidates.append(id);
        }
    };
    if (!preferredRemovalDesktop.isEmpty() && !active.contains(preferredRemovalDesktop)
        && !referencedDesktops.contains(preferredRemovalDesktop)) {
        addCandidate(preferredRemovalDesktop);
    }
    for (int i = current - 1; i >= 0; --i) {
        const auto &id = workspace.desktops[i].id;
        if (!active.contains(id) && !referencedDesktops.contains(id)) {
            addCandidate(id);
        }
    }
    for (int i = current - 1; i >= 0; --i) {
        const auto &id = workspace.desktops[i].id;
        if (!active.contains(id)) {
            addCandidate(id);
        }
    }
    for (int i = current - 1; i >= 0; --i) {
        addCandidate(workspace.desktops[i].id);
    }

    const int removable = std::min(needed, current - 1);
    for (int i = 0; i < candidates.size() && plan.removals.size() < removable; ++i) {
        plan.removals.append(candidates[i]);
    }
    return plan;
}

void resetCollectionDesktopAssignments(Preferences &preferences, const Workspace &workspace,
                                       const QStringList &orderedOutputs)
{
    if (workspace.desktops.isEmpty() || preferences.collections.isEmpty()) {
        return;
    }
    const int collections = int(preferences.collections.size());
    const int desktops = int(workspace.desktops.size());
    for (int i = 0; i < collections; ++i) {
        auto &collection = preferences.collections[i];
        collection.desktop = workspace.desktops[i % desktops].id;
        collection.desktopsByOutput.clear();
        if (workspace.independentOutputs && orderedOutputs.size() > 1) {
            for (int m = 0; m < orderedOutputs.size(); ++m) {
                const int slot = (m * collections + i) % desktops;
                collection.desktopsByOutput.insert(orderedOutputs[m], workspace.desktops[slot].id);
            }
        }
    }
}

double usageScale(int count, int maximum, double minimumScale, double maximumScale)
{
    if (maximum <= 0) {
        return 1.0;
    }
    return std::min(maximumScale, minimumScale + (maximumScale - minimumScale)
        * std::log1p(std::max(0, count)) / std::log1p(std::max(maximum, 10)));
}
}
