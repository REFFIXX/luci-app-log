# luci-app-log v5.1.0

**See who is scanning you, one row per scanner.** For OpenWrt 25.12.

## New: Who is scanning me

The page now opens on a list of scanners instead of a list of packets. Each row shows the address, country and network, the services it tried, whether it was blocked, and when.

| Kind | Meaning |
| --- | --- |
| **Port scan** | 4 or more ports within 10 minutes |
| **Slow scan** | 4 or more ports, spread over a longer time |
| **Hammering** | 10 or more tries on fewer than 4 ports |
| **Network sweep** | 3 or more addresses of one network, working like one scanner |

- **No clutter.** One-off knocks are counted, not listed, and automatic resends count once.
- **Research scanners** such as Censys can be hidden.
- **Click an address** for its events, ports and reverse DNS.

The full event list is one click away on the **All events** tab. Your bookmarked filters still work.

## See further back

Memory holds the newest 500 events, which can be only a few hours. To catch slow scans over several days, raise that number or turn on daily files under **Settings → Persistent history settings**.

## Upgrading

```sh
uclient-fetch -qO- https://raw.githubusercontent.com/REFFIXX/luci-app-log/main/install-online.sh | sh
```

Then **hard-refresh the page** (Ctrl+F5 / Cmd+Shift+R). Settings, ports and history are kept.

Coming from v5.0.1 or earlier? Read the [v5.0.2 notes](https://github.com/REFFIXX/luci-app-log/releases/tag/v5.0.2) too. Help is in the [wiki](https://github.com/REFFIXX/luci-app-log/wiki). GeoLite2 databases are not in the APK and are subject to the [MaxMind EULA](https://www.maxmind.com/en/geolite2/eula).
