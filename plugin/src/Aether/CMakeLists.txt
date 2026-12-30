qml_module(aether-core
    URI Aether
    INCLUDE_PREFIX core
    SOURCES
        cutils.cpp
        layerexclusion.cpp
        requests.cpp
        shmclock.cpp
        shmwallpaper.cpp
        toaster.cpp
        circularbuffer.cpp
        waylandlayershell.cpp
    LIBRARIES
        Qt::Gui
        Qt::Quick
        Qt::Concurrent
        PkgConfig::WaylandClient
)
target_link_libraries(aether-core PUBLIC aether-util)

# Bake the shell version in so CUtils can expose it without spawning a process. This is the
# display string from the top-level CMakeLists (a tag, or r<short sha> for untagged builds).
target_compile_definitions(aether-core PRIVATE AETHER_VERSION="${AETHER_DISPLAY_VERSION}")

# Node macros expand to Q_OBJECT, automoc can't see it otherwise
list(APPEND CMAKE_AUTOMOC_MACRO_NAMES
    SETTINGS_NODE SETTINGS_NODE_NO_CTOR SETTINGS_LIST_TYPE SETTINGS_SINGLETON_DECL
    CONFIG_NODE CONFIG_NODE_NO_CTOR CONFIG_LIST_TYPE
    STATE_NODE_NO_CTOR
)

add_subdirectory(Settings)
add_subdirectory(Components)
add_subdirectory(Config)
add_subdirectory(State)
add_subdirectory(Models)
add_subdirectory(Services)
add_subdirectory(AudioAnalysis)
add_subdirectory(Calc)
add_subdirectory(QuickShare)
add_subdirectory(Blobs)
add_subdirectory(Images)
add_subdirectory(I18n)
add_subdirectory(Editor)
add_subdirectory(Multimedia)
add_subdirectory(Video)
add_subdirectory(Shaders)
add_subdirectory(Plugins)
add_subdirectory(QtTheme)
