#include "controller.h"

#include <KWindowSystem>
#include <LayerShellQt/Window>
#include <QDir>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QOpenGLContext>
#include <QOpenGLFunctions>
#include <QPainter>
#include <QQuickWindow>
#include <QRasterWindow>
#include <QScreen>
#include <QScopedValueRollback>
#include <QSGRendererInterface>
#include <QUuid>
#include <QWheelEvent>
#include <algorithm>
#include <chrono>

namespace dc {
namespace {
void setupLayer(QWindow *window, QScreen *screen, LayerShellQt::Window::KeyboardInteractivity keyboard)
{
    auto *layer = LayerShellQt::Window::get(window);
    // KWin's utility scope keeps the switcher and its click shields out of the
    // normal-window Scale effect while retaining the overlay layer and focus.
    layer->setScope(QStringLiteral("utility"));
    layer->setLayer(LayerShellQt::Window::LayerOverlay);
    layer->setExclusiveZone(-1);
    layer->setAnchors({LayerShellQt::Window::AnchorTop, LayerShellQt::Window::AnchorBottom,
                       LayerShellQt::Window::AnchorLeft, LayerShellQt::Window::AnchorRight});
    layer->setScreen(screen);
    layer->setKeyboardInteractivity(keyboard);
    layer->setCloseOnDismissed(true);
}

class ClickShield : public QRasterWindow {
public:
    ClickShield()
    {
        auto format = requestedFormat();
        format.setAlphaBufferSize(8);
        setFormat(format);
        setFlags(Qt::FramelessWindowHint);
    }

protected:
    void paintEvent(QPaintEvent *) override
    {
        QPainter painter(this);
        painter.setCompositionMode(QPainter::CompositionMode_Source);
        painter.fillRect(QRect(QPoint(), size()), Qt::transparent);
    }
};

QVariantMap itemMap(const Item &item, const Preferences &prefs, const Usage &usage, int maximum)
{
    const auto location = !item.location.isEmpty() ? item.location
        : item.running ? QStringLiteral("New window") : item.canLaunch
            ? QStringLiteral("Launch") : QStringLiteral("Unavailable");
    return {{"key", item.key}, {"token", item.token()}, {"app", item.app}, {"name", item.name},
        {"icon", item.icon.isEmpty() ? QStringLiteral("application-x-executable") : item.icon},
        {"title", item.title}, {"window", item.window}, {"location", location},
        {"collection", item.collection}, {"suggested", item.suggested}, {"canMove", item.canMove},
        {"running", item.running}, {"local", item.local}, {"allDesktops", item.allDesktops},
        {"canLaunch", item.canLaunch}, {"quick", item.quick && prefs.connectDuplicates},
        {"perCollection", item.perCollection},
        {"scale", prefs.adaptive && prefs.track ? usageScale(usage.count(item.app), maximum, prefs.usageMin, prefs.usageMax) : 1}};
}

QString compactLocation(const Window &window, const QStringList &outputs, const Workspace &work, const QString &target = {})
{
    const auto index = outputs.indexOf(window.output);
    auto label = index >= 0 ? QStringLiteral("M%1").arg(index + 1) : QString();
    if (window.sticky && target.isEmpty()) {
        return label.isEmpty() ? QStringLiteral("All Desktops") : label + QStringLiteral(" · All Desktops");
    }
    const auto ids = target.isEmpty() ? window.desktops : QStringList{target};
    for (const auto &id : ids) {
        const auto desk = std::ranges::find(work.desktops, id, &Desktop::id);
        if (desk != work.desktops.end()) {
            if (!label.isEmpty()) {
                label += QLatin1Char(' ');
            }
            label += QStringLiteral("D%1").arg(desk - work.desktops.begin() + 1);
        }
    }
    return label;
}
}

qint64 Controller::now()
{
    return std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}

QString Controller::newId() { return QUuid::createUuid().toString(QUuid::WithoutBraces); }

Controller::Controller(const QString &directory, bool metrics, const QString &capture, QObject *parent)
    : QObject(parent), files(directory), capturePath(capture), metrics(metrics)
{
    const auto settings = readJson(QDir(directory).filePath(QStringLiteral("settings.json")));
    const auto statistics = readJson(QDir(directory).filePath(QStringLiteral("usage.json")));
    prefs = parsePreferences(settings.object);
    usage.load(statistics.object);
    settingsError = settings.error;
    usageError = statistics.error;
    message = !settingsError.isEmpty() ? settingsError : usageError;

    pendingTimer.setSingleShot(true);
    reconcileTimer.setSingleShot(true);
    preferenceTimer.setSingleShot(true);
    usageTimer.setSingleShot(true);
    connect(&pendingTimer, &QTimer::timeout, this, &Controller::timedOut);
    connect(&reconcileTimer, &QTimer::timeout, this, [this] { finishDesktopReconciliation(true); });
    connect(&preferenceTimer, &QTimer::timeout, this, &Controller::savePreferences);
    connect(&usageTimer, &QTimer::timeout, this, &Controller::saveUsage);
    connect(&files, &LocalFiles::failure, this, &Controller::setNotice, Qt::QueuedConnection);
    connect(&kwin, &KWin::changed, this, &Controller::rebuild);
    connect(&applications, &Applications::changed, this, &Controller::rebuild);
    connect(&applications, &Applications::launched, this, [this](quint64 serial, qint64 pid, const QString &error) {
        if (!operation || operation->serial != serial || operation->phase != Phase::Launch) {
            return;
        }
        if (!error.isEmpty()) {
            finish(QStringLiteral("Launch failed. %1").arg(error), false);
        } else if (!operation->url.isEmpty()) {
            finish(QStringLiteral("Handed the link to %1.").arg(operation->label), true);
        } else {
            operation->launchPid = pid;
            operation->jobFinished = true;
            continueOperation();
        }
    });
    connect(&shortcuts, &Shortcuts::triggered, this, &Controller::shortcut);
    connect(&shortcuts, &Shortcuts::changed, this, &Controller::settingsChanged);
    connect(&shortcuts, &Shortcuts::changed, this, [this] {
        if (!shortcuts.message().isEmpty()) {
            setNotice(shortcuts.message());
        }
    });
    if (prefs.shortcutsEnabled) {
        QTimer::singleShot(0, this, [this] { shortcuts.enable(prefs.shortcuts); });
    }
}

Controller::~Controller()
{
    hideShields();
    if (preferenceTimer.isActive()) {
        savePreferences();
    }
    if (usageTimer.isActive()) {
        saveUsage();
    }
}

bool Controller::ready() const { return kwin.ready() && applications.ready() && !work.visibleDesktops.isEmpty(); }

void Controller::setWindows(QQuickWindow *switcher, QQuickWindow *window)
{
    overlay = switcher;
    settings = window;
    overlay->installEventFilter(this);
    overlay->setPersistentGraphics(true);
    overlay->setPersistentSceneGraph(true);
    connect(overlay, &QWindow::activeChanged, this, [this] { focusChanged(overlay->isActive()); });
    connect(overlay, &QWindow::visibleChanged, this, [this](bool shown) {
        if (!shown && visible) {
            cancel(false);
        }
    });
    connect(qGuiApp, &QGuiApplication::screenRemoved, this, [this](QScreen *) { screenRemoved(); });
    if (metrics || !capturePath.isEmpty()) {
        connect(overlay, &QQuickWindow::frameSwapped, this, [this] {
            const auto time = now();
            QMetaObject::invokeMethod(this, [this, time] { frame(time); }, Qt::QueuedConnection);
        }, Qt::DirectConnection);
    }
    if (metrics) {
        connect(overlay, &QQuickWindow::sceneGraphInitialized, overlay, [switcher] {
            const auto api = switcher->rendererInterface()->graphicsApi();
            auto *context = QOpenGLContext::currentContext();
            const auto *renderer = context ? context->functions()->glGetString(GL_RENDERER) : nullptr;
            qInfo().noquote() << "dc renderer" << int(api) << (renderer ? reinterpret_cast<const char *>(renderer) : "unavailable");
        }, Qt::DirectConnection);
    }
}

void Controller::rebuild()
{
    work = kwin.workspace();
    if (kwin.locked()) {
        if (visible) {
            cancel(false);
        }
        operation.reset();
        pendingTimer.stop();
        if (kwin.ready()) {
            queuedLinks.clear();
        }
    }
    if (prefs.collections.isEmpty() && !work.desktops.isEmpty()) {
        for (const auto &desktop : work.desktops) {
            prefs.collections.append(Collection{ .id = newId(), .name = desktop.name, .desktop = desktop.id });
        }
        prefs.active = matchingCollection(prefs, work);
        preferenceTimer.start(200);
    }
    if (!findCollection(prefs, prefs.active)) {
        prefs.active = matchingCollection(prefs, work);
    }
    continueDesktopReconciliation();

    running = dc::inventory(applications.entries(), kwin.windows(), prefs, work);
    model = buildModel(prefs, work, running);
    if (visible) {
        if (!model.row(selected.base)) {
            selected.open(model, prefs.active);
        } else {
            selected.refresh(model);
        }
        regenerateRows();
    }
    Q_EMIT settingsChanged();
    continueOperation();
    if (settingsFocusUntil > now()) {
        focusExternalSettings(settingsFocusPid);
    }

    if (ready() && !readyObserved) {
        readyObserved = true;
        if (metrics) {
            qInfo().noquote() << "dc ready windows" << running.windows.size() << "outputs" << work.visibleDesktops.size();
        }
    }
    if (ready() && wantSwitcher && (overlay || externalPresentation)) {
        wantSwitcher = false;
        showSwitcher();
    }
    processLinks();
}

void Controller::regenerateRows()
{
    viewRows.clear();
    const auto maximum = usage.maximum();
    QStringList outputIds;
    for (const auto *screen : QGuiApplication::screens()) {
        outputIds.append(screen->name());
    }
    for (const auto &id : model.visibleRows(selected.row, selected.base)) {
        const auto *row = model.row(id);
        const auto items = id == selected.row ? selected.items : model.items(id, selected.base, {});
        QVariantList cards;
        for (const auto &item : items) {
            auto mapped = itemMap(item, prefs, usage, maximum);
            if (item.collection != selected.base) {
                if (const auto *target = findCollection(prefs, item.collection)) {
                    mapped.insert("destination", target->name);
                }
            }
            if (item.local && !item.suggested.isEmpty()) {
                mapped.insert("unexpected", true);
            }
            if (const auto window = running.windows.constFind(item.window); window != running.windows.cend()) {
                mapped.insert("compactLocation", compactLocation(window.value(), outputIds, work));
                if (!item.suggested.isEmpty()) {
                    if (const auto *target = findCollection(prefs, item.moveCollection.isEmpty() ? item.collection : item.moveCollection)) {
                        const auto desktop = targetDesktop(*target, work, window->output);
                        if (!desktop.isEmpty()) {
                            mapped.insert("compactSuggested", compactLocation(window.value(), outputIds, work, desktop));
                        }
                    }
                }
            }
            cards.append(mapped);
        }
        QString position;
        if (const auto *collection = findCollection(prefs, id)) {
            QSet<QString> shown;
            QStringList parts;
            for (const auto *screen : QGuiApplication::screens()) {
                const auto output = screen->name();
                const auto desktop = targetDesktop(*collection, work, output);
                if (!desktop.isEmpty() && !shown.contains(desktop)) {
                    shown.insert(desktop);
                    const auto desk = std::ranges::find(work.desktops, desktop, &Desktop::id);
                    if (desk != work.desktops.end()) {
                        parts.append(QStringLiteral("D%1").arg(desk - work.desktops.begin() + 1));
                    }
                }
            }
            position = QString::number(collectionIndex(prefs, id) + 1);
            if (!parts.isEmpty()) {
                position += QStringLiteral(" – ") + parts.join(QLatin1Char(' '));
            }
        }
        viewRows.append(QVariantMap{{"id", id}, {"label", row ? row->name : QStringLiteral("Quick Access")},
            {"items", cards}, {"position", position}, {"current", id == selected.row}, {"quick", id == quickRow}});
    }
    Q_EMIT rowsChanged();
    Q_EMIT selectionChanged();
}

QVariantMap Controller::selection() const
{
    if (!selected.selected) {
        return {};
    }
    auto result = itemMap(*selected.selected, prefs, usage, usage.maximum());
    const auto window = running.windows.value(selected.selected->window);
    result.insert("canPin", window.movable && !window.sticky);
    result.insert("pinned", window.sticky);
    result.insert("canMove", selected.selected->canMove || (window.sticky && window.movable));
    if (selected.selected->moveCollection != selected.selected->collection && !selected.selected->moveCollection.isEmpty()) {
        const auto *target = findCollection(prefs, selected.selected->moveCollection);
        if (target) {
            result.insert("assignment", target->name);
        }
    }
    if (const auto *collection = findCollection(prefs, selected.selected->collection)) {
        result.insert("destination", collection->name);
    }
    return result;
}

void Controller::showSettings()
{
    showSettingsWithToken({});
}

void Controller::showSettingsWithToken(const QString &token)
{
    if (visible) {
        cancel(false);
    }
    if (externalPresentation) {
        Q_EMIT settingsRequested(false);
    } else if (settings) {
        settings->show();
        settings->raise();
        if (!token.isEmpty()) {
            KWindowSystem::setCurrentXdgActivationToken(token);
            KWindowSystem::activateWindow(settings);
        } else {
            settings->requestActivate();
        }
    }
}

void Controller::toggleSettings()
{
    if (externalPresentation) {
        if (visible) {
            cancel(false);
        }
        Q_EMIT settingsRequested(true);
    } else if (settings && settings->isVisible()) {
        settings->hide();
    } else {
        showSettings();
    }
}

QScreen *Controller::screenFor(const QString &output) const
{
    for (auto *screen : QGuiApplication::screens()) {
        if (!output.isEmpty() && screen->name() == output) {
            return screen;
        }
    }
    return nullptr;
}

void Controller::showSwitcher()
{
    if (kwin.locked() && ready()) {
        return;
    }
    if (visible) {
        if (selected.advance(1)) {
            markHighlight();
        }
        return;
    }
    if (awaitingPresentationClose) {
        wantSwitcher = true;
        return;
    }
    if (!ready() || (!overlay && !externalPresentation) || prefs.active.isEmpty()) {
        wantSwitcher = true;
        QTimer::singleShot(2000, this, [this] {
            if (wantSwitcher) {
                wantSwitcher = false;
                setNotice(QStringLiteral("Waiting for KWin Wayland and an active output."));
                showSettings();
            }
        });
        return;
    }

    if (operation && operation->link) {
        wantSwitcher = true;
        return;
    }
    if (operation) {
        operation.reset();
        pendingTimer.stop();
    }
    lastOpened = openStarted = now();
    prevFrame = 0;
    highlightStarted = 0;
    previous = kwin.activeWindow();
    previousDesktops = work.visibleDesktops;
    previousCollection = prefs.active;
    previousActivity = work.activity;
    selected.open(model, prefs.active);

    const auto *collection = findCollection(prefs, prefs.active);
    auto *screen = screenFor(collection ? collection->output : QString());
    if (!screen) {
        screen = screenFor(previous.output);
    }
    if (!screen) {
        screen = QGuiApplication::primaryScreen();
    }
    if (!screen) {
        return;
    }

    wheel = 0;
    pointerMove = hoverMove = 0;
    pointerKnown = false;
    const auto mods = QGuiApplication::keyboardModifiers();
    alt = mods.testFlag(Qt::AltModifier);
    control = mods.testFlag(Qt::ControlModifier);
    focused = false;
    setNotice(QString());
    regenerateRows();
    if (externalPresentation) {
        overlayOutput = screen;
        setVisible(true);
        openShields(screen);
        waitForOverlayFocus();
        return;
    }

    // A layer surface's output is fixed at creation time.
    if (overlayOutput != screen) {
        overlay->destroy();
    }
    overlayOutput = screen;
    overlay->setScreen(screen);
    overlay->resize(screen->size());
    setupLayer(overlay, screen, LayerShellQt::Window::KeyboardInteractivityExclusive);
    openShields(screen);
    setVisible(true);
    overlay->show();
    waitForOverlayFocus();
}

void Controller::openShields(QScreen *screen)
{
    for (auto *other : QGuiApplication::screens()) {
        if (other != screen && work.visibleDesktops.contains(other->name())) {
            auto *shield = new ClickShield;
            shield->installEventFilter(this);
            shield->setScreen(other);
            shield->resize(other->size());
            setupLayer(shield, other, LayerShellQt::Window::KeyboardInteractivityNone);
            shields.append(shield);
            shield->show();
        }
    }
}

void Controller::waitForOverlayFocus()
{
    QTimer::singleShot(750, this, [this, opened = lastOpened] {
        if (visible && lastOpened == opened && !focused) {
            cancel(false);
            setNotice(QStringLiteral("KWin did not give the switcher keyboard focus."));
        }
    });
}

void Controller::setVisible(bool shown)
{
    if (visible != shown) {
        visible = shown;
        Q_EMIT shownChanged();
    }
}

void Controller::hideShields()
{
    for (auto *shield : std::exchange(shields, {})) {
        shield->hide();
        shield->deleteLater();
    }
}

void Controller::cancel(bool restore)
{
    if (!visible) {
        return;
    }
    if (operation && (operation->phase == Phase::Token || operation->browsing)) {
        operation.reset();
        pendingTimer.stop();
    }
    awaitingPresentationClose = externalPresentation;
    setVisible(false);
    if (overlay) {
        overlay->hide();
    }
    hideShields();
    if (awaitingPresentationClose) {
        const auto session = lastOpened;
        QTimer::singleShot(750, this, [this, session] {
            if (awaitingPresentationClose && session == lastOpened) {
                afterClose.clear();
                awaitingPresentationClose = false;
                setNotice(QStringLiteral("The switcher did not confirm that its surface closed."));
            }
        });
    }
    if (restore && kwin.ready() && !kwin.locked() && work.activity == previousActivity) {
        const auto origin = previous;
        const auto desktops = previousDesktops;
        const auto collection = previousCollection;
        afterPresentation([this, origin, desktops, collection] {
            if (!visible && work.activity == previousActivity) {
                if (prefs.applyWhileBrowsing && !desktops.isEmpty()) {
                    kwin.applyDesktops(desktops);
                    setCollectionActive(collection);
                }
                if (!origin.id.isEmpty()) {
                    kwin.focus(origin.id);
                }
            }
        });
    }
    afterPresentation([this] { processLinks(); });
}

void Controller::screenRemoved()
{
    if (visible) {
        cancel(false);
    }
}

void Controller::markHighlight()
{
    highlightStarted = inputStarted > 0 ? inputStarted : now();
    Q_EMIT selectionChanged();
}

void Controller::frame(qint64 timestamp)
{
    if (!visible) {
        return;
    }
    if (metrics) {
        if (openStarted > 0) {
            const auto opened = openStarted;
            QTimer::singleShot(100, this, [this, opened] {
                if (visible && lastOpened == opened) {
                    qInfo().noquote() << "dc output_settled" << overlay->screen()->name()
                                      << "dpr" << overlay->effectiveDevicePixelRatio()
                                      << "size" << overlay->width() << overlay->height();
                }
            });
            qInfo().noquote() << "dc first_frame_us" << timestamp - openStarted
                              << "output" << overlay->screen()->name() << "dpr" << overlay->devicePixelRatio();
        }
        if (highlightStarted > 0 && timestamp >= highlightStarted) {
            qInfo().noquote() << "dc highlight_us" << timestamp - highlightStarted;
            highlightStarted = 0;
        }
        if (prevFrame > 0 && timestamp > prevFrame) {
            qInfo().noquote() << "dc frame_gap_us" << timestamp - prevFrame;
        }
    }
    prevFrame = timestamp;
    if (openStarted > 0 && !capturePath.isEmpty()) {
        const auto path = std::exchange(capturePath, QString());
        QTimer::singleShot(100, this, [this, path] {
            if (visible && !overlay->grabWindow().save(path)) {
                setNotice(QStringLiteral("Could not save the preview."));
            }
        });
    }
    openStarted = 0;
}

void Controller::chooseRow(const QString &id)
{
    const auto previousRow = selected.row;
    selected.selectRow(model, id);
    if (selected.row != previousRow) {
        markHighlight();
        regenerateRows();
        if (prefs.applyWhileBrowsing && id != quickRow) {
            startCollection(id, true);
        }
    }
}

void Controller::pick(const QString &row, const QString &token, bool activate)
{
    if (!visible || !model.visibleRows(selected.row, selected.base).contains(row)) {
        return;
    }
    const auto candidates = row == selected.row ? selected.items : model.items(row, selected.base, {});
    const auto item = std::ranges::find_if(candidates, [&](const Item &value) { return value.token() == token; });
    if (item == candidates.end()) {
        return;
    }
    if (activate) {
        startActivation(*item);
        return;
    }
    chooseRow(row);
    const auto current = std::ranges::find_if(selected.items, [&](const Item &value) { return value.token() == token; });
    if (current != selected.items.end() && selected.index != current - selected.items.begin()
        && selected.select(int(current - selected.items.begin()))) {
        markHighlight();
    }
}

void Controller::hover(const QString &row, const QString &token)
{
    if (pointerMove != hoverMove && now() - pointerMovedAt < 350000) {
        hoverMove = pointerMove;
        pick(row, token, false);
    }
}

bool Controller::keyPress(int key, Qt::KeyboardModifiers mods, const QString &text, bool inhibited)
{
    if (mods == Qt::ControlModifier && key == Qt::Key_M) {
        moveSelection();
        return true;
    }
    if (mods == Qt::ControlModifier && key == Qt::Key_P) {
        pinSelection();
        return true;
    }
    if (shortcuts.matchesSwitcher(key, mods)) {
        if (inhibited && selected.advance(1)) {
            markHighlight();
        }
        return true;
    }
    if (key == Qt::Key_Alt && !alt) {
        alt = true;
        chooseRow(quickRow);
        return true;
    }
    if (key == Qt::Key_Control && !control) {
        control = true;
        if (selected.row == quickRow) {
            chooseRow(selected.base);
        }
        return true;
    }
    if (key >= Qt::Key_0 && key <= Qt::Key_9 && !(mods & (Qt::ControlModifier | Qt::MetaModifier))) {
        if (mods.testFlag(Qt::AltModifier)) {
            chooseRow(quickRow);
            if (selected.row != quickRow) {
                return true;
            }
        }
        if (selected.select((key - Qt::Key_0 + 9) % 10)) {
            markHighlight();
        }
        return true;
    }

    switch (key) {
    case Qt::Key_Escape:
        cancel(true);
        break;
    case Qt::Key_Return:
    case Qt::Key_Enter:
        activateSelection();
        break;
    case Qt::Key_Tab:
    case Qt::Key_Backtab:
    case Qt::Key_Left:
    case Qt::Key_Right:
        if (selected.advance(key == Qt::Key_Left || key == Qt::Key_Backtab
                || (key == Qt::Key_Tab && mods.testFlag(Qt::ShiftModifier)) ? -1 : 1)) {
            markHighlight();
        }
        break;
    case Qt::Key_Up:
    case Qt::Key_Down: {
        const auto size = prefs.collections.size();
        const auto index = collectionIndex(prefs, selected.base);
        if (size > 0 && index >= 0) {
            chooseRow(prefs.collections[(index + (key == Qt::Key_Up ? -1 : 1) + size) % size].id);
        }
        break;
    }
    case Qt::Key_Backspace:
        if (!selected.query.isEmpty()) {
            auto query = selected.query;
            query.chop(query.back().isLowSurrogate() && query.size() > 1 ? 2 : 1);
            selected.search(model, query);
            regenerateRows();
            markHighlight();
        }
        break;
    default:
        if (!(mods & (Qt::AltModifier | Qt::ControlModifier | Qt::MetaModifier)) && !text.isEmpty()
            && selected.query.size() + text.size() <= 32
            && std::ranges::all_of(text.toUcs4(), [](char32_t c) { return QChar::isLetter(c) || QChar::isMark(c) || c == U' '; })) {
            selected.search(model, selected.query + text);
            regenerateRows();
            markHighlight();
        }
        break;
    }
    return true;
}

bool Controller::eventFilter(QObject *watched, QEvent *event)
{
    if (!visible) {
        return QObject::eventFilter(watched, event);
    }
    if (shields.contains(qobject_cast<QWindow *>(watched)) && event->type() == QEvent::MouseButtonPress) {
        cancel(true);
        return true;
    }
    if (watched != overlay) {
        return QObject::eventFilter(watched, event);
    }
    if (event->type() == QEvent::KeyPress) {
        auto *key = static_cast<QKeyEvent *>(event);
        const QScopedValueRollback keyStart(inputStarted, now());
        return keyPress(key->key(), key->modifiers(), key->text());
    }
    if (event->type() == QEvent::KeyRelease) {
        const auto key = static_cast<QKeyEvent *>(event)->key();
        if (key == Qt::Key_Alt) {
            if (selected.row == quickRow && control) {
                chooseRow(selected.base);
            }
            alt = false;
        } else if (key == Qt::Key_Control) {
            control = false;
        }
    } else if (event->type() == QEvent::Enter) {
        pointerPosition = static_cast<QEnterEvent *>(event)->globalPosition();
        pointerKnown = true;
    } else if (event->type() == QEvent::MouseMove) {
        const auto pos = static_cast<QMouseEvent *>(event)->globalPosition();
        if (pointerKnown && pos != pointerPosition) {
            ++pointerMove;
            pointerMovedAt = now();
        }
        pointerPosition = pos;
        pointerKnown = true;
    } else if (event->type() == QEvent::Wheel) {
        const auto *scroll = static_cast<QWheelEvent *>(event);
        const auto delta = scroll->angleDelta();
        const auto pixels = scroll->pixelDelta();
        const auto axis = [](const QPoint &point) { return std::abs(point.x()) > std::abs(point.y()) ? point.x() : point.y(); };
        wheel += pixels.isNull() ? axis(delta) : axis(pixels) * 4;
        if (std::abs(wheel) >= 120) {
            const int direction = wheel > 0 ? -1 : 1;
            wheel %= 120;
            if (selected.advance(direction)) {
                markHighlight();
            }
        }
        return true;
    }
    return QObject::eventFilter(watched, event);
}

void Controller::quit()
{
    if (!shuttingDown) {
        shuttingDown = true;
        cancel(false);
        QCoreApplication::quit();
    }
}

}
