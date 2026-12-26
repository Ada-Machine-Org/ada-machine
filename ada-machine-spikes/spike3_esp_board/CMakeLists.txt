# ESP-IDF project of spike 3 (ESP32-C3). The Ada part is the Alire crate in
# this directory, built from main/CMakeLists.txt and linked in as
# .objs/app_main.o; modelled on godunko/esp32c3_template.
cmake_minimum_required(VERSION 3.16)

include($ENV{IDF_PATH}/tools/cmake/project.cmake)
# "Trim" the build: only the components main depends on.
idf_build_set_property(MINIMAL_BUILD ON)
project(spike3_esp)

set_property(TARGET "${PROJECT_NAME}.elf" APPEND PROPERTY
    ADDITIONAL_CLEAN_FILES "${CMAKE_CURRENT_SOURCE_DIR}/.objs")
