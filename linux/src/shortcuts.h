#pragma once

#include <QHash>
#include <QKeySequence>
#include <QObject>
#include <QVariantList>

class QAction;

namespace dc {

class Shortcuts : public QObject {
    Q_OBJECT
public:
    explicit Shortcuts(QObject *parent = nullptr);
    void enable(const QHash<QString, QString> &preferences);
    void disable();
    bool change(const QString &id, const QString &key);
    QVariantList fields(const QHash<QString, QString> &preferences) const;
    QString message() const { return lastError; }
    bool matchesSwitcher(int key, Qt::KeyboardModifiers modifiers) const;

signals:
    void triggered(const QString &action);
    void changed();

private:
    QAction *action(const QString &id, const QString &name);
    QHash<QString, QAction *> actions;
    QList<QKeySequence> switcherBindings;
    bool enabled = false;
    QString lastError;
};

}
