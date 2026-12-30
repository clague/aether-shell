qml_module(aether-video
    URI Aether.Video
    SOURCES
        livevideoplayer.cpp
        livevideoplayer.hpp
    QML_FILES
        LiveVideo.qml
    LIBRARIES
        Qt::Quick
        Qt::Multimedia
)
