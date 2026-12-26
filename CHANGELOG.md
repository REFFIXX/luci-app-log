# Changelog

## v5.1.0 (2026-12-26)

### Who is scanning me

- The page opens on a new view with **one row per scanner** instead of one row
  per packet: who it is, what it did, which services it tried, and when.
- Four kinds of scanner: **Port scan** (4 or more ports within 10 minutes),
  **Slow scan** (the same over a longer time), **Hammering** (10 or more tries
  on fewer ports) and **Network sweep** (3 or more addresses of one /24 or /48).
- One-off knocks are counted, not listed. A TCP connection that repeats itself
  counts as one try.
- Known research scanners such as Censys and Shadowserver are marked by network
  name and can be hidden. UDP-only scanners are marked, because the sender of a
  UDP packet can be forged.
- In probe mode, visitors of a port with an exposed-service label are not
  scanners. A scanner that also reached such a port is marked.
- The router does the work over the newest 20,000 stored events, including the
  daily files when disk history is on.
- `log-viewer-query --scanners` prints the same list as JSON.

### Changed

- The event list is on the **All events** tab. Links with filters still open it.
- The scanner view replaces **Scan / burst signals** under Insights, which
  counted loaded events without a time limit.

## v5.0.2 (2026-12-26)

Fixes for the page itself, found by running it in a browser with LuCI's own
code and standard theme. No router script or configuration file changed.

### Controls

- **WAN watch settings** could not be saved. The port list opened empty, so
  saving answered "Add at least one port to the watch list".
- **Copy latest log line** in the source panel was always disabled.
- The check boxes in **Copy labels from port forwards** were all locked, and
  forwards without a usable port were ticked.
- Router history opened from a source did not show which source it was
  filtered to, so the filter could not be removed.

LuCI writes `false` as an attribute value, which a browser reads as "on". The
test double for LuCI's `E()` now does the same.

### Appearance

- The page title was dark on dark in light mode, and its header stayed on top
  of the content while scrolling.
- Secondary text was nearly invisible in dark mode. Verdict and port colours
  are brighter there too.
- Router history uses the width of the window. Its filters no longer overlap,
  and events no longer run underneath the page buttons.
- On a phone, source addresses are no longer cut off, and router history shows
  events as cards.
- The help text for service labels describes what they do: they apply to
  probe mode.

## v5.0.1 (2026-12-26)

Fixes for problems that only show on a real router. The test suite ran against
GNU tools; OpenWrt's BusyBox has no `flock -w`,
`find -delete`, `sort -k`, `stat` or `timeout`.

### Installer

- The installer and the package metadata pointed at the repository's previous
  owner name. It only worked through GitHub's rename redirect, which ends as
  soon as someone else registers that name. They now use `REFFIXX/luci-app-log`.

### Router history

- Persistent disk history never wrote a file and **Clear router history** always
  answered "history is busy", because every lock attempt used `flock -w`.
- Clearing the history and the retention limit in days never deleted a daily
  file, because they used `find -delete`.
- The lock is released after each flush. The collector would have kept it.
- Stopping or reconfiguring the service takes effect at once and saves buffered
  lines. The collector used to ignore SIGTERM and leave its `logread` running.
- An unavailable history directory no longer stops the memory ring.
- A ring above 3,000 lines was counted twice against the daily files.
- "Last 24 hours", 7 and 30 days filter by event time instead of by file.
- Sorting by source or port returned no usable result on a router, because
  BusyBox `sort` has no keys. Events with the same key are listed newest first.
- The pager stops at the last page the router can serve. Past 20,000 events it
  used to show the first page again.

### WAN watch

- A port taken off the watch list stayed active until a reboot, because a
  firewall reload keeps the contents of a named set.

### Page

- An event present in both the live log and the router ring was listed and
  counted twice, because the two sources format the line differently.
- Adding a port from an event switched off other-port sampling and switched IPv6
  back on. Exporting settings changed both flags the same way.
- Country and ASN cover every loaded source, looked up in batches of 120.
  Only the newest 60 events were considered.
- GeoIP database age and size are reported again. Updating the databases also
  refreshes addresses the browser had remembered.
- A relative time window keeps moving when no new line arrives.
- New: **Search router history** in the source panel opens the stored events of
  that address.

### Performance

- Filtered history queries no longer build a regular expression per field.
- The WAN watch leaves the firewall alone at boot and on a WAN reconnect when
  its rules are already active, and saving settings reloads it once, not twice.
- The router ring is parsed only when it changed, and the GeoIP browser cache is
  written once per batch.

### Release pipeline

- Packages are built only after the full validation has passed.

## v5.0.0 (2026-12-17)

History you can page, and GeoIP for the IPv6 the watcher already logs.

### History query

- The dedupe window forgot the line it had just accepted once a history passed
  3,000 unique lines, then counted that line again when the memory ring repeated
  the tail of the daily file. The slot is evicted before it is overwritten.
- Sorting by source or port kept the oldest 2,000 matches and the page called
  them the newest. The sort window is now a ring of the most recent 2,000, and
  the reported total is written with a portable `print` redirection.
- Router history can filter **Probes** and **ICMP**, which the query already
  understood and the dialog did not offer.

### GeoIP

- A global IPv6 address was treated as private, so it never received a country,
  an ASN, a scan signal, or an AbuseIPDB link. Link-local, unique-local,
  loopback, multicast and IPv4-mapped private addresses still skip the lookup.

### Page

- The "Known ports" chip now includes probes, matching the filter it applies.
- The history toolbar is a seven-column grid, one column per control.
- On a phone, a long address scrolls inside its card instead of widening the page.
- Font weights are multiples of 100, so the browser keeps them.

## v4.0.5 (2026-11-06)

### Table layout

- Destination IP addresses no longer wrap at the last octet. The theme rewrite
  in 4.0.0 dropped the `nowrap` rules for the destination column, so
  `overflow-wrap: break-word` split `5.103.97.94` into `5.103.97.9` and `4`.
- Source addresses, ports and the timestamp are now atomic as well; those cells
  use `overflow-wrap: normal`.
- The mobile card layout no longer re-enables wrapping for the destination.
- A regression test checks the rules, and the table was verified with a rendered
  sample before release.

## v4.0.4 (2026-11-06)

### GeoIP parser

The page fed a whole newline-delimited batch to `JSON.parse`. As soon as the
databases were present and a batch contained more than one address, it threw

```
Unexpected non-whitespace character after JSON at position 129 (line 2 column 1)
```

every address was cached as a miss, and the table showed **GeoIP unavailable**
on every row. Detection used `text.startsWith('{')`, which is true for every
NDJSON line.

- Parse the batch one line at a time and accept both shapes: the current
  one-object-per-address output and the 3.x single object keyed by address.
- Keep `error` records so the page can explain them.
- New unit tests cover NDJSON, the 3.x payload, error records and garbage; the
  "whole batch" case is an explicit regression test.

## v4.0.3 (2026-11-06)

### GeoIP diagnostics

- `flint4-geoip --status` now performs one real lookup against the country
  database and reports a `reason`: `no database`, `mmdblookup missing` or
  `database unreadable`. A truncated file is no longer reported as available.
- A lookup without a database or without `mmdblookup` returns an explicit
  `{"error":"no database"}` / `{"error":"no mmdblookup"}` record instead of an
  empty object, so the page can explain itself.
- The GeoIP banner uses that reason (`GeoIP off · no database`, …) and points at
  the update button.
- Shell tests cover missing, corrupt and unreadable database states, and each
  test case now starts from a clean environment.

## v4.0.2 (2026-11-06)

### GeoIP

- The lookup wrapper no longer `exec`s the native helper blindly. It captures
  the helper's output and falls back to `mmdblookup(1)` when the helper produces
  nothing, so a broken or missing `/usr/libexec/log-viewer-geoip` no longer turns
  every lookup into a silent miss.
- The page now says **GeoIP off** and shows a banner with an update button when
  no databases are installed, instead of printing "unavailable" on every row.
- Lookup failures are reported once with the actual reason ("no database",
  "invalid ip", …) instead of being cached as empty results.
- After a successful update the miss cache is cleared and the table is enriched
  immediately; previously it kept empty entries for up to five minutes and only
  refreshed on the next tick.

### Tests

- New CI job compiles the helper against the real libmaxminddb, downloads
  MaxMind's public test databases, and asserts that `2.125.160.216` resolves to
  `GB`, both through the native helper and through the `mmdblookup` fallback.

## v4.0.1 (2026-11-06)

GeoIP updates were broken on a default 4.0.0 install. Two shell bugs made the
updater exit before it printed anything, and the page then reported success
because cgi-io answers 200 even for a failed command.

### Fixed

- **GeoIP updater aborted silently.** `load_uci()` ended with
  `[ -n "$v" ] && VAR="$v"`. With the shipped empty `sha256_country` and
  `sha256_asn` options the function returned 1, and `set -e` exited the script.
  Every branch is now an explicit `if`, and the function returns 0.
- **Stderr was swallowed.** `exec 9>"$LOCK" 2>/dev/null` applies its
  redirections to the whole shell, so the updater (and the history collector)
  lost every error message. The lock no longer redirects stderr.
- **The page claimed success for failed writes.** cgi-io always returns
  `200 OK` for cgi-exec, so the promise resolving means nothing. Settings
  saves, history changes, clearing history, re-applying rules and GeoIP updates
  now verify the JSON/status the script produced and surface the failure.
- **The installer hid the reason.** It now prints the updater's own output and
  the status file when a GeoIP refresh fails.
- `flint4-geoip` had the same `set -e` pattern when the `geoip` UCI section was
  missing; it now works on a half-migrated configuration.
- The 3.x history-section migration used the same pattern for empty options.

### Tests

- The GeoIP updater is now executed by the shell suite: empty checksum
  defaults, a failed download, a checksum-pin mismatch, and a lookup on a
  router without a `geoip` section. These tests fail on 4.0.0.

## v4.0.0 (2026-11-06)

The "confirmed verdicts" release. The watcher moved from iptables to native
nftables, and the page now distinguishes a packet the firewall really dropped
from a probe whose verdict was never observed.

### Verdicts

- Emit `INFRA_PORT_BLOCK` from fw4 chain-post includes on `input_<zone>` and
  `forward_<zone>`. The rule sits after every allow rule and before the zone
  policy, so a **Blocked** row is a fact, not an inference. Default mode.
- Keep raw-prerouting logging as an opt-in **probe** mode. Its rows are labelled
  **Probe** and the page, the details panel and the status line all state that
  the verdict was not observed.
- Show the verdict source in event details ("Confirmed by the firewall" vs
  "Not observed (probe mode)").
- Restore explicit accept logs as **Allowed**; drop the old heuristic that
  treated any allow/forward label as proof.

### Watcher

- Rewrite `/usr/sbin/infra-port-watch` on nftables: no iptables, no
  `iptables-mod-hashlimit`, no xtables compatibility shim.
- Per-source meters replace hashlimit; IPv6 is logged alongside IPv4.
- Verdict includes are picked up by fw4 automatically and survive fw4 reloads.
  A generated ruleset is validated with `nft -c` and with the rendered firewall
  before anything is applied; a bad file is rolled back.
- Remove 3.x iptables chains on upgrade.
- Add **Re-apply rules** for the case where `fw4 flush`/`firewall stop` removed
  every table.

### History

- Stop duplicating the persisted tail on every restart: the collector resumes
  after the last persisted line and only rebuilds the ring after a reboot.
- Configurable ring size (100–5000 lines) in the UI.
- `flock` around every writer, a PID file for the collector, and a throttle on
  directory pruning.
- Rewrite `/usr/sbin/log-viewer-query` as a streaming pass: no more full copies
  of the history in `/tmp` (a 32 MB history needed ~128 MB of RAM before).
- Fix `--source` matching `MACSRC=` and fix `--search` mangling backslashes.
- Add `--days` for age-bounded searches and report when a source/port sort only
  covered the most recent 2,000 matches.
- Move the shipped section from `log-viewer.main` to `log-viewer.history` and
  migrate it automatically.

### GeoIP

- Add `log-viewer-geoip`, a small C helper that keeps both databases mapped and
  answers a whole batch in one process. The shell implementation remains as a
  fallback.
- Emit newline-delimited JSON; the page also still reads a 3.x object payload.
- Serialise updates with a lock, check free space, support checksum pins and a
  configurable database directory/mirror, and validate downloads with
  `mmdblookup` before replacing anything.

### UI

- Inherit the active LuCI theme through its CSS variables instead of forcing a
  hard-coded palette; light, dark and legacy themes all work.
- Card layout below 760 px so the page is usable on a phone.
- Mirror filters into the URL and add **Copy view link**.
- Add `port:`, `country:`, `asn:`, `proto:`, `verdict:`, `src:` and `after:`
  search tokens.
- Add a history age filter, "Re-apply rules", and the new mode/zone/IPv6 fields.
- Move the stylesheet out of the view into `log-viewer/firewall.css`.

### Security and packaging

- Split the ACL: read-only access keeps the menu entry, while settings, history
  retention, GeoIP updates and destructive actions require
  `luci-app-log-viewer-admin`. The collector no longer grants every subcommand
  to the read group.
- Bound reverse DNS with `timeout` and validate the address properly.
- Single-source the version in `VERSION`; the Makefile, installer and tests read
  it.
- Add `.gitattributes` (LF for scripts), ShellCheck and a 93-case shell
  integration suite, plus `dash -n` and C syntax checks to CI.
- Build the GeoIP helper in the package and drop `PKGARCH:=all`.

### Fixes

- Persistent history no longer grows on every service restart.
- The shipped `log-viewer` conffile is now actually read.
- `install.sh` no longer misses the log-viewer configuration.
- `uninstall.sh` removes generated nftables includes and the watch table.

## v3.3.5 (2026-11-01)
