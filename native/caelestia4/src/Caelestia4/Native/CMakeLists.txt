# import Caelestia4.Native
# Add new types by appending their .hpp/.cpp to SOURCES (and any Qt module they need to LIBRARIES).
qml_module(caelestia4-native
    URI Caelestia4.Native
    SOURCES
        nativeinfo.hpp
        nativeinfo.cpp
        bluetoothagent.hpp
        bluetoothagent.cpp
        bluetoothsender.hpp
        bluetoothsender.cpp
        bluetoothsenddevices.hpp
        bluetoothsenddevices.cpp
        bluetoothreceiver.hpp
        bluetoothreceiver.cpp
        hypripc.hpp
        hypripc.cpp
        coloursampler.hpp
        coloursampler.cpp
        settingsguard.hpp
        settingsguard.cpp
        fontfallback.hpp
        fontfallback.cpp
    LIBRARIES
        Qt::Network
        Qt::DBus
        Qt::Gui
        Qt::Concurrent
)

target_compile_definitions(caelestia4-native PRIVATE CAELESTIA4_NATIVE_VERSION="${PROJECT_VERSION}")
