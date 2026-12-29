#!/usr/bin/env bash
set -euo pipefail
case "$1" in
    13|21|38|43|44|45|46|0) ;;
    1|2|5|6) echo "::error::SD SCK GPIO$1 is forbidden"; exit 1 ;;
    *) echo "::error::SD SCK GPIO$1 is in use, reserved or invalid"; exit 1 ;;
esac
