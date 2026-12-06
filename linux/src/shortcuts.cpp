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
    const auto normalized = normalizeShortcutText(key);
    return normalized.isEmpty() ? QKeySequence{} : QKeySequence::fromString(normalized, QKeySequence::PortableText);
}

QString labelForId(const QString &id)
{
    for (const auto &[entryId, label] : descriptions()) {
        if (entryId == id) {
            return label;
        }
    }
    return {};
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
        bool conflict = false;
        if (!binding.isEmpty()) {
            if (registered.contains(binding)) {
                conflict = true;
            } else {
                bool ownedBySelf = false;
                for (const auto &other : KGlobalAccel::globalShortcutsByKey(binding)) {
                    if (other.componentUniqueName() == desktopFileId && other.uniqueName() == id) {
                        ownedBySelf = true;
                    } else {
                        conflict = true;
                        break;
                    }
                }
                if (!conflict && !ownedBySelf
                    && !KGlobalAccel::isGlobalShortcutAvailable(binding, desktopFileId)) {
                    conflict = true;
                }
            }
        }
        const QList<QKeySequence> keys = (!binding.isEmpty() && !conflict)
            ? QList<QKeySequence>{binding} : QList<QKeySequence>{};
        accel->setDefaultShortcut(entry, keys, KGlobalAccel::NoAutoloading);
        accel->setShortcut(entry, keys, KGlobalAccel::NoAutoloading);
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

ShortcutChangeResult Shortcuts::change(const QString &id, const QString &rawKey, bool force,
                                       const QHash<QString, QString> &preferences)
{
    lastError.clear();
    ShortcutChangeResult result;
    result.id = id;
    const auto defaults = defaultShortcuts();
    const auto trimmed = rawKey.trimmed();
    const auto normalized = normalizeShortcutText(trimmed);
    const auto binding = sequence(normalized);

    if (!defaults.contains(id) || (!trimmed.isEmpty() && (binding.count() != 1
        || binding[0].key() == Qt::Key_unknown || binding[0].keyboardModifiers() == Qt::NoModifier))) {
        lastError = QStringLiteral("Enter one key with a modifier, such as Meta+Tab or Meta+Ctrl+Up.");
        result.error = lastError;
        result.key = trimmed;
        Q_EMIT changed();
        return result;
    }

    if (binding.isEmpty()) {
        if (enabled) {
            if (auto *entry = actions.value(id)) {
                KGlobalAccel::self()->setShortcut(entry, {}, KGlobalAccel::NoAutoloading);
            }
            if (id == QLatin1String("switcher")) {
                switcherBindings.clear();
            }
        }
        result.ok = true;
        result.key = QString();
        return result;
    }

    const auto canonical = binding.toString(QKeySequence::PortableText);
    result.key = canonical;

    QString displacedId;
    QString displacedLabel;
    for (const auto &[otherId, otherLabel] : descriptions()) {
        if (otherId == id) {
            continue;
        }
        const auto otherBinding = sequence(preferences.value(otherId));
        if (!otherBinding.isEmpty() && otherBinding == binding) {
            displacedId = otherId;
            displacedLabel = otherLabel;
            break;
        }
    }

    bool ownedBySelf = false;
    QString conflictComponent;
    QString conflictActionId;
    QString conflictOwner;
    QString conflictAction;
    for (const auto &other : KGlobalAccel::globalShortcutsByKey(binding)) {
        if (other.componentUniqueName() == desktopFileId && other.uniqueName() == id) {
            ownedBySelf = true;
        } else if (conflictOwner.isEmpty()) {
            conflictComponent = other.componentUniqueName();
            conflictActionId = other.uniqueName();
            conflictOwner = other.componentFriendlyName().isEmpty()
                ? other.componentUniqueName() : other.componentFriendlyName();
            conflictAction = other.friendlyName().isEmpty()
                ? other.uniqueName() : other.friendlyName();
        }
    }
    if (enabled && !ownedBySelf) {
        if (auto *entry = actions.value(id)) {
            ownedBySelf = KGlobalAccel::self()->shortcut(entry).contains(binding);
        }
    }
    if (conflictOwner.isEmpty() && !displacedId.isEmpty()) {
        conflictComponent = desktopFileId;
        conflictActionId = displacedId;
        conflictOwner = QStringLiteral("Desktop Collections");
        conflictAction = displacedLabel;
    }
    if (conflictOwner.isEmpty() && !ownedBySelf
        && !KGlobalAccel::isGlobalShortcutAvailable(binding, desktopFileId)) {
        conflictOwner = QStringLiteral("KDE");
        conflictAction = QStringLiteral("a reserved system shortcut");
    }

    if (!conflictOwner.isEmpty()) {
        if (conflictComponent == desktopFileId && !conflictActionId.isEmpty() && displacedId.isEmpty()) {
            displacedId = conflictActionId;
        }
        if (!force) {
            if (conflictOwner == QLatin1String("KDE")
                && conflictAction == QLatin1String("a reserved system shortcut")) {
                lastError = QStringLiteral("%1 is already reserved by KDE.")
                    .arg(binding.toString(QKeySequence::NativeText));
            } else {
                lastError = QStringLiteral("%1 is already used by %2 (%3).")
                    .arg(binding.toString(QKeySequence::NativeText), conflictOwner, conflictAction);
            }
            result.error = lastError;
            result.conflictOwner = conflictOwner;
            result.conflictAction = conflictAction;
            result.displacedId = displacedId;
            result.canReassign = true;
            Q_EMIT changed();
            return result;
        }
        if (!displacedId.isEmpty() && enabled) {
            if (auto *otherEntry = actions.value(displacedId)) {
                KGlobalAccel::self()->setShortcut(otherEntry, {}, KGlobalAccel::NoAutoloading);
            }
            if (displacedId == QLatin1String("switcher")) {
                switcherBindings.clear();
            }
        }
        if (enabled) {
            KGlobalAccel::stealShortcutSystemwide(binding);
        }
    }

    if (enabled) {
        auto *entry = action(id, labelForId(id));
        const QList<QKeySequence> keys{binding};
        KGlobalAccel::self()->setShortcut(entry, keys, KGlobalAccel::NoAutoloading);
        if (id == QLatin1String("switcher")) {
            switcherBindings = KGlobalAccel::self()->shortcut(entry);
        }
        if (KGlobalAccel::self()->shortcut(entry).isEmpty()) {
            lastError = QStringLiteral("KDE could not reserve %1.")
                .arg(binding.toString(QKeySequence::NativeText));
            result.error = lastError;
            Q_EMIT changed();
            return result;
        }
    }

    result.ok = true;
    result.displacedId = displacedId;
    return result;
}

QVariantList Shortcuts::fields(const QHash<QString, QString> &preferences) const
{
    QVariantList result;
    for (const auto &[id, label] : descriptions()) {
        auto value = normalizeShortcutText(preferences.value(id));
        if (const auto parsed = sequence(value); !parsed.isEmpty()) {
            value = parsed.toString(QKeySequence::PortableText);
        }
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
                bool ownedBySelf = false;
                for (const auto &other : KGlobalAccel::globalShortcutsByKey(binding)) {
                    if (other.componentUniqueName() == desktopFileId && other.uniqueName() == id) {
                        ownedBySelf = true;
                    } else {
                        conflict = QStringLiteral("Used by %1 (%2)")
                            .arg(other.componentFriendlyName(), other.friendlyName());
                        break;
                    }
                }
                if (conflict.isEmpty() && !ownedBySelf
                    && !KGlobalAccel::isGlobalShortcutAvailable(binding, desktopFileId)) {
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
