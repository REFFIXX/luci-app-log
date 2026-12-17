<p align="center"><img src="docs/banner.svg" alt="Firewall Log — confirmed WAN verdicts for OpenWrt 25.12" width="100%"></p>

<h1 align="center">Firewall Log</h1>

<p align="center">
  A LuCI page for OpenWrt that shows <strong>what the firewall actually did</strong> with inbound WAN traffic,
  enriched with country and ASN data that never leaves the router.
</p>

<p align="center">
  <a href="https://github.com/REFFIXX/luci-app-log/releases/latest"><img alt="Release" src="https://img.shields.io/badge/release-v5.0.0-22d3ee?style=flat-square"></a>
  <img alt="OpenWrt" src="https://img.shields.io/badge/OpenWrt-25.12-00b5e2?style=flat-square">
  <img alt="Package" src="https://img.shields.io/badge/package-apk-0ea5e9?style=flat-square">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-34d399?style=flat-square">
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#upgrade">Upgrade</a> ·
  <a href="#using-the-page">Using the page</a> ·
  <a href="#troubleshooting">Troubleshooting</a>
</p>

---

## Why

Every OpenWrt router already logs dropped packets, but reading `logread` is miserable: the lines are noisy, the ring buffer is small, and "was that blocked?" is guesswork. Firewall Log turns the firewall's own verdict into a table you can sort, filter, and keep.

- **Confirmed verdicts.** In the default mode the log rule is injected into fw4's `input_wan` / `forward_wan` chains after every allow rule. If a row says **Blocked**, the firewall evaluated that packet and the zone policy dropped it.
- **Probe mode when you want visibility.** A native nftables raw-prerouting watcher can log every probe to your watch list, including ports behind a forward. Those rows are marked **Probe**, and the page says the verdict was not observed.
- **No cloud lookup for country or ASN.** Both come from a local GeoLite2 database, for global IPv4 and global IPv6. Link-local and unique-local addresses are skipped. The only optional external link is AbuseIPDB, off by default.
- **History that stays on the router.** A 500-line ring in RAM survives page reloads. Optional daily files on a mounted disk survive reboots. The page searches that history in pages, so a large log never has to load into the browser.

## Features

| | |
| --- | --- |
| **Verdicts** | Confirmed drops, probes marked unverified, other-port samples, explicit accept logs |
| **Families** | IPv4 and IPv6 in both modes. TCP SYN and UDP, plus explicit drop and allow lines |
| **GeoIP** | Local GeoLite2 Country and ASN. One process for a batch. Global IPv6 included. Seven-day browser cache. Optional checksum pins |
| **History** | RAM ring of 100–5000 lines. Optional daily files with day and size retention. Server-side filter, sort, and paging. Probe and ICMP filters. Source and port sorts cover the newest 2,000 matches |
| **Filtering** | Verdict, protocol, time window, country, ASN, port, source IP, free text, and a `key:value` search |
| **Sharing** | Every filter is mirrored into the URL. **Copy view link** bookmarks the view |
| **Files** | CSV of the filtered view or everything loaded. Settings export and import, for this browser and for the router |
| **UI** | Follows the active LuCI theme, light or dark. Cards on a phone. Long addresses scroll inside the card |
| **Safety** | Separate read and admin ACL groups. Router writes go through a helper that checks them. `flock` around state |

## Install

The published packages are **APKs for OpenWrt 25.12 on aarch64** (MediaTek Filogic, including the Flint 4). The installer refuses anything else, including IPK/opkg and other architectures.

Run the commands below **on the router, as root**. The router needs a path to GitHub.

### One command

This is the path to use on a supported router.

```sh
uclient-fetch -qO- https://raw.githubusercontent.com/REFFIXX/luci-app-log/main/install-online.sh | sh
```

The script does the checks for you:

1. Confirms OpenWrt 25.12, or a `mediatek/filogic` snapshot, and an `aarch64_cortex-a53` APK architecture.
2. Downloads `luci-app-log-viewer` and `libmaxminddb` for 25.12.
3. Verifies both against `SHA256SUMS` before it installs either one.
4. Upgrades an older copy in place. Saved ports, the WAN zone, and `/etc/config/infra-port-watch` stay.
5. Downloads the local GeoLite2 country and ASN databases.
6. Restarts `rpcd` so the menu entry and the ACL are visible.

When it finishes it prints `Done. Open Status -> Firewall Log in LuCI.`

Then:

1. If **Status → Firewall Log** is missing, log out of LuCI and back in.
2. Hard-refresh the page (Ctrl+F5, or Cmd+Shift+R) so the browser loads the new script and stylesheet.
3. A banner on the page means the GeoIP databases are not ready yet. Use **Settings → Files → Update GeoIP databases**, or run `/usr/bin/flint4-geoip-update` again.

Running the same command later upgrades the package. It does not wipe your watch list.

### Download the packages yourself

Use this when you want to inspect the files before `apk add`. Stay in one directory so the checksum file can see the APKs. OpenWrt ships `uclient-fetch`; use that if `wget` is not installed.

```sh
cd /tmp
uclient-fetch -O reffix-libmaxminddb-openwrt-25.12.apk \
  https://github.com/REFFIXX/luci-app-log/releases/download/v5.0.0/reffix-libmaxminddb-openwrt-25.12.apk
uclient-fetch -O reffix-luci-app-log-viewer-openwrt-25.12.apk \
  https://github.com/REFFIXX/luci-app-log/releases/download/v5.0.0/reffix-luci-app-log-viewer-openwrt-25.12.apk
uclient-fetch -O SHA256SUMS-openwrt-25.12.txt \
  https://github.com/REFFIXX/luci-app-log/releases/download/v5.0.0/SHA256SUMS-openwrt-25.12.txt
sha256sum -c SHA256SUMS-openwrt-25.12.txt
apk add --allow-untrusted \
  ./reffix-libmaxminddb-openwrt-25.12.apk \
  ./reffix-luci-app-log-viewer-openwrt-25.12.apk
/usr/bin/flint4-geoip-update
```

`--allow-untrusted` is required because the APKs are not signed with the OpenWrt build key. The checksum file is the check. If `sha256sum` reports a mismatch, do not install the files.

Current assets are on the [v5.0.0 release](https://github.com/REFFIXX/luci-app-log/releases/tag/v5.0.0). After a future release, take the three files from [Releases](https://github.com/REFFIXX/luci-app-log/releases/latest) and keep their names: the checksum file looks for those exact filenames.

Log in again if the menu is missing, and hard-refresh the page.

### Copy a checkout onto the router

`install.sh` copies this repository onto a router that is already running LuCI. It does not build the C helper, so GeoIP lookups use `mmdblookup` until you install the APK. Files it replaces are copied to `/root/reffix-log-viewer-backup-<date>` first. Existing `/etc/config` files are left alone.

```sh
sh install.sh
apk add libmaxminddb
/usr/bin/flint4-geoip-update
```

To take that overlay off again:

```sh
sh uninstall.sh
```

That stops the watch, removes the generated nftables includes, and leaves `/etc/config/log-viewer`, `/etc/config/infra-port-watch`, and the GeoIP databases in place.

### Build the APK

The release build is two feed packages: `packaging/libmaxminddb`, and this directory as `luci-app-log-viewer` (it needs `Makefile`, `htdocs/`, `root/`, `src/`, and `VERSION` side by side). From an OpenWrt 25.12 SDK, with both directories in a feed:

```sh
make package/libmaxminddb/compile V=s
make package/luci-app-log-viewer/compile V=s
```

`luci-app-log-viewer` links `src/log-viewer-geoip.c` against `libmaxminddb`. Everything else in the package is scripts and assets.

## Upgrade

**From 4.x.** Run the one-command installer again, or install the new APK over the old one. Then hard-refresh the page. Ports, the WAN zone, history, and GeoIP settings are kept. v5.0.0 does not change the config files.

**From 3.x.** The same installer is enough. On first start the package runs `/usr/sbin/log-viewer-migrate`, which:

- moves `log-viewer.main` (the old section nothing read) to `log-viewer.history` and keeps its values
- adds `ring`, `geoip`, `mode`, `wan_zone`, and `ipv6` without touching your ports or WAN device
- removes the iptables rules the 3.x watcher installed
- keeps `/etc/config/infra-port-watch`, the history directory, and the saved ports

`postinst` restarts the watcher, so the new nftables rules replace the old ones.

Settings, history retention, and GeoIP updates require the `luci-app-log-viewer-admin` group. `root` has it. A non-root account that could change settings in 3.x needs that group under **LuCI → System → Administration**.

## Remove

```sh
apk del luci-app-log-viewer
```

That stops both services and deletes the generated nftables includes. The GeoIP databases stay, so another install does not have to download them again. Remove `libmaxminddb` only when nothing else on the router links it.

## How the verdict is decided

```
                    ┌──────────────────────────────┐
   WAN packet ─────▶│ fw4: input_wan / forward_wan │
                    │  user allow rules            │──accept──▶ no row (it was allowed)
                    │  ct status dnat accept       │
                    │  ── chain-post include ──────│──▶ log "INFRA_PORT_BLOCK"  (confirmed)
                    │  zone policy drop/reject     │
                    └──────────────────────────────┘
```

| Mode | Rule location | A row means | Requires |
| --- | --- | --- | --- |
| `verdict` (default) | `/usr/share/nftables.d/chain-post/input_<zone>/` and `forward_<zone>/` | The packet survived every allow rule and the zone policy drops it | fw4, and the zone name used in **Network → Firewall** |
| `probe` | its own `inet` table, `prerouting` hook, priority `raw` | Somebody tried that port. The verdict was not observed | the WAN device name |

Two consequences:

- A forwarded port that is **accepted** produces no row. `ct status dnat accept` returns before the include runs. You see blocked traffic, not a copy of every connection.
- Probe mode logs before filtering, so a probe to a port that is actually allowed still appears. That is why those rows are labelled **Probe**.

## Configuration

Change these in the page under **Settings**. The files below are the same data.

### `/etc/config/infra-port-watch`

| Option | Default | Meaning |
| --- | --- | --- |
| `enabled` | `1` | Install the watch rules |
| `mode` | `verdict` | `verdict` logs confirmed drops. `probe` logs every probe before filtering |
| `wan_zone` | `wan` | Firewall zone whose `input_` and `forward_` chains are watched |
| `wan_interface` | `auto` | Device for probe mode. `auto` uses the WAN `l3_device` from ubus |
| `ipv6` | `1` | Include IPv6 rules |
| `log_other_ports` | `0` | Also sample ports outside the list, at a low rate |
| `ports` | see the file | Ports to log, up to 256 |

### `/etc/config/log-viewer`

| Option | Default | Meaning |
| --- | --- | --- |
| `history.enabled` | `0` | Write daily firewall files to `history.directory` |
| `history.directory` | `/srv/log-viewer` | Must be under `/srv`, `/mnt`, `/media`, `/etc/log-viewer`, or `/tmp` |
| `history.days` | `7` | Delete daily files older than this |
| `history.max_mb` | `32` | Remove the oldest files once the directory passes this size |
| `history.ring` | `500` | Lines kept in RAM (100–5000). Survives a page reload, not a reboot |
| `geoip.directory` | `/usr/share/GeoIP` | Where the `.mmdb` files live. Point it at USB to spare flash |
| `geoip.url` | `https://github.com/P3TERX/GeoLite.mmdb/raw/download` | Base URL for the updater |
| `geoip.sha256_country` / `sha256_asn` | empty | Optional checksum pins. A mismatch aborts the update |

The same actions from SSH:

```sh
/usr/sbin/log-viewer-history status
/usr/sbin/log-viewer-history configure 1 /mnt/usb/logs 30 128 1000
/usr/sbin/log-viewer-query --verdict blocked --limit 50 --sort time --order desc
/usr/bin/flint4-geoip --batch 203.0.113.7 2001:4860:4860::8888
/usr/bin/flint4-geoip-update --status
```

`log-viewer-query` also accepts `--verdict probe`, `--protocol icmp`, and `--sort source` or `--sort port`. A source or port sort that covers more than 2,000 matches says so: it sorted the newest 2,000 and still reports the full count.

## Using the page

- **Stats** count matching events, confirmed blocks, probes, exposed-service hits, and explicit accepts.
- **Chips** filter by verdict, country, ASN, and port. They stack with the toolbar. **Known ports** counts blocked, probe, exposed, and allowed rows, which is what that filter shows.
- **Search** understands `port:22`, `country:cn`, `asn:telekom`, `proto:udp`, `proto:icmp`, `verdict:blocked`, `verdict:probe`, `src:203.0.113.9`, and `after:1h`, next to free text. A token it does not understand stays free text.
- **Click a source IP** for the drawer: events in view, ports, first and last seen, reverse DNS, copy actions, and **watch this port**.
- **Router history** (Settings → History) pages through the ring and the daily files. Filter there by probe or ICMP as well as blocked, other, and allowed. Sorting and paging happen on the router.
- **GeoIP status** shows the age of the databases. **Update GeoIP databases** downloads them, checks them, and applies them, with progress on the page.
- **AbuseIPDB links** are off by default. Turning them on is the only action that shares an IP with a third party, and the page says so.

## Privacy

- Country and ASN are computed on the router from local files.
- Reverse DNS uses the router's configured resolver only.
- Browser history, if you turn it on, lives in IndexedDB on the machine you browse from.
- There is no telemetry and no external asset host. The flags are bundled SVGs.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| The installer stops immediately | It only accepts OpenWrt 25.12, or a Filogic snapshot, with an aarch64 APK. `cat /etc/openwrt_release` and `cat /etc/apk/arch` show what it saw |
| **Status → Firewall Log** is missing | Log out and back in. `rpcd` was restarted so the new ACL applies |
| The page looks like the previous version | Hard-refresh (Ctrl+F5 or Cmd+Shift+R) |
| No rows at all | Settings → WAN watch: mode `verdict`, and the zone name exactly as in **Network → Firewall**. `nft list chain inet fw4 input_wan \| grep INFRA_PORT_BLOCK` |
| "Enabled · rules not detected" | **Re-apply rules** in WAN watch. `fw4 flush` removes the includes |
| Probe mode logs nothing | The WAN device must match `IN=`. Use `auto`, or the name `logread -f` shows while you connect |
| GeoIP column is empty | `flint4-geoip --status`, then `flint4-geoip-update`. The last updater message is in `/tmp/log-viewer/geoip-update.status`. A link-local or unique-local address is left blank on purpose |
| History does not grow | `log-viewer-history status`. The directory has to be mounted and writable. Internal flash is a poor place for it |
| It worked until a firewall change | fw4 keeps the includes across a reload. `fw4 flush` and `firewall stop` delete every table. Re-apply, or reboot |

Logs: `logread | grep -E 'INFRA_PORT|log-viewer'` and `logread | grep infra-port-watch`.

## Development

```sh
node --check htdocs/luci-static/resources/view/log-viewer/firewall.js
node --test tests/*.test.cjs
sh tests/shell-tests.sh
```

The shell suite uses the stand-ins in `tests/support/` for uci, nft, fw4, and mmdblookup. `tests/stub/` compiles the C helper without a real database. CI runs those commands, plus `dash -n`, ShellCheck, JSON validation, and `nft -c` on the generated rulesets.

## License

MIT. This is a fork of [gSpotx2f/luci-app-log](https://github.com/gSpotx2f/luci-app-log); the original application is MIT-licensed. Country flag SVGs are from [flag-icons](https://github.com/lipis/flag-icons) (MIT). GeoLite2 data is subject to the [MaxMind GeoLite2 EULA](https://www.maxmind.com/en/geolite2/eula).
