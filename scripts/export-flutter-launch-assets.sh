#!/usr/bin/env bash
# Size the approved brand exports into the Flutter app's launcher icons and launch screens.
# Run from the repository root. Needs ImageMagick 6 (`convert`), or ImageMagick 7 with GROUPIFY_IMAGE_CONVERTER=magick.
# It only resizes the checked-in exports in assets/brand and the app's splash lockup; it draws nothing new.
set -euo pipefail

brand=assets/brand
lockup=mobile/assets/images/splash-lockup.png
res=mobile/android/app/src/main/res
ios=mobile/ios/Runner/Assets.xcassets
web=mobile/web

image() { "${GROUPIFY_IMAGE_CONVERTER:-convert}" "$@"; }
pixels() { awk -v size="$1" -v scale="$2" 'BEGIN { printf "%d", size * scale + 0.5 }'; }
# Opaque RGB on white, as app stores require for icons.
opaque() { image "$1" -resize "$2x$2" -background white -alpha remove -alpha off -strip -define png:color-type=2 "$3"; }
# RGBA, keeping the transparent background.
transparent() { image "$1" -resize "$2" -strip -define png:color-type=6 "$3"; }

# Android: the 48dp legacy icon, the 108dp adaptive foreground (also its monochrome layer) and the 200dp launch lockup.
for density in mdpi:1 hdpi:1.5 xhdpi:2 xxhdpi:3 xxxhdpi:4; do
  name=${density%%:*} scale=${density##*:}
  mkdir -p "$res/mipmap-$name" "$res/drawable-$name"
  opaque "$brand/groupify-app-icon.png" "$(pixels 48 "$scale")" "$res/mipmap-$name/ic_launcher.png"
  transparent "$brand/groupify-adaptive-foreground.png" "$(pixels 108 "$scale")x" "$res/mipmap-$name/ic_launcher_foreground.png"
  transparent "$lockup" "$(pixels 200 "$scale")x" "$res/drawable-$name/launch_lockup.png"
done

# iOS: every size the app icon set lists (its file names carry the point size and scale), and the 200pt launch lockup.
for file in "$ios"/AppIcon.appiconset/Icon-App-*.png; do
  base=${file##*/} size=${base#Icon-App-} size=${size%%x*} scale=${base##*@} scale=${scale%x.png}
  opaque "$brand/groupify-app-icon.png" "$(pixels "$size" "$scale")" "$file"
done
transparent "$lockup" 200x "$ios/LaunchImage.imageset/LaunchImage.png"
transparent "$lockup" 400x "$ios/LaunchImage.imageset/LaunchImage@2x.png"
transparent "$lockup" 600x "$ios/LaunchImage.imageset/LaunchImage@3x.png"

# Web: favicon, install icons, and maskable icons whose artwork stays inside the safe circle.
cp "$brand/groupify-favicon.png" "$web/favicon.png"
opaque "$brand/groupify-app-icon.png" 192 "$web/icons/Icon-192.png"
opaque "$brand/groupify-app-icon.png" 512 "$web/icons/Icon-512.png"
opaque "$brand/groupify-adaptive-foreground.png" 192 "$web/icons/Icon-maskable-192.png"
opaque "$brand/groupify-adaptive-foreground.png" 512 "$web/icons/Icon-maskable-512.png"
