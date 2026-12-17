cmake_minimum_required(VERSION 3.16.5)
project(lindo_ech_napi)

set(CMAKE_CXX_STANDARD 17)

add_library(lindo_ech SHARED IMPORTED)
set_target_properties(lindo_ech PROPERTIES
    IMPORTED_LOCATION "${CMAKE_CURRENT_SOURCE_DIR}/../../../libs/${OHOS_ARCH}/liblindo_ech.so"
    IMPORTED_SONAME "liblindo_ech.so"
)

add_library(lindo_ech_napi SHARED
    lindo_ech_napi.cpp
)

target_include_directories(lindo_ech_napi PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../crates/lindo-core/include"
)

target_link_libraries(lindo_ech_napi PUBLIC
    libace_napi.z.so
    lindo_ech
)
