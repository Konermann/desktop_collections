#pragma once

#include "applications.h"
#include "kwin.h"
#include "preferences.h"
#include "shortcuts.h"
#include <QPointer>
#include <QQueue>
#include <QTimer>
#include <QVariantMap>
#include <functional>

class QQuickWindow;
class QScreen;
class QWindow;

namespace dc {

class Controller : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList rows READ rows NOTIFY rowsChanged)
    Q_PROPERTY(QVariantMap selection READ selection NOTIFY selectionChanged)
    Q_PROPERTY(QString selectedRow READ selectedRow NOTIFY selectionChanged)
    Q_PROPERTY(QString query READ query NOTIFY selectionChanged)
    Q_PROPERTY(int selectedIndex READ selectedIndex NOTIFY selectionChanged)
    Q_PROPERTY(bool shown READ shown NOTIFY shownChanged)
    Q_PROPERTY(QString notice READ notice NOTIFY noticeChanged)
    Q_PROPERTY(QVariantList collections READ collections NOTIFY settingsChanged)
    Q_PROPERTY(QVariantList desktops READ desktops NOTIFY settingsChanged)
    Q_PROPERTY(QVariantList outputs READ outputs NOTIFY settingsChanged)
    Q_PROPERTY(QVariantList apps READ apps NOTIFY settingsChanged)
    Q_PROPERTY(QVariantList shortcutFields READ shortcutFields NOTIFY settingsChanged)
    Q_PROPERTY(QVariantList appLinks READ appLinks NOTIFY settingsChanged)
    Q_PROPERTY(QVariantMap options READ options NOTIFY settingsChanged)
    Q_PROPERTY(QString activeName READ activeName NOTIFY settingsChanged)
    Q_PROPERTY(QString configPath READ configPath CONSTANT)
    Q_PROPERTY(bool ready READ ready NOTIFY settingsChanged)
    Q_PROPERTY(bool independentOutputs READ independentOutputs NOTIFY settingsChanged)
    Q_PROPERTY(bool outOfSync READ outOfSync NOTIFY settingsChanged)

public:
    Controller(const QString &directory, bool metrics, const QString &capture, QObject *parent = nullptr);
    ~Controller() override;
    void setWindows(QQuickWindow *overlay, QQuickWindow *settings);
    void useExternalPresentation();
    QVariantMap presentation() const;
    QVariantMap overlayState(bool includeRows) const;
    QVariantMap settingsState() const;
    QVariantMap diagnostics() const;
    QStringList warmupIcons() const;
    QVariantMap warmupState() const;
    void presentationFocus(qint64 session, bool active);
    void presentationClosed(qint64 session);
    void presentationKey(const QString &key, Qt::KeyboardModifiers modifiers, const QString &text, qint64 received, bool inhibited = false);
    void presentationModifiers(Qt::KeyboardModifiers modifiers);
    void presentationWheel(int delta);
    void refreshApplications();
    void assignApps(const QStringList &apps, const QStringList &collections, bool quick, bool searchOnly);
    void resetOptions();
    void focusExternalSettings(qint64 pid);

    QVariantList rows() const { return viewRows; }
    QVariantMap selection() const;
    QString selectedRow() const { return selected.row; }
    QString query() const { return selected.query; }
    int selectedIndex() const { return selected.index; }
    bool shown() const { return visible; }
    Appearance appearance() const { return prefs.appearance; }
    bool ready() const;
    bool canPresent() const { return ready() && !kwin.locked(); }
    QString notice() const { return message; }
    QVariantList collections() const;
    QVariantList desktops() const;
    QVariantList outputs() const;
    QVariantList apps() const;
    QVariantList shortcutFields() const { return shortcuts.fields(prefs.shortcuts); }
    QVariantList appLinks() const;
    QVariantMap options() const;
    QString activeName() const;
    QString configPath() const { return files.directory(); }
    bool independentOutputs() const { return work.independentOutputs; }
    bool outOfSync() const;

    Q_INVOKABLE void showSwitcher();
    Q_INVOKABLE void showSettings();
    Q_INVOKABLE void cancel(bool restore);
    Q_INVOKABLE void pick(const QString &row, const QString &token, bool activate);
    Q_INVOKABLE void hover(const QString &row, const QString &token);
    Q_INVOKABLE void chooseRow(const QString &id);
    Q_INVOKABLE void activateSelection();
    Q_INVOKABLE void moveSelection();
    Q_INVOKABLE void pinSelection();
    Q_INVOKABLE void applyCollection(const QString &id);
    Q_INVOKABLE void stepCollection(int delta);
    Q_INVOKABLE void restoreCollection();
    Q_INVOKABLE void addCollection();
    Q_INVOKABLE void removeCollection(const QString &id);
    Q_INVOKABLE void reorderCollection(const QString &id, int offset);
    Q_INVOKABLE void editCollection(const QString &id, const QString &field, const QString &value);
    Q_INVOKABLE void setOutputDesktop(const QString &id, const QString &output, const QString &desktop);
    Q_INVOKABLE void refreshDisplays();
    Q_INVOKABLE void resetDesktopAssignments();
    Q_INVOKABLE void equalizeDesktops();
    Q_INVOKABLE QVariantMap appRule(const QString &id) const;
    Q_INVOKABLE void editApp(const QString &id, const QString &field, const QVariant &value);
    Q_INVOKABLE void assignApp(const QString &app, const QString &collection, bool assigned);
    Q_INVOKABLE void setOption(const QString &key, const QVariant &value);
    Q_INVOKABLE void changeShortcut(const QString &id, const QString &key, bool force = false);
    Q_INVOKABLE void enableShortcuts(bool enabled);
    Q_INVOKABLE void clearUsage(const QString &app = {});
    Q_INVOKABLE void addLink(const QString &app);
    Q_INVOKABLE void removeLink(const QString &id);
    Q_INVOKABLE void copyLink(const QString &id);
    Q_INVOKABLE void route(const QString &url);
    Q_INVOKABLE void quit();
    void showSettingsWithToken(const QString &token);

signals:
    void rowsChanged();
    void selectionChanged();
    void shownChanged();
    void noticeChanged();
    void settingsChanged();
    void actionFailed(const QString &message);
    void settingsRequested(bool toggle);
    void shortcutResult(const QVariantMap &result);

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void toggleSettings();
    enum class Phase { Token, Preparing, Desktops, Focus, Launch, MoveNew, Move, Pin };

    struct Operation {
        quint64 serial = 0;
        Phase phase = Phase::Desktops;
        Item item;
        ActivationKind kind = ActivationKind::Unavailable;
        QString collection;
        QString targetWindow;
        QString targetDesktop;
        QString label;
        QString launchAction;
        QUrl url;
        QByteArray token;
        QHash<QString, QString> desktops;
        QSet<QString> beforeLaunch;
        QString launchOrigin;
        qint64 launchPid = 0;
        bool jobFinished = false;
        bool followFocus = true;
        bool browsing = false;
        bool link = false;
        bool adjusted = false;
        bool focusRetried = false;
        qint64 started = 0;
        qint64 focusStarted = 0;
    };

    struct DesktopReconcile {
        int targetCount = 1;
        int added = 0;
        int removed = 0;
        bool resetAssignments = false;
        QString addedCollectionId;
        QSet<QString> beforeDesktopIds;
    };

    static qint64 now();
    static QString newId();
    QStringList orderedOutputIds() const;
    void startDesktopReconciliation(bool resetAssignments, const QString &preferredRemoval = {},
                                    const QString &addedCollectionId = {});
    void continueDesktopReconciliation();
    void finishDesktopReconciliation(bool timedOut);
    void repairMissingDesktops();
    void rebuild();
    void regenerateRows();
    void changedPreferences();
    void savePreferences();
    void saveUsage();
    void setNotice(const QString &notice);
    void setVisible(bool visible);
    void hideShields();
    void openShields(QScreen *screen);
    void waitForOverlayFocus();
    void afterPresentation(std::function<void()> action);
    void focusChanged(bool active);
    void shortcut(const QString &id);
    bool keyPress(int key, Qt::KeyboardModifiers modifiers, const QString &text, bool inhibited = false);
    void markHighlight();
    void frame(qint64 timestamp);
    void screenRemoved();
    QScreen *screenFor(const QString &output) const;

    void startActivation(const Item &item, const QUrl &payload = {}, bool link = false);
    void startCollection(const QString &id, bool browsing);
    void sendDesktops();
    void continueOperation();
    void focusOperation();
    void launchOperation();
    void timedOut();
    void finish(const QString &status, bool succeeded);
    bool desktopsReached(const QHash<QString, QString> &targets) const;
    void setCollectionActive(const QString &id);
    void markUsed(const QString &app);
    bool canEditApp(const QString &id) const;
    void processLinks();

    LocalFiles files;
    Preferences prefs;
    Usage usage;
    KWin kwin;
    Applications applications;
    Shortcuts shortcuts;
    Workspace work;
    Inventory running;
    SwitcherModel model;
    Selection selected;
    QVariantList viewRows;
    QPointer<QQuickWindow> overlay;
    QPointer<QScreen> overlayOutput;
    QPointer<QQuickWindow> settings;
    QList<QWindow *> shields;
    QList<std::function<void()>> afterClose;
    QTimer pendingTimer;
    QTimer reconcileTimer;
    QTimer preferenceTimer;
    QTimer usageTimer;
    std::optional<Operation> operation;
    std::optional<DesktopReconcile> desktopReconcile;
    Window previous;
    QHash<QString, QString> previousDesktops;
    QString previousCollection;
    QString previousActivity;
    QString message;
    QString settingsError;
    QString usageError;
    QQueue<QString> queuedLinks;
    QString capturePath;
    bool metrics = false;
    bool externalPresentation = false;
    bool awaitingPresentationClose = false;
    bool visible = false;
    bool focused = false;
    bool wantSwitcher = false;
    bool alt = false;
    bool control = false;
    bool shuttingDown = false;
    bool readyObserved = false;
    quint64 operationSerial = 0;
    quint64 pointerMove = 0;
    quint64 hoverMove = 0;
    bool pointerKnown = false;
    qint64 pointerMovedAt = 0;
    QPointF pointerPosition;
    int wheel = 0;
    qint64 lastOpened = 0;
    qint64 openStarted = 0;
    qint64 inputStarted = 0;
    qint64 highlightStarted = 0;
    qint64 prevFrame = 0;
    qint64 settingsFocusPid = 0;
    qint64 settingsFocusUntil = 0;
};

}
