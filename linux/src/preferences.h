#pragma once

#include "model.h"
#include <QJsonObject>
#include <QThreadPool>

namespace dc {

struct ReadJson {
    QJsonObject object;
    QString error;
};

ReadJson readJson(const QString &path);
Preferences parsePreferences(const QJsonObject &object);
QJsonObject preferencesJson(const Preferences &preferences);
QHash<QString, QString> defaultShortcuts();

class LocalFiles : public QObject {
    Q_OBJECT
public:
    explicit LocalFiles(const QString &directory, QObject *parent = nullptr);
    ~LocalFiles() override;
    QString directory() const { return path; }
    void save(const QString &name, const QJsonObject &object);
signals:
    void failure(const QString &message);
private:
    QString path;
    QThreadPool writer;
};

class Usage {
public:
    void load(const QJsonObject &object);
    QJsonObject json() const;
    int count(const QString &app) const;
    int maximum() const;
    void record(const QString &app);
    void clear();
    void remove(const QString &app);

private:
    QString key(const QString &app) const;
    QString salt;
    QHash<QString, int> counts;
};

}
