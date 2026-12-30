#!/usr/bin/env bash
# Usage: scripts/build.sh [SD_SCK_GPIO]   (needs ESP-IDF 5.4 exported)
set -euo pipefail
cd "$(dirname "$0")/.."
SCK="${1:-13}"
bash scripts/check_sck.sh "$SCK"
bash scripts/prepare.sh

# int32_t is "long" on Xtensa: fix the fps format in the generated source
python3 - <<'PY'
import re, sys
p = ".work/retro-go/retro-core/main/main_snes.c"
with open(p) as f:
    s = f.read()
s, n = re.subn(r"fps=%d\b", 'fps=%" PRId32 "', s)
if not n:
    sys.exit("::error::fps=%d not found in " + p)
with open(p, "w") as f:
    f.write("#include <inttypes.h>\n" + s)
PY
# Fit/Full/Zoom: send a private snapshot of the frame. The emulator has one
# framebuffer and redraws it while the display task is still reading it.
python3 - <<'PY'
import sys
p = ".work/retro-go/components/retro-go/rg_display.c"
with open(p) as f:
    s = f.read()

old = """    while (display_busy())
        rg_task_yield();
    rg_task_send(display_task_queue, &(rg_task_msg_t){.dataPtr = update});
"""
new = """    while (display_busy())
        rg_task_yield();

    // The display task is idle here, so the snapshot is safe to overwrite
    static rg_surface_t *snapshot;
    if (config.scaling != RG_DISPLAY_SCALING_OFF && !(update->format & (RG_PIXEL_PALETTE | RG_PIXEL_INDEX16)))
    {
        if (!snapshot || snapshot->width != update->width || snapshot->height != update->height ||
            snapshot->format != update->format)
        {
            if (snapshot)
                rg_surface_free(snapshot);
            snapshot = rg_surface_create(update->width, update->height, update->format, MEM_SLOW);
        }
        if (snapshot)
        {
            const size_t row_bytes = update->width * RG_PIXEL_GET_SIZE(update->format);
            for (int y = 0; y < update->height; ++y)
                memcpy((uint8_t *)snapshot->data + snapshot->offset + y * snapshot->stride,
                       (const uint8_t *)update->data + update->offset + y * update->stride, row_bytes);
            update = snapshot;
        }
    }
    rg_task_send(display_task_queue, &(rg_task_msg_t){.dataPtr = update});
"""
n = s.count(old)
if n != 1:
    at = s.find("void rg_display_submit(")
    print("\n".join(s[max(at, 0):].split("\n")[:60]))
    sys.exit("::error::%s: expected 1 submit anchor, found %d" % (p, n))
with open(p, "w") as f:
    f.write(s.replace(old, new))
PY

# ROM browser Exit, 0.05x speed steps and the FPS/MEM overlay. The in-game "Exit"
# entry keeps the wrapper patch's own handler (back to the ROM browser).
python3 - <<'PY'
import re, sys
base = ".work/retro-go/components/retro-go/"
files = {}

def load(name):
    if name not in files:
        with open(base + name) as f:
            files[name] = f.read()
    return files[name]

def patch(name, pattern, repl, context):
    s = load(name)
    found = list(re.finditer(pattern, s, re.M | re.S))
    if len(found) != 1:
        lines = s.split("\n")
        at = next((i for i, l in enumerate(lines) if context in l), 0)
        for i in range(max(at - 5, 0), min(at + 80, len(lines))):
            print("%5d  %s" % (i + 1, lines[i]))
        sys.exit("::error::%s: expected 1 match, found %d: %s" % (name, len(found), pattern))
    m = found[0]
    files[name] = s[:m.start()] + repl(m) + s[m.end():]

# In-game Exit must still be the wrapper's handler
patch("rg_gui.c", r'rg_system_switch_app\("snes9x", "snes", "", 0\);', lambda m: m[0], "sel == 8000")

# ROM browser: "Exit" as the last entry, only for the SNES ROM folder
patch("rg_gui.c", r'^[ \t]*f\.options\[f\.count\] = \(rg_gui_option_t\)RG_DIALOG_END;\n',
      lambda m: """        if (strcmp(path, RG_BASE_PATH_ROMS "/snes") == 0)
        {
            rg_gui_option_t *more = realloc(f.options, (f.count + 2) * sizeof(rg_gui_option_t));
            if (more)
            {
                f.options = more;
                f.options[f.count++] = (rg_gui_option_t){1, _("Exit"), NULL, RG_DIALOG_FLAG_NORMAL, NULL};
            }
        }
""" + m[0], "char *rg_gui_file_picker(")
patch("rg_gui.c", r'^[ \t]*intptr_t ret = rg_gui_dialog\(title, f\.options, sel\);\n[ \t]*wide_dialog = false;\n',
      lambda m: m[0] + """        if (ret == 1) // the "Exit" entry
            rg_system_exit();
""", "char *rg_gui_file_picker(")

# Speed: 5% steps from 0.10x to 2.50x, showing the value actually applied
patch("rg_gui.c", r'^static rg_gui_event_t speedup_update_cb\(.*?^\}\n',
      lambda m: """static rg_gui_event_t speedup_update_cb(rg_gui_option_t *option, rg_gui_event_t event)
{
    int pct = (int)(rg_system_get_app_speed() * 20.f + 0.5f) * 5;
    if (event == RG_DIALOG_PREV || event == RG_DIALOG_NEXT)
    {
        pct += (event == RG_DIALOG_NEXT) ? 5 : -5;
        pct = RG_MIN(250, RG_MAX(10, pct));
        rg_system_set_app_speed(pct / 100.f);
        pct = (int)(rg_system_get_app_speed() * 100.f + 0.5f);
    }
    sprintf(option->value, "%d.%02dx", pct / 100, pct % 100);
    return RG_DIALOG_VOID;
}
""", "speedup_update_cb")

# Overlay: two lines, no box, 1 px drop shadow, orange labels and blue values
patch("rg_display.c", r'^#define HUD_LINES 5\n#define HUD_COLS 7\n',
      lambda m: "#define HUD_LINES 2\n#define HUD_COLS 10\n", "#define HUD_Y")
patch("rg_display.c", r'^static void hud_overlay\(.*?^\}\n',
      lambda m: """static void hud_overlay(uint16_t *lines, int width, int screen_y, int count)
{
    const int buf = hud_buf;
    if (width < HUD_COLS * 8 + 3)
        return;
    for (int i = 0; i < count; ++i)
    {
        int row = screen_y + i - HUD_Y;
        if (row < 0 || row >= HUD_ROWS)
            continue;
        uint16_t *out = lines + i * width + 2;
        if (row > 0) // shadow: the glyph row above, shifted 1 px right
            for (int c = 0; c < HUD_COLS; ++c)
                for (int x = 0, bits = hud_mask[buf][row - 1][c]; bits; ++x, bits >>= 1)
                    if (bits & 1)
                        out[c * 8 + x + 1] = 0x0000;
        for (int c = 0; c < HUD_COLS; ++c) // colors are in panel byte order
            for (int x = 0, bits = hud_mask[buf][row][c]; bits; ++x, bits >>= 1)
                if (bits & 1)
                    out[c * 8 + x] = c < 3 ? 0x20FD : 0x7F2D;
    }
}
""", "hud_overlay")
patch("rg_system.c", r'snprintf\(text, sizeof\(text\), "FPS.*?\);\n(?=\s*rg_display_set_hud\(text\);)',
      lambda m: """snprintf(text, sizeof(text), "FPS %d\\nMEM %d", (int)(statistics.totalFPS + .5f),
             statistics.freeMemoryInt / 1024);
""", "draw_debug_hud")

for name, s in files.items():
    with open(base + name, "w") as f:
        f.write(s)
PY
# For reference: any limit the system applies to the speed
grep -n -A8 "^void rg_system_set_app_speed" .work/retro-go/components/retro-go/rg_system.c || true

rm -rf build sdkconfig dist
echo "CONFIG_SD_SCK_PIN=$SCK" > .work/sdkconfig.sck
idf.py -D SDKCONFIG_DEFAULTS="sdkconfig.defaults;.work/sdkconfig.sck" app

BIN=build/snes9x_app.bin
MAX=2097152
SIZE=$(stat -c %s "$BIN")
echo "snes9x_app.bin: $SIZE / $MAX bytes"
if [ "$SIZE" -gt "$MAX" ]; then
    echo "::error::binary exceeds the snes9x partition"
    exit 1
fi
grep -qx "CONFIG_SD_SCK_PIN=$SCK" sdkconfig
for want in COMPILER_OPTIMIZATION_SIZE ESP_DEFAULT_CPU_FREQ_MHZ_240 ESPTOOLPY_FLASHMODE_QIO \
            ESPTOOLPY_FLASHSIZE_16MB SPIRAM_MODE_OCT SPIRAM_SPEED_80M ESP32S3_INSTRUCTION_CACHE_32KB \
            ESP32S3_DATA_CACHE_64KB ESP32S3_DATA_CACHE_LINE_64B; do
    grep -qx "CONFIG_$want=y" sdkconfig || { echo "::error::CONFIG_$want not applied"; exit 1; }
done

mkdir -p dist
cp "$BIN" dist/
cat > dist/FLASH.txt <<'TXT'
esptool.py --chip esp32s3 erase_region 0xAB0000 0x200000
esptool.py --chip esp32s3 --flash_mode qio --flash_size 16MB write_flash 0xAB0000 snes9x_app.bin
TXT
