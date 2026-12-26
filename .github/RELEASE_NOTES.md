# luci-app-log v5.0.2

A fix release for the page, for OpenWrt 25.12. Recommended for everyone on v5.0.1 or v5.0.0.

## Fixed

- **WAN watch settings can be saved again.** The port list opened empty, so saving always failed.
- **Readable in light and dark mode.** The title was unreadable in light mode and small text was nearly invisible in dark mode.
- **Router history** uses the full window, its filters and buttons no longer overlap, and you can see and remove the source it is filtered to.
- **On a phone**, addresses are no longer cut off and router history shows events as cards.
- **Copy latest log line** and the check boxes in **Copy labels from port forwards** work.

## Check your ports

If you used **Add missing default ports** and saved in an earlier version, any ports you had added yourself were removed from the watch list. Open **Settings → WAN watch settings** and add them again.

## Upgrading

```sh
uclient-fetch -qO- https://raw.githubusercontent.com/REFFIXX/luci-app-log/main/install-online.sh | sh
```

Then **hard-refresh the page** (Ctrl+F5 / Cmd+Shift+R) so the browser picks up the new script and stylesheet.

Coming from v5.0.0 or earlier? Read the [v5.0.1 notes](https://github.com/REFFIXX/luci-app-log/releases/tag/v5.0.1) too: daily history files older than your retention setting are deleted, and event totals will be lower.

Settings, ports, WAN zone and history are kept. Help is in the [wiki](https://github.com/REFFIXX/luci-app-log/wiki). GeoLite2 databases are not in the APK and are subject to the [MaxMind EULA](https://www.maxmind.com/en/geolite2/eula).
