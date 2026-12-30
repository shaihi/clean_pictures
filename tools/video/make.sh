#!/bin/bash
# Makes docs/years.png, docs/months.png, docs/tutorial.gif, docs/promo.mp4 and docs/promo.jpg. No photo library is read: the photos are CC0 and the app's answers are made up.
#   make.sh <chrome>          chrome: path of a Chrome or chrome-headless-shell program
# Needs ffmpeg, Xcode, `npm install` in this folder, and Python with numpy, scipy, soundfile and pillow (set PYTHON to choose one).
# Everything runs one step at a time and at background priority, so the Mac stays usable. Work files go to build/video; delete it afterwards.
set -euo pipefail
chrome=${1:?Usage: make.sh <chrome>}; python=${PYTHON:-python3}
here=$(cd "$(dirname "$0")" && pwd); project=$(cd "$here/../.." && pwd); work=$project/build/video; public=$work/promo-public
low() { taskpolicy -b "$@"; }
mkdir -p "$public/ui" "$public/photos"

[ -f "$work/photos/dog.jpg" ] || low "$python" "$here/fetch-photos.py" "$work/photos"
low "$here/app-shots/build.sh" "$work/app" "$work/shots"
cp "$work/shots/years.png" "$work/shots/months.png" "$project/docs/"
low node "$here/tutorial/capture.mjs" "$work" "$chrome"
low ffmpeg -v error -y -threads 2 -f concat -safe 0 -i "$work/tutorial/list.txt" -loop 0 -filter_complex \
  "fps=12.5,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" "$project/docs/tutorial.gif"

# The review pages in the promo are pictures of the tutorial: "down" while the key is pressed, "up" after it.
# If script.js of the tutorial changes, look up their numbers again in build/video/tutorial.
page() { low ffmpeg -v error -y -i "$work/tutorial/$1.png" -vf crop=1320:787:60:144 "$public/ui/$2.png"; }
page 0126 page-0
number=1
for down in 127 129 134 136 138 140 144; do
  page "0$down" "page-$number-down"; page "0$((down + 1))" "page-$number-up"
  number=$((number + 1))
done
cp "$work"/shots/flight-*.png "$work/shots/by-month.png" "$public/ui/"
cp "$work"/photos/*.jpg "$public/photos/"; cp "$project/docs/icon.png" "$public/"
low "$python" "$here/promo/soundtrack.py" "$public/promo.wav"
cd "$here/promo"
low ../node_modules/.bin/remotion render src/index.jsx promo "$work/promo-master.mp4" --public-dir="$public" --browser-executable="$chrome" \
  --gl=angle --concurrency=1 --crf=16 --log=error
"$here/promo/publish.sh" "$work/promo-master.mp4" "$project/docs"
