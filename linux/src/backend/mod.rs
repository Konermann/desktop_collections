pub mod controller;
pub mod dbus_service;
pub mod delivery;
pub mod desktop_entries;
mod inotify;
mod journal;
pub mod kwin;
pub mod links;
pub mod model;
pub mod plasma_protocols;
pub mod preferences;
pub mod shortcuts;
mod starting_apps;
mod steps;

#[cfg(test)]
mod tests;
