#!/usr/bin/env bash
# Run speedtest-cli every 5 minutes and push results to GitHub.
set -u
REPO="${REPO:-/home/matt/R510-Speedtest-Results}"
DIR="${DIR:-$HOME/.local/share/r510-speedtest}"
LOG="$DIR/speedtest_loop.log"
INTERVAL="${INTERVAL:-300}"
HOST="$(hostname -s)"
export GIT_TERMINAL_PROMPT=0

mkdir -p "$DIR"
exec >>"$LOG" 2>&1

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }

record_failure() {
  local reason="$1"
  printf '%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$reason" >>"$DIR/speedtest_failures.log"
  log "FAIL $reason"
}

run_one() {
  local tmp json code
  tmp="$(mktemp)"
  log "starting speedtest-cli --secure --json --share"
  if ! speedtest-cli --secure --json --share >"$tmp" 2>"$tmp.err"; then
    record_failure "speedtest-cli exited $(tr '\n' ' ' <"$tmp.err" | tr '\t' ' ')"
    rm -f "$tmp" "$tmp.err"
    return 1
  fi
  json="$(cat "$tmp")"
  rm -f "$tmp" "$tmp.err"
  if ! python3 -c "import json,sys; json.loads(sys.argv[1])" "$json" >/dev/null 2>&1; then
    record_failure "speedtest-cli returned invalid JSON"
    return 1
  fi

  python3 - "$REPO" "$HOST" "$json" <<'PY'
import csv, json, os, re, subprocess, sys
from datetime import datetime, timezone
from urllib.parse import urlsplit

repo, host, raw = sys.argv[1], sys.argv[2], sys.argv[3]
data = json.loads(raw)
now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
data["recorded_at"] = now
data["host"] = host
server = data.get("server") or {}
client = data.get("client") or {}
ping_ms = None
ping_url = urlsplit((server.get("url") or ""))
ping_host = ping_url.hostname or (server.get("host") or "").rsplit(":", 1)[0]
if ping_host:
    try:
        result = subprocess.run(
            ["/usr/bin/ping", "-n", "-c", "3", "-W", "2", ping_host],
            capture_output=True, text=True, timeout=9, check=False
        )
        match = re.search(r"rtt [^=]+ = [0-9.]+/([0-9.]+)/", result.stdout)
        if result.returncode == 0 and match:
            ping_ms = float(match.group(1))
    except (OSError, subprocess.TimeoutExpired):
        pass
data["ping"] = ping_ms
server["latency"] = ping_ms
if isinstance(client, dict):
    client.pop("ip", None)
down_mbps = float(data.get("download") or 0) / 1_000_000
up_mbps = float(data.get("upload") or 0) / 1_000_000
row = {
    "timestamp": data.get("timestamp") or now,
    "host": host,
    "ping_ms": ping_ms,
    "download_mbps": f"{down_mbps:.3f}",
    "upload_mbps": f"{up_mbps:.3f}",
    "server_id": server.get("id"),
    "server_name": server.get("name"),
    "server_sponsor": server.get("sponsor"),
    "server_location": ", ".join(p for p in [server.get("name"), server.get("cc")] if p),
    "client_ip": "",
    "share_url": data.get("share") or "",
}

csv_path = os.path.join(repo, "results.csv")
jsonl_path = os.path.join(repo, "results.jsonl")
latest_path = os.path.join(repo, "latest.json")
fields = [
    "timestamp", "host", "ping_ms", "download_mbps", "upload_mbps",
    "server_id", "server_name", "server_sponsor", "server_location",
    "client_ip", "share_url",
]
write_header = not os.path.exists(csv_path) or os.path.getsize(csv_path) == 0
with open(csv_path, "a", newline="") as f:
    w = csv.DictWriter(f, fieldnames=fields)
    if write_header:
        w.writeheader()
    w.writerow(row)
with open(jsonl_path, "a") as f:
    f.write(json.dumps(data, separators=(",", ":")) + "\n")
with open(latest_path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
print(f"{row['timestamp']} ping={row['ping_ms']} down={row['download_mbps']} up={row['upload_mbps']}")
PY
}

push_results() {
  cd "$REPO" || { record_failure "cannot cd to $REPO"; return 1; }
  git add results.csv results.jsonl latest.json README.md
  if git diff --cached --quiet; then
    log "nothing to commit"
    return 0
  fi
  local summary
  summary="$(python3 - "$REPO/latest.json" <<'PY'
import json,sys
d=json.load(open(sys.argv[1]))
print("speedtest: ping=%.1f down=%.1fMbps up=%.1fMbps" % (
    float(d.get("ping") or 0),
    float(d.get("download") or 0)/1_000_000,
    float(d.get("upload") or 0)/1_000_000,
))
PY
)"
  if ! git commit -m "$summary"; then
    record_failure "git commit failed"
    return 1
  fi
  if ! git push -u origin HEAD; then
    record_failure "git push failed"
    return 1
  fi
  log "pushed $summary"
}

log "speedtest loop starting pid=$$ repo=$REPO interval=${INTERVAL}s"
while :; do
  start="$(date +%s)"
  if run_one; then
    push_results || true
  fi
  elapsed=$(( $(date +%s) - start ))
  sleep_for=$(( INTERVAL - elapsed ))
  if [ "$sleep_for" -lt 5 ]; then
    sleep_for=5
  fi
  log "sleeping ${sleep_for}s (run took ${elapsed}s)"
  sleep "$sleep_for"
done
