#include "applications.h"

#include <KSycoca>
#include <KServiceAction>
#include <KIO/ApplicationLauncherJob>
#include <QTimer>
#include <QtConcurrentRun>

namespace dc {

Applications::Applications(QObject *parent) : QObject(parent)
{
    // Each scan opens a fresh thread-local view of the KDE service database.
    scanner.setMaxThreadCount(1);
    scanner.setExpiryTimeout(0);
    connect(KSycoca::self(), &KSycoca::databaseChanged, this, &Applications::scan);
    connect(&scanning, &QFutureWatcher<Catalog>::finished, this, [this] {
        catalog = scanning.result();
        scanInProgress = false;
        loaded = true;
        Q_EMIT changed();
        if (std::exchange(rescan, false)) {
            scan();
        }
    });
    QTimer::singleShot(0, this, &Applications::scan);
}

void Applications::scan()
{
    if (scanInProgress) {
        rescan = true;
        return;
    }
    scanInProgress = true;
    scanning.setFuture(QtConcurrent::run(&scanner, [] {
        Catalog result;
        for (const auto &service : KService::allServices()) {
            const auto id = service->storageId();
            if (!service->isApplication() || !id.endsWith(QLatin1String(".desktop"))
                || id.contains('/') || id == desktopFileId + QStringLiteral(".desktop")
                || id == desktopFileId + QStringLiteral(".LinkHandler.desktop")) {
                continue;
            }
            Application entry{
                .id = id,
                .name = service->name(),
                .icon = service->icon(),
                .startupClass = service->property<QString>(QStringLiteral("StartupWMClass")),
                .canLaunch = service->isValid(),
                .listed = !service->noDisplay() && service->showInCurrentDesktop()
            };
            entry.schemes = service->schemeHandlers();
            for (const auto &action : service->actions()) {
                if (!action.name().isEmpty() && !action.exec().isEmpty()) {
                    entry.actions.insert(action.name(), action.text());
                }
            }
            result.entries.insert(id, entry);
            result.services.insert(id, service);
        }
        return result;
    }));
}

QString Applications::newWindowAction(const QString &app, const QString &preferred) const
{
    const auto actions = catalog.entries.value(app).actions;
    if (!preferred.isEmpty()) {
        return actions.contains(preferred) ? preferred : QString();
    }
    for (const auto &key : actions.keys()) {
        auto simple = key.toLower();
        simple.remove('-').remove('_');
        if (simple == "newwindow" || simple == "newemptywindow" || simple == "opennewwindow") {
            return key;
        }
    }
    return {};
}

void Applications::launch(quint64 request, const QString &app, const QString &action, const QUrl &url,
                          const QByteArray &startupId)
{
    const auto service = catalog.services.value(app);
    if (!service) {
        Q_EMIT launched(request, 0, QStringLiteral("The desktop entry is no longer installed."));
        return;
    }
    auto launchJob = [&]() -> KIO::ApplicationLauncherJob * {
        if (action.isEmpty()) {
            return new KIO::ApplicationLauncherJob(service, this);
        }
        for (const auto &serviceAction : service->actions()) {
            if (serviceAction.name() == action) {
                return new KIO::ApplicationLauncherJob(serviceAction, this);
            }
        }
        return nullptr;
    };
    auto *job = launchJob();
    if (!job) {
        Q_EMIT launched(request, 0, QStringLiteral("The selected New Window action is no longer available."));
        return;
    }
    if (!url.isEmpty()) {
        job->setUrls({url});
    }
    if (!startupId.isEmpty()) {
        job->setStartupId(startupId);
    }
    connect(job, &KJob::result, this, [this, request, job] {
        const auto pids = job->pids();
        Q_EMIT launched(request, pids.value(0), job->error() ? job->errorText() : QString());
    });
    job->start();
}

}
