#pragma once

#include "model.h"
#include <QObject>
#include <memory>

namespace dc {

class KWin : public QObject {
    Q_OBJECT
public:
    explicit KWin(QObject *parent = nullptr);
    ~KWin() override;

    bool ready() const;
    bool locked() const;
    Workspace workspace() const;
    QHash<QString, Window> windows() const;
    Window activeWindow() const;

    bool applyDesktops(const QHash<QString, QString> &targets);
    bool createDesktop(const QString &name, int position);
    bool removeDesktop(const QString &id);
    void refreshConfig();
    bool focus(const QString &id);
    bool focusSettingsWindow(qint64 pid);
    bool move(const QString &id, const QString &desktop);
    bool pin(const QString &id);

signals:
    void changed();

private slots:
    void setActivity(const QString &activity);
    void setLocked(bool locked);

private:
    struct Private;
    std::unique_ptr<Private> d;
};

}
