qml_module(aether-audioanalysis
    URI Aether.AudioAnalysis
    SOURCES
        beattracker.cpp
        audiocollector.cpp
        audioprovider.cpp
        cavaprovider.cpp
    LIBRARIES
        PkgConfig::Pipewire
        PkgConfig::Aubio
        PkgConfig::Cava
        aether-services
        aether-util
        aether-config
    DEPENDENCIES
        Aether.Services
)
