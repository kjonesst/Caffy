#!/bin/zsh
# Builds the harbour film from the picture. Run again to carry on after a stop.
#   tools/harbour-3d/render.sh            the full film (about an hour on an M6)
#   tools/harbour-3d/render.sh preview    a small, quick version
set -e
here=${0:a:h}; build=${HARBOUR_BUILD:-$here/build}; out=$here/../../marketing/instagram-01/harbour
blender=(/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python-exit-code 1 --python)
frameworks=(~/Library/Developer/Xcode/DerivedData/Caffy-*/SourcePackages/artifacts/lottie-spm/Lottie/Lottie.xcframework/macos-arm64_x86_64(N))
(( $#frameworks )) || { echo "Open Caffy in Xcode once, so it fetches the Lottie package."; exit 1 }
mkdir -p $build/lottie $out

python3 $here/lottie/generate.py
swiftc -O -F $frameworks[1] -framework Lottie -Xlinker -rpath -Xlinker $frameworks[1] $here/lottie/export.swift -o $build/lottie-export
for name in ripples glints splash; do $build/lottie-export $here/lottie/$name.json $build/lottie/$name; done
$blender $here/artwork.py -- $build

# One render at a time: two at once are far slower than one.
if [[ $1 == preview ]]; then
  $blender $here/animate.py -- $build render $build/preview 360 8 1-1200
  $blender $here/join.py -- $build/preview $build/preview.mp4
else
  caffeinate -i $blender $here/animate.py -- $build render $build/frames 1080 32 1-1200
  $blender $here/join.py -- $build/frames $out/harbour.mp4
  $blender $here/animate.py -- $build save $out/harbour.blend
fi
