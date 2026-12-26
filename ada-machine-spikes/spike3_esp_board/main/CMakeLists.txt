# The Ada application, built by Alire (alr build) as a relocatable object and
# linked into the IDF image. Test mode (ADA_MACHINE_TEST_MODE=on, see
# ../../test_support/test_mode.gpr) is selected with
#   idf.py -B build/test -DADA_MACHINE_TEST_MODE=on build
# and uses the separate object dir .objs/test, so both builds can coexist.
# ALR may be overridden (`ALR="alr -n"` in the environment) for CI.
# DMA scratch area of esp32c3_hal's ESP32C3.SPI2: this address is reserved in
# dma_scratch.c and must equal esp32c3_hal.DMA_Scratch_Base in ../alire.toml
# (checked below). 1070268416 = 0x3FCB0000.
set(ADA_DMA_SCRATCH_BASE 1070268416)
file(STRINGS ${COMPONENT_DIR}/../alire.toml ADA_SCRATCH_LINE
     REGEX "^esp32c3_hal\\.DMA_Scratch_Base[ ]*=")
string(REGEX REPLACE ".*=[ ]*([0-9]+).*" "\\1" ADA_SCRATCH_ALIRE
       "${ADA_SCRATCH_LINE}")
if(NOT "${ADA_SCRATCH_ALIRE}" STREQUAL "${ADA_DMA_SCRATCH_BASE}")
    message(FATAL_ERROR "esp32c3_hal.DMA_Scratch_Base in alire.toml "
            "(${ADA_SCRATCH_ALIRE}) differs from ADA_DMA_SCRATCH_BASE "
            "(${ADA_DMA_SCRATCH_BASE}) in main/CMakeLists.txt")
endif()

# WHOLE_ARCHIVE: nothing references dma_scratch.c's object, whose only content
# is the reservation record in a section the linker script keeps.
idf_component_register(SRCS "dma_scratch.c" PRIV_REQUIRES heap WHOLE_ARCHIVE)
target_compile_definitions(${COMPONENT_LIB} PRIVATE
    ADA_DMA_SCRATCH_BASE=${ADA_DMA_SCRATCH_BASE})

if("$ENV{ALR}" STREQUAL "")
    set(ALR_CMD alr)
else()
    separate_arguments(ALR_CMD NATIVE_COMMAND "$ENV{ALR}")
endif()

if("${ADA_MACHINE_TEST_MODE}" STREQUAL "on")
    set(ADA_OBJECT "${COMPONENT_DIR}/../.objs/test/app_main.o")
    set(ADA_GPR_SWITCHES -XADA_MACHINE_TEST_MODE=on)
else()
    set(ADA_OBJECT "${COMPONENT_DIR}/../.objs/app_main.o")
    set(ADA_GPR_SWITCHES)
endif()

ExternalProject_Add(app_main_build
    PREFIX ${COMPONENT_DIR}
    SOURCE_DIR ${COMPONENT_DIR}
    BUILD_IN_SOURCE 1
    BUILD_ALWAYS 1
    CONFIGURE_COMMAND ""
    BUILD_COMMAND ${ALR_CMD} build -- ${ADA_GPR_SWITCHES} -cargs:c
        "-D$<JOIN:$<TARGET_PROPERTY:app_main,INTERFACE_COMPILE_DEFINITIONS>,$<SEMICOLON>-D>"
        "-I$<JOIN:$<TARGET_PROPERTY:app_main,INTERFACE_INCLUDE_DIRECTORIES>,$<SEMICOLON>-I>"
    COMMAND_EXPAND_LISTS
    INSTALL_COMMAND ""
    BUILD_BYPRODUCTS ${ADA_OBJECT}
)

add_prebuilt_library(app_main "${COMPONENT_LIB}" REQUIRES freertos)

target_link_libraries(
    ${COMPONENT_LIB} INTERFACE ${ADA_OBJECT})
