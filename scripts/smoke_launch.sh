#!/bin/sh
# Launches the built app once on the simulator. A crash at startup is explained and fails fast.
# Usage: smoke_launch.sh <simulator udid> <path to LumeMusic.app>
UDID=$1
APP=$2
ID=com.howknowme.lume
mkdir -p build
xcrun simctl boot "$UDID" 2>/dev/null
xcrun simctl bootstatus "$UDID" >/dev/null
xcrun simctl install "$UDID" "$APP" || exit 1

# Simulator apps are host processes, so their pid can be checked directly.
PID=$(xcrun simctl launch --stdout="$PWD/build/app.out" --stderr="$PWD/build/app.err" "$UDID" $ID -uiTesting | awk '{print $NF}')
sleep 15
if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then
  xcrun simctl terminate "$UDID" $ID
  echo "Startup check: the app is running."
  exit 0
fi
echo "Startup check: the app (pid $PID) stopped right after launch."

echo "=== Debugger"
PID=$(xcrun simctl launch --wait-for-debugger "$UDID" $ID -uiTesting | awk '{print $NF}')
# In batch mode the -k commands run when the process crashes.
xcrun lldb --batch -p "$PID" -o continue -k "thread info" -k "thread backtrace" -k "process kill" -k quit > build/lldb.log 2>&1 &
DEBUGGER=$!
for _ in $(seq 60); do kill -0 $DEBUGGER 2>/dev/null || break; sleep 1; done
kill $DEBUGGER 2>/dev/null
tail -60 build/lldb.log

echo "=== App output"
cat build/app.out build/app.err 2>/dev/null | grep -v "^CoreData:" | tail -30
echo "=== System log"
xcrun simctl spawn "$UDID" log show --last 3m --style compact \
  --predicate 'process == "LumeMusic" AND (messageType == error OR messageType == fault OR eventMessage CONTAINS[c] "exception" OR eventMessage CONTAINS "required condition")' \
  2>&1 | grep -v "CoreData" | tail -30
echo "=== Crash reports"
python3 scripts/crash_report.py
exit 1
