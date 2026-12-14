# Third-Party Notices

## Hammerspoon

The native Spaces API surface and portions of the private macOS Spaces integration in `HammerspoonSpaces.swift` are adapted from the Hammerspoon `hs.spaces` module.

Hammerspoon: <https://github.com/Hammerspoon/hammerspoon>

The MIT License (MIT)

Copyright (c) 2014-2025 [Various Contributors](https://github.com/Hammerspoon/hammerspoon/graphs/contributors)

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## Linux Pure-Rust GPUI Implementation

The Linux implementation builds the standalone GPUI framework (`gpui`, `gpui_platform`, `gpui_platform_linux`, `gpui_renderer_wgpu` `0.3.0`) from crates.io under Apache 2.0. [Upstream GPUI repository](https://github.com/zed-industries/gpui)

Desktop Collections carries modified copies of the Apache-licensed `gpui_renderer_wgpu` `0.3.0` and `gpui_platform_linux` `0.3.0` crates for pooled Wayland layer surfaces, keyboard-shortcut inhibition while the overlay is open, Vulkan-first adapter selection, and Wayland activation helpers. [Renderer changes and attribution](linux/vendor/gpui_renderer_wgpu/README.md) · [Renderer license](linux/vendor/gpui_renderer_wgpu/LICENSE-APACHE) · [Linux backend changes and attribution](linux/vendor/gpui_platform_linux/README.md) · [Linux backend license](linux/vendor/gpui_platform_linux/LICENSE-APACHE)

All direct Linux crate dependencies (`gpui`, `gpui_platform`, `gpui_platform_linux`, `wayland-client`, `wayland-protocols`, `wayland-protocols-plasma`, `wayland-protocols-wlr`, `wayland-scanner`, `zbus`, `freedesktop-icons`, `jiff`, `sha2`, `url`, `unicode-normalization`, `unicode-segmentation`, `serde`, `serde_json`, `smol`, `futures-lite`, `async-channel`, `uuid`, `libc`, `env_logger`) use permissive licenses (MIT, Apache-2.0, Unlicense). The pinned Linux dependency graph includes transitive `option-ext` under MPL 2.0 (via `dirs-sys` / `zed-font-kit` / `freedesktop-icons`) and uses the Apache 2.0 option for `self_cell`. [option-ext source and license](https://github.com/soc/option-ext) · [self_cell source and license](https://github.com/Voultapher/self_cell)
