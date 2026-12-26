# luci-app-log v5.0.1

OpenWrt 25.12 bug-fix release. The package name remains `luci-app-log-viewer`.

## What changed

Several router-side features only worked with the GNU tools used in testing, not with OpenWrt's BusyBox. They are now checked against an OpenWrt 25.12 root filesystem.

- **Persistent disk history works.** It never wrote a file before, and **Clear router history** always reported "history is busy". The retention limit in days now works too: daily files older than your setting (7 days by default) are removed after the upgrade.
- **Events are no longer counted twice** when they are in both the live log and the router ring. Expect lower totals than in v5.0.0.
- **Adding a port from an event keeps your settings.** It used to switch off other-port sampling and switch IPv6 back on. If you used that button, check **WAN watch settings** once.
- **The installer uses this repository directly** instead of a redirect from its previous owner name. Use the command below and discard older copies.
- **Removing a port from the watch list takes effect** when you save, not after a reboot.
- Sorting the router history by source or port works.
- "Last 24 hours" in the router history means 24 hours, and large histories page correctly.
- Country and ASN cover every loaded source, and database age is shown again.
- Fewer firewall reloads: none at boot or on a WAN reconnect when the rules are already active.
- New: **Search router history** in the source panel.

## Upgrading

```sh
uclient-fetch -qO- https://raw.githubusercontent.com/REFFIXX/luci-app-log/main/install-online.sh | sh
```

Then **hard-refresh the page** (Ctrl+F5 / Cmd+Shift+R) so the browser picks up the new script and stylesheet.

No configuration changes. Settings, ports, WAN zone and history are preserved.

GeoLite2 databases are not in the APK. See the README for the MaxMind EULA.
