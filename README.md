# R510 Speedtest Results

Continuous `speedtest-cli` measurements from this host, recorded every 5 minutes.

| File | Description |
| --- | --- |
| `results.csv` | Append-only history (Mbps, ping, server) |
| `results.jsonl` | Full `speedtest-cli --json` payload, one object per line |
| `latest.json` | Most recent successful run |

Speeds in the CSV are megabits per second. JSON keeps the native bit/s values from `speedtest-cli`.
