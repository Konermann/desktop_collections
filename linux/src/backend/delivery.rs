//! Starts apps, with or without a link. If an app cannot open a link, the next one gets it.
use super::dbus_service::{self, ServiceEvent};
use super::desktop_entries::{self, DesktopCatalog};
use super::links::{Link, address_for, previous_apps, route_link};
use super::model::{Inventory, Workspace, inventory};
use super::preferences::{self, parse_preferences, read_json};
use futures_lite::FutureExt;
use std::collections::HashMap;
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};
use url::Url;

/// An app that ends this soon with an error did not open the link.
const EARLY_END: Duration = Duration::from_secs(3);

/// An app to start.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Target {
    pub app: String,
    /// An action of its desktop file, such as opening a new window.
    pub action: String,
    /// The link to open, if there is one.
    pub address: String,
    /// It has windows already. The new process then only passes the link on, and how it ends says
    /// little.
    pub running: bool,
}

impl Target {
    pub fn new(app: &str, address: String, running: &Inventory) -> Self {
        Self {
            app: app.to_string(),
            action: String::new(),
            address,
            running: running
                .windows_for_app
                .get(app)
                .is_some_and(|windows| !windows.is_empty()),
        }
    }
}

/// The apps for a link, in the order to try them.
pub fn targets(link: &Link, running: &Inventory) -> Vec<Target> {
    let mut targets = vec![Target::new(&link.app, link.payload.clone(), running)];
    if let Some(app) = running.apps.get(&link.fallback_app)
        && app.can_launch
        && let Ok(address) = Url::parse(&link.payload)
    {
        targets.push(Target::new(&app.id, address_for(app, &address), running));
    }
    targets
}

/// What became of a start.
pub struct Report {
    pub serial: u64,
    pub link: bool,
    /// The app that was started and its process, or why there is none.
    pub result: Result<(String, u32), String>,
}

/// Start the first app on its own thread, and the next one if that fails. A failure can turn out after
/// the report of a start, so there may be several reports.
pub fn start(
    serial: u64,
    targets: Vec<Target>,
    token: String,
    catalog: Arc<DesktopCatalog>,
    reports: async_channel::Sender<Report>,
) {
    let link = targets.iter().any(|target| !target.address.is_empty());
    let run = move || {
        let report = |result| {
            let _ = reports.send_blocking(Report {
                serial,
                link,
                result,
            });
        };
        let mut problem = None;
        for target in &targets {
            let started = |pid| report(Ok((target.app.clone(), pid)));
            match open(target, &token, &catalog, started) {
                Ok(()) => return,
                // The first app is the one that the user expects.
                Err(error) => problem = problem.or(Some(error)),
            }
        }
        report(Err(problem.unwrap_or_default()));
    };
    let thread = thread::Builder::new().name("dc-launch".to_string());
    thread.spawn(run).ok();
}

/// Start an app and wait for its end. An error means that it did not open the link.
fn open(
    target: &Target,
    token: &str,
    catalog: &DesktopCatalog,
    started: impl Fn(u32),
) -> Result<(), String> {
    let mut child = catalog.launch(&target.app, &target.action, &target.address, token)?;
    let start = Instant::now();
    started(child.id());
    desktop_entries::move_to_own_scope(&target.app, child.id());
    // Without waiting, the ended process would stay in the process list.
    let failed = child.wait().is_ok_and(|status| !status.success());
    if failed && !target.address.is_empty() && !target.running && start.elapsed() < EARLY_END {
        let app = catalog.apps.by_id.get(&target.app);
        let name = app.map_or(target.app.as_str(), |app| app.name.as_str());
        return Err(format!("{name} ended with an error."));
    }
    Ok(())
}

/// Start the first app that works. When this returns, the app no longer depends on this process.
pub fn start_before_exit(
    targets: &[Target],
    token: &str,
    catalog: &DesktopCatalog,
) -> Result<(), String> {
    let mut problem = None;
    for target in targets {
        match catalog.launch(&target.app, &target.action, &target.address, token) {
            Ok(child) => {
                desktop_entries::move_to_own_scope(&target.app, child.id());
                return Ok(());
            }
            Err(error) => problem = problem.or(Some(error)),
        }
    }
    Err(problem.unwrap_or_default())
}

/// Open a link without the rest of the app, for example in a session without Wayland. The visible
/// desktop is unknown then, so the collection that was chosen last counts.
pub fn open_alone(address: &str, token: &str) -> Result<(), String> {
    let settings = read_json(&preferences::config_dir().join("settings.json"));
    let preferences = parse_preferences(&settings.object);
    let catalog = Arc::new(DesktopCatalog::scan());
    let workspace = Workspace::default();
    let apps = inventory(&catalog.apps, &HashMap::new(), &preferences, &workspace);
    let link = route_link(
        address,
        &preferences.active,
        &preferences,
        &workspace,
        &apps,
        &previous_apps(&preferences::state_dir()),
    );
    if !link.error.is_empty() {
        return Err(link.error);
    }
    let mut token = token.to_string();
    if link.needs_consent {
        let (answers, answer) = async_channel::bounded(1);
        dbus_service::ask_about_link(address.to_string(), answers);
        match answer.recv_blocking() {
            Ok(ServiceEvent::RouteLink { token: new, .. }) => token = new,
            _ => return Ok(()),
        }
    }

    let (reports, results) = async_channel::bounded(4);
    start(0, targets(&link, &apps), token, catalog, reports);
    smol::block_on(async {
        // Stay until an app has shown that it works.
        loop {
            let limit = async {
                smol::Timer::after(EARLY_END).await;
                None
            };
            match async { results.recv().await.ok() }.or(limit).await {
                Some(report) => report.result.map(drop)?,
                None => return Ok(()),
            }
        }
    })
}
