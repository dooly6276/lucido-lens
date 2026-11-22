#!/bin/zsh
# Launch the Mac app in the background (no focus change) with demo arguments and capture its window.
# Usage: scripts/apple-shot.sh out.png <seconds> [app args...]
set -e
OUT=$1; WAIT=$2; shift 2
APP="$(cd "$(dirname $0)/.." && pwd)/apple/build/Build/Products/Debug/Lucido Lens.app"
open -g -n "$APP" --args "$@"
sleep $WAIT
PID=$(pgrep -n -f "Lucido Lens.app/Contents/MacOS/Lucido Lens")
WID=$(swift -e 'import CoreGraphics; let pid = Int32(CommandLine.arguments[1])!; let l = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]]; for w in l where (w[kCGWindowOwnerPID as String] as? Int32) == pid && (w[kCGWindowLayer as String] as? Int) == 0 && (w[kCGWindowName as String] as? String) == "Lucido Lens" { print(w[kCGWindowNumber as String]!); break }' $PID)
screencapture -x -o -l $WID "$OUT"
kill $PID 2>/dev/null || true
echo "$OUT"
