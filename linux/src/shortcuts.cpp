#include "shortcuts.h"
#include "preferences.h"

#include <KGlobalAccel>
#include <KGlobalShortcutInfo>
#include <QAction>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QKeySequence>

namespace dc {
namespace {
QList<QPair<QString, QString>> descriptions()
{
    QList<QPair<QString, QString>> result{
        {QStringLiteral("switcher"), QStringLiteral("Open or advance switcher")},
        {QStringLiteral("previous"), QStringLiteral("Previous collection")},
        {QStringLiteral("next"), QStringLiteral("Next collection")},
        {QStringLiteral("restore"), QStringLiteral("Restore collection")},
        {QStringLiteral("settings"), QStringLiteral("Open settings")}
    };
    for (int i = 1; i <= 10; ++i) {
        result.append({QStringLiteral("collection-%1").arg(i), QStringLiteral("Select collection %1").arg(i)});
    }
    return result;
}

QKeySequence sequence(const QString &key)
{
    return QKeySequence::fromString(key, QKeySequence::PortableText);
}
}

Shortcuts::Shortcuts(QObject *parent) : QObject(parent) {}

QAction *Shortcuts::action(const QString &id, const QString &name)
{
    if (auto *existing = actions.value(id)) {
        return existing;
    }
    auto *created = new QAction(name, this);
    created->setObjectName(id);
    created->setProperty("componentName", desktopFileId);
    created->setProperty("componentDisplayName", QStringLiteral("Desktop Collections"));
    connect(created, &QAction::triggered, this, [this, id] { Q_EMIT triggered(id); });
    actions.insert(id, created);
    return created;
}

void Shortcuts::enable(const QHash<QString, QString> &preferences)
{
    if (enabled) {
        return;
    }
    enabled = true;
    lastError.clear();
    auto *accel = KGlobalAccel::self();
    connect(accel, &KGlobalAccel::globalShortcutChanged, this, [this](QAction *action, const QKeySequence &) {
        if (action == actions.value(QStringLiteral("switcher"))) {
            switcherBindings = KGlobalAccel::self()->shortcut(action);
        }
        Q_EMIT changed();
    });
    QList<QKeySequence> registered;
    for (const auto &[id, name] : descriptions()) {
        const auto binding = sequence(preferences.value(id));
        auto *entry = action(id, name);
        const bool available = !binding.isEmpty() && !registered.contains(binding)
            && KGlobalAccel::isGlobalShortcutAvailable(binding, desktopFileId);
        const QList<QKeySequence> keys = available ? QList<QKeySequence>{binding} : QList<QKeySequence>{};
        accel->setDefaultShortcut(entry, keys);
        accel->setShortcut(entry, keys);
        const auto actual = accel->shortcut(entry);
        registered.append(actual);
        if (!binding.isEmpty() && actual.isEmpty()) {
            lastError = QStringLiteral("One or more shortcuts are unavailable. Choose a free key in Shortcuts.");
        }
    }
    switcherBindings = accel->shortcut(actions.value(QStringLiteral("switcher")));
    Q_EMIT changed();
}

void Shortcuts::disable()
{
    enabled = false;
    switcherBindings.clear();
    QObject::disconnect(KGlobalAccel::self(), nullptr, this, nullptr);
    lastError.clear();
    // Unregister this component's actions even after the original process has exited.
    auto bus = QDBusConnection::sessionBus();
    for (const auto &[id, name] : descriptions()) {
        if (auto *entry = actions.take(id)) {
            KGlobalAccel::self()->removeAllShortcuts(entry);
            entry->deleteLater();
        } else {
            auto message = QDBusMessage::createMethodCall(QStringLiteral("org.kde.kglobalaccel"),
                QStringLiteral("/kglobalaccel"), QStringLiteral("org.kde.KGlobalAccel"), QStringLiteral("unregister"));
            message.setArguments({desktopFileId, id});
            bus.call(message, QDBus::Block, 1000);
        }
    }
    Q_EMIT changed();
}

bool Shortcuts::change(const QString &id, const QString &key)
{
    lastError.clear();
    const auto defaults = defaultShortcuts();
    const auto binding = sequence(key);
    if (!defaults.contains(id) || (!key.isEmpty() && (binding.count() != 1
        || binding[0].key() == Qt::Key_unknown || binding[0].keyboardModifiers() == Qt::NoModifier))) {
        lastError = QStringLiteral("Enter one key with a modifier, such as Meta+Tab.");
    } else if (!binding.isEmpty()) {
        for (const auto &other : KGlobalAccel::globalShortcutsByKey(binding)) {
            if (other.componentUniqueName() != desktopFileId || other.uniqueName() != id) {
                lastError = QStringLiteral("%1 is already used by %2.")
                    .arg(binding.toString(QKeySequence::NativeText), other.friendlyName());
                break;
            }
        }
    }
    if (lastError.isEmpty() && !binding.isEmpty()
        && !KGlobalAccel::isGlobalShortcutAvailable(binding, desktopFileId)) {
        lastError = QStringLiteral("%1 is already reserved by KDE.").arg(binding.toString(QKeySequence::NativeText));
    }
    if (!lastError.isEmpty()) {
        Q_EMIT changed();
        return false;
    }
    if (enabled) {
        auto *entry = actions.value(id);
        const auto keys = binding.isEmpty() ? QList<QKeySequence>{} : QList<QKeySequence>{binding};
        KGlobalAccel::self()->setShortcut(entry, keys, KGlobalAccel::NoAutoloading);
        if (id == "switcher") {
            switcherBindings = KGlobalAccel::self()->shortcut(entry);
        }
        if (!binding.isEmpty() && KGlobalAccel::self()->shortcut(entry).isEmpty()) {
            lastError = QStringLiteral("KDE could not reserve that shortcut.");
            Q_EMIT changed();
            return false;
        }
    }
    return true;
}

QVariantList Shortcuts::fields(const QHash<QString, QString> &preferences) const
{
    QVariantList result;
    for (const auto &[id, label] : descriptions()) {
        auto value = preferences.value(id);
        bool assigned = false;
        if (enabled && actions.contains(id)) {
            const auto actual = KGlobalAccel::self()->shortcut(actions.value(id));
            if (!actual.isEmpty()) {
                assigned = true;
                value = actual.first().toString(QKeySequence::PortableText);
            }
        }
        QString conflict;
        if (!assigned && !value.isEmpty()) {
            const auto binding = sequence(value);
            if (!binding.isEmpty()) {
                for (const auto &other : KGlobalAccel::globalShortcutsByKey(binding)) {
                    if (other.componentUniqueName() != desktopFileId || other.uniqueName() != id) {
                        conflict = QStringLiteral("Used by %1 (%2)")
                            .arg(other.componentFriendlyName(), other.friendlyName());
                        break;
                    }
                }
                if (conflict.isEmpty() && !KGlobalAccel::isGlobalShortcutAvailable(binding, desktopFileId)) {
                    conflict = QStringLiteral("Reserved by KDE");
                }
            }
        }
        result.append(QVariantMap{{"id", id}, {"label", label}, {"key", value}, {"assigned", assigned}, {"conflict", conflict}});
    }
    return result;
}

bool Shortcuts::matchesSwitcher(int key, Qt::KeyboardModifiers modifiers) const
{
    return switcherBindings.contains(QKeySequence(QKeyCombination(modifiers, Qt::Key(key))));
}

}
