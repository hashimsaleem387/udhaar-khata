#!/bin/bash
# All Flutter tests, in parallel parts (one run takes about 7 minutes).
# Every test still runs exactly once.   bash tool/test.sh [parts]
PARTS="${1:-5}"
cd "$(dirname "$0")/.."
LOGS="$(mktemp -d)"
flutter pub get > /dev/null || exit 1
part() { # number, most seconds
  timeout -k 5 "$2" flutter test --no-pub -j 2 --total-shards "$PARTS" \
    --shard-index "$1" --reporter compact > "$LOGS/$1.log" 2>&1
}
for ((i = 0; i < PARTS; i++)); do
  part "$i" 300 &
  PIDS[i]=$!
  # Started at the same moment they clash on Flutter's compile cache.
  sleep 8
done
FAILED=0
for ((i = 0; i < PARTS; i++)); do
  wait "${PIDS[i]}"
  CODE=$?
  # Stuck (124) = Flutter's compile cache clashed: run that part again, alone.
  [ $CODE = 124 ] && { part "$i" 400; CODE=$?; }
  [ $CODE = 0 ] || { FAILED=1; tr '\r' '\n' < "$LOGS/$i.log" | grep -E "\[E\]|Error|Expected|Actual|overflow" | sort -u | head -40; }
  echo "part $((i + 1)): $(tr '\r' '\n' < "$LOGS/$i.log" | grep -v '^\s*$' | tail -1)"
done
[ $FAILED = 0 ] && rm -r "$LOGS" || echo "Full logs: $LOGS"
exit $FAILED
