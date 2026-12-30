# GPUI Linux platform backend

This crate is derived from official standalone crates.io release `gpui_platform_linux` `0.3.0` (`zed-industries/gpui`) and is distributed under Apache-2.0. [Upstream repository](https://github.com/zed-industries/gpui) · [License](LICENSE-APACHE)

Desktop Collections retains a single pooled Wayland layer surface (`wl_surface`, `wp_viewport`, `wp_fractional_scale_v1`, and `WgpuRenderer`) when a `LayerShell` overlay window closes. Dismissal destroys the `zwlr_layer_surface_v1` role (and any active `zwp_keyboard_shortcuts_inhibitor_v1`), attaches a null buffer, commits, and flushes immediately so KWin unmaps the overlay and releases exclusive keyboard focus without delay. Reopening a `LayerShell` window attaches a fresh `zwlr_layer_surface_v1` role to the retained surface, avoiding repeated Vulkan surface creation, swapchain allocations, and glyph/icon atlas rebuilds.

For `LayerShell` surfaces with `KeyboardInteractivity::Exclusive`, this backend also binds `zwp_keyboard_shortcuts_inhibit_manager_v1` and attaches a `zwp_keyboard_shortcuts_inhibitor_v1` while the overlay is open so KWin delivers modifier/shortcut keys (such as bare `Meta` or repeated `Meta+Tab`) directly to the overlay instead of triggering Plasma's Application Launcher, releasing inhibition automatically on dismissal.

It also exposes small Wayland helpers (`wayland_shortcuts_inhibited`, `wayland_request_activation_token`, `wayland_activate_toplevel_with_token`) so the in-process pure-Rust controller can coordinate `xdg-activation-v1` tokens and shortcut inhibition directly with GPUI's Wayland session.

`wayland_take_keyboard` asks KWin for the keyboard again, because KWin gives it to a window whenever the desktop changes, even if an exclusive layer surface is open.

Scroll events without a source, for example from a remote control, are not ignored. The original waits for the steps of a mouse wheel then, which never come.

GPUI starts one worker thread per processor core. Here there are at most four, because each of them needs memory of its own.

GPUI can only blur the background of a whole window. `wayland_set_blur_area` blurs a rounded rectangle behind the overlay and tells whether the compositor supports that.

`wayland_key_text` and `wayland_held_keys` tell what a key writes in the current layout and which keys are down, for the drawn keyboard in the settings.

`wayland_set_scene_effects` lets the app change a copy of each finished picture right before it is shown, and asks for more pictures as long as something moves, up to 120 in a second. GPUI itself would draw the views again for each of them. The crate also passes on `CosmicTextSystem`, so that a test of the app can compare remembered lines with new ones.
