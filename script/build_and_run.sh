#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd -P)"
BUNDLE="/Applications/Dockfold.app"
CONFIG=debug
MODE="${1:-run}"

case "$MODE" in
  --test)
    fixture="$ROOT/.build/WindowFixture.app/Contents"
    mkdir -p "$fixture/MacOS"
    cp Tests/WindowFixture/Info.plist "$fixture/"
    swiftc Tests/WindowFixture/main.swift -o "$fixture/MacOS/WindowFixture"
    DOCKFOLD_WINDOW_TEST=1 swift test
    exit 0 ;;
  --package)
    mkdir -p dist
    stage="$(mktemp -d "$ROOT/dist/.package.XXXXXXXX")"
    trap 'rm -rf "$stage"' EXIT
    BUNDLE="$stage/Dockfold.app"
    CONFIG=release
    CODE_SIGN_IDENTITY=-
    ;;
  run|--verify|--build|--debug|--logs|--telemetry) ;;
  *) echo 'usage: ./script/build_and_run.sh [--build|--package|--test|--verify|--debug|--logs|--telemetry]' >&2; exit 2 ;;
esac

# Only quit the installed copy. One running from another folder is left alone.
EXE="$BUNDLE/Contents/MacOS/Dockfold"
if [[ "$MODE" != --build && "$MODE" != --package ]]; then
  while read -r pid; do
    if [[ "$(ps -p "$pid" -o comm=)" == "$EXE" ]]; then
      kill "$pid"
    fi
  done < <(pgrep -x Dockfold || true)
fi

swift build -c "$CONFIG" --product Dockfold
BIN="$(swift build -c "$CONFIG" --show-bin-path)"
mkdir -p "$BUNDLE/Contents/"{MacOS,Resources}
cp -f "$BIN/Dockfold" "$EXE.new"
mv -f "$EXE.new" "$EXE"
# Debug records hold the folder names of the Mac that built the app.
if [[ "$MODE" == --package ]]; then xcrun strip -S "$EXE"; fi
cp Resources/Info.plist "$BUNDLE/Contents/Info.plist"
cp Resources/Dockfold.icns "$BUNDLE/Contents/Resources/"
# A certificate keeps the Accessibility grant across rebuilds. Ad hoc signing resets it.
IDENTITY="${CODE_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null |
  sed -n '/"Apple Development: /{s/.*"\(Apple Development: [^"]*\)".*/\1/p;q;}' || true)}"
codesign --force --sign "${IDENTITY:--}" "$BUNDLE"
codesign --verify --strict "$BUNDLE"
case "$MODE" in
  --package)
    version="$(plutil -extract CFBundleShortVersionString raw -o - "$BUNDLE/Contents/Info.plist")"
    zip="$ROOT/dist/Dockfold-$version-$(uname -m).zip"
    if [[ -e "$zip" || -L "$zip" ]]; then echo "Move the existing ZIP first: $zip" >&2; exit 1; fi
    ditto -c -k --sequesterRsrc --keepParent "$BUNDLE" "$stage/app.zip"
    ditto -x -k "$stage/app.zip" "$stage/unpacked"
    codesign --verify --strict "$stage/unpacked/Dockfold.app"
    ln "$stage/app.zip" "$zip"
    echo "$zip"
    exit 0 ;;
  --build) echo "$BUNDLE"; exit 0 ;;
  --debug) exec lldb -- "$EXE" ;;
esac

/usr/bin/open -n "$BUNDLE"
case "$MODE" in
  --verify)
    sleep 2
    for pid in $(pgrep -x Dockfold || true); do
      if [[ "$(ps -p "$pid" -o comm=)" == "$EXE" ]]; then
        echo "Running $EXE (PID $pid)"
        exit 0
      fi
    done
    echo "Dockfold did not stay running." >&2
    exit 1 ;;
  --logs) /usr/bin/log stream --info --style compact --predicate 'process == "Dockfold"' ;;
  --telemetry) /usr/bin/log stream --info --style compact --predicate 'subsystem == "app.dockfold.mac"' ;;
esac
