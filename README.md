<p align="center">
  <a href="https://github.com/REFFIXX/luci-app-log/releases/latest"><img src="docs/banner.svg" width="100%" alt="Firewall Log. See who is knocking on your router. For OpenWrt 25.12."></a>
</p>

<p align="center">
  <b>One row per scanner: who it is, which services it tried, and whether it was blocked.</b><br>
  A LuCI page for OpenWrt 25.12. Country and network names are looked up on the router itself.
</p>

<p align="center">
  <a href="https://github.com/REFFIXX/luci-app-log/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/REFFIXX/luci-app-log?style=flat-square&color=22d3ee&label=release"></a>
  <a href="https://github.com/REFFIXX/luci-app-log/actions/workflows/validate.yml"><img alt="Tests" src="https://img.shields.io/github/actions/workflow/status/REFFIXX/luci-app-log/validate.yml?branch=main&style=flat-square&label=tests"></a>
  <img alt="OpenWrt 25.12" src="https://img.shields.io/badge/OpenWrt-25.12-00b5e2?style=flat-square">
  <img alt="aarch64 APK" src="https://img.shields.io/badge/package-aarch64%20apk-0ea5e9?style=flat-square">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-34d399?style=flat-square"></a>
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#upgrade">Upgrade</a> ·
  <a href="#what-you-get">Features</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="https://github.com/REFFIXX/luci-app-log/wiki"><strong>Wiki</strong></a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

<p align="center"><img src="docs/screenshots/scanners.png" alt="Who is scanning me: one row per scanner with country, network, kind of scan, ports tried and time" width="100%"></p>
<p align="center"><sub>The real page in LuCI's standard dark theme. The events, addresses and network names are made up.</sub></p>

## Install

You need **OpenWrt 25.12** on an **aarch64_cortex-a53** router, such as the Flint 4 and other MediaTek Filogic devices. Run this on the router as root:

```sh
uclient-fetch -qO- https://raw.githubusercontent.com/REFFIXX/luci-app-log/main/install-online.sh | sh
```

Then open **Status → Firewall Log**. If the menu entry is missing, log out of LuCI and back in.

The installer checks your router, verifies the packages against their SHA-256 checksums, and downloads the GeoIP databases.

Want to inspect the files first, or build them yourself? See [Installation](https://github.com/REFFIXX/luci-app-log/wiki/Installation).

## Upgrade

Run the same command again on the router:

```sh
uclient-fetch -qO- https://raw.githubusercontent.com/REFFIXX/luci-app-log/main/install-online.sh | sh
```

Then hard-refresh the page (Ctrl+F5, or Cmd+Shift+R). Your settings, ports and history are kept, and no reboot is needed. See [what's new](CHANGELOG.md).

## What you get

- **Scanners, not packets.** Port scans, slow scans, hammering and network sweeps each get one row. One-off knocks are counted, not listed.
- **Verdicts you can trust.** A **Blocked** row was logged by the firewall itself, after all your allow rules.
- **Names, not just numbers.** Country, flag and network owner for public IPv4 and IPv6 addresses, from a database on the router.
- **Fast filtering.** Click a chip, or type `port:22 country:cn after:1h`. Every view has a link you can bookmark.
- **The story behind an address.** Click a source to see its ports, first and last visit, reverse DNS and recent events.
- **Every event when you want it.** The second tab lists each packet, with a timeline and the top sources, ports and networks.
- **History on your terms.** The newest 500 events stay in memory. Turn on daily files to keep them across reboots.
- **Your data stays portable.** Export to CSV, and back up or move your settings as a file.

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/screenshots/overview.png" alt="All events: counters, filters, and a table of blocked connections with country, network, port and verdict"></td>
    <td width="50%" valign="top"><img src="docs/screenshots/source-panel.png" alt="Source panel: event count, ports, country, network, reverse DNS and recent events for one address"></td>
  </tr>
  <tr>
    <td align="center"><sub><strong>All events:</strong> every packet, with filters and search</sub></td>
    <td align="center"><sub><strong>Source panel:</strong> everything about one address</sub></td>
  </tr>
</table>

## How it works

```mermaid
flowchart TD
    A([Packet from WAN]) --> B{Allowed by a rule<br>or port forward?}
    B -- Yes --> C([Let through, no row])
    B -- No --> D[Log it as Blocked]
    D --> E([Firewall drops it])
```

The app adds one logging step at the end of the WAN zone's firewall chains. A packet only gets that far when no earlier rule handled it. The watch **only logs**: it never accepts or drops traffic itself.

By default it covers 105 commonly probed ports, over TCP and UDP, with a limit per source so a scan can't flood your log.

To see attempts on ports you have opened, switch to **probe mode**. It logs before the firewall decides, so those rows are marked **Probe** instead of Blocked. [Compare the two modes](https://github.com/REFFIXX/luci-app-log/wiki/Verdicts-and-modes).

## Privacy

There is no telemetry, and country and network lookups never leave the router. It goes online for three things:

- **Updates you start:** the packages and GeoIP databases come from GitHub.
- **Reverse DNS:** opening a source asks your router's normal DNS resolver for its name.
- **AbuseIPDB links:** off by default. Opening one shares that address with AbuseIPDB.

## Wiki

| Page | What's in it |
| --- | --- |
| [Installation](https://github.com/REFFIXX/luci-app-log/wiki/Installation) | Manual install, upgrade, removal |
| [Using the page](https://github.com/REFFIXX/luci-app-log/wiki/Using-the-page) | Scanners, filters, search, export |
| [Verdicts and modes](https://github.com/REFFIXX/luci-app-log/wiki/Verdicts-and-modes) | What each row means |
| [Configuration](https://github.com/REFFIXX/luci-app-log/wiki/Configuration) | Every setting and its default |
| [History](https://github.com/REFFIXX/luci-app-log/wiki/History) | Keep events across reboots |
| [GeoIP](https://github.com/REFFIXX/luci-app-log/wiki/GeoIP) | Updates, storage, checksums |
| [Command line](https://github.com/REFFIXX/luci-app-log/wiki/Command-line) | The same tools over SSH |
| [Troubleshooting](https://github.com/REFFIXX/luci-app-log/wiki/Troubleshooting) | Known issues and fixes |
| [Development](https://github.com/REFFIXX/luci-app-log/wiki/Development) | Tests, builds, releases |

Found a bug? [Open an issue](https://github.com/REFFIXX/luci-app-log/issues) with your OpenWrt version and what you saw. Remove your own public IP address from any log lines first.

## License

[MIT](LICENSE). A fork of [gSpotx2f/luci-app-log](https://github.com/gSpotx2f/luci-app-log), with flags from [flag-icons](https://github.com/lipis/flag-icons) (MIT). GeoLite2 data is subject to the [MaxMind GeoLite2 EULA](https://www.maxmind.com/en/geolite2/eula).
