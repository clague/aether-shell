qml_module(aether-calc
    URI Aether.Calc
    SOURCES
        qalculator.cpp
    LIBRARIES
        Qt::Concurrent
        PkgConfig::Qalculate
        aether-util
)
