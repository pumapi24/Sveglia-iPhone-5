#!/bin/bash
# Ricompila il pacchetto sul box (Theos + toolchain L1ghtmann + SDK 10.3 in [PERCORSO]/theos-linux).
# Nella VM: THEOS=~/theos ./build.sh  (stessi sorgenti).
set -euo pipefail
cd "$(dirname "$0")"
export THEOS="${THEOS:?imposta THEOS=[PERCORSO]/theos-linux}"
python3 tools/make_assets.py
make -C Sveglia clean package FINALPACKAGE=1 2>&1 | grep -v "built for iOS Simulator"
cp "$(ls -t Sveglia/packages/ch.isan.sveglia_*_iphoneos-arm.deb | head -1)" ./sveglia.deb
sha256sum sveglia.deb
