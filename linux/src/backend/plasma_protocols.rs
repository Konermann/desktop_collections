#![allow(
    dead_code,
    non_camel_case_types,
    unused_unsafe,
    unused_variables,
    non_upper_case_globals,
    non_snake_case,
    unused_imports,
    missing_docs,
    clippy::all
)]

pub mod window_management {
    use wayland_client;
    use wayland_client::protocol::*;

    pub mod __interfaces {
        use wayland_client::protocol::__interfaces::*;
        wayland_scanner::generate_interfaces!("./protocols/plasma-window-management.xml");
    }
    use self::__interfaces::*;

    wayland_scanner::generate_client_code!("./protocols/plasma-window-management.xml");
}

pub mod virtual_desktop {
    use wayland_client;
    use wayland_client::protocol::*;

    pub mod __interfaces {
        use wayland_client::protocol::__interfaces::*;
        wayland_scanner::generate_interfaces!("./protocols/plasma-virtual-desktop.xml");
    }
    use self::__interfaces::*;

    wayland_scanner::generate_client_code!("./protocols/plasma-virtual-desktop.xml");
}

pub mod output_device_v2 {
    use wayland_client;
    use wayland_client::protocol::*;

    pub mod __interfaces {
        use wayland_client::protocol::__interfaces::*;
        wayland_scanner::generate_interfaces!("./protocols/kde-output-device-v2.xml");
    }
    use self::__interfaces::*;

    wayland_scanner::generate_client_code!("./protocols/kde-output-device-v2.xml");
}

pub const STATE_ACTIVE: u32 = 0x1;
pub const STATE_MINIMIZED: u32 = 0x2;
pub const STATE_ON_ALL_DESKTOPS: u32 = 0x40;
pub const STATE_SKIPTASKBAR: u32 = 0x1000;
pub const STATE_VIRTUAL_DESKTOP_CHANGEABLE: u32 = 0x20000;
pub const STATE_SKIPSWITCHER: u32 = 0x40000;
