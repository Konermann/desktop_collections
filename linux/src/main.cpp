#include "controller.h"
#include "presentation_pipe.h"

#include <QApplication>
#include <QCommandLineParser>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QFileInfo>
#include <QIcon>
#include <QMenu>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickImageProvider>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QSystemTrayIcon>
#include <QUrl>
#include <memory>

namespace {
const auto objectPath = QStringLiteral("/DesktopCollections");
const auto service = dc::desktopFileId;

class SessionCommands : public QObject {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "io.github.Konermann.DesktopCollections")
public:
    explicit SessionCommands(dc::Controller &controller) : controller(controller) {}
public slots:
    void OpenSwitcher() { controller.showSwitcher(); }
    void OpenSettings(const QString &token) { controller.showSettingsWithToken(token.left(512)); }
    void EnableShortcuts(bool enabled) { controller.enableShortcuts(enabled); }
    void RouteLink(const QString &url) { controller.route(url); }
    void Quit() { QTimer::singleShot(0, &controller, &dc::Controller::quit); }
private:
    dc::Controller &controller;
};

class Icons : public QQuickImageProvider {
public:
    Icons() : QQuickImageProvider(QQuickImageProvider::Image, QQuickImageProvider::ForceAsynchronousImageLoading) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requested) override
    {
        static const QRegularExpression iconName(QStringLiteral("^[a-zA-Z0-9._+-]{1,255}$"));
        const auto name = QUrl::fromPercentEncoding(id.toLatin1());
        const auto fallback = QIcon::fromTheme(QStringLiteral("application-x-executable"));
        QIcon icon = fallback;
        if (iconName.match(name).hasMatch()) {
            icon = QIcon::fromTheme(name, fallback);
        } else if (QFileInfo(name).isAbsolute() && QFileInfo(name).isFile()) {
            icon = QIcon(name);
        }
        const auto bounds = requested.isValid() ? requested.boundedTo(QSize(256, 256)) : QSize(64, 64);
        const auto pixmap = icon.pixmap(bounds);
        if (size) {
            *size = pixmap.size();
        }
        return pixmap.toImage();
    }
};

bool forward(const QDBusConnection &bus, const QString &method, const QVariantList &args = {})
{
    auto message = QDBusMessage::createMethodCall(service, objectPath, service, method);
    message.setArguments(args);
    const auto reply = bus.call(message, QDBus::Block, 3000);
    if (reply.type() == QDBusMessage::ErrorMessage) {
        qWarning().noquote() << reply.errorMessage();
        return false;
    }
    return true;
}
}

int main(int argc, char **argv)
{
    const auto startupToken = qEnvironmentVariable("XDG_ACTIVATION_TOKEN");
    QApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("desktop-collections"));
    app.setApplicationDisplayName(QStringLiteral("Desktop Collections"));
    app.setOrganizationName(QStringLiteral("DesktopCollections"));
    app.setDesktopFileName(dc::desktopFileId);
    app.setWindowIcon(QIcon::fromTheme(QStringLiteral("preferences-desktop-virtual")));
    app.setQuitOnLastWindowClosed(false);
    QCoreApplication::setQuitLockEnabled(false);

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("Collection-aware switcher for KDE Plasma Wayland"));
    parser.addHelpOption();
    parser.addOptions({
        {{"d", "daemon"}, "Run without opening a window."},
        {"settings", "Open Settings."},
        {"switcher", "Open or advance the switcher."},
        {"enable-shortcuts", "Register this application's shortcuts with KDE."},
        {"disable-shortcuts", "Remove this application's shortcuts from KDE."},
        {"quit", "Quit the existing instance."},
        {"route", "Handle a collection-aware link.", "url"},
        {"metrics", "Emit local timing samples and renderer information."},
        {"capture-overlay", "Save the first overlay frame in a disposable test session.", "path"},
        {"frontend-pipe", "Run the platform service for the GPUI frontend."},
        {"setup-program", "Use the given Desktop Collections setup program.", "path"}
    });
    parser.process(app);
    if (parser.isSet("metrics")) {
        qputenv("QT_FORCE_STDERR_LOGGING", "1");
    }

    auto bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        qCritical("Desktop Collections requires a session D-Bus connection.");
        return 2;
    }
    const bool enable = parser.isSet("enable-shortcuts");
    const bool disable = parser.isSet("disable-shortcuts");
    const bool quit = parser.isSet("quit");
    const bool route = parser.isSet("route");
    const bool open = parser.isSet("switcher");
    const bool daemon = parser.isSet("daemon");
    const bool settings = parser.isSet("settings") || !(daemon || open || route || enable || disable || quit);

    if (!bus.registerService(service)) {
        bool ok = true;
        if (enable || disable) {
            ok = forward(bus, QStringLiteral("EnableShortcuts"), {enable && !disable});
        }
        if (quit) {
            ok = forward(bus, QStringLiteral("Quit")) && ok;
        } else if (route) {
            ok = forward(bus, QStringLiteral("RouteLink"), {parser.value("route")}) && ok;
        } else if (open) {
            ok = forward(bus, QStringLiteral("OpenSwitcher")) && ok;
        } else if (settings) {
            ok = forward(bus, QStringLiteral("OpenSettings"), {startupToken}) && ok;
        }
        return ok ? 0 : 1;
    }
    if (quit) {
        return 0;
    }

    const auto configPath = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation)
        + QStringLiteral("/desktop-collections");
    dc::Controller controller(configPath, parser.isSet("metrics"), parser.value("capture-overlay"));
    if (disable && !settings && !open && !route && !daemon) {
        controller.enableShortcuts(false);
        return 0;
    }

    SessionCommands api(controller);
    if (!bus.registerObject(objectPath, &api, QDBusConnection::ExportAllSlots)) {
        qCritical("Could not register the Desktop Collections session object.");
        return 2;
    }
    std::unique_ptr<QQmlApplicationEngine> engine;
    std::unique_ptr<dc::PresentationPipe> presentation;
    if (parser.isSet("frontend-pipe")) {
        presentation = std::make_unique<dc::PresentationPipe>(controller, parser.value("setup-program"),
                                                             daemon && !open && !settings && !route);
    } else {
        QQuickStyle::setFallbackStyle(QStringLiteral("Fusion"));
        engine = std::make_unique<QQmlApplicationEngine>();
        engine->addImageProvider(QStringLiteral("appicon"), new Icons);
        engine->rootContext()->setContextProperty(QStringLiteral("dc"), &controller);
        engine->loadFromModule(QStringLiteral("DesktopCollections"), QStringLiteral("Switcher"));
        engine->loadFromModule(QStringLiteral("DesktopCollections"), QStringLiteral("Settings"));
        const auto roots = engine->rootObjects();
        if (roots.size() != 2 || !qobject_cast<QQuickWindow *>(roots[0]) || !qobject_cast<QQuickWindow *>(roots[1])) {
            return 2;
        }
        controller.setWindows(qobject_cast<QQuickWindow *>(roots[0]), qobject_cast<QQuickWindow *>(roots[1]));
    }

    QMenu menu;
    menu.addAction(QStringLiteral("Open switcher"), &controller, &dc::Controller::showSwitcher);
    menu.addAction(QStringLiteral("Settings"), &controller, &dc::Controller::showSettings);
    menu.addAction(QStringLiteral("Restore collection"), &controller, &dc::Controller::restoreCollection);
    menu.addSeparator();
    menu.addAction(QStringLiteral("Quit"), &controller, &dc::Controller::quit);
    QSystemTrayIcon tray(app.windowIcon());
    tray.setToolTip(QStringLiteral("Desktop Collections"));
    tray.setContextMenu(&menu);
    QObject::connect(&tray, &QSystemTrayIcon::activated, &controller, [&](QSystemTrayIcon::ActivationReason reason) {
        if (reason == QSystemTrayIcon::Trigger) {
            controller.showSettings();
        }
    });
    QObject::connect(&controller, &dc::Controller::actionFailed, &tray, [&](const QString &message) {
        if (tray.isVisible() && QSystemTrayIcon::supportsMessages()) {
            tray.showMessage(QStringLiteral("Desktop Collections"), message, QSystemTrayIcon::Warning);
        }
    });
    if (QSystemTrayIcon::isSystemTrayAvailable()) {
        tray.show();
    }

    if (enable || disable) {
        QTimer::singleShot(0, &controller, [&] { controller.enableShortcuts(enable && !disable); });
    }
    if (settings) {
        controller.showSettingsWithToken(startupToken);
    }
    if (open) {
        controller.showSwitcher();
    }
    if (route) {
        controller.route(parser.value("route"));
    }
    return app.exec();
}
#include "main.moc"
