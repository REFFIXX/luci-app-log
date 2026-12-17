# luci-app-log v5.0.0

OpenWrt 25.12 release. The package name remains `luci-app-log-viewer`.

## What changed

Router history stays accurate once it grows, and global IPv6 addresses get the same local GeoIP treatment as IPv4.

- A repeated firewall line is counted once, including the overlap between the daily files and the memory ring after 3,000 unique lines.
- Sorting stored events by source or port uses the most recent 2,000 matches. The page already described that window; the query was keeping the oldest 2,000.
- Router history can filter probes and ICMP.
- Global IPv6 sources are enriched from the local GeoLite2 databases. Link-local and unique-local addresses are still skipped.
- The known-port count includes probes. Long addresses scroll inside the phone card. Font weights are values a browser will actually apply.

## Upgrading

```sh
uclient-fetch -qO- https://raw.githubusercontent.com/softstaticx/luci-app-log/main/install-online.sh | sh
```

Then **hard-refresh the page** (Ctrl+F5 / Cmd+Shift+R) so the browser picks up the new script and stylesheet.

No configuration changes. Settings, ports, WAN zone and history are preserved.

GeoLite2 databases are not in the APK. See the README for the MaxMind EULA.
