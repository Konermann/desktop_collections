# GPUI WGPU renderer

This crate is derived from official standalone crates.io release `gpui_renderer_wgpu` `0.3.0` (`zed-industries/gpui`) and is distributed under Apache-2.0. [Upstream repository](https://github.com/zed-industries/gpui) · [License](LICENSE-APACHE)

Desktop Collections shares immutable bind group layouts and pipelines for surfaces on the same GPU device (`PipelineCache`), keyed on target texture format and alpha mode (creating a fresh cache on device recovery). First-time GPU initialization probes Vulkan alone before falling back to OpenGL so Wayland clients avoid EGL/GL loader overhead when Vulkan is available, avoids redundant surface compatibility checks on subsequent surfaces, and trims initial per-surface instance buffer preallocation from 2 MiB to 256 KiB (still growing dynamically on demand).

On Wayland, a new or pooled layer-shell window defers initial swapchain configuration until its first frame (`prepare_for_reuse`), skips swapchain reconfiguration when the live configuration already matches, and retries one inline reconfigure/acquire on `Suboptimal`/`Outdated`/`Lost` instead of dropping a frame interval.

The effects of `src/scene_effects.rs` can change a copy of a picture before the renderer draws it, and move its paths. A linear gradient whose angle is 1000 or more is a round light: the rest of the angle is its radius, and the places of its two color stops are its middle.

`src/drawing.rs` fills one rectangle of a picture with a shader of the app. It has the place and the depth of that rectangle, so whatever lies above the rectangle also lies above the drawing. `check_shader` tells in a test what is wrong with such a shader.

Pictures and letters between two pixels of the window no longer show a bit of their neighbors in the texture (`tile_limits` in `src/shaders.wgsl`).

The text system remembers the shaped lines of all windows (`KnownLines` in `src/cosmic_text_system.rs`), because the switcher opens a new window each time.
