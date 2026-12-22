# caelestia4: our own native QML module (import Caelestia4.Native), separate from the vendored Caelestia plugin.
# Built and installed user-locally by tools/build-caelestia4-native.sh; nothing goes system-wide.
cmake_minimum_required(VERSION 3.19)

if(NOT DEFINED VERSION)
    set(VERSION "0.1.0")
endif()

project(caelestia4-native VERSION ${VERSION} LANGUAGES CXX)

include(GNUInstallDirs)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# Same layout as the vendored plugin: <prefix>/lib/qt6/qml/Caelestia4/Native, backing lib in .../Caelestia4/lib
set(INSTALL_QMLDIR "${CMAKE_INSTALL_LIBDIR}/qt6/qml" CACHE STRING "QML install dir")

find_package(Qt6 6.9 REQUIRED COMPONENTS Core Gui Qml Network Concurrent DBus)

set(QT_QML_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/qml")
qt_standard_project_setup(REQUIRES 6.9)

add_compile_definitions(
    QT_NO_CAST_FROM_ASCII
    QT_NO_CAST_TO_ASCII
    QT_NO_CAST_FROM_BYTEARRAY
)

add_compile_options(
    -Wall -Wextra -Wpedantic -Wshadow -Wconversion
    -Wold-style-cast -Wnull-dereference -Wdouble-promotion
    -Wformat=2 -Wfloat-equal -Woverloaded-virtual
    -Wsign-conversion -Wredundant-decls -Wswitch
    -Wunreachable-code
)

if(CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    add_compile_options(-Wunused-lambda-capture -Wno-nonportable-include-path)
endif()

include(cmake/qml-module.cmake)

add_subdirectory(src/Caelestia4/Native)
