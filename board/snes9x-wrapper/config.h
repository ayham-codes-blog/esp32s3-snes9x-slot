// ESP32-S3-N16R8 SNES board: overlay for Retro-Go
#include <sdkconfig.h>
#ifndef CONFIG_SD_SCK_PIN
#define CONFIG_SD_SCK_PIN 13
#endif

#define RG_TARGET_NAME              "S3-SNES"

// Exit goes to the first of these that exists in the flashed partition table
#define RG_APP_LAUNCHER             "boot-menu"
#define RG_APP_LAUNCHER_FALLBACK    "launcher"

// Never write app partitions from files on the SD card
#define RG_NO_SD_FIRMWARE_UPDATE    1

// microSD (SPI3)
#define RG_STORAGE_ROOT             "/sd"
#define RG_STORAGE_SDSPI_HOST       SPI3_HOST
#define RG_STORAGE_SDSPI_SPEED      SDMMC_FREQ_DEFAULT
#define RG_GPIO_SDSPI_MISO          GPIO_NUM_9
#define RG_GPIO_SDSPI_MOSI          GPIO_NUM_11
#define RG_GPIO_SDSPI_CS            GPIO_NUM_10
#define RG_GPIO_SDSPI_CLK           CONFIG_SD_SCK_PIN

#define SNES_SCK_IS(p)  (CONFIG_SD_SCK_PIN == (p))
_Static_assert(!(SNES_SCK_IS(1) || SNES_SCK_IS(2) || SNES_SCK_IS(5) || SNES_SCK_IS(6)),
               "SD SCK must not be GPIO 1, 2, 5 or 6");
_Static_assert(!(SNES_SCK_IS(3) || (CONFIG_SD_SCK_PIN >= 7 && CONFIG_SD_SCK_PIN <= 12) || SNES_SCK_IS(4) ||
                 (CONFIG_SD_SCK_PIN >= 14 && CONFIG_SD_SCK_PIN <= 20) ||
                 (CONFIG_SD_SCK_PIN >= 22 && CONFIG_SD_SCK_PIN <= 37) ||
                 (CONFIG_SD_SCK_PIN >= 39 && CONFIG_SD_SCK_PIN <= 42) || SNES_SCK_IS(47) || SNES_SCK_IS(48)),
               "SD SCK collides with another device, flash/PSRAM, or a missing GPIO");

// Audio: MAX98357A
#define RG_AUDIO_USE_INT_DAC        0
#define RG_AUDIO_USE_EXT_DAC        1
#define RG_GPIO_SND_I2S_BCK         41
#define RG_GPIO_SND_I2S_WS          42
#define RG_GPIO_SND_I2S_DATA        40

// Video: ILI9341 320x240 SPI, CS tied to GND
#define RG_SCREEN_DRIVER            0
#define RG_SCREEN_HOST              SPI2_HOST
#define RG_SCREEN_SPEED             SPI_MASTER_FREQ_40M
#define RG_SCREEN_BACKLIGHT         1
#define RG_SCREEN_WIDTH             320
#define RG_SCREEN_HEIGHT            240
#define RG_SCREEN_ROTATE            0
#define RG_SCREEN_VISIBLE_AREA      {0, 0, 0, 0}
#define RG_SCREEN_SAFE_AREA         {0, 0, 0, 0}
#define RG_GPIO_LCD_MISO            GPIO_NUM_NC
#define RG_GPIO_LCD_MOSI            GPIO_NUM_12
#define RG_GPIO_LCD_CLK             GPIO_NUM_48
#define RG_GPIO_LCD_CS              GPIO_NUM_NC
#define RG_GPIO_LCD_DC              GPIO_NUM_47
#define RG_GPIO_LCD_RST             GPIO_NUM_3
#define RG_GPIO_LCD_BCKL            GPIO_NUM_39
// MADCTL 0x68: right way up, unmirrored (verified on the board)
#define RG_SCREEN_INIT()                                                                                         \
    ILI9341_CMD(0xCF, 0x00, 0xc3, 0x30);                                                                         \
    ILI9341_CMD(0xED, 0x64, 0x03, 0x12, 0x81);                                                                   \
    ILI9341_CMD(0xE8, 0x85, 0x00, 0x78);                                                                         \
    ILI9341_CMD(0xCB, 0x39, 0x2c, 0x00, 0x34, 0x02);                                                             \
    ILI9341_CMD(0xF7, 0x20);                                                                                     \
    ILI9341_CMD(0xEA, 0x00, 0x00);                                                                               \
    ILI9341_CMD(0xC0, 0x1B);                                                                                     \
    ILI9341_CMD(0xC1, 0x12);                                                                                     \
    ILI9341_CMD(0xC5, 0x32, 0x3C);                                                                               \
    ILI9341_CMD(0xC7, 0x91);                                                                                     \
    ILI9341_CMD(0x36, 0x68);                                                                                     \
    ILI9341_CMD(0xB1, 0x00, 0x10);                                                                               \
    ILI9341_CMD(0xB6, 0x0A, 0xA2);                                                                               \
    ILI9341_CMD(0xF6, 0x01, 0x30);                                                                               \
    ILI9341_CMD(0xF2, 0x00);                                                                                     \
    ILI9341_CMD(0x26, 0x01);                                                                                     \
    ILI9341_CMD(0xE0, 0x0F, 0x31, 0x2B, 0x0C, 0x0E, 0x08, 0x4E, 0xF1, 0x37, 0x07, 0x10, 0x03, 0x0E, 0x09, 0x00); \
    ILI9341_CMD(0xE1, 0x00, 0x0E, 0x14, 0x03, 0x11, 0x07, 0x31, 0xC1, 0x48, 0x08, 0x0F, 0x0C, 0x31, 0x36, 0x0F);

// Controller: 0 = PS1 (default; GPIO 1/2/5/6/7 untouched), 1 = Genesis
#define SNES_PAD_GENESIS            0
#define RG_GAMEPAD_BOARD_HEADER     "targets/snes9x-wrapper/pad.h"
// Select+Start = menu (PS1 L2 = menu, R2 = options)
#define RG_GAMEPAD_VIRT_MAP {{RG_KEY_MENU, .src = RG_KEY_START | RG_KEY_SELECT}}
#define RG_RECOVERY_BTN             RG_KEY_MENU

#define RG_BATTERY_DRIVER           0
