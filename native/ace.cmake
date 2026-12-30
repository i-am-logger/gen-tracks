FetchContent_Declare(ace
  URL https://codeload.github.com/ServeurpersoCom/acestep.cpp/tar.gz/dea01b490beb0a58dfd6d4b8d37bfb8392236176
  URL_HASH SHA256=d6e11c8e698cca5015d125771267ee63477e25d1bd13121c070df064473e8093
  SOURCE_SUBDIR src)
FetchContent_MakeAvailable(ace)
set(ace_dir "${CMAKE_CURRENT_BINARY_DIR}/ace")
file(MAKE_DIRECTORY "${ace_dir}")
file(CONFIGURE OUTPUT "${ace_dir}/version.h" CONTENT "#define ACE_VERSION \"dea01b49 (Gen Tracks)\"\n")
# The synth uses the number of 5 Hz codes as its duration, even if the
# request gives a longer duration. Plan the requested number of codes.
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ace-length.patch)
file(SHA256 "${CMAKE_CURRENT_SOURCE_DIR}/ace-length.patch" ace_patch)
set(ace_lm "${ace_dir}/pipeline-lm-dea01b49-${ace_patch}.inc")
if(NOT EXISTS "${ace_lm}")
  execute_process(COMMAND "${PATCH_EXECUTABLE}" --silent -o "${ace_lm}.tmp"
    "${ace_SOURCE_DIR}/src/pipeline-lm.cpp" -i "${CMAKE_CURRENT_SOURCE_DIR}/ace-length.patch"
    COMMAND_ERROR_IS_FATAL ANY)
  file(RENAME "${ace_lm}.tmp" "${ace_lm}")
endif()
foreach(unit src/request src/model-store src/pipeline-lm src/pipeline-synth
             src/pipeline-synth-ops src/pipeline-understand tools/ace-lm tools/ace-synth tools/ace-understand)
  set(ace_unit "${ace_SOURCE_DIR}/${unit}.cpp")
  if(unit STREQUAL "src/pipeline-lm")
    set(ace_unit "${ace_lm}")
  endif()
  configure_file(ace.cpp.in "${ace_dir}/${unit}.cpp" @ONLY)
  target_sources(gt_gguf PRIVATE "${ace_dir}/${unit}.cpp")
  set_source_files_properties("${ace_dir}/${unit}.cpp" PROPERTIES
    INCLUDE_DIRECTORIES "${ace_dir};${ace_SOURCE_DIR}/src;${ace_SOURCE_DIR}")
endforeach()
set_source_files_properties("${ace_dir}/tools/ace-lm.cpp" PROPERTIES COMPILE_DEFINITIONS main=lm_main)
set_source_files_properties("${ace_dir}/tools/ace-synth.cpp" PROPERTIES COMPILE_DEFINITIONS main=synth_main)
set_source_files_properties("${ace_dir}/tools/ace-understand.cpp" PROPERTIES COMPILE_DEFINITIONS main=understand_main)
