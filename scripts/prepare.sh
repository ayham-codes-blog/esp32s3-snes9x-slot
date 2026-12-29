#!/usr/bin/env bash
# Fetch upstream sources directly, then build a patched copy.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ ! -d upstream/.git ]; then
    rm -rf upstream
    git clone --depth 1 https://github.com/ashkan89/esp32-emu-turbo.git upstream
fi
# upstream/.gitmodules points at pjcau/retro-go, which cannot be cloned anonymously.
# The same pinned commit is served by ashkan89/retro-go.
git -C upstream config submodule.retro-go.url https://github.com/ashkan89/retro-go.git
git -C upstream submodule update --init retro-go
rm -rf .work && mkdir -p .work
cp -a upstream/retro-go .work/retro-go
rm -rf .work/retro-go/.git
git -C .work/retro-go init -q
git -C .work/retro-go apply --verbose "$PWD/patches/snes9x_wrapper_changes.patch"
cp -a board/snes9x-wrapper .work/retro-go/components/retro-go/targets/
