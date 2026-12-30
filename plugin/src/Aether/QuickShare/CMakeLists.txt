set(PROTO_SRCS)
set(PROTO_HDRS)
protobuf_generate_cpp(PROTO_SRCS PROTO_HDRS
    proto/device_to_device_messages.proto
    proto/offline_wire_formats.proto
    proto/securegcm.proto
    proto/securemessage.proto
    proto/ukey.proto
    proto/wire_format.proto
)

# protoc's output is not ours to lint. CI builds with -Werror, and generated code trips
# warnings that vary with the protoc and compiler version -- clang's -Wnullability-extension
# broke the clazy leg on code no one here wrote. Silencing warnings for exactly these files
# keeps -Werror meaningful for every file that is ours.
set_source_files_properties(${PROTO_SRCS} PROPERTIES COMPILE_OPTIONS "-w")

qml_module(aether-quickshare
    URI Aether.QuickShare
    SOURCES
        filepaths.cpp
        QuickShareDiscovery.cpp
        QuickShareCrypto.cpp
        QuickShareConnection.cpp
        quickshare_service.cpp
        QuickShareBle.cpp
        QuickShareBle.hpp
        ${PROTO_SRCS}
    LIBRARIES
        Qt::DBus
        Qt::Network
        protobuf::libprotobuf
        OpenSSL::Crypto
        OpenSSL::SSL
        aether-util
        aether-config
)

target_include_directories(aether-quickshare PRIVATE ${CMAKE_CURRENT_SOURCE_DIR} ${CMAKE_CURRENT_BINARY_DIR})
