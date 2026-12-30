/* Standalone entry: replaces retro-core's multi-emulator app_main(). */
#include "freertos/FreeRTOS.h"
#include "freertos/portmacro.h"
#include "shared.h"
#include <stdlib.h>
#include <driver/gpio.h>
#include <esp_attr.h>
#include <esp_cpu.h>
#include <esp_rom_sys.h>
#include <soc/gpio_reg.h>
#include <soc/soc.h>

/* One all-zero WS2812 frame on GPIO38 (GPIO48 is the LCD clock: never touched) */
static void IRAM_ATTR rgb_led_off(void)
{
    static portMUX_TYPE lock = portMUX_INITIALIZER_UNLOCKED;
    const uint32_t mask = 1u << (38 - 32);
    gpio_reset_pin(GPIO_NUM_38);
    gpio_set_level(GPIO_NUM_38, 0);
    gpio_set_direction(GPIO_NUM_38, GPIO_MODE_OUTPUT);
    esp_rom_delay_us(300);
    const uint32_t mhz = esp_rom_get_cpu_ticks_per_us();
    const uint32_t high = mhz * 3 / 10, period = mhz * 5 / 4;
    portENTER_CRITICAL(&lock);
    for (int i = 0; i < 24; i++) {
        uint32_t start = esp_cpu_get_cycle_count();
        REG_WRITE(GPIO_OUT1_W1TS_REG, mask);
        while (esp_cpu_get_cycle_count() - start < high) {}
        REG_WRITE(GPIO_OUT1_W1TC_REG, mask);
        while (esp_cpu_get_cycle_count() - start < period) {}
    }
    portEXIT_CRITICAL(&lock);
    esp_rom_delay_us(300);
}

void snes_settings_load(void);
void snes_options_handler(rg_gui_option_t *dest);

static bool is_snes_rom(const char *path)
{
    return rg_extension_match(path, "sfc smc fig swc zip");
}

/* Cross in the ROM browser: settings home */
static void home_menu(void)
{
    const rg_gui_option_t items[] = {
        {1, "Options",          NULL, RG_DIALOG_FLAG_NORMAL, NULL},
        {2, "Emulator options", NULL, RG_DIALOG_FLAG_NORMAL, NULL},
        {3, "System monitor",   NULL, RG_DIALOG_FLAG_NORMAL, NULL},
        {4, "About",            NULL, RG_DIALOG_FLAG_NORMAL, NULL},
        {5, "Back to games",    NULL, RG_DIALOG_FLAG_NORMAL, NULL},
        RG_DIALOG_END,
    };
    int sel = 0;
    for (;;)
    {
        rg_display_clear(C_BLACK);
        int r = rg_gui_dialog("Snes9x", items, sel);
        if (r == 1)
            rg_gui_options_menu();
        else if (r == 2)
        {
            rg_gui_option_t opts[16] = {RG_DIALOG_END};
            snes_options_handler(opts);
            rg_display_clear(C_BLACK);
            rg_gui_dialog("Emulator options", opts, 0);
            rg_settings_commit();
        }
        else if (r == 3)
            rg_gui_sysmon_menu();
        else if (r == 4)
            rg_gui_about_menu();
        else
            break;
        sel = r - 1;
    }
    rg_display_clear(C_BLACK);
}

void app_main(void)
{
    rgb_led_off();
    const rg_handlers_t handlers = {.options = &snes_options_handler};
    rg_app_t *app = rg_system_init(AUDIO_SAMPLE_RATE, &handlers, NULL);
    app->configNs = "snes";
    snes_settings_load();

    /* A boot menu (or a previous run) may already have chosen a ROM. */
    if (!app->romPath || !app->romPath[0] || !is_snes_rom(app->romPath) ||
        !rg_storage_stat(app->romPath).is_file)
    {
        rg_gui_picker_home = &home_menu;
        rg_display_clear(C_BLACK);
        char *path = NULL;
        while (!path || !path[0])
            path = rg_gui_file_picker("SNES games", RG_BASE_PATH_ROMS "/snes", is_snes_rom, true, false);
        rg_gui_picker_home = NULL;
        app->bootArgs = path;
        app->romPath = path;
        app->bootFlags = 0;
        app->saveSlot = 0;
        rg_display_clear(C_BLACK);
    }

    snes_main();
    RG_PANIC("Never reached");
}
