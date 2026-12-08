#!/bin/bash
# Starts the UI test planner server on 127.0.0.1:$PORT with a fresh made-up seed.
#   run_server.sh <work dir> [port]   -> base URL http://127.0.0.1:<port>/planner/testtoken/
# The work dir gets a copy of the server files, planner/state.json and seed.json (the
# UI tests PUT seed.json back before each scenario).
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$1"; PORT="${2:-8899}"
mkdir -p "$WORK"
cp "$HERE"/planner_*.py "$HERE"/planner_app.html "$HERE"/planner_icon.png "$WORK"/
echo testtoken > "$WORK/planner_token.txt"
python3 "$WORK/make_seed.py" "$WORK" "$WORK/seed.json" 2>/dev/null || python3 "$HERE/make_seed.py" "$WORK" "$WORK/seed.json"
cd "$WORK"
PLANNER_ALT=1 PLANNER_PORT="$PORT" nohup python3 planner_server.py > server.out 2>&1 &
echo $! > server.pid
for i in $(seq 1 30); do
  curl -sf "http://127.0.0.1:$PORT/planner/testtoken/api/time" >/dev/null && { echo "server up on $PORT"; exit 0; }
  sleep 1
done
echo "server did not start"; cat server.out planner_server.log 2>/dev/null; exit 1
