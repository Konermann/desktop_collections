# KDE Plasma 6.3 of Debian 13 without a screen. linux/scripts/test_on_debian.sh uses it.
FROM docker.io/library/debian:13-slim

RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        breeze \
        breeze-icon-theme \
        dbus \
        dbus-user-session \
        desktop-file-utils \
        fontconfig \
        fonts-noto-core \
        gir1.2-glib-2.0 \
        kde-cli-tools \
        kglobalacceld \
        kwin-wayland \
        libkscreen-bin \
        libxkbcommon-x11-0 \
        mesa-vulkan-drivers \
        plasma-integration \
        python3 \
        python3-gi \
        qt6-wayland \
        shared-mime-info \
        systemd \
        xdg-utils \
        xwayland \
    && rm -rf /var/lib/apt/lists/*

# KDE finds no applications without a menu, which only the full desktop brings along. KWin starts
# without the right to raise priorities, which a container does not have.
RUN mkdir -p /etc/xdg/menus \
    && printf '%s' '<Menu><Name>Applications</Name><DefaultAppDirs/><Include><All/></Include></Menu>' \
        > /etc/xdg/menus/applications.menu \
    && setcap -r "$(command -v kwin_wayland)" \
    && rm -rf /usr/share/dbus-1/services/* \
    && useradd --create-home --home-dir /srv/demo demo \
    && install -d -m 0700 -o demo -g demo /run/user/1000 /tmp/demo \
    && install -d -m 1777 /tmp/.X11-unix

USER demo
WORKDIR /srv/demo
# The same variables as in linux/scripts/virtual_desktop.py.
ENV HOME=/srv/demo \
    USER=demo \
    PATH=/srv/demo/.local/bin:/usr/bin \
    LANG=C.UTF-8 \
    XDG_RUNTIME_DIR=/run/user/1000 \
    XDG_CURRENT_DESKTOP=KDE \
    XDG_SESSION_TYPE=wayland \
    KDE_FULL_SESSION=true \
    KDE_SESSION_VERSION=6 \
    KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 \
    KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1
