# Build the inference code with the app. Model setup never needs a toolchain.
include(FetchContent)
if(POLICY CMP0135)
  cmake_policy(SET CMP0135 NEW)
endif()
set(CMAKE_AUTOMOC OFF)
set(BUILD_SHARED_LIBS OFF)
set(GGML_NATIVE OFF CACHE BOOL "Optimize ggml for this build machine")
option(GT_PORTABLE_CPU "Build the inference kernels for baseline x86-64" OFF)
if(GT_PORTABLE_CPU)
  foreach(feature NATIVE SSE42 AVX AVX2 BMI2 FMA F16C)
    set(GGML_${feature} OFF)
  endforeach()
endif()
set(GGML_VULKAN ON CACHE BOOL "Enable Vulkan alongside CPU inference")
set(GGML_OPENMP OFF CACHE BOOL "Use ggml's built-in thread pool")
set(GGML_CCACHE OFF)
add_compile_definitions(GGML_MAX_NAME=160)
FetchContent_Declare(ggml
  URL https://codeload.github.com/ggml-org/ggml/tar.gz/9b044a1dabb929ba14444fab3fdff5ddebe067ee
  URL_HASH SHA256=e3f86f7a395835691648aa660bf9c3cb4b79f14d4a9cb978c3911d521be5fb60)
FetchContent_Declare(minimax
  URL https://codeload.github.com/ServeurpersoCom/minimaxmusic.cpp/tar.gz/9054773550ab25dd37fd80c1016b195abe966546
  URL_HASH SHA256=a73779b48cd8e59d68364ce496f926aaf50a76ecd3131678e3eadf9d6cefa2b7
  SOURCE_SUBDIR src) # Skip upstream's server, web UI, converters and tests.
FetchContent_MakeAvailable(ggml minimax)
# Export the actual x86 requirements to the Rust worker's preflight. ggml
# enables these by default even with GGML_NATIVE off.
set(cpu_features "")
if(CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|amd64|AMD64)$")
  foreach(feature SSE42 AVX AVX2 BMI2 FMA F16C)
    if(GGML_${feature})
      string(APPEND cpu_features "${feature}\n")
    endif()
  endforeach()
endif()
file(GENERATE OUTPUT "${CMAKE_BINARY_DIR}/gguf-cpu.txt" CONTENT "${cpu_features}")

# Patch a private copy so repeated configuration and read-only sources work.
set(mm "${CMAKE_CURRENT_BINARY_DIR}/mm")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS minimax.patch)
find_program(PATCH_EXECUTABLE patch REQUIRED)
file(SHA256 "${CMAKE_CURRENT_SOURCE_DIR}/minimax.patch" patch_id)
file(SHA256 "${CMAKE_CURRENT_SOURCE_DIR}/CMakeLists.txt" build_id)
set(stamp "${mm}/${build_id}-${patch_id}")
if(NOT EXISTS "${stamp}")
  file(REMOVE_RECURSE "${mm}")
  file(COPY "${minimax_SOURCE_DIR}/src" "${minimax_SOURCE_DIR}/tools/mm-synth.cpp" DESTINATION "${mm}")
  execute_process(COMMAND "${PATCH_EXECUTABLE}" -p1 -i "${CMAKE_CURRENT_SOURCE_DIR}/minimax.patch"
    WORKING_DIRECTORY "${mm}" COMMAND_ERROR_IS_FATAL ANY)
  file(WRITE "${mm}/version.h" "#define MM3_VERSION \"90547735 (Gen Tracks)\"\n")
  file(TOUCH "${stamp}")
endif()
add_library(gt_gguf STATIC runner.cpp artwork.cpp "${mm}/mm-synth.cpp"
  "${mm}/src/pipeline.cpp" "${mm}/src/model-store.cpp" "${mm}/src/request.cpp"
  "${minimax_SOURCE_DIR}/vendor/yyjson/yyjson.c")
set_source_files_properties("${mm}/mm-synth.cpp" PROPERTIES COMPILE_DEFINITIONS main=mm_synth_main)
target_include_directories(gt_gguf PRIVATE "${mm}/src" "${mm}" "${minimax_SOURCE_DIR}"
  "${minimax_SOURCE_DIR}/vendor/yyjson")
target_link_libraries(gt_gguf PRIVATE ggml)
include(ace.cmake)

# Embed the Stable Audio inference pipeline on the same static ggml backends.
# The upstream CLI, browser, training tools and ggml fork are not built.
FetchContent_Declare(sa3
  URL https://codeload.github.com/betweentwomidnights/sa3.cpp/tar.gz/f47c62c4720c8916ddd34be03b17453c40fc0147
  URL_HASH SHA256=ae605f52c49c1f63ed606f98193f581b3bf7efbcf4b9769b7d162cf444e6c914
  SOURCE_SUBDIR src)
FetchContent_MakeAvailable(sa3)
target_sources(gt_gguf PRIVATE stable-audio.cpp)
set_source_files_properties(stable-audio.cpp PROPERTIES INCLUDE_DIRECTORIES "${sa3_SOURCE_DIR}/src")

# Use the same static backends for image generation and device selection.
# Build the library only, without the sd-cli downloader, server or video I/O.
set(SD_USE_SYSTEM_GGML ON)
set(SD_USE_UPSTREAM_GGML ON)
set(SD_BUILD_EXAMPLES OFF)
set(SD_WEBP OFF)
set(SD_WEBM OFF)
FetchContent_Declare(sd
  URL https://codeload.github.com/leejet/stable-diffusion.cpp/tar.gz/96eeca11791fd14f30ef355706e9f9221aa99b4d
  URL_HASH SHA256=af8a5b7d93f2cca2d8331d84111cb152be66925a1140c3a1f096e7e44f303979)
FetchContent_MakeAvailable(sd)
set_source_files_properties("${sd_SOURCE_DIR}/src/tokenizers/vocab/vocab.cpp"
  TARGET_DIRECTORY stable-diffusion PROPERTIES HEADER_FILE_ONLY ON)
target_sources(stable-diffusion PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/artwork-vocab.cpp")
target_compile_options(stable-diffusion PRIVATE -Os -ffunction-sections -fdata-sections)
target_link_libraries(gt_gguf PRIVATE stable-diffusion)

# Cargo owns the final link, so pass it the actual archive paths.
set(archives "$<TARGET_FILE:gt_gguf>\n$<TARGET_FILE:stable-diffusion>\n$<TARGET_FILE:ggml>\n$<TARGET_FILE:ggml-cpu>\n")
if(GGML_VULKAN)
  string(APPEND archives "$<TARGET_FILE:ggml-vulkan>\n")
endif()
string(APPEND archives "$<TARGET_FILE:ggml-base>\n")
file(GENERATE OUTPUT "${CMAKE_BINARY_DIR}/gguf-libs.txt" CONTENT "${archives}")
