qml_module(aether-multimedia
    URI Aether.Multimedia
    SOURCES
        visualsource.cpp
        imagecache.cpp
        imagecacheworker.cpp
        ktxencoder.cpp
    QML_FILES
        Visual.qml
    LIBRARIES
        Qt::Quick
        Qt::Concurrent
        Qt::Sql
        rgbcx
)
target_link_libraries(aether-multimedia PUBLIC aether-util)
