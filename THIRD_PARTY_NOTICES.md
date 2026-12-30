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

## Linux app

Every Linux release contains the full license texts mentioned here in its folder `licenses`.

### Rust crates

The app is built from the crates listed in `linux/Cargo.lock`. `linux/scripts/check_licenses.py` accepts only permissive licenses and collects their texts for each release in `licenses/rust-crates.txt`. There is one exception: `option-ext` is used unchanged under the Mozilla Public License 2.0. [Source code and license](https://github.com/soc/option-ext)

If a crate offers several licenses, the permissive one applies, for example the Apache License 2.0 for [`self_cell`](https://github.com/Voultapher/self_cell).

### GPUI

[GPUI](https://github.com/zed-industries/gpui) 0.3.0 draws the interface. It is licensed under the Apache License 2.0. This repository contains changed copies of two of its crates:

| Crate | Changes | License |
| --- | --- | --- |
| `gpui_platform_linux` | [README](linux/vendor/gpui_platform_linux/README.md) | [LICENSE-APACHE](linux/vendor/gpui_platform_linux/LICENSE-APACHE) |
| `gpui_renderer_wgpu` | [README](linux/vendor/gpui_renderer_wgpu/README.md) | [LICENSE-APACHE](linux/vendor/gpui_renderer_wgpu/LICENSE-APACHE) |

### Inter

The interface uses the font [Inter](https://github.com/rsms/inter), Copyright (c) 2016 The Inter Project Authors, under the [SIL Open Font License 1.1](linux/assets/fonts/OFL-1.1.txt). The files in `linux/assets/fonts/` contain only the characters that the app needs.

### KDE protocol descriptions

The XML files in `linux/protocols/` describe the messages that KWin and other programs exchange. They contain names, numbers and data types, but no program code. They come from [plasma-wayland-protocols](https://invent.kde.org/libraries/plasma-wayland-protocols) and are shortened, as noted in each file.

| File | Copyright | License |
| --- | --- | --- |
| `plasma-window-management.xml` | 2013-2014 Pier Luigi Fiorini | [LGPL 2.1 or later](linux/protocols/LGPL-2.1-or-later.txt) |
| `plasma-virtual-desktop.xml` | 2018 Marco Martin | [LGPL 2.1 or later](linux/protocols/LGPL-2.1-or-later.txt) |
| `kde-output-device-v2.xml` | 2008-2011 Kristian Høgsberg, 2010-2011 Intel Corporation, 2012-2013 Collabora, Ltd., 2015 Sebastian Kügler, 2021 Méven Car | [MIT-CMU](linux/protocols/MIT-CMU.txt) |
