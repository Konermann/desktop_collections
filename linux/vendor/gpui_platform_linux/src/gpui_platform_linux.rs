// Desktop Collections modification under Apache-2.0.
// Export the Wayland helpers for activation, shortcut inhibition and blur.

#![cfg(any(target_os = "linux", target_os = "freebsd"))]
mod linux;

pub use linux::{current_platform, linux_platform};
#[cfg(feature = "wayland")]
pub use gpui_renderer_wgpu::{
    Changes, CosmicTextSystem, Drawing, SceneEffects, Shift, check_shader,
};
#[cfg(feature = "wayland")]
pub use linux::{
    wayland_activate_toplevel_with_token, wayland_held_keys, wayland_key_text,
    wayland_request_activation_token, wayland_set_blur_area, wayland_set_scene_effects,
    wayland_shortcuts_inhibited, wayland_take_keyboard,
};
