#!/bin/bash
set -uo pipefail
APP=$(find dd/Build/Products -name Paperweight.app -maxdepth 3 | head -1)
B=media.baltar.paperweight
mkdir -p shots
rt=$(xcrun simctl list runtimes -j | python3 -c 'import json,sys;print([r["identifier"] for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and "iOS" in r["identifier"]][-1])')
run() { # udid prefix lang screens...
  local u=$1 p=$2 l=$3; shift 3
  for s in "$@"; do
    xcrun simctl terminate $u $B 2>/dev/null
    SIMCTL_CHILD_PW_SCREEN="$s" xcrun simctl launch $u $B -AppleLanguages "($l)" -AppleLocale "$l" >/dev/null
    sleep 5
    xcrun simctl io $u screenshot --type=png "shots/$p-$l-${s/@/_}.png" 2>/dev/null
  done
}
ALL="setup-empty open locked locked-simple locked-overgrown settings settings@bottom schedule days days-empty nfc nfc@bottom nfc-empty guide guide@bottom theme theme@bottom translations unlock addday editday disable disable-pending recovery codes codes@bottom"
SUB="open locked settings schedule days nfc translations unlock editday disable codes theme"
for d in "big:com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro" "se:com.apple.CoreSimulator.SimDeviceType.iPhone-SE-3rd-generation"; do
  p=${d%%:*}; u=$(xcrun simctl create "$p" "${d#*:}" "$rt") || continue
  xcrun simctl boot $u; xcrun simctl bootstatus $u -b >/dev/null
  xcrun simctl ui $u appearance ${APPEAR:-light}
  xcrun simctl install $u "$APP"
  if [ $p = big ]; then run $u $p en_US $ALL; run $u $p es $SUB
  else run $u $p en_US $ALL; run $u $p nl $SUB; xcrun simctl ui $u content_size accessibility-medium; run $u seAX en_US $SUB; fi
  xcrun simctl shutdown $u
done
cd shots; for f in *.png; do sips -Z 1100 "$f" >/dev/null; done; ls | wc -l
