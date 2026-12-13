#pragma once

#include <QByteArray>
#include <QJsonObject>
#include <QObject>
#include <QSocketNotifier>

namespace dc {

class Controller;

class PresentationPipe : public QObject {
    Q_OBJECT
public:
    PresentationPipe(Controller &controller, const QString &setupPath, bool warmup, QObject *parent = nullptr);
    ~PresentationPipe() override;

private:
    bool eventFilter(QObject *watched, QEvent *event) override;
    bool darkAppearance() const;
    void refreshAppearance();
    void sendOverlayNow(bool withRows);
    void scheduleOverlay(bool withRows = false);
    void scheduleSettings();
    void maybeWarmup();
    void readCommands();
    void consume(const QJsonObject &command);
    void send(const QString &type, const QVariantMap &state = {});
    void writePending();
    void runSetup(const QStringList &arguments = {});

    Controller &controller;
    QString setupPath;
    QSocketNotifier reader;
    QSocketNotifier writer;
    QByteArray input;
    QByteArray output;
    bool overlayScheduled = false;
    bool rowsDirty = false;
    bool settingsOpen = false;
    bool settingsScheduled = false;
    bool setupRunning = false;
    bool warmupPending;
    qint64 settingsRequest = 0;
    bool settingsReady = false;
    bool lastDark = false;
    QString lastTheme;
};

}
