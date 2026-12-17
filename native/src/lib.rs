mod about;
mod update;
pub mod active;
pub mod appbar;
pub mod audio;
pub mod bar;
// cxx-qt does not forward the Safety section of ownDib to its generated shim.
#[allow(clippy::missing_safety_doc)]
pub mod capture;
pub mod colors;
pub mod config;
pub mod controls;
pub mod desktop;
pub mod focus;
mod ipc;
pub mod komorebi;
pub mod launcher;
mod lyrics;
pub mod media;
mod mixer;
pub mod motion;
pub mod notifications;
mod pacer;
pub mod power;
pub mod profiles;
mod shortcuts;
pub mod sounds;
mod spectrum;
pub mod stats;
mod tray;
pub mod store;
pub mod wallpapers;
mod weather;
mod win;
mod wireless;
#[allow(clippy::too_many_arguments)] // placePreview uses the existing scalar QML signature.
pub mod wm;
mod worker;
