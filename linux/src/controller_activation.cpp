#include "controller.h"

#include <KWaylandExtras>
#include <QQuickWindow>
#include <algorithm>

namespace dc {
namespace {
constexpr int switchTimeout = 900;
constexpr int focusTimeout = 280;
}

void Controller::activateSelection()
{
    if (selected.selected) {
        startActivation(*selected.selected);
    } else {
        cancel(true);
    }
}

void Controller::startActivation(const Item &item, const QUrl &payload, bool link)
{
    if (!ready() || kwin.locked()) {
        return;
    }
    const auto *collection = findCollection(prefs, item.collection);
    if (!collection) {
        setNotice(QStringLiteral("Choose an available collection."));
        return;
    }
    const auto activation = payload.isEmpty() ? resolveActivation(item, prefs, work, running, link)
        : Activation{ .kind = ActivationKind::Launch };
    if (activation.kind == ActivationKind::Unavailable) {
        setNotice(activation.error);
        return;
    }
    Operation request{
        .serial = ++operationSerial, .item = item, .kind = activation.kind,
        .collection = item.collection, .targetWindow = activation.window, .label = item.name,
        .url = payload, .desktops = desktopTargets(*collection, work), .link = link, .started = now()
    };
    if (activation.kind == ActivationKind::Focus) {
        const auto window = running.windows.value(activation.window);
        const auto target = targetDesktop(*collection, work, window.output);
        if (!window.sticky && !window.desktops.isEmpty() && !window.desktops.contains(target)) {
            const auto displayed = work.visibleDesktops.value(window.output, work.legacyDesktop);
            const auto destination = window.desktops.contains(displayed) ? displayed : window.desktops.last();
            request.adjusted = true;
            if (work.independentOutputs && work.visibleDesktops.contains(window.output)) {
                request.desktops[window.output] = destination;
            } else if (!work.independentOutputs) {
                for (auto &id : request.desktops) {
                    id = destination;
                }
            }
        }
    }
    if (activation.kind == ActivationKind::NewWindow) {
        request.launchAction = applications.newWindowAction(item.app, prefs.apps.value(item.app).newWindowAction);
        if (request.launchAction.isEmpty() && !prefs.reopen) {
            setNotice(QStringLiteral("Choose a New Window action or enable reopen in Settings."));
            return;
        }
    }

    operation = request;
    if (activation.kind != ActivationKind::Focus && visible && overlay && overlay->isActive()) {
        const quint32 serial = KWaylandExtras::lastInputSerial(overlay);
        if (serial != 0) {
            operation->phase = Phase::Token;
            pendingTimer.start(180);
            auto app = item.app;
            if (app.endsWith(QLatin1String(".desktop"))) {
                app.chop(8);
            }
            KWaylandExtras::xdgActivationToken(overlay, serial, app).then(this, [this, requestId = request.serial](const QString &token) {
                if (operation && operation->serial == requestId && operation->phase == Phase::Token) {
                    operation->token = token.toUtf8();
                    sendDesktops();
                }
            });
            return;
        }
    }
    sendDesktops();
}

void Controller::startCollection(const QString &id, bool browsing)
{
    const auto *collection = findCollection(prefs, id);
    if (!ready() || !collection || kwin.locked()) {
        return;
    }
    operation = Operation{
        .serial = ++operationSerial, .collection = id, .label = collection->name,
        .desktops = desktopTargets(*collection, work), .browsing = browsing, .started = now()
    };
    sendDesktops();
}

void Controller::sendDesktops()
{
    auto &request = *operation;
    request.phase = Phase::Preparing;
    if (std::ranges::any_of(request.desktops, [&](const QString &id) { return !work.hasDesktop(id); })) {
        finish(QStringLiteral("A desktop in this collection is unavailable. Edit its assignment in Settings."), false);
        return;
    }
    if (!request.browsing && visible) {
        cancel(false);
    }
    pendingTimer.start(switchTimeout);
    const auto serial = request.serial;
    afterPresentation([this, serial] {
        if (!operation || operation->serial != serial || operation->phase != Phase::Preparing) {
            return;
        }
        if (!kwin.applyDesktops(operation->desktops)) {
            finish(QStringLiteral("KWin could not apply the collection's desktops."), false);
            return;
        }
        operation->phase = Phase::Desktops;
        setCollectionActive(operation->collection);
        continueOperation();
    });
}

bool Controller::desktopsReached(const QHash<QString, QString> &targets) const
{
    for (auto it = targets.cbegin(); it != targets.cend(); ++it) {
        if ((it.key().isEmpty() ? work.legacyDesktop : work.visibleDesktops.value(it.key())) != it.value()) {
            return false;
        }
    }
    return !targets.isEmpty();
}

void Controller::continueOperation()
{
    if (!operation) {
        return;
    }
    auto &request = *operation;
    const auto finishFocus = [&] {
        finish(request.adjusted ? QStringLiteral("Focused %1 on its actual desktop. Restore reapplies the collection.").arg(request.label)
                                : QStringLiteral("Focused %1.").arg(request.label), true);
    };
    switch (request.phase) {
    case Phase::Token:
    case Phase::Preparing:
        break;
    case Phase::Desktops:
        if (!desktopsReached(request.desktops)) {
            break;
        }
        if (request.kind == ActivationKind::Focus) {
            focusOperation();
        } else if (request.kind != ActivationKind::Unavailable) {
            launchOperation();
        } else {
            finish(QStringLiteral("%1 is active.").arg(request.label), true);
        }
        break;
    case Phase::Focus:
        if (kwin.activeWindow().id == request.targetWindow) {
            if (metrics) {
                qInfo().noquote() << "dc focus_ack_us" << now() - request.focusStarted;
            }
            finishFocus();
        } else if (!running.windows.contains(request.targetWindow)) {
            finish(QStringLiteral("That window closed before it could be focused."), false);
        }
        break;
    case Phase::Launch: {
        const auto active = kwin.activeWindow().id;
        const auto windowIds = running.windowsForApp.value(request.item.app);
        if (!active.isEmpty() && active != request.launchOrigin && !windowIds.contains(active)) {
            request.followFocus = false;
        }
        if (!request.jobFinished) {
            break;
        }
        const auto *collection = findCollection(prefs, request.collection);
        if (!collection) {
            finish(QStringLiteral("The launch collection is unavailable."), false);
            break;
        }
        QStringList fresh;
        QStringList byPid;
        for (const auto &id : windowIds) {
            if (!request.beforeLaunch.contains(id)) {
                fresh.append(id);
                if (qint64(running.windows.value(id).pid) == request.launchPid && request.launchPid > 0) {
                    byPid.append(id);
                }
            }
        }
        if (fresh.isEmpty()) {
            break;
        }
        const auto candidates = byPid.isEmpty() ? fresh : byPid;
        if (candidates.size() != 1) {
            finish(QStringLiteral("%1 opened several windows. Select the window you want from the switcher.").arg(request.label), false);
            break;
        }
        request.targetWindow = candidates.first();
        const auto window = running.windows.value(request.targetWindow);
        if (!request.followFocus || !desktopsReached(request.desktops)) {
            finish(QStringLiteral("%1 opened. Its window is on %2.").arg(request.label,
                window.sticky ? QStringLiteral("All Desktops") : work.desktopName(window.desktops.value(0))), true);
            break;
        }
        if (localWindow(window, *collection, work)) {
            focusOperation();
            break;
        }
        request.targetDesktop = targetDesktop(*collection, work, window.output);
        if (kwin.move(window.id, request.targetDesktop)) {
            request.phase = Phase::MoveNew;
            pendingTimer.start(switchTimeout);
        } else {
            finish(QStringLiteral("%1 opened, but KWin could not place it in %2.").arg(request.label, collection->name), false);
        }
        break;
    }
    case Phase::Move:
    case Phase::MoveNew:
    case Phase::Pin: {
        const auto window = running.windows.value(request.targetWindow);
        if (window.id.isEmpty()) {
            finish(QStringLiteral("The window closed before its placement could be confirmed."), false);
        } else if (request.phase == Phase::Pin && window.sticky) {
            finish(QStringLiteral("Window pinned to All Desktops."), true);
        } else if (request.phase != Phase::Pin && !window.sticky && window.desktops == QStringList{request.targetDesktop}) {
            if (request.phase == Phase::MoveNew) {
                focusOperation();
            } else {
                finish(QStringLiteral("Moved window to %1.").arg(work.desktopName(request.targetDesktop)), true);
            }
        }
        break;
    }
    }
}

void Controller::focusOperation()
{
    auto &request = *operation;
    const auto target = running.windows.value(request.targetWindow);
    if (target.id.isEmpty() || running.appForWindow.value(target.id) != request.item.app) {
        finish(QStringLiteral("The selected window is no longer available."), false);
        return;
    }
    request.phase = Phase::Focus;
    request.focusStarted = now();
    if (!kwin.focus(target.id)) {
        finish(QStringLiteral("KWin could not focus the selected window."), false);
        return;
    }
    pendingTimer.start(focusTimeout);
    continueOperation();
}

void Controller::launchOperation()
{
    auto &request = *operation;
    if (request.url.isEmpty()) {
        const auto checked = resolveActivation(request.item, prefs, work, running, request.link);
        if (checked.kind == ActivationKind::Focus) {
            request.targetWindow = checked.window;
            focusOperation();
            return;
        }
        if (checked.kind == ActivationKind::Unavailable) {
            finish(checked.error, false);
            return;
        }
        request.launchAction = checked.kind == ActivationKind::NewWindow
            ? applications.newWindowAction(request.item.app, prefs.apps.value(request.item.app).newWindowAction) : QString();
        if (checked.kind == ActivationKind::NewWindow && request.launchAction.isEmpty() && !prefs.reopen) {
            finish(QStringLiteral("This desktop entry has no available New Window action."), false);
            return;
        }
    }
    const auto ids = running.windowsForApp.value(request.item.app);
    request.beforeLaunch = QSet<QString>(ids.begin(), ids.end());
    request.launchOrigin = kwin.activeWindow().id;
    request.phase = Phase::Launch;
    pendingTimer.start(8000);
    applications.launch(request.serial, request.item.app, request.launchAction, request.url, request.token);
}

void Controller::timedOut()
{
    if (!operation) {
        return;
    }
    auto &request = *operation;
    switch (request.phase) {
    case Phase::Token:
        sendDesktops();
        break;
    case Phase::Preparing:
    case Phase::Desktops:
        finish(QStringLiteral("KWin did not confirm the requested desktops."), false);
        break;
    case Phase::Focus:
        if (!request.focusRetried && desktopsReached(request.desktops) && kwin.activeWindow().id.isEmpty()) {
            request.focusRetried = true;
            focusOperation();
        } else {
            finish(QStringLiteral("KWin did not confirm focus on the selected window."), false);
        }
        break;
    case Phase::Launch:
        finish(QStringLiteral("%1 did not announce a new matching window. Check its desktop entry or New Window action.")
                   .arg(request.label), false);
        break;
    case Phase::MoveNew:
    case Phase::Move:
    case Phase::Pin:
        finish(QStringLiteral("KWin did not confirm the requested window placement."), false);
        break;
    }
}

void Controller::finish(const QString &status, bool succeeded)
{
    if (!operation) {
        return;
    }
    const auto request = *operation;
    operation.reset();
    pendingTimer.stop();
    setNotice(status);
    if (succeeded && !request.item.app.isEmpty()) {
        markUsed(request.item.app);
    }
    if (metrics) {
        qInfo().noquote() << "dc operation_us" << now() - request.started
                          << "phase" << int(request.phase) << "ok" << succeeded;
    }
    if (!succeeded && !visible) {
        Q_EMIT actionFailed(status);
    }
    QTimer::singleShot(0, this, [this] {
        if (wantSwitcher) {
            wantSwitcher = false;
            showSwitcher();
        }
        processLinks();
    });
}

void Controller::moveSelection()
{
    if (!selected.selected || !visible) {
        return;
    }
    const auto item = *selected.selected;
    const auto *collection = findCollection(prefs, item.moveCollection.isEmpty() ? item.collection : item.moveCollection);
    const auto window = running.windows.value(item.window);
    if (!collection || window.id.isEmpty() || running.appForWindow.value(item.window) != item.app) {
        setNotice(QStringLiteral("The selected window or collection is no longer available."));
        return;
    }
    const auto desktop = targetDesktop(*collection, work, window.output);
    if (!kwin.move(window.id, desktop)) {
        setNotice(QStringLiteral("KWin could not move the selected window."));
        return;
    }
    operation = Operation{ .serial = ++operationSerial, .phase = Phase::Move,
        .targetWindow = item.window, .targetDesktop = desktop, .started = now() };
    pendingTimer.start(switchTimeout);
    continueOperation();
}

void Controller::pinSelection()
{
    if (!selected.selected || !visible) {
        return;
    }
    const auto item = *selected.selected;
    if (running.appForWindow.value(item.window) != item.app || !kwin.pin(item.window)) {
        setNotice(QStringLiteral("KWin could not pin the selected window."));
        return;
    }
    operation = Operation{ .serial = ++operationSerial, .phase = Phase::Pin,
        .targetWindow = item.window, .started = now() };
    pendingTimer.start(switchTimeout);
    continueOperation();
}

void Controller::applyCollection(const QString &id) { startCollection(id, false); }

void Controller::stepCollection(int delta)
{
    const auto index = collectionIndex(prefs, prefs.active);
    const int size = int(prefs.collections.size());
    if (size > 0 && index >= 0) {
        applyCollection(prefs.collections[(index + (delta < 0 ? -1 : 1) + size) % size].id);
    }
}

void Controller::restoreCollection() { applyCollection(prefs.active); }

void Controller::shortcut(const QString &id)
{
    if (kwin.locked()) {
        return;
    }
    if (id == "switcher") {
        showSwitcher();
    } else if (id == "settings") {
        toggleSettings();
    } else if (id == "restore") {
        restoreCollection();
    } else if (id == "next" || id == "previous") {
        stepCollection(id == "next" ? 1 : -1);
    } else if (id.startsWith(QLatin1String("collection-"))) {
        const int position = id.mid(11).toInt() - 1;
        if (position >= 0 && position < prefs.collections.size()) {
            applyCollection(prefs.collections[position].id);
        }
    }
}

}
