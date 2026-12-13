cmake_minimum_required(VERSION 3.25)
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/VERSION" DC_VERSION_RAW)
string(STRIP "${DC_VERSION_RAW}" DC_VERSION_FULL)
string(REGEX MATCH "^[0-9]+\\.[0-9]+\\.[0-9]+" DC_CMAKE_VERSION "${DC_VERSION_FULL}")
if(NOT DC_CMAKE_VERSION)
    message(FATAL_ERROR "Invalid semantic version in linux/VERSION: '${DC_VERSION_FULL}'")
endif()
project(DesktopCollections VERSION ${DC_CMAKE_VERSION} LANGUAGES C CXX)
add_compile_definitions(DESKTOP_COLLECTIONS_VERSION="${DC_VERSION_FULL}")

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
include(CTest)

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Widgets Quick QuickControls2 DBus Concurrent WaylandClient)
find_package(LayerShellQt 6.6 REQUIRED)
find_package(KF6GlobalAccel REQUIRED)
find_package(KF6KIO REQUIRED)
find_package(KF6Service REQUIRED)
find_package(KF6WindowSystem 6.19 REQUIRED)
find_package(KF6Config REQUIRED)
find_package(PlasmaWaylandProtocols 1.23 REQUIRED)
find_package(PkgConfig REQUIRED)
pkg_check_modules(Wayland REQUIRED IMPORTED_TARGET wayland-client)
qt_standard_project_setup(REQUIRES 6.8)

add_library(collections-model STATIC src/model.cpp src/preferences.cpp src/links.cpp)
target_link_libraries(collections-model PUBLIC Qt6::Core)
target_include_directories(collections-model PUBLIC src)

add_library(collections-kwin STATIC src/kwin.cpp)
qt6_generate_wayland_protocol_client_sources(collections-kwin FILES
    "${PLASMA_WAYLAND_PROTOCOLS_DIR}/kde-output-device-v2.xml"
    "${PLASMA_WAYLAND_PROTOCOLS_DIR}/plasma-window-management.xml"
    "${PLASMA_WAYLAND_PROTOCOLS_DIR}/org-kde-plasma-virtual-desktop.xml"
)
target_link_libraries(collections-kwin PUBLIC collections-model Qt6::Gui Qt6::DBus KF6::ConfigCore
    PRIVATE Qt6::WaylandClient PkgConfig::Wayland)

qt_add_executable(desktop-collections
    src/main.cpp src/controller.cpp src/controller_activation.cpp src/controller_presentation.cpp src/controller_settings.cpp
    src/presentation_pipe.cpp
    src/applications.cpp src/shortcuts.cpp
)
target_link_libraries(desktop-collections PRIVATE
    collections-kwin Qt6::Widgets Qt6::Quick Qt6::QuickControls2 Qt6::Concurrent
    LayerShellQt::Interface KF6::GlobalAccel KF6::KIOGui KF6::Service KF6::WindowSystem)
set_source_files_properties(qml/Switcher.qml PROPERTIES QT_RESOURCE_ALIAS Switcher.qml)
set_source_files_properties(qml/Settings.qml PROPERTIES QT_RESOURCE_ALIAS Settings.qml)
qt_add_qml_module(desktop-collections
    URI DesktopCollections
    QML_FILES qml/Switcher.qml qml/Settings.qml
)

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    add_executable(collections-tests tests/model_test.cpp)
    target_link_libraries(collections-tests PRIVATE collections-model Qt6::Test)
    target_compile_definitions(collections-tests PRIVATE
        DC_SHARED_FIXTURES_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../shared/fixtures"
    )
    add_test(NAME collections-model COMMAND collections-tests)
endif()
