# R510 Speedtest Results

Continuous `speedtest-cli` measurements from this host, recorded every 5 minutes.

| File | Description |
| --- | --- |
| `results.csv` | Append-only history (Mbps, ping, server) |
| `results.jsonl` | Full measurement payload, one object per line |
| `latest.json` | Most recent successful run |

Speeds in the CSV are megabits per second. JSON keeps the native bit/s values from `speedtest-cli`.

## R510 runtime

The `r510-speedtest` tmux session runs the collector, the local dashboard, and its Cloudflare Tunnel. The dashboard listens on loopback port 3044, matching `~/.cloudflared/r510-speedtest.yml`. It serves only the dashboard and sanitized JSON endpoints; the client's IP is omitted from new measurements and dashboard responses. The results repository remains the durable history.
