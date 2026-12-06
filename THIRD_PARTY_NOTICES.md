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

## Fedora GPUI frontend

The Linux frontend builds the GPUI framework and its supporting Zed workspace crates from revision `ce8287d2db6a529656c58b26161187b499652caf` under Apache 2.0. [Upstream GPUI license](https://github.com/zed-industries/zed/blob/ce8287d2db6a529656c58b26161187b499652caf/crates/gpui/LICENSE-APACHE)

Desktop Collections carries modified copies of the Apache-licensed GPUI WGPU renderer and GPUI Linux platform backend from the same revision. [Renderer changes and attribution](linux/gpui/vendor/gpui_wgpu/README.md) · [Renderer license](linux/gpui/vendor/gpui_wgpu/LICENSE-APACHE) · [Linux backend changes and attribution](linux/gpui/vendor/gpui_linux/README.md) · [Linux backend license](linux/gpui/vendor/gpui_linux/LICENSE-APACHE)

The pinned Linux dependency graph includes `option-ext` under MPL 2.0 and uses the Apache 2.0 option for `self_cell`. [option-ext source and license](https://github.com/soc/option-ext) · [self_cell source and license](https://github.com/Voultapher/self_cell)
