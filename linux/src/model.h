#pragma once

#include <QHash>
#include <QList>
#include <QRect>
#include <QSet>
#include <QStringList>
#include <optional>

namespace dc {

inline const QString quickRow = QStringLiteral("@quick");
inline const QString desktopFileId = QStringLiteral("io.github.Konermann.DesktopCollections");

struct Desktop {
    QString id;
    QString name;
    int position = 0;
};

struct Workspace {
    QList<Desktop> desktops;
    QHash<QString, QString> visibleDesktops;
    QHash<QString, double> outputScales;
    QString legacyDesktop;
    QString activity;
    bool independentOutputs = false;

    QString desktopName(const QString &id) const;
    bool hasDesktop(const QString &id) const;
};

struct Window {
    QString id;
    QString appId;
    QString resourceName;
    QString title;
    QString icon;
    QString output;
    QRect geometry;
    QStringList desktops;
    QSet<QString> activities;
    quint32 pid = 0;
    quint64 focusOrder = 0;
    bool active = false;
    bool minimized = false;
    bool sticky = false;
    bool movable = false;
};

struct Application {
    QString id;
    QString name;
    QString icon;
    QString startupClass;
    QStringList schemes;
    QHash<QString, QString> actions;
    bool canLaunch = false;
    bool listed = true;
};

struct Collection {
    QString id;
    QString name;
    QString desktop;
    QString output;
    QHash<QString, QString> desktopsByOutput;
    QString browser;
    QString editor;
};

struct AppRule {
    QSet<QString> collections;
    QString name;
    QString match;
    QString newWindowAction;
    bool quick = false;
    bool searchOnly = false;
    bool blocked = false;
    bool perCollection = false;
    bool allDesktops = false;
};

enum class QuickMode { Hidden, Merged, Separate };
enum class Appearance { System, Light, Dark };

struct Preferences {
    QList<Collection> collections;
    QHash<QString, AppRule> apps;
    QHash<QString, QString> shortcuts;
    QHash<QString, QString> routes;
    QString active;
    QString browserFamily = QStringLiteral("any");
    QuickMode quickMode = QuickMode::Separate;
    Appearance appearance = Appearance::System;
    bool groupWindows = false;
    bool searchAll = true;
    bool applyWhileBrowsing = false;
    bool reopen = true;
    bool adaptive = true;
    bool fit = true;
    bool track = true;
    bool connectDuplicates = true;
    bool shortcutsEnabled = false;
    bool browserFallback = true;
    bool sanitize = true;
    bool autoManageDesktops = true;
    bool keepRunningInBackground = true;
    double usageMin = 0.8;
    double usageMax = 1.25;
    int iconMin = 32;
    int iconMax = 56;
};

struct Item {
    QString key;
    QString app;
    QString name;
    QString icon;
    QString window;
    QString title;
    QString collection;
    QString location;
    QString suggested;
    QString moveCollection;
    bool running = false;
    bool local = false;
    bool perCollection = false;
    bool allDesktops = false;
    bool canLaunch = false;
    bool quick = false;
    bool canMove = false;

    QString token() const;
};

struct Row {
    QString id;
    QString name;
    QList<Item> items;
};

struct Inventory {
    QHash<QString, Application> apps;
    QHash<QString, Window> windows;
    QHash<QString, QString> appForWindow;
    QHash<QString, QList<QString>> windowsForApp;
};

struct SwitcherModel {
    QList<Row> rows;
    QHash<QString, QList<Item>> quick;
    QHash<QString, QList<Item>> searchOnly;
    QuickMode quickMode = QuickMode::Separate;
    bool searchAll = true;

    const Row *row(const QString &id) const;
    QList<Item> items(const QString &rowId, const QString &base, const QString &query) const;
    QList<QString> visibleRows(const QString &rowId, const QString &base) const;
};

struct Selection {
    QString row;
    QString base;
    QString query;
    QList<Item> items;
    std::optional<Item> selected;
    QHash<QString, QString> remembered;
    int index = -1;

    void open(const SwitcherModel &model, const QString &collection);
    void refresh(const SwitcherModel &model);
    void selectRow(const SwitcherModel &model, const QString &id);
    void search(const SwitcherModel &model, const QString &text);
    bool select(int position);
    bool advance(int offset);
};

enum class ActivationKind { Unavailable, Focus, Launch, NewWindow };

struct Activation {
    ActivationKind kind = ActivationKind::Unavailable;
    QString window;
    QString error;
};

QString resolveApp(const Window &window, const QHash<QString, Application> &entries,
                   const QHash<QString, AppRule> &rules);
Inventory inventory(const QHash<QString, Application> &entries, const QHash<QString, Window> &windows,
                    const Preferences &preferences, const Workspace &workspace);
SwitcherModel buildModel(const Preferences &preferences, const Workspace &workspace, const Inventory &inventory);
QString targetDesktop(const Collection &collection, const Workspace &workspace, const QString &output);
bool localWindow(const Window &window, const Collection &collection, const Workspace &workspace);
const Collection *findCollection(const Preferences &preferences, const QString &id);
int collectionIndex(const Preferences &preferences, const QString &id);
QHash<QString, QString> desktopTargets(const Collection &collection, const Workspace &workspace);
QString matchingCollection(const Preferences &preferences, const Workspace &workspace);
Activation resolveActivation(const Item &item, const Preferences &preferences,
                             const Workspace &workspace, const Inventory &inventory, bool allowBlocked = false);
struct DesktopReconciliationPlan {
    int targetCount = 1;
    int additions = 0;
    QStringList removals;
};

DesktopReconciliationPlan planDesktopReconciliation(const Workspace &workspace, int collectionCount, int outputCount,
                                                    const QString &preferredRemovalDesktop = {},
                                                    const QSet<QString> &referencedDesktops = {});
void resetCollectionDesktopAssignments(Preferences &preferences, const Workspace &workspace,
                                       const QStringList &orderedOutputs);
int searchRank(const QString &text, const QString &query);
double usageScale(int count, int maximum, double minimumScale, double maximumScale);

}
