#pragma once

#include "model.h"
#include <QUrl>

namespace dc {

struct Link {
    QString app;
    QString collection;
    QUrl payload;
    QString error;
};

Link routeLink(const QString &input, const Preferences &preferences, const Inventory &inventory,
               const QHash<QString, QString> &fallbacks);
QString editorScheme(const Application &app);
bool isBrowser(const Application &app);

}
