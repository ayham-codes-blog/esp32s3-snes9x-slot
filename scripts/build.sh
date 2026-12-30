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
# Fit/Full/Zoom: give the display task its own copy of each frame, so the emulator
# cannot redraw rows while they are still being sent. Off keeps its old path.
python3 - <<'PY'
import re, sys
p = ".work/retro-go/components/retro-go/rg_display.c"
with open(p) as f:
    s = f.read()

s, n = re.subn(
    r"const\s+bool\s+copy_frame\s*=\s*[^;]*rg_display_uses_frame_copy\(\)[^;]*;",
    "const bool copy_frame = (rg_display_uses_frame_copy() || config.scaling != RG_DISPLAY_SCALING_OFF) &&\n"
    "                            !(flags & RG_DISPLAY_SUBMIT_BORROW);",
    s,
    flags=re.S,
)
if n != 1:
    lines = [l for l in s.splitlines() if "copy_frame" in l]
    sys.exit("::error::%s: expected 1 copy_frame assignment, found %d. Lines: %s" % (p, n, " | ".join(lines)))

s, n = re.subn(
    r"if\s*\(\s*rg_display_uses_frame_copy\(\)\s*\)\s*\{\s*frame_copy_lock\s*=\s*rg_mutex_create\(\);",
    "if (true)\n    {\n        frame_copy_lock = rg_mutex_create();",
    s,
    flags=re.S,
)
if n != 1:
    lines = [l for l in s.splitlines() if "frame_copy_lock" in l]
    sys.exit("::error::%s: expected 1 frame_copy_lock init, found %d. Lines: %s" % (p, n, " | ".join(lines)))

with open(p, "w") as f:
    f.write(s)
PY
echo "RG_DISPLAY_ASYNC_FRAMES definitions:"
grep -rn "define RG_DISPLAY_ASYNC_FRAMES" .work/retro-go/components/retro-go || echo "  none found"

# In-game menu: one "Exit" entry that calls rg_system_exit() (replaces "Quit")
python3 - <<'PY'
import re, sys
p = ".work/retro-go/components/retro-go/rg_gui.c"
with open(p) as f:
    s = f.read()

def fail(what):
    sys.exit("::error::%s: %s" % (p, what))

m = list(re.finditer(r"^void rg_gui_game_menu\(void\)\n\{\n.*?^\}\n", s, re.M | re.S))
if len(m) != 1:
    fail("rg_gui_game_menu not found exactly once")
body = m[0][0]
if '_("Exit")' in body:
    fail("game menu already has an Exit entry")
body = re.sub(r'^[ \t]*\{7000, _\("Quit"\),.*\n', "", body, flags=re.M)
body, n = re.subn(r"^([ \t]*)RG_DIALOG_END\b",
                  lambda g: g[1] + '{8000, _("Exit"), NULL, RG_DIALOG_FLAG_NORMAL, NULL},\n' + g[0],
                  body, count=1, flags=re.M)
if n != 1:
    fail("RG_DIALOG_END not found")
body, n = re.subn(r"^([ \t]*)case 1000:",
                  lambda g: g[1] + "case 8000:\n" + g[1] + "    rg_system_exit();\n" + g[1] + "    break;\n" + g[0],
                  body, flags=re.M)
if n != 1:
    fail("expected one 'case 1000:', found %d" % n)
with open(p, "w") as f:
    f.write(s[:m[0].start()] + body + s[m[0].end():])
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
