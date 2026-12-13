#include "links.h"
#include "model.h"
#include "preferences.h"

#include <QtTest>
#include <QJsonDocument>

namespace {
const dc::Collection first{.id = "alpha", .name = "Studio", .desktop = "one"};
const dc::Collection second{.id = "beta", .name = "Research", .desktop = "two"};
const dc::Collection third{.id = "gamma", .name = "Review", .desktop = "three"};
const QString editorId = QStringLiteral("org.example.Editor.desktop");
const QString webId = QStringLiteral("org.example.Web.desktop");
const QString notesId = QStringLiteral("org.example.Notes.desktop");

dc::Preferences preferences()
{
    auto prefs = dc::parsePreferences({});
    prefs.collections = {first, second, third};
    prefs.active = first.id;
    return prefs;
}

dc::Workspace workspace()
{
    return {.desktops = {{"one", "Desktop 1", 0}, {"two", "Desktop 2", 1}, {"three", "Desktop 3", 2}},
        .visibleDesktops = {{"DP-1", "one"}, {"DP-2", "one"}}, .legacyDesktop = "one", .activity = "activity"};
}

QHash<QString, dc::Application> entries()
{
    return {
        {editorId, {.id = editorId, .name = "Café Editor", .schemes = {"vscodium"}, .canLaunch = true}},
        {webId, {.id = webId, .name = "Web Browser", .schemes = {"http", "https"}, .canLaunch = true}},
        {notesId, {.id = notesId, .name = "Notes", .canLaunch = true}}
    };
}

dc::Window window(QString id, QString app, QString desktop = "one")
{
    return {.id = id, .appId = app, .title = "Duplicate", .output = "DP-1",
        .desktops = {desktop}, .pid = 100, .movable = true};
}
}

class ModelTests : public QObject {
    Q_OBJECT
private slots:
    void ranksFoldedQueries() {
        QCOMPARE(dc::searchRank("Café", "cafe"), 0);
        QCOMPARE(dc::searchRank("Test Editor", "edi"), 1);
        QCOMPARE(dc::searchRank("Code Writer", "iter"), 2);
        QCOMPARE(dc::searchRank("Visual Studio Code", "vsc"), 3);
        QCOMPARE(dc::searchRank("Editor", "cloud"), -1);
    }

    void matchesExactVariantsAndRejectsSharedAliases() {
        auto apps = entries();
        const auto prof = QStringLiteral("org.example.Editor.Profile.desktop");
        apps[prof] = {.id = prof, .name = "Editor Personal", .startupClass = "EditorShared", .canLaunch = true};
        apps[editorId].startupClass = "EditorShared";
        auto unresolved = window("window-1", "EditorShared");
        QCOMPARE(dc::resolveApp(unresolved, apps, {}), "kwin:editorshared");
        auto exact = window("window-2", prof);
        exact.resourceName = "EditorShared";
        QCOMPARE(dc::resolveApp(exact, apps, {}), prof);
        const QHash<QString, dc::AppRule> rules{{prof, {.match = "PersonalClass"}}};
        auto variant = window("window-3", editorId);
        variant.resourceName = "PersonalClass";
        QCOMPARE(dc::resolveApp(variant, apps, rules), prof);
    }

    void quickAndSearchOnlyStayIndependentOfMembership() {
        auto prefs = preferences();
        prefs.apps[webId].quick = true;
        prefs.apps[webId].collections = {first.id};
        prefs.apps[editorId].searchOnly = true;
        const auto work = workspace();
        const auto state = dc::inventory(entries(), {}, prefs, work);
        auto model = dc::buildModel(prefs, work, state);
        QCOMPARE(model.row(first.id)->items.size(), 1);
        QCOMPARE(model.quick[first.id].first().app, webId);
        QVERIFY(model.row(second.id)->items.isEmpty());
        QCOMPARE(model.items(first.id, first.id, "cafe").first().app, editorId);
        QCOMPARE(model.visibleRows(first.id, first.id), QList<QString>({dc::quickRow, third.id, first.id, second.id}));
        prefs.quickMode = dc::QuickMode::Hidden;
        model = dc::buildModel(prefs, work, state);
        QVERIFY(!model.visibleRows(first.id, first.id).contains(dc::quickRow));
        QCOMPARE(model.items(second.id, second.id, "web").first().app, webId);
        prefs.quickMode = dc::QuickMode::Merged;
        model = dc::buildModel(prefs, work, state);
        QCOMPARE(model.row(second.id)->items.first().app, webId);
    }

    void resolvesRemoteSearchAndPreservesDuplicateTitles() {
        auto prefs = preferences();
        prefs.groupWindows = true;
        prefs.apps[editorId].collections = {second.id};
        const auto work = workspace();
        const auto opener = window("a", editorId, "two");
        const auto twin = window("b", editorId, "two");
        const auto state = dc::inventory(entries(), {{"a", opener}, {"b", twin}}, prefs, work);
        const auto model = dc::buildModel(prefs, work, state);
        const auto results = model.items(first.id, first.id, "cafe");
        QCOMPARE(results.size(), 2);
        QCOMPARE(results.first().collection, second.id);
        QCOMPARE(results.last().window, "b");
        QVERIFY(results.first().token() != results.last().token());
        QCOMPARE(dc::resolveActivation(results.last(), prefs, work, state).window, "b");
    }

    void keepsStaleInsteadOfRetargeting() {
        auto prefs = preferences();
        prefs.apps[editorId].collections = {first.id};
        const auto work = workspace();
        auto selected = window("selected", editorId);
        selected.focusOrder = 5;
        auto sibling = window("sibling", editorId);
        auto state = dc::inventory(entries(), {{selected.id, selected}, {sibling.id, sibling}}, prefs, work);
        dc::Selection selection;
        selection.open(dc::buildModel(prefs, work, state), first.id);
        QCOMPARE(selection.selected->window, selected.id);
        state = dc::inventory(entries(), {{sibling.id, sibling}}, prefs, work);
        selection.refresh(dc::buildModel(prefs, work, state));
        QCOMPARE(selection.selected->window, selected.id);
        QCOMPARE(dc::resolveActivation(*selection.selected, prefs, work, state).kind, dc::ActivationKind::Unavailable);
        QVERIFY(selection.advance(1));
        QCOMPARE(selection.selected->window, sibling.id);
    }

    void usesNewlyMappedWindowInsteadOfLaunchingAgain() {
        auto prefs = preferences();
        prefs.apps[notesId].collections = {first.id};
        prefs.apps[notesId].perCollection = true;
        const auto work = workspace();
        const auto remote = window("remote", notesId, "two");
        auto state = dc::inventory(entries(), {{remote.id, remote}}, prefs, work);
        const auto item = dc::buildModel(prefs, work, state).rows.first().items.first();
        QVERIFY(item.window.isEmpty());
        QCOMPARE(dc::resolveActivation(item, prefs, work, state).kind, dc::ActivationKind::NewWindow);
        const auto local = window("local", notesId);
        state = dc::inventory(entries(), {{remote.id, remote}, {local.id, local}}, prefs, work);
        QCOMPARE(dc::resolveActivation(item, prefs, work, state).window, local.id);
    }

    void detectsActualDesktopAndActivityMembership() {
        auto prefs = preferences();
        auto work = workspace();
        prefs.collections[0].desktopsByOutput.insert("DP-2", "two");
        prefs.apps[editorId].searchOnly = true;
        auto local = window("local", editorId, "two");
        local.output = "DP-2";
        auto hidden = window("hidden", editorId);
        hidden.activities = {"other"};
        QVERIFY(!dc::localWindow(local, prefs.collections[0], work));
        work.independentOutputs = true;
        work.visibleDesktops["DP-2"] = "two";
        QVERIFY(dc::localWindow(local, prefs.collections[0], work));
        QCOMPARE(dc::desktopTargets(prefs.collections[0], work), work.visibleDesktops);
        QCOMPARE(dc::matchingCollection(prefs, work), first.id);
        const auto state = dc::inventory(entries(), {{local.id, local}, {hidden.id, hidden}}, prefs, work);
        QVERIFY(!state.appForWindow.contains(hidden.id));
        QCOMPARE(dc::buildModel(prefs, work, state).rows.first().items.first().window, local.id);
        local.sticky = true;
        QVERIFY(dc::localWindow(local, third, work));
    }

    void suggestsAssignedPlacementForAnUnexpectedWindow() {
        auto prefs = preferences();
        prefs.apps[editorId].collections = {second.id};
        const auto work = workspace();
        const auto misplaced = window("misplaced", editorId, "one");
        const auto state = dc::inventory(entries(), {{misplaced.id, misplaced}}, prefs, work);
        const auto model = dc::buildModel(prefs, work, state);
        const auto item = model.row(first.id)->items.first();
        QCOMPARE(item.collection, first.id);
        QCOMPARE(item.moveCollection, second.id);
        QCOMPARE(item.suggested, "Desktop 2");
        QVERIFY(item.canMove);
    }

    void remembersStableSelectionAcrossRowsAndSearch() {
        auto prefs = preferences();
        prefs.apps[editorId].collections = {first.id};
        prefs.apps[webId].quick = true;
        prefs.apps[notesId].collections = {first.id, second.id};
        const auto work = workspace();
        const auto model = dc::buildModel(prefs, work, dc::inventory(entries(), {}, prefs, work));
        dc::Selection selection;
        selection.open(model, first.id);
        QCOMPARE(selection.selected->app, editorId);
        QVERIFY(selection.advance(-1));
        QCOMPARE(selection.selected->app, notesId);
        selection.selectRow(model, dc::quickRow);
        QCOMPARE(selection.selected->app, webId);
        QCOMPARE(selection.base, first.id);
        selection.selectRow(model, first.id);
        QCOMPARE(selection.selected->app, notesId);
        selection.search(model, "cafe");
        QCOMPARE(selection.selected->app, editorId);
        selection.search(model, QString());
        QCOMPARE(selection.selected->app, notesId);
    }

    void hidesBlockedAppsAndShowsUnassignedFirst() {
        auto prefs = preferences();
        prefs.apps[editorId] = {.collections = {second.id}, .blocked = true};
        const auto blocked = window("blocked", editorId);
        const auto unknown = window("unknown", "org.example.Unknown");
        const auto work = workspace();
        const auto model = dc::buildModel(prefs, work,
            dc::inventory(entries(), {{blocked.id, blocked}, {unknown.id, unknown}}, prefs, work));
        QCOMPARE(model.rows.first().items.first().window, unknown.id);
        QVERIFY(model.rows[1].items.isEmpty());
        QVERIFY(model.items(first.id, first.id, "cafe").isEmpty());
    }

    void validatesLinksAndRewritesEditorScheme() {
        auto prefs = preferences();
        prefs.collections[0].editor = editorId;
        prefs.collections[0].browser = webId;
        const QString route = "11b44bc2-63e3-4996-a6b3-2bffaf3526c9";
        prefs.routes.insert(route, webId);
        const auto state = dc::inventory(entries(), {}, prefs, workspace());
        QCOMPARE(dc::routeLink("vscode://file/project/test.cpp:5:3", prefs, state, {}).payload.scheme(), "vscodium");
        QVERIFY(!dc::routeLink("vscode://file/%2e%2e/test", prefs, state, {}).error.isEmpty());
        QVERIFY(!dc::routeLink("vscode://vscode-remote/dev-container+test/path", prefs, state, {}).error.isEmpty());
        QVERIFY(!dc::routeLink("vscode://file/path%0a", prefs, state, {}).error.isEmpty());
        const auto base = "desktop-collections://open/" + route;
        QCOMPARE(dc::routeLink(base + "?url=https%3A%2F%2Fexample.test", prefs, state, {}).app, webId);
        QVERIFY(!dc::routeLink(base + "?url=file%3A%2F%2F%2Ftmp%2Ftest", prefs, state, {}).error.isEmpty());
        QVERIFY(!dc::routeLink(base + "?collection=alpha&collection=beta", prefs, state, {}).error.isEmpty());
        QVERIFY(!dc::routeLink(base + "?url=desktop-collections%3A%2F%2Fopen%2Ffoo", prefs, state, {}).error.isEmpty());
    }

    void keepsUsageLocalAndBounded() {
        dc::Usage usage;
        usage.load({});
        for (int i = 0; i < 1040; ++i) {
            usage.record(editorId);
        }
        QVERIFY(usage.count(editorId) < 1000);
        for (int i = 0; i < 400; ++i) {
            usage.record(QString::number(i));
        }
        QCOMPARE(usage.json().value("counts").toObject().size(), 256);
        QVERIFY(!QJsonDocument(usage.json()).toJson().contains(editorId.toUtf8()));
        usage.remove(editorId);
        QCOMPARE(usage.count(editorId), 0);
        QCOMPARE(dc::usageScale(0, 0, 0.8, 1.25), 1.0);
    }

    void migratesUsageWithoutInventingDates() {
        dc::Usage source;
        source.load({});
        source.record(editorId);
        auto legacy = source.json();
        legacy.remove("lastUsed");
        legacy.remove("lastActivation");
        legacy.remove("days");
        legacy.remove("activations");
        dc::Usage restored;
        restored.load(legacy);
        QCOMPARE(restored.count(editorId), 1);
        QCOMPARE(restored.total(), 1);
        QCOMPARE(restored.lastUsed(editorId), 0);
        QCOMPARE(restored.activity(QDate::currentDate()), 0);
        restored.record(editorId);
        source.load(restored.json());
        QCOMPARE(source.total(), 2);
        QCOMPARE(source.activity(QDate::currentDate()), 1);
        QVERIFY(source.lastUsed(editorId) > 0);
        source.clear();
        QCOMPARE(source.total(), 0);
        QCOMPARE(source.activity(QDate::currentDate()), 0);
    }

    void preservesAppearanceAndDefaultsOlderSettingsToSystem() {
        QCOMPARE(dc::parsePreferences({}).appearance, dc::Appearance::System);
        QCOMPARE(dc::parsePreferences({{"appearance", "unexpected"}}).appearance, dc::Appearance::System);
        for (const auto appearance : {dc::Appearance::System, dc::Appearance::Light, dc::Appearance::Dark}) {
            dc::Preferences settings;
            settings.appearance = appearance;
            QCOMPARE(dc::parsePreferences(dc::preferencesJson(settings)).appearance, appearance);
        }
    }

    void roundTripsCollectionAssignmentsAndShortcuts() {
        auto prefs = preferences();
        prefs.collections[0].desktopsByOutput.insert("DP-2", "two");
        prefs.shortcuts["switcher"] = "";
        prefs.apps[editorId] = {.collections = {second.id}, .name = "Code Work", .quick = true};
        prefs.track = false;
        const auto saved = dc::parsePreferences(dc::preferencesJson(prefs));
        QCOMPARE(saved.collections.first().desktopsByOutput.value("DP-2"), "two");
        QCOMPARE(saved.shortcuts.value("switcher"), "");
        QCOMPARE(saved.apps.value(editorId).name, "Code Work");
        QVERIFY(saved.apps.value(editorId).quick);
        QVERIFY(!saved.track);
    }

    void usesUpdatedShortcutDefaultsAndAutoManageOptions() {
        const auto defaults = dc::defaultShortcuts();
        QCOMPARE(defaults.value("switcher"), "Meta+Tab");
        QCOMPARE(defaults.value("settings"), "Meta+Ctrl+Up");
        QCOMPARE(defaults.value("previous"), "Meta+Ctrl+F5");
        QCOMPARE(dc::normalizeShortcutText("Ctrl+Meta+Up"), "Meta+Ctrl+Up");
        QCOMPARE(dc::normalizeShortcutText("  super + tab  "), "Meta+Tab");
        QCOMPARE(dc::normalizeShortcutText("Control+Shift+pageup"), "Ctrl+Shift+PgUp");
        QCOMPARE(dc::normalizeShortcutText("Meta++"), "Meta++");
        QCOMPARE(dc::normalizeShortcutText("Meta + +"), "Meta++");
        QCOMPARE(dc::normalizeShortcutText("win+enter"), "Meta+Return");
        QCOMPARE(dc::normalizeShortcutText(""), "");
        const auto empty = dc::parsePreferences({});
        QVERIFY(empty.autoManageDesktops);
        QVERIFY(empty.keepRunningInBackground);
        dc::Preferences modified = empty;
        modified.autoManageDesktops = false;
        modified.keepRunningInBackground = false;
        const auto restored = dc::parsePreferences(dc::preferencesJson(modified));
        QVERIFY(!restored.autoManageDesktops);
        QVERIFY(!restored.keepRunningInBackground);
        const auto legacyOrder = dc::parsePreferences({{"shortcuts", QJsonObject{{"settings", "Ctrl+Meta+Up"}}}});
        QCOMPARE(legacyOrder.shortcuts.value("settings"), "Meta+Ctrl+Up");
    }

    void plansDesktopReconciliationAndResetsAssignments() {
        auto work = workspace();
        const auto addPlan = dc::planDesktopReconciliation(work, 5, 2);
        QCOMPARE(addPlan.targetCount, 5);
        QCOMPARE(addPlan.additions, 2);
        QVERIFY(addPlan.removals.isEmpty());

        const auto removePlan = dc::planDesktopReconciliation(work, 2, 2, "two", {"one", "three"});
        QCOMPARE(removePlan.targetCount, 2);
        QCOMPARE(removePlan.additions, 0);
        QCOMPARE(removePlan.removals, QStringList({"two"}));

        work.independentOutputs = true;
        work.desktops = {{"d1", "D1", 0}, {"d2", "D2", 1}, {"d3", "D3", 2},
                         {"d4", "D4", 3}, {"d5", "D5", 4}, {"d6", "D6", 5}};
        const auto indiePlan = dc::planDesktopReconciliation(work, 3, 2);
        QCOMPARE(indiePlan.targetCount, 6);
        QCOMPARE(indiePlan.additions, 0);
        QVERIFY(indiePlan.removals.isEmpty());

        auto prefs = preferences();
        dc::resetCollectionDesktopAssignments(prefs, work, {"DP-1", "DP-2"});
        QCOMPARE(prefs.collections[0].desktop, "d1");
        QCOMPARE(prefs.collections[0].desktopsByOutput.value("DP-1"), "d1");
        QCOMPARE(prefs.collections[0].desktopsByOutput.value("DP-2"), "d4");
        QCOMPARE(prefs.collections[1].desktopsByOutput.value("DP-1"), "d2");
        QCOMPARE(prefs.collections[1].desktopsByOutput.value("DP-2"), "d5");
        QCOMPARE(prefs.collections[2].desktopsByOutput.value("DP-1"), "d3");
        QCOMPARE(prefs.collections[2].desktopsByOutput.value("DP-2"), "d6");
    }

    void matchesSharedLinkAndSearchFixtures() {
        const QString fixturesDir = QStringLiteral(DC_SHARED_FIXTURES_DIR);

        // 1. Validate shared link-routing and sanitization vectors
        const auto linkJson = dc::readJson(fixturesDir + "/link-routing-cases.json");
        QVERIFY2(linkJson.error.isEmpty(), qPrintable(linkJson.error));
        auto prefs = preferences();
        prefs.collections[0].editor = editorId;
        prefs.collections[0].browser = webId;
        const auto state = dc::inventory(entries(), {}, prefs, workspace());
        for (const auto &entry : linkJson.object.value("editorCases").toArray()) {
            const auto item = entry.toObject();
            prefs.sanitize = item.value("sanitize").toBool(true);
            const auto routed = dc::routeLink(item.value("url").toString(), prefs, state, {});
            if (item.value("expectValid").toBool()) {
                QVERIFY2(routed.error.isEmpty(), qPrintable(item.value("name").toString() + ": " + routed.error));
                QCOMPARE(routed.payload.scheme(), item.value("expectedScheme").toString());
            } else {
                QVERIFY2(!routed.error.isEmpty(), qPrintable("Expected rejection for " + item.value("name").toString()));
            }
        }
        for (const auto &entry : linkJson.object.value("appLinkCases").toArray()) {
            const auto item = entry.toObject();
            const auto routeId = item.value("routeId").toString();
            prefs.routes.insert(routeId, webId);
            prefs.sanitize = item.value("sanitize").toBool(true);
            const auto url = QStringLiteral("desktop-collections://open/") + routeId + item.value("query").toString();
            const auto routed = dc::routeLink(url, prefs, state, {});
            if (item.value("expectValid").toBool()) {
                QVERIFY2(routed.error.isEmpty(), qPrintable(item.value("name").toString() + ": " + routed.error));
                QCOMPARE(routed.app, webId);
            } else {
                QVERIFY2(!routed.error.isEmpty(), qPrintable("Expected rejection for " + item.value("name").toString()));
            }
        }

        // 2. Validate shared search-ranking and diacritic-folding vectors
        const auto searchJson = dc::readJson(fixturesDir + "/search-ranking-cases.json");
        QVERIFY2(searchJson.error.isEmpty(), qPrintable(searchJson.error));
        for (const auto &entry : searchJson.object.value("cases").toArray()) {
            const auto item = entry.toObject();
            QHash<QString, dc::Application> fixtureEntries;
            dc::Preferences searchPrefs = preferences();
            int idx = 0;
            for (const auto &candidate : item.value("candidates").toArray()) {
                const auto id = QStringLiteral("org.example.app%1.desktop").arg(idx++);
                fixtureEntries.insert(id, {.id = id, .name = candidate.toString(), .canLaunch = true, .listed = true});
                searchPrefs.apps[id] = {.collections = {first.id}};
            }
            const auto work = workspace();
            const auto model = dc::buildModel(searchPrefs, work, dc::inventory(fixtureEntries, {}, searchPrefs, work));
            const auto results = model.items(first.id, first.id, item.value("query").toString());
            QStringList actualNames;
            for (const auto &result : results) {
                actualNames.append(result.name);
            }
            QStringList expectedNames;
            for (const auto &expected : item.value("expectedOrder").toArray()) {
                expectedNames.append(expected.toString());
            }
            QCOMPARE(actualNames, expectedNames);
        }
    }
};
QTEST_GUILESS_MAIN(ModelTests)
#include "model_test.moc"
