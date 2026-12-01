set -u

AVD=""
SDK=""

usage() {
  cat <<'EOF'
Usage: bash emulator.sh [options]

  -a AVD    launch a specific AVD
  -s SDK    set the SDK path manually
  -h        show this help
EOF
}

while getopts "a:s:h" opt; do
  case $opt in
    a) AVD="$OPTARG" ;;
    s) SDK="$OPTARG" ;;
    h) usage; exit 0 ;;
    *) exit 1 ;;
  esac
done

find_sdk() {
  local c
  for c in "$SDK" "${ANDROID_SDK_ROOT:-}" "${ANDROID_HOME:-}" \
           "$HOME/Android/Sdk" "$HOME/Packages/Android" \
           "$HOME/.android/sdk" "/opt/android-sdk" "/usr/lib/android-sdk"; do
    [ -n "$c" ] && [ -x "$c/emulator/emulator" ] && { echo "$c"; return 0; }
  done
  return 1
}

SDK=$(find_sdk) || { echo "Android SDK/emulator not found. Pass -s /path/to/sdk." >&2; exit 1; }
export ANDROID_SDK_ROOT="$SDK"
export ANDROID_HOME="$SDK"
EMU="$SDK/emulator/emulator"

export QT_QPA_PLATFORM=xcb

if [ -z "$AVD" ]; then
  AVD=$("$EMU" -list-avds 2>/dev/null | grep -v '^INFO' | grep -v '^$' | head -n1)
fi

[ -n "$AVD" ] || { echo "No AVD found. Create one in Android Studio first." >&2; exit 1; }

exec "$EMU" -avd "$AVD"
