#!/bin/bash
# Builds every Onyx watch face, has Google's checker approve it, and puts it in the watch app's assets with its token.
# Needs the Android SDK, Java, Python and curl. The faces have a throwaway test key of their own, kept beside this
# script like the app's: a face can only replace another with the same key.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
sdk=${ANDROID_HOME:?set ANDROID_HOME}
tools=$(ls -d "$sdk"/build-tools/*/ | sort -V | tail -1)
platform=$(ls -d "$sdk"/platforms/android-3[3-6] | sort -V | tail -1)/android.jar
out=$here/../app/src/main/assets/faces
work=$(mktemp -d)
checker=$work/checker.jar
key=$here/faces.keystore
curl -fsSL --retry 4 -o "$checker" https://dl.google.com/dl/android/maven2/com/google/android/wearable/watchface/validator/validator-push-cli/1.0.0-alpha10/validator-push-cli-1.0.0-alpha10.jar
mkdir -p "$out"

one() {
  local name=$1-$2
  local dir=$work/$name
  mkdir -p "$dir"
  python3 "$here/faces.py" project "$1" "$2" "$dir"
  "$tools/aapt2" compile --dir "$dir/res" -o "$dir/res.zip"
  "$tools/aapt2" link -I "$platform" --manifest "$dir/AndroidManifest.xml" -o "$dir/raw.apk" "$dir/res.zip"
  "$tools/zipalign" -f 4 "$dir/raw.apk" "$out/$name.apk"
  "$tools/apksigner" sign --v4-signing-enabled false --ks "$key" --ks-pass pass:android "$out/$name.apk"
  if ! java -jar "$checker" --apk_path="$out/$name.apk" --package_name=app.watchlink > "$dir/checked.txt" 2>&1 ||
     ! python3 "$here/read_token.py" "$dir/checked.txt" > "$out/$name.txt"; then
    echo "== $name"; cat "$dir/checked.txt"; return 1
  fi
}
export -f one; export here tools platform out work checker key
python3 "$here/faces.py" list | xargs -P 4 -L 1 bash -c 'set -euo pipefail; one "$0" "$1"'
du -sh "$out"
