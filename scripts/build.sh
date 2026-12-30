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
# Diagnostic only (changes nothing): print the display code that is really being built
echo "::group::rg_display.c after prepare.sh"
cat -n .work/retro-go/components/retro-go/rg_display.c
echo "::endgroup::"
echo "::group::frame submit and sync calls in main_snes.c"
grep -n -C6 -E "rg_display_(submit|sync)|currentUpdate|GFX\.Screen" .work/retro-go/retro-core/main/main_snes.c || echo "no matches"
echo "::endgroup::"

# In-game menu: one "Exit" entry that calls rg_system_exit() (replaces "Quit")
python3 - <<'PY'
import re, sys
p = ".work/retro-go/components/retro-go/rg_gui.c"
with open(p) as f:
    s = f.read()

def fail(what):
    at = s.find("void rg_gui_game_menu(")
    print("\n".join(s[max(at, 0):].split("\n")[:120]))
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
