cmake_minimum_required(VERSION 3.16)

# Sources come from a patched COPY of upstream/retro-go (see scripts/prepare.sh).
set(RG_DIR "${CMAKE_CURRENT_LIST_DIR}/.work/retro-go")
if(NOT EXISTS "${RG_DIR}/base.cmake")
    message(FATAL_ERROR "Run scripts/prepare.sh first")
endif()

set(COMPONENTS main retro-go snes9x)
set(RG_BUILD_TARGET "RG_TARGET_SNES9X_WRAPPER")
set(RG_BUILD_RELEASE 1)
set(RG_PROJECT_APP "snes")
set(RG_ENABLE_NETWORKING 0)

include("${RG_DIR}/base.cmake")
list(APPEND EXTRA_COMPONENT_DIRS "${RG_DIR}/retro-core/components/snes9x")
project(snes9x_app)
