#!/bin/bash
# All Flutter tests, in parallel parts (one run takes about 7 minutes).
# Every test still runs exactly once.   bash tool/test.sh [parts]
PARTS="${1:-5}"
cd "$(dirname "$0")/.."
LOGS="$(mktemp -d)"
flutter pub get > /dev/null || exit 1
for ((i = 0; i < PARTS; i++)); do
  flutter test --no-pub -j 2 --total-shards "$PARTS" --shard-index "$i" \
    --reporter compact > "$LOGS/$i.log" 2>&1 &
  PIDS[i]=$!
  # Started at the same moment they clash on Flutter's compile cache.
  sleep 8
done
FAILED=0
for ((i = 0; i < PARTS; i++)); do
  wait "${PIDS[i]}" || { FAILED=1; tr '\r' '\n' < "$LOGS/$i.log" | grep -E "\[E\]|Error|Expected|Actual|overflow" | sort -u | head -40; }
  echo "part $((i + 1)): $(tr '\r' '\n' < "$LOGS/$i.log" | grep -v '^\s*$' | tail -1)"
done
[ $FAILED = 0 ] && rm -r "$LOGS" || echo "Full logs: $LOGS"
exit $FAILED
