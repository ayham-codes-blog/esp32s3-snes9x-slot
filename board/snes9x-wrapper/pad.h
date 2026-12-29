/* PS1 pad, bit-banged. DI = data FROM pad, DO = command TO pad. */
#pragma once
#include <driver/gpio.h>
#include <rom/ets_sys.h>
#include <esp_ota_ops.h>
#include <esp_partition.h>
#include <esp_system.h>
#include <esp_timer.h>
#define PAD_BOOT GPIO_NUM_0
#define PAD_DI  GPIO_NUM_15
#define PAD_DO  GPIO_NUM_16
#define PAD_CS  GPIO_NUM_17
#define PAD_CLK GPIO_NUM_18
#define BOARD_PAD_KEYS (RG_KEY_UP|RG_KEY_DOWN|RG_KEY_LEFT|RG_KEY_RIGHT|RG_KEY_A|RG_KEY_B|RG_KEY_X|RG_KEY_Y| \
                        RG_KEY_L|RG_KEY_R|RG_KEY_START|RG_KEY_SELECT|RG_KEY_MENU|RG_KEY_OPTION)

static uint8_t pad_xfer(uint8_t out)
{
    uint8_t in = 0;
    for (int i = 0; i < 8; i++) {
        gpio_set_level(PAD_DO, (out >> i) & 1);
        gpio_set_level(PAD_CLK, 0);
        ets_delay_us(4);
        gpio_set_level(PAD_CLK, 1);
        in |= gpio_get_level(PAD_DI) << i;
        ets_delay_us(4);
    }
    ets_delay_us(10);
    return in;
}

/* Hold BOOT for 3 s anywhere: go to boot-menu, else launcher */
static void boot_hold_check(void)
{
    static int64_t since;
    if (gpio_get_level(PAD_BOOT)) {
        since = 0;
        return;
    }
    int64_t now = esp_timer_get_time();
    if (!since)
        since = now;
    if (now - since < 3000000)
        return;
    since = 0;
    const esp_partition_t *p = esp_partition_find_first(ESP_PARTITION_TYPE_APP, ESP_PARTITION_SUBTYPE_ANY, "boot-menu");
    if (!p)
        p = esp_partition_find_first(ESP_PARTITION_TYPE_APP, ESP_PARTITION_SUBTYPE_ANY, "launcher");
    if (p && esp_ota_set_boot_partition(p) == ESP_OK)
        esp_restart();
}

static void board_pad_init(void)
{
    gpio_reset_pin(PAD_BOOT);
    gpio_set_direction(PAD_BOOT, GPIO_MODE_INPUT);
    gpio_set_pull_mode(PAD_BOOT, GPIO_PULLUP_ONLY);
    const gpio_num_t outs[] = {PAD_DO, PAD_CS, PAD_CLK};
    for (int i = 0; i < 3; i++) {
        gpio_reset_pin(outs[i]);
        gpio_set_level(outs[i], 1);
        gpio_set_direction(outs[i], GPIO_MODE_OUTPUT);
    }
    gpio_reset_pin(PAD_DI);
    gpio_set_direction(PAD_DI, GPIO_MODE_INPUT);
    gpio_set_pull_mode(PAD_DI, GPIO_PULLUP_ONLY);
}

static uint32_t board_pad_read(void)
{
    static const uint32_t map[16] = {
        RG_KEY_SELECT, 0, 0, RG_KEY_START, RG_KEY_UP, RG_KEY_RIGHT, RG_KEY_DOWN, RG_KEY_LEFT,
        RG_KEY_MENU /*L2*/, RG_KEY_OPTION /*R2*/, RG_KEY_L, RG_KEY_R,
        RG_KEY_X /*Triangle*/, RG_KEY_A /*Circle*/, RG_KEY_B /*Cross*/, RG_KEY_Y /*Square*/};
    uint8_t d[8] = {0};
    uint32_t state = 0;
    boot_hold_check();
    gpio_set_level(PAD_CS, 0);
    ets_delay_us(16);
    pad_xfer(0x01);
    uint8_t id = pad_xfer(0x42);
    uint8_t ready = pad_xfer(0x00);
    int n = (id == 0x73 || id == 0x79) ? 6 : 2;
    for (int i = 0; i < n; i++)
        d[i] = pad_xfer(0x00);
    gpio_set_level(PAD_CS, 1);
    if (ready != 0x5A || id == 0xFF)
        return 0;
    uint16_t bits = ~(d[0] | (d[1] << 8));
    for (int i = 0; i < 16; i++)
        if (bits & (1 << i))
            state |= map[i];
    if (n == 6) { /* left stick as D-pad */
        if (d[4] < 0x40) state |= RG_KEY_LEFT;
        if (d[4] > 0xC0) state |= RG_KEY_RIGHT;
        if (d[5] < 0x40) state |= RG_KEY_UP;
        if (d[5] > 0xC0) state |= RG_KEY_DOWN;
    }
    return state;
}
