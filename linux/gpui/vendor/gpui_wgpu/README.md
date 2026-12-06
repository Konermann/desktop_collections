# GPUI WGPU renderer

The renderer comes from Zed revision `ce8287d2db6a529656c58b26161187b499652caf` and is distributed under Apache 2.0. Its manifest resolves the original dependencies directly so Cargo can patch this crate inside the pinned GPUI dependency graph. The upstream renderer test and benchmark environment lives in the Zed workspace. [Upstream source](https://github.com/zed-industries/zed/tree/ce8287d2db6a529656c58b26161187b499652caf/crates/gpui_wgpu) · [License](LICENSE-APACHE)

Desktop Collections shares immutable bind group layouts and pipelines for surfaces on the same GPU device. Pipeline selection keys on target texture format and alpha mode. The atlas, swapchain, per-window buffers and Wayland surface still use the window lifetime. Device recovery creates a fresh cache. Recheck these changes against upstream when updating the GPUI pin.

On Wayland, a new window accepts initial size and scale changes before it configures its swapchain for the first frame. Adapter selection verifies a real surface configuration on the first window. Later resize events reconfigure the swapchain immediately. Device loss invokes the renderer's recovery path.
