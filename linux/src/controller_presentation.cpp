#include "controller.h"

#include <QGuiApplication>
#include <QScreen>
#include <QScopedValueRollback>
#include <algorithm>
#include <cmath>
#include <utility>

namespace dc {

void Controller::useExternalPresentation()
{
    externalPresentation = true;
    connect(qGuiApp, &QGuiApplication::screenRemoved, this, &Controller::screenRemoved);
}

QVariantMap Controller::presentation() const
{
    const auto *screen = overlayOutput.data();
    const auto geometry = screen ? screen->geometry() : QRect();
    return {{"session", lastOpened}, {"visible", visible},
            {"screen", screen ? screen->name() : QString()},
            {"x", geometry.x()}, {"y", geometry.y()}, {"width", geometry.width()}, {"height", geometry.height()}};
}

QVariantMap Controller::overlayState(bool includeRows) const
{
    auto state = presentation();
    state.insert("selection", selection());
    state.insert("selectedRow", selectedRow());
    state.insert("selectedIndex", selectedIndex());
    state.insert("query", query());
    state.insert("notice", notice());
    state.insert("highlightAt", highlightStarted);
    if (includeRows) {
        state.insert("rows", rows());
        state.insert("options", options());
    }
    return state;
}

QStringList Controller::warmupIcons() const
{
    auto rows = model.visibleRows(prefs.active, prefs.active);
    rows.removeAll(prefs.active);
    rows.prepend(prefs.active);
    QStringList icons;
    for (const auto &row : rows) {
        for (const auto &item : model.items(row, prefs.active, {})) {
            if (!item.icon.isEmpty() && !icons.contains(item.icon)) {
                icons.append(item.icon);
                if (icons.size() == 32) {
                    return icons;
                }
            }
        }
    }
    return icons;
}

QVariantMap Controller::warmupState() const
{
    const auto *screen = QGuiApplication::primaryScreen();
    if (!screen && !QGuiApplication::screens().isEmpty()) {
        screen = QGuiApplication::screens().first();
    }
    const auto geometry = screen ? screen->geometry() : QRect();
    double scale = 1.0;
    if (screen) {
        scale = work.outputScales.value(screen->name(), screen->devicePixelRatio());
        if (scale <= 0.0) {
            scale = 1.0;
        }
    }
    return {{"icons", warmupIcons()}, {"width", geometry.width()}, {"height", geometry.height()}, {"scale", scale}};
}

void Controller::focusChanged(bool active)
{
    if (!visible) {
        return;
    }
    if (active) {
        focused = true;
    } else if (focused && (!operation || operation->phase != Phase::Token)) {
        cancel(false);
    }
}

void Controller::presentationFocus(qint64 session, bool active)
{
    if (externalPresentation && session == lastOpened) {
        focusChanged(active);
    }
}

void Controller::focusExternalSettings(qint64 pid)
{
    if (pid <= 0 || !externalPresentation || kwin.locked()) {
        return;
    }
    if (settingsFocusPid != pid || settingsFocusUntil <= now()) {
        settingsFocusPid = pid;
        settingsFocusUntil = now() + 1500000;
    }
    if (kwin.focusSettingsWindow(pid)) {
        settingsFocusUntil = 0;
    }
}

void Controller::afterPresentation(std::function<void()> action)
{
    if (awaitingPresentationClose) {
        afterClose.append(std::move(action));
    } else {
        QTimer::singleShot(0, this, std::move(action));
    }
}

void Controller::presentationClosed(qint64 session)
{
    if (!externalPresentation || session != lastOpened) {
        return;
    }
    if (visible) {
        cancel(false);
    }
    awaitingPresentationClose = false;
    for (auto &action : std::exchange(afterClose, {})) {
        QTimer::singleShot(0, this, std::move(action));
    }
    if (wantSwitcher) {
        wantSwitcher = false;
        QTimer::singleShot(0, this, &Controller::showSwitcher);
    }
}

void Controller::presentationKey(const QString &key, Qt::KeyboardModifiers modifiers, const QString &text, qint64 received, bool inhibited)
{
    if (!visible) {
        return;
    }
    static const QHash<QString, Qt::Key> names{
        {"escape", Qt::Key_Escape}, {"enter", Qt::Key_Return}, {"return", Qt::Key_Return},
        {"tab", Qt::Key_Tab}, {"left", Qt::Key_Left}, {"right", Qt::Key_Right},
        {"up", Qt::Key_Up}, {"down", Qt::Key_Down}, {"backspace", Qt::Key_Backspace},
        {"home", Qt::Key_Home}, {"end", Qt::Key_End}, {"pageup", Qt::Key_PageUp}, {"pagedown", Qt::Key_PageDown}
    };
    int nativeKey = names.value(key, Qt::Key_unknown);
    if (key.size() == 1 && key[0].unicode() < 128) {
        nativeKey = key[0].toUpper().unicode();
    } else if (key.startsWith('f')) {
        const int number = key.mid(1).toInt();
        if (number >= 1 && number <= 24) {
            nativeKey = Qt::Key_F1 + number - 1;
        }
    }
    const auto time = now();
    const QScopedValueRollback input(inputStarted, received <= time && received > time - 2000000 ? received : time);
    keyPress(nativeKey, modifiers, text, inhibited);
}

void Controller::presentationModifiers(Qt::KeyboardModifiers modifiers)
{
    if (!visible) {
        return;
    }
    const bool newAlt = modifiers.testFlag(Qt::AltModifier);
    const bool newControl = modifiers.testFlag(Qt::ControlModifier);
    if (newAlt && !alt) {
        keyPress(Qt::Key_Alt, modifiers, {});
    }
    if (newControl && !control) {
        keyPress(Qt::Key_Control, modifiers, {});
    }
    if (alt && !newAlt && newControl && selected.row == quickRow) {
        chooseRow(selected.base);
    }
    alt = newAlt;
    control = newControl;
}

void Controller::presentationWheel(int delta)
{
    if (!visible) {
        return;
    }
    wheel += std::clamp(delta, -120, 120);
    if (std::abs(wheel) >= 120) {
        const int direction = wheel > 0 ? -1 : 1;
        wheel %= 120;
        if (selected.advance(direction)) {
            markHighlight();
        }
    }
}

}
