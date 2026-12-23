#!/bin/zsh
# Redraws the README's pictures from docs/sample-state.json, which scripts/sample.py writes.
set -e
cd "${0:A:h}/.."
swift build
app=.build/debug/Quackline
state=docs/sample-state.json
$app --icon docs/icon.png && sips -Z 256 docs/icon.png >/dev/null
for look in dark light; do
  frames=$(mktemp -d)
  $app --shot $frames.png --state $state --film $frames $([[ $look == light ]] && echo --light)
  python3 scripts/film.py $frames docs/quackline-$look.png
done
$app --shot docs/small-dark.png --state $state --mini --duck
$app --shot docs/small-light.png --state $state --mini --duck --light
$app --shot docs/choose-dark.png --state $state --choose
$app --shot docs/choose-light.png --state $state --choose --light
