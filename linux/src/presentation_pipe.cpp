#include "presentation_pipe.h"
#include "controller.h"

#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QEvent>
#include <QGuiApplication>
#include <QIcon>
#include <QJsonArray>
#include <QJsonDocument>
#include <QPalette>
#include <QProcess>
#include <QStyleHints>
#include <QUrl>
#include <cerrno>
#include <csignal>
#include <fcntl.h>
#include <unistd.h>

namespace dc {
namespace {
constexpr auto commandLimit = 64 * 1024;
constexpr auto queueLimit = 8 * 1024 * 1024;

int takePipe(int stream, int direction)
{
    const auto pipe = fcntl(stream, F_DUPFD_CLOEXEC, STDERR_FILENO + 1);
    const auto null = open("/dev/null", direction | O_CLOEXEC);
    if (pipe < 0 || null < 0 || dup2(null, stream) < 0) {
        qFatal("Could not isolate the private presentation pipe.");
    }
    close(null);
    return pipe;
}

Qt::KeyboardModifiers modifiers(int value)
{
    Qt::KeyboardModifiers result;
    if (value & 1) result |= Qt::ShiftModifier;
    if (value & 2) result |= Qt::ControlModifier;
    if (value & 4) result |= Qt::AltModifier;
    if (value & 8) result |= Qt::MetaModifier;
    return result;
}

QStringList identifiers(const QJsonArray &values, qsizetype limit)
{
    QStringList result;
    for (const auto &value : values) {
        const auto id = value.toString();
        if (result.size() >= limit) {
            break;
        }
        if (!id.isEmpty() && id.size() <= 255) {
            result.append(id);
        }
    }
    return result;
}
}

PresentationPipe::PresentationPipe(Controller &controller, const QString &setupPath, bool warmup, QObject *parent)
    : QObject(parent), controller(controller), setupPath(setupPath),
      reader(takePipe(STDIN_FILENO, O_RDONLY), QSocketNotifier::Read),
      writer(takePipe(STDOUT_FILENO, O_WRONLY), QSocketNotifier::Write), warmupPending(warmup)
{
    controller.useExternalPresentation();
    const int outputFd = writer.socket();
    const auto flags = fcntl(outputFd, F_GETFL);
    if (flags < 0 || fcntl(outputFd, F_SETFL, flags | O_NONBLOCK) < 0) {
        qFatal("Could not configure the private presentation pipe.");
    }
    std::signal(SIGPIPE, SIG_IGN);
    writer.setEnabled(false);
    connect(&reader, &QSocketNotifier::activated, this, &PresentationPipe::readCommands);
    connect(&writer, &QSocketNotifier::activated, this, &PresentationPipe::writePending);
    connect(&controller, &Controller::shownChanged, this, [this] { sendOverlayNow(true); });
    connect(&controller, &Controller::rowsChanged, this, [this] { scheduleOverlay(true); });
    connect(&controller, &Controller::selectionChanged, this, [this] { scheduleOverlay(); });
    connect(&controller, &Controller::noticeChanged, this, [this] {
        scheduleOverlay();
        if (settingsOpen) {
            send(QStringLiteral("notice"), {{"text", this->controller.notice()}});
        }
    });
    connect(&controller, &Controller::settingsChanged, this, &PresentationPipe::scheduleSettings);
    connect(&controller, &Controller::settingsChanged, this, &PresentationPipe::maybeWarmup);
    connect(&controller, &Controller::settingsChanged, this, &PresentationPipe::refreshAppearance);
    connect(&controller, &Controller::settingsRequested, this, [this](bool toggle) {
        settingsReady = false;
        send(QStringLiteral("open_settings"), {{"request", ++settingsRequest}, {"toggle", toggle}});
    });
    connect(&controller, &Controller::shortcutResult, this, [this](const QVariantMap &result) {
        if (settingsOpen) {
            send(QStringLiteral("shortcut_result"), result);
        }
    });
    connect(QGuiApplication::styleHints(), &QStyleHints::colorSchemeChanged, this, &PresentationPipe::refreshAppearance);
    qGuiApp->installEventFilter(this);
    lastDark = darkAppearance();
    lastTheme = QIcon::themeName();
    send(QStringLiteral("hello"), {{"version", 2}, {"theme", lastTheme},
        {"dark", lastDark}, {"setup", !setupPath.isEmpty()}});
}

bool PresentationPipe::eventFilter(QObject *watched, QEvent *event)
{
    if (watched == qGuiApp && event->type() == QEvent::ApplicationPaletteChange) {
        refreshAppearance();
    }
    return QObject::eventFilter(watched, event);
}

bool PresentationPipe::darkAppearance() const
{
    if (controller.appearance() != Appearance::System) {
        return controller.appearance() == Appearance::Dark;
    }
    const auto scheme = QGuiApplication::styleHints()->colorScheme();
    return scheme == Qt::ColorScheme::Unknown
        ? QGuiApplication::palette().color(QPalette::Window).lightness() < 128
        : scheme == Qt::ColorScheme::Dark;
}

void PresentationPipe::refreshAppearance()
{
    const auto dark = darkAppearance();
    const auto theme = QIcon::themeName();
    if (dark != lastDark || theme != lastTheme) {
        lastDark = dark;
        lastTheme = theme;
        send(QStringLiteral("appearance"), {{"dark", dark}, {"theme", theme}});
    }
}

PresentationPipe::~PresentationPipe()
{
    reader.setEnabled(false);
    writer.setEnabled(false);
    close(reader.socket());
    close(writer.socket());
}

void PresentationPipe::maybeWarmup()
{
    if (warmupPending && controller.canPresent() && !controller.shown() && !settingsOpen) {
        warmupPending = false;
        send(QStringLiteral("warmup"), controller.warmupState());
    }
}

void PresentationPipe::sendOverlayNow(bool withRows)
{
    overlayScheduled = false;
    const bool includeRows = rowsDirty || withRows;
    rowsDirty = false;
    if (controller.shown()) {
        send(QStringLiteral("overlay"), controller.overlayState(includeRows));
    } else {
        send(QStringLiteral("overlay"), controller.presentation());
    }
}

void PresentationPipe::scheduleOverlay(bool withRows)
{
    rowsDirty |= withRows;
    if (overlayScheduled || (!controller.shown() && !withRows)) {
        return;
    }
    overlayScheduled = true;
    QTimer::singleShot(0, this, [this] {
        if (!overlayScheduled) {
            return;
        }
        overlayScheduled = false;
        if (controller.shown()) {
            send(QStringLiteral("overlay"), controller.overlayState(rowsDirty));
        } else {
            send(QStringLiteral("overlay"), controller.presentation());
        }
        rowsDirty = false;
    });
}

void PresentationPipe::scheduleSettings()
{
    if (!settingsOpen || settingsScheduled) {
        return;
    }
    settingsScheduled = true;
    QTimer::singleShot(24, this, [this] {
        settingsScheduled = false;
        if (settingsOpen) {
            send(QStringLiteral("settings"), controller.settingsState());
        }
    });
}

void PresentationPipe::readCommands()
{
    char bytes[8192];
    const auto size = ::read(reader.socket(), bytes, sizeof(bytes));
    if (size <= 0) {
        if (size == 0 || (errno != EINTR && errno != EAGAIN)) {
            reader.setEnabled(false);
            controller.quit();
        }
        return;
    }
    input.append(bytes, size);
    qsizetype start = 0;
    for (auto end = input.indexOf('\n', start); end >= 0; end = input.indexOf('\n', start)) {
        if (end - start <= commandLimit) {
            const auto document = QJsonDocument::fromJson(input.sliced(start, end - start));
            if (document.isObject()) {
                consume(document.object());
            }
        }
        start = end + 1;
    }
    input.remove(0, start);
    if (input.size() > commandLimit) {
        controller.quit();
    }
}

void PresentationPipe::consume(const QJsonObject &command)
{
    const auto type = command.value("cmd").toString();
    const auto field = [&](const char *name, qsizetype bound = 255) {
        return command.value(QLatin1String(name)).toString().left(bound);
    };
    const auto session = command.value("session").toInteger();
    if (session != 0) {
        if (type == "closed") {
            controller.presentationClosed(session);
        } else if (type == "focus") {
            controller.presentationFocus(session, command.value("active").toBool());
        } else if (!controller.shown() || session != controller.presentation().value("session").toLongLong()) {
            return;
        } else if (type == "key") {
            controller.presentationKey(field("key", 32), modifiers(command.value("mods").toInt()),
                                       field("text", 32), command.value("received").toInteger(),
                                       command.value("inhibited").toBool());
        } else if (type == "modifiers") {
            controller.presentationModifiers(modifiers(command.value("mods").toInt()));
        } else if (type == "wheel") {
            controller.presentationWheel(command.value("delta").toInt());
        } else if (type == "cancel") {
            controller.cancel(true);
        } else if (type == "pick") {
            controller.pick(field("row"), field("token", 1024), command.value("activate").toBool());
        } else if (type == "row") {
            controller.chooseRow(field("row"));
        }
        return;
    }
    if (type == "settings_closed" || type == "settings_ready") {
        if (settingsRequest == 0 || command.value("request").toInteger() != settingsRequest) {
            return;
        }
        settingsOpen = type == "settings_ready";
        if (settingsOpen && !settingsReady) {
            settingsReady = true;
            controller.focusExternalSettings(getppid());
            scheduleSettings();
            runSetup();
        }
    } else if (type == "diagnostics") {
        send(QStringLiteral("diagnostics"), controller.diagnostics());
    } else if (type == "refresh_apps") {
        controller.refreshApplications();
    } else if (type == "collection_add") {
        controller.addCollection();
    } else if (type == "collection_remove") {
        controller.removeCollection(field("id"));
    } else if (type == "collection_reorder") {
        controller.reorderCollection(field("id"), command.value("offset").toInt());
    } else if (type == "collection_edit") {
        controller.editCollection(field("id"), field("field"), field("value"));
    } else if (type == "collection_output") {
        controller.setOutputDesktop(field("id"), field("output"), field("desktop"));
    } else if (type == "collection_apply") {
        controller.applyCollection(field("id"));
    } else if (type == "collection_step") {
        controller.stepCollection(command.value("offset").toInt() < 0 ? -1 : 1);
    } else if (type == "collection_restore") {
        controller.restoreCollection();
    } else if (type == "collection_refresh_displays") {
        controller.refreshDisplays();
    } else if (type == "collection_reset_assignments") {
        controller.resetDesktopAssignments();
    } else if (type == "collection_equalize") {
        controller.equalizeDesktops();
    } else if (type == "quit") {
        controller.quit();
    } else if (type == "app_edit") {
        controller.editApp(field("id"), field("field"), command.value("value").toVariant());
    } else if (type == "app_assign") {
        controller.assignApp(field("app"), field("collection"), command.value("on").toBool());
    } else if (type == "app_assign_many") {
        controller.assignApps(identifiers(command.value("apps").toArray(), 2048),
                              identifiers(command.value("collections").toArray(), 64),
                              command.value("quick").toBool(), command.value("searchOnly").toBool());
    } else if (type == "option") {
        controller.setOption(field("key"), command.value("value").toVariant());
    } else if (type == "option_reset") {
        controller.resetOptions();
    } else if (type == "shortcut") {
        controller.changeShortcut(field("id"), field("key"), command.value("force").toBool());
    } else if (type == "shortcuts_enabled") {
        controller.enableShortcuts(command.value("on").toBool());
    } else if (type == "usage_clear") {
        controller.clearUsage(field("app"));
    } else if (type == "usage_refresh") {
        scheduleSettings();
    } else if (type == "link_add") {
        controller.addLink(field("app"));
    } else if (type == "link_remove") {
        controller.removeLink(field("id"));
    } else if (type == "open_config") {
        const QDir directory(controller.configPath());
        if (directory.exists()) {
            QDesktopServices::openUrl(QUrl::fromLocalFile(directory.path()));
        } else {
            send(QStringLiteral("notice"), {{"text", QStringLiteral("Local data will appear after the first settings change.")}});
        }
    } else if (type == "open_kcm") {
        const auto panel = field("panel");
        if (panel == "kcm_kwin_virtualdesktops" || panel == "kcm_keys") {
            QProcess::startDetached(QStringLiteral("kcmshell6"), {panel});
        }
    } else if (type == "setup") {
        const bool on = command.value("on").toBool();
        const auto feature = field("feature");
        if (feature == "autostart") {
            runSetup({"autostart", on ? "on" : "off"});
        } else if (feature == "web" || feature == "editor" || feature == "application") {
            runSetup({on ? "links-enable" : "links-disable", feature});
        }
    }
}

void PresentationPipe::send(const QString &type, const QVariantMap &state)
{
    if (output.size() > queueLimit) {
        controller.quit();
        return;
    }
    auto object = QJsonObject::fromVariantMap(state);
    object.insert(QStringLiteral("type"), type);
    output.append(QJsonDocument(object).toJson(QJsonDocument::Compact));
    output.append('\n');
    writePending();
}

void PresentationPipe::writePending()
{
    if (!output.isEmpty()) {
        const auto size = ::write(writer.socket(), output.constData(), output.size());
        if (size > 0) {
            output.remove(0, size);
        } else if (size < 0 && errno != EINTR && errno != EAGAIN) {
            controller.quit();
            return;
        }
    }
    writer.setEnabled(!output.isEmpty());
}

void PresentationPipe::runSetup(const QStringList &arguments)
{
    if (setupPath.isEmpty() || setupRunning) {
        return;
    }
    setupRunning = true;
    auto *process = new QProcess(this);
    connect(process, &QProcess::errorOccurred, process, [this, process](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            setupRunning = false;
            send(QStringLiteral("notice"), {{"text", process->errorString()}});
            process->deleteLater();
        }
    });
    connect(process, &QProcess::finished, process, [this, process, arguments](int code, QProcess::ExitStatus) {
        setupRunning = false;
        if (code != 0) {
            send(QStringLiteral("notice"), {{"text", QString::fromUtf8(process->readAllStandardError()).trimmed().left(300)}});
        } else if (arguments.isEmpty()) {
            const auto status = QJsonDocument::fromJson(process->readAllStandardOutput());
            if (status.isObject()) {
                send(QStringLiteral("setup"), status.object().toVariantMap());
            }
        }
        process->deleteLater();
        if (code == 0 && !arguments.isEmpty()) {
            runSetup();
        }
    });
    process->start(setupPath, arguments.isEmpty() ? QStringList{"status"} : arguments);
}
}
