set(RG_CORE "${CMAKE_CURRENT_LIST_DIR}/../.work/retro-go/retro-core/main")

idf_component_register(
    SRCS "app_main.c" "${RG_CORE}/main_snes.c"
    INCLUDE_DIRS "${RG_CORE}"
    REQUIRES retro-go snes9x
)
rg_setup_compile_options(-O2 -Wno-error=format)
