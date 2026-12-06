#pragma once

#include "model.h"
#include <KService>
#include <QObject>
#include <QUrl>
#include <QFutureWatcher>
#include <QThreadPool>

namespace dc {

class Applications : public QObject {
    Q_OBJECT
public:
    explicit Applications(QObject *parent = nullptr);
    const QHash<QString, Application> &entries() const { return catalog.entries; }
    bool ready() const { return loaded; }
    void refresh() { scan(); }
    QString newWindowAction(const QString &app, const QString &preferred) const;
    void launch(quint64 request, const QString &app, const QString &action, const QUrl &url, const QByteArray &startupId);

signals:
    void changed();
    void launched(quint64 request, qint64 pid, const QString &error);

private:
    struct Catalog {
        QHash<QString, Application> entries;
        QHash<QString, KService::Ptr> services;
    };
    void scan();

    Catalog catalog;
    QThreadPool scanner;
    QFutureWatcher<Catalog> scanning;
    bool scanInProgress = false;
    bool rescan = false;
    bool loaded = false;
};

}
