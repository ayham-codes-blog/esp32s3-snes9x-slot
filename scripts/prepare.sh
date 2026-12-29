#!/usr/bin/env bash
# Fetch submodules, then build a patched copy. upstream/ is never modified.
set -euo pipefail
cd "$(dirname "$0")/.."
git submodule update --init upstream
# upstream/.gitmodules points at pjcau/retro-go, which cannot be cloned anonymously.
# The same pinned commit is served by ashkan89/retro-go.
git -C upstream config submodule.retro-go.url https://github.com/ashkan89/retro-go.git
git -C upstream submodule update --init retro-go
rm -rf .work && mkdir -p .work
cp -a upstream/retro-go .work/retro-go
rm -rf .work/retro-go/.git
git -C .work/retro-go init -q
for p in patches/*.patch; do
    git -C .work/retro-go apply --verbose "$PWD/$p"
done
cp -a board/snes9x-wrapper .work/retro-go/components/retro-go/targets/
