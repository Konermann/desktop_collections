#include "kwin.h"
#include "qwayland-org-kde-plasma-virtual-desktop.h"
#include "qwayland-plasma-window-management.h"

#include <KConfigGroup>
#include <KConfigWatcher>
#include <KSharedConfig>
#include <QDBusConnection>
#include <QDBusError>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QGuiApplication>
#include <QScreen>
#include <QSocketNotifier>
#include <QStandardPaths>
#include <QTimer>
#include <algorithm>
#include <cerrno>
#include <map>
#include <wayland-client.h>

namespace dc {
namespace {
using WindowProtocol = QtWayland::org_kde_plasma_window;
using WindowManagerProtocol = QtWayland::org_kde_plasma_window_management;
using DesktopProtocol = QtWayland::org_kde_plasma_virtual_desktop;
using DesktopManagerProtocol = QtWayland::org_kde_plasma_virtual_desktop_management;

QString windowOutput(const QRect &geometry)
{
    if (!geometry.isValid()) {
        return {};
    }
    if (const auto *screen = QGuiApplication::screenAt(geometry.center())) {
        return screen->name();
    }
    int area = 0;
    QString name;
    for (const auto *screen : QGuiApplication::screens()) {
        const auto intersection = geometry.intersected(screen->geometry());
        const int intersectionArea = intersection.width() * intersection.height();
        if (intersectionArea > area) {
            area = intersectionArea;
            name = screen->name();
        }
    }
    return name;
}

template <typename T, typename Callback>
void getAsync(QObject *context, const QString &service, const QString &path, const QString &interface,
              const QString &method, Callback callback)
{
    auto bus = QDBusConnection::sessionBus();
    auto request = QDBusMessage::createMethodCall(service, path, interface, method);
    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(request, 1500), context);
    QObject::connect(watcher, &QDBusPendingCallWatcher::finished, context, [watcher, callback] {
        QDBusPendingReply<T> reply = *watcher;
        callback(reply);
        watcher->deleteLater();
    });
}
}

struct KWin::Private {
    struct WindowProxy : WindowProtocol {
        Private &owner;
        Window state;
        bool initial = false;
        bool mapped = false;
        bool removed = false;
        bool skip = false;

        WindowProxy(Private &owner, const QString &id, struct ::org_kde_plasma_window *proxy)
            : WindowProtocol(proxy), owner(owner)
        {
            state.id = id;
        }

        ~WindowProxy() override { destroy(); }

        bool ready() const { return initial && mapped && !removed; }

        void org_kde_plasma_window_title_changed(const QString &value) override
        {
            state.title = value.left(512);
            owner.schedule();
        }
        void org_kde_plasma_window_app_id_changed(const QString &value) override
        {
            state.appId = value.left(255);
            owner.schedule();
        }
        void org_kde_plasma_window_resource_name_changed(const QString &value) override
        {
            state.resourceName = value.left(255);
            owner.schedule();
        }
        void org_kde_plasma_window_themed_icon_name_changed(const QString &value) override
        {
            state.icon = value.contains('/') ? QString() : value.left(255);
            owner.schedule();
        }
        void org_kde_plasma_window_pid_changed(uint32_t value) override
        {
            state.pid = value;
            owner.schedule();
        }
        void org_kde_plasma_window_geometry(int32_t x, int32_t y, uint32_t width, uint32_t height) override
        {
            state.geometry = QRect(x, y, int(width), int(height));
            state.output = windowOutput(state.geometry);
            owner.schedule();
        }
        void org_kde_plasma_window_state_changed(uint32_t flags) override
        {
            const bool active = flags & WindowManagerProtocol::state_active;
            if (active && !state.active) {
                state.focusOrder = ++owner.focusOrder;
            }
            state.active = active;
            state.minimized = flags & WindowManagerProtocol::state_minimized;
            state.sticky = flags & WindowManagerProtocol::state_on_all_desktops;
            state.movable = flags & WindowManagerProtocol::state_virtual_desktop_changeable;
            skip = flags & (WindowManagerProtocol::state_skiptaskbar | WindowManagerProtocol::state_skipswitcher);
            owner.schedule();
        }
        void org_kde_plasma_window_virtual_desktop_entered(const QString &id) override
        {
            if (!state.desktops.contains(id)) {
                state.desktops.append(id);
                owner.schedule();
            }
        }
        void org_kde_plasma_window_virtual_desktop_left(const QString &id) override
        {
            state.desktops.removeAll(id);
            owner.schedule();
        }
        void org_kde_plasma_window_activity_entered(const QString &id) override
        {
            state.activities.insert(id);
            owner.schedule();
        }
        void org_kde_plasma_window_activity_left(const QString &id) override
        {
            state.activities.remove(id);
            owner.schedule();
        }
        void org_kde_plasma_window_initial_state() override
        {
            initial = true;
            if (version() < 21) {
                mapped = true;
            }
            owner.schedule();
        }
        void org_kde_plasma_window_mapped() override
        {
            mapped = true;
            owner.schedule();
        }
        void org_kde_plasma_window_unmapped() override
        {
            removed = true;
            owner.schedule();
        }
    };

    struct WindowManager : WindowManagerProtocol {
        Private &owner;
        explicit WindowManager(Private &owner) : owner(owner) {}

        void org_kde_plasma_window_management_window_with_uuid(uint32_t, const QString &uuid) override
        {
            if (!owner.windows.contains(uuid)) {
                owner.windows.emplace(uuid, std::make_unique<WindowProxy>(owner, uuid, get_window_by_uuid(uuid)));
            }
        }
    };

    struct DesktopProxy : DesktopProtocol {
        Private &owner;
        Desktop state;
        bool initial = false;

        DesktopProxy(Private &owner, Desktop state, struct ::org_kde_plasma_virtual_desktop *proxy)
            : DesktopProtocol(proxy), owner(owner), state(std::move(state)) {}

        ~DesktopProxy() override { ::org_kde_plasma_virtual_desktop_destroy(object()); }

        void org_kde_plasma_virtual_desktop_name(const QString &name) override { state.name = name.left(100); }
        void org_kde_plasma_virtual_desktop_position(uint32_t index) override { state.position = int(index); }
        void org_kde_plasma_virtual_desktop_activated() override { owner.legacy = state.id; }
        void org_kde_plasma_virtual_desktop_output_entered(const QString &name) override
        {
            owner.desktopByOutput.insert(name, state.id);
            owner.schedule();
        }
        void org_kde_plasma_virtual_desktop_done() override
        {
            initial = true;
            owner.schedule();
        }
    };

    struct DesktopManager : DesktopManagerProtocol {
        Private &owner;
        explicit DesktopManager(Private &owner) : owner(owner) {}

        void org_kde_plasma_virtual_desktop_management_desktop_created(const QString &id, uint32_t position) override
        {
            if (!owner.desktops.contains(id)) {
                owner.desktops.emplace(id, std::make_unique<DesktopProxy>(
                    owner, Desktop{ id, {}, int(position) }, get_virtual_desktop(id)));
            }
        }
        void org_kde_plasma_virtual_desktop_management_desktop_removed(const QString &id) override
        {
            owner.removedDesktops.insert(id);
            owner.schedule();
        }
        void org_kde_plasma_virtual_desktop_management_done() override { owner.schedule(); }
    };

    KWin &q;
    QTimer notify;
    wl_display *display = nullptr;
    wl_registry *registry = nullptr;
    std::unique_ptr<QSocketNotifier> readWatcher;
    std::unique_ptr<QSocketNotifier> writeWatcher;
    WindowManager windowManager{*this};
    DesktopManager desktopManager{*this};
    std::map<QString, std::unique_ptr<WindowProxy>> windows;
    std::map<QString, std::unique_ptr<DesktopProxy>> desktops;
    QSet<QString> removedDesktops;
    QHash<QString, QString> desktopByOutput;
    KConfigWatcher::Ptr configWatcher;
    QFileSystemWatcher configFileWatcher;
    QString legacy;
    QString activity;
    quint64 focusOrder = 0;
    uint32_t windowGlobal = 0;
    uint32_t desktopGlobal = 0;
    bool independent = false;
    bool locked = true;
    bool lockKnown = false;
    bool connected = false;

    explicit Private(KWin &q) : q(q)
    {
        notify.setSingleShot(true);
        QObject::connect(&notify, &QTimer::timeout, &q, [this] {
            std::erase_if(windows, [](const auto &entry) { return entry.second->removed; });
            for (const auto &id : std::as_const(removedDesktops)) {
                desktops.erase(id);
            }
            removedDesktops.clear();
            flush();
            Q_EMIT this->q.changed();
        });
        auto config = KSharedConfig::openConfig(QStringLiteral("kwinrc"));
        const auto configPath = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation)
            + QStringLiteral("/kwinrc");
        const auto updateConfig = [this, config, configPath] {
            config->reparseConfiguration();
            const auto mode = KConfigGroup(config, QStringLiteral("Windows"))
                .readEntry("PerOutputVirtualDesktops", false);
            if (mode != independent) {
                independent = mode;
                schedule();
            }
            if (QFileInfo::exists(configPath) && !configFileWatcher.files().contains(configPath)) {
                configFileWatcher.addPath(configPath);
            }
        };
        updateConfig();
        configWatcher = KConfigWatcher::create(config);
        QObject::connect(configWatcher.get(), &KConfigWatcher::configChanged, &q, updateConfig);
        configFileWatcher.addPath(QFileInfo(configPath).absolutePath());
        QObject::connect(&configFileWatcher, &QFileSystemWatcher::fileChanged, &q, updateConfig);
        QObject::connect(&configFileWatcher, &QFileSystemWatcher::directoryChanged, &q, [this, configPath, updateConfig] {
            if (!configFileWatcher.files().contains(configPath)) {
                updateConfig();
            }
        });

        if (QGuiApplication::platformName() != QLatin1String("wayland")) {
            return;
        }
        display = wl_display_connect(nullptr);
        if (!display) {
            return;
        }
        connected = true;
        registry = wl_display_get_registry(display);
        static const wl_registry_listener listener{
            [](void *data, wl_registry *registry, uint32_t name, const char *interface, uint32_t version) {
                auto &self = *static_cast<Private *>(data);
                const QByteArrayView iface(interface);
                if (iface == QByteArrayView(WindowManagerProtocol::interface()->name) && version >= 17) {
                    self.windowGlobal = name;
                    self.windowManager.init(registry, name, std::min(version, 21u));
                } else if (iface == QByteArrayView(DesktopManagerProtocol::interface()->name) && version >= 2) {
                    self.desktopGlobal = name;
                    self.desktopManager.init(registry, name, std::min(version, 4u));
                }
                self.schedule();
            },
            [](void *data, wl_registry *, uint32_t name) {
                auto &self = *static_cast<Private *>(data);
                if (name == self.windowGlobal || name == self.desktopGlobal) {
                    self.disconnected();
                }
            }
        };
        wl_registry_add_listener(registry, &listener, this);

        const int fd = wl_display_get_fd(display);
        readWatcher = std::make_unique<QSocketNotifier>(fd, QSocketNotifier::Read);
        writeWatcher = std::make_unique<QSocketNotifier>(fd, QSocketNotifier::Write);
        QObject::connect(readWatcher.get(), &QSocketNotifier::activated, &q, [this] {
            if (wl_display_dispatch(display) < 0) {
                disconnected();
                return;
            }
            flush();
        });
        QObject::connect(writeWatcher.get(), &QSocketNotifier::activated, &q, [this] { flush(); });
        flush();

        const auto outputsChanged = [this] {
            for (const auto &[id, window] : windows) {
                window->state.output = windowOutput(window->state.geometry);
            }
            schedule();
        };
        const auto observeScreen = [this, outputsChanged](QScreen *screen) {
            QObject::connect(screen, &QScreen::geometryChanged, &this->q, outputsChanged);
            outputsChanged();
        };
        QObject::connect(qGuiApp, &QGuiApplication::screenAdded, &q, observeScreen);
        QObject::connect(qGuiApp, &QGuiApplication::screenRemoved, &q, outputsChanged);
        for (auto *screen : QGuiApplication::screens()) {
            observeScreen(screen);
        }
    }

    ~Private()
    {
        if (display) {
            windows.clear();
            desktops.clear();
            if (windowManager.isInitialized()) {
                ::org_kde_plasma_window_management_destroy(windowManager.object());
            }
            if (desktopManager.isInitialized()) {
                ::org_kde_plasma_virtual_desktop_management_destroy(desktopManager.object());
            }
            wl_registry_destroy(registry);
            wl_display_disconnect(display);
        }
    }

    void schedule() { if (!notify.isActive()) notify.start(0); }
    void disconnected()
    {
        connected = false;
        readWatcher->setEnabled(false);
        writeWatcher->setEnabled(false);
        schedule();
    }

    void flush()
    {
        if (!connected) {
            return;
        }
        const int result = wl_display_flush(display);
        if (result < 0 && errno != EAGAIN) {
            disconnected();
        } else {
            writeWatcher->setEnabled(result < 0);
        }
    }
};

KWin::KWin(QObject *parent) : QObject(parent), d(std::make_unique<Private>(*this))
{
    const QString activityService = QStringLiteral("org.kde.ActivityManager");
    const QString activityPath = QStringLiteral("/ActivityManager/Activities");
    const QString activityInterface = QStringLiteral("org.kde.ActivityManager.Activities");
    const QString locker = QStringLiteral("org.freedesktop.ScreenSaver");
    const QString lockerPath = QStringLiteral("/ScreenSaver");

    auto bus = QDBusConnection::sessionBus();
    bus.connect(activityService, activityPath, activityInterface, QStringLiteral("CurrentActivityChanged"),
                this, SLOT(setActivity(QString)));
    bus.connect(locker, lockerPath, locker, QStringLiteral("ActiveChanged"), this, SLOT(setLocked(bool)));
    getAsync<QString>(this, activityService, activityPath, activityInterface, QStringLiteral("CurrentActivity"),
                      [this](const QDBusPendingReply<QString> &reply) { setActivity(reply.isValid() ? reply.value() : QString()); });
    getAsync<bool>(this, locker, lockerPath, locker, QStringLiteral("GetActive"), [this](const QDBusPendingReply<bool> &reply) {
        if (!d->lockKnown) {
            const auto unavailable = reply.error().type() == QDBusError::ServiceUnknown;
            setLocked(reply.isValid() ? reply.value() : !unavailable);
        }
    });
}

KWin::~KWin() = default;

bool KWin::ready() const
{
    return d->connected && d->lockKnown && d->windowManager.isInitialized() && d->desktopManager.isInitialized()
        && !d->desktops.empty()
        && std::ranges::all_of(d->desktops, [](const auto &entry) { return entry.second->initial; });
}

bool KWin::locked() const { return d->locked; }

void KWin::setActivity(const QString &activity)
{
    d->activity = activity;
    d->schedule();
}

void KWin::setLocked(bool locked)
{
    d->locked = locked;
    d->lockKnown = true;
    d->schedule();
}

Workspace KWin::workspace() const
{
    Workspace workspace;
    if (!d->connected) {
        return workspace;
    }
    for (const auto &[id, desktop] : d->desktops) {
        if (desktop->initial) {
            workspace.desktops.append(desktop->state);
        }
    }
    std::ranges::sort(workspace.desktops, {}, &Desktop::position);
    for (const auto *screen : QGuiApplication::screens()) {
        const auto id = d->desktopManager.isInitialized() && d->desktopManager.version() < 4
            ? d->legacy : d->desktopByOutput.value(screen->name());
        if (!id.isEmpty()) {
            workspace.visibleDesktops.insert(screen->name(), id);
        }
    }
    workspace.legacyDesktop = d->legacy;
    workspace.activity = d->activity;
    workspace.independentOutputs = d->independent && d->desktopGlobal && d->desktopManager.version() >= 4;
    return workspace;
}

QHash<QString, Window> KWin::windows() const
{
    QHash<QString, Window> result;
    if (ready()) {
        for (const auto &[id, window] : d->windows) {
            if (window->ready() && !window->skip && window->state.appId != desktopFileId) {
                result.insert(id, window->state);
            }
        }
    }
    return result;
}

Window KWin::activeWindow() const
{
    Window active;
    if (ready()) {
        for (const auto &[id, window] : d->windows) {
            if (window->ready() && window->state.active && window->state.focusOrder >= active.focusOrder) {
                active = window->state;
            }
        }
    }
    return active;
}

bool KWin::applyDesktops(const QHash<QString, QString> &targets)
{
    if (!ready() || locked() || targets.isEmpty()) {
        return false;
    }
    const auto current = workspace();
    for (auto it = targets.cbegin(); it != targets.cend(); ++it) {
        if (!d->desktops.contains(it.value()) || (!it.key().isEmpty() && !current.visibleDesktops.contains(it.key()))) {
            return false;
        }
    }
    for (auto it = targets.cbegin(); it != targets.cend(); ++it) {
        auto &desktop = *d->desktops.at(it.value());
        if (it.key().isEmpty() || d->desktopManager.version() < 4) {
            if (current.legacyDesktop != it.value()) {
                desktop.request_activate();
            }
        } else if (current.visibleDesktops.value(it.key()) != it.value()) {
            desktop.request_enter_output(it.key());
        }
    }
    d->flush();
    return true;
}

bool KWin::focus(const QString &id)
{
    const auto found = d->windows.find(id);
    if (!ready() || locked() || found == d->windows.end() || !found->second->ready()) {
        return false;
    }
    found->second->set_state(WindowManagerProtocol::state_active, WindowManagerProtocol::state_active);
    d->flush();
    return true;
}

bool KWin::move(const QString &id, const QString &desktop)
{
    const auto found = d->windows.find(id);
    if (!ready() || locked() || !d->desktops.contains(desktop) || found == d->windows.end()
        || !found->second->ready() || !found->second->state.movable) {
        return false;
    }
    auto &window = *found->second;
    if (!window.state.desktops.contains(desktop)) {
        window.request_enter_virtual_desktop(desktop);
    }
    for (const auto &old : window.state.desktops) {
        if (old != desktop) {
            window.request_leave_virtual_desktop(old);
        }
    }
    d->flush();
    return true;
}

bool KWin::pin(const QString &id)
{
    const auto found = d->windows.find(id);
    if (!ready() || locked() || found == d->windows.end() || !found->second->ready() || !found->second->state.movable) {
        return false;
    }
    for (const auto &old : found->second->state.desktops) {
        found->second->request_leave_virtual_desktop(old);
    }
    d->flush();
    return true;
}

}
