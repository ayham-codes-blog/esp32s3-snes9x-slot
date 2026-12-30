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

# The wrapper patch already adds the "Exit" entry (8000). Route it to case 7000,
# which calls rg_system_exit()
python3 - <<'PY'
import re, sys
p = ".work/retro-go/components/retro-go/rg_gui.c"
with open(p) as f:
    s = f.read()

s, n = re.subn(r'^([ \t]*)if \(sel == 8000\)[^\n]*\n[ \t]*rg_system_switch_app\("snes9x"[^\n]*\n',
               lambda g: g[1] + "if (sel == 8000)\n" + g[1] + "    sel = 7000;\n", s, flags=re.M)
entries = len(re.findall(r'\{8000, _\("Exit"\)', s))
exits = len(re.findall(r"case 7000:\s*rg_system_exit\(\);", s))
if (n, entries, exits) != (1, 1, 1):
    at = s.find("void rg_gui_game_menu(")
    print("\n".join(s[max(at, 0):].split("\n")[:120]))
    sys.exit("::error::%s: handler=%d entry=%d case7000=%d, expected 1 each" % (p, n, entries, exits))
with open(p, "w") as f:
    f.write(s)
PY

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
