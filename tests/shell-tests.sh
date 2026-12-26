#!/bin/sh
# Integration tests for the shell side of luci-app-log-viewer.
#
# Runs with a plain POSIX shell (dash, busybox ash, or bash) and does not need
# a router: uci, nft, fw4 and mmdblookup are replaced by the deterministic
# stand-ins in tests/support. CI runs this file directly; run it locally before
# sending a release.
set -u

# The CDPATH= prefix is deliberate: it keeps `cd` from printing a path.
# shellcheck disable=SC1007
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SUPPORT="$ROOT/tests/support"
BASE_PATH="${PATH:-/usr/bin:/bin}"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/lv-tests.XXXXXX") || exit 1
trap 'rm -rf "$WORK"' EXIT INT TERM

PASS=0
FAIL=0
CURRENT=""

group() {
	CURRENT="$1"
	printf '\n# %s\n' "$CURRENT"
}

ok() { PASS=$((PASS + 1)); }
no() {
	FAIL=$((FAIL + 1))
	printf 'not ok - %s\n' "$1"
}

check() {
	desc="$1"
	shift
	if "$@" >/dev/null 2>&1; then ok; else no "$desc"; fi
}

has() { grep -qF -- "$2" "$1"; }
hasnt() { ! grep -qF -- "$2" "$1"; }
file_exists() { [ -e "$1" ]; }
file_missing() { [ ! -e "$1" ]; }
equals() { [ "$1" = "$2" ]; }

json_ok() {
	if command -v node >/dev/null 2>&1; then
		node -e 'const fs=require("fs");JSON.parse(fs.readFileSync(process.argv[1],"utf8"));' "$1" >/dev/null 2>&1
	else
		return 0
	fi
}

# ------------------------------------------------------------------ setup ---

new_env() {
	# Each case starts from a clean environment; PATH and exported GeoIP
	# settings from a previous group must not leak into the next one.
	unset LOG_VIEWER_GEOIP_HELPER GEOIP_DB_DIR GEOIP_UPDATE_TMP GEOIP_UPDATE_STATUS GEOIP_UPDATE_LOCK
	unset GEOIP_SHA256_COUNTRY GEOIP_SHA256_ASN FAKE_COUNTRY_FILE FAKE_ASN_FILE FAKE_FETCH_FAIL
	env_dir="$WORK/$1"
	mkdir -p "$env_dir/bin" "$env_dir/nft" "$env_dir/include" "$env_dir/data"
	: > "$env_dir/uci"
	cp "$SUPPORT/fake-uci" "$env_dir/bin/uci"
	cp "$SUPPORT/fake-nft" "$env_dir/bin/nft"
	cp "$SUPPORT/fake-fw4" "$env_dir/bin/fw4"
	cp "$SUPPORT/fake-fw4-init" "$env_dir/fw4-init"
	cp "$SUPPORT/busybox-flock" "$env_dir/bin/flock"
	chmod +x "$env_dir/bin/flock"
	chmod +x "$env_dir/bin/uci" "$env_dir/bin/nft" "$env_dir/bin/fw4" "$env_dir/fw4-init"
	export FAKE_UCI="$env_dir/uci"
	export FAKE_NFT_DIR="$env_dir/nft"
	export FAKE_FW4_INIT_LOG="$env_dir/fw4.log"
	export FAKE_NFT_INSTALLED=0
	export FAKE_NFT_REJECT=0
	export LOG_VIEWER_FUNCTIONS="$SUPPORT/functions.sh"
	export LOG_VIEWER_FIREWALL_CONFIG="$env_dir/no-firewall.conf"
	export LOG_VIEWER_INCLUDE_DIR="$env_dir/include"
	export LOG_VIEWER_FW4_INIT="$env_dir/fw4-init"
	export LOG_VIEWER_WATCH_INIT="$env_dir/fw4-init"
	export LOG_VIEWER_WATCH_BIN="$ROOT/root/usr/sbin/infra-port-watch"
	export LOG_VIEWER_TMP="$env_dir/data"
	PATH="$env_dir/bin:$BASE_PATH"
	export PATH
}

uci_set() {
	printf '%s=%s\n' "$1" "$2" >> "$FAKE_UCI"
}

watch_apply() { sh "$ROOT/root/usr/sbin/infra-port-watch" apply; }
watch_get() { sh "$ROOT/root/usr/sbin/infra-port-watch" get; }

# ------------------------------------------------------------- portability ---

group "portability: scripts only use what OpenWrt's BusyBox ships"
# These exist on a CI runner and not on the router, so a run here cannot tell.
router_uses() { grep -rnE -- "$1" "$ROOT/root" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | grep -q .; }
router_avoids() { ! router_uses "$1"; }
check "no stat(1)" router_avoids '(^|[^a-z_-])stat -'
check "no timeout(1)" router_avoids '(^|[|&;(])[[:space:]]*timeout [0-9]'
check "no flock -w" router_avoids 'flock .*-w'
check "no find -delete" router_avoids 'find .*-delete'
check "no keyed sort" router_avoids 'sort +-[a-z]*[kt]'
check "no find -exec +" router_avoids 'find .*[{][}] [+]'

# ------------------------------------------------------------------ watch ---

group "watch: probe mode generates a native nftables ruleset"
new_env probe
uci_set infra-port-watch.main.enabled 1
uci_set infra-port-watch.main.mode probe
uci_set infra-port-watch.main.wan_interface eth2
uci_set infra-port-watch.main.ipv6 1
uci_set infra-port-watch.main.log_other_ports 0
uci_set infra-port-watch.main.ports "22 80 443"
check "probe apply succeeds" watch_apply
PROBE="$FAKE_NFT_DIR/applied"
check "probe ruleset checked before apply" file_exists "$FAKE_NFT_DIR/checked"
check "probe table is inet" has "$PROBE" "table inet log_viewer_probe"
check "probe hooks raw prerouting" has "$PROBE" "hook prerouting priority raw"
check "probe matches the WAN device" has "$PROBE" 'iifname "eth2"'
check "probe uses the confirmed prefix set" has "$PROBE" "INFRA_PORT_HIT"
check "probe limits per IPv4 source" has "$PROBE" "ip saddr timeout 2m"
check "probe limits per IPv6 source" has "$PROBE" "ip6 saddr timeout 2m"
check "probe only logs TCP SYNs" has "$PROBE" "tcp flags & (fin|syn|rst|ack) == syn"
check "probe does not use iptables" hasnt "$PROBE" "iptables"
watch_get > "$env_dir/data/status.json" 2>/dev/null || true
check "probe status is valid JSON" json_ok "$env_dir/data/status.json"
check "probe status reports the mode" has "$env_dir/data/status.json" '"mode":"probe"'
check "probe status reports unknown verdicts" has "$env_dir/data/status.json" '"verdict":"unknown"'
check "probe status counts ports" has "$env_dir/data/status.json" '"port_count":3'
check "probe status does not claim installation" has "$env_dir/data/status.json" '"installed":false'

group "watch: verdict mode writes fw4 chain-post includes"
new_env verdict
uci_set infra-port-watch.main.enabled 1
uci_set infra-port-watch.main.mode verdict
uci_set infra-port-watch.main.wan_zone wan
uci_set infra-port-watch.main.wan_interface auto
uci_set infra-port-watch.main.ipv6 0
uci_set infra-port-watch.main.log_other_ports 1
uci_set infra-port-watch.main.ports "22 443"
check "verdict apply succeeds" watch_apply
SET_FILE="$env_dir/include/table-pre/10-log-viewer.nft"
IN_FILE="$env_dir/include/chain-post/input_wan/10-log-viewer.nft"
FWD_FILE="$env_dir/include/chain-post/forward_wan/10-log-viewer.nft"
check "table-pre set exists" file_exists "$SET_FILE"
check "set holds the configured ports" has "$SET_FILE" "elements = { 22, 443 }"
check "input include exists" file_exists "$IN_FILE"
check "forward include exists" file_exists "$FWD_FILE"
check "input include logs confirmed drops" has "$IN_FILE" "INFRA_PORT_BLOCK"
check "input include uses the shared set" has "$IN_FILE" "@lv_watch_ports"
check "input include is IPv4-only when IPv6 is off" hasnt "$IN_FILE" "ip6 saddr"
check "other-port sampling adds a complementary rule" has "$IN_FILE" "tcp dport != @lv_watch_ports"
check "firewall was reloaded once" has "$env_dir/fw4.log" "reload"
check "no probe table was loaded in verdict mode" file_missing "$env_dir/nft/applied"
FAKE_NFT_INSTALLED=1 watch_get > "$env_dir/data/status.json" 2>/dev/null || true
check "verdict status is valid JSON" json_ok "$env_dir/data/status.json"
check "verdict status reports the mode" has "$env_dir/data/status.json" '"mode":"verdict"'
check "verdict status reports confirmed verdicts" has "$env_dir/data/status.json" '"verdict":"confirmed"'
check "verdict status reports the zone" has "$env_dir/data/status.json" '"wan_zone":"wan"'
check "verdict status detects installed rules" has "$env_dir/data/status.json" '"installed":true'

group "watch: unchanged rules are left alone, changed ones are applied once"
new_env ensure
uci_set infra-port-watch.main.mode verdict
uci_set infra-port-watch.main.ports "22 443"
watch_ensure() { sh "$ROOT/root/usr/sbin/infra-port-watch" ensure; }
reloads() { wc -l < "$FAKE_FW4_INIT_LOG" | tr -d ' '; }
check "ensure installs missing rules" watch_ensure
check "the first ensure reloads once" equals "$(reloads)" "1"
export FAKE_NFT_INSTALLED=1
# The stand-in answers for every table; the probe table must not exist here.
export FAKE_NFT_NO_PROBE=1
check "ensure accepts active rules" watch_ensure
check "active rules cause no reload" equals "$(reloads)" "1"
check "ensure leaves no staging directory" equals "$(find "${TMPDIR:-/tmp}" -maxdepth 1 -name 'log-viewer-verdict.*' 2>/dev/null | wc -l | tr -d ' ')" "0"
uci_set infra-port-watch.main.ports "22 8443"
check "ensure applies a changed port list" watch_ensure
check "a changed list reloads once" equals "$(reloads)" "2"
check "the live port set is emptied before the reload" has "$FAKE_NFT_DIR/calls" "flush set inet fw4 lv_watch_ports"
check "the new list is written" has "$env_dir/include/table-pre/10-log-viewer.nft" "22, 8443"
uci_set infra-port-watch.main.ports "9443"
printf '#!/bin/sh\nexit 1\n' > "$env_dir/bin/fw4"
check "a failed reload is reported" sh -c "! LOG_VIEWER_FW4_INIT=/nonexistent sh '$ROOT/root/usr/sbin/infra-port-watch' ensure"
check "a failed reload refills the live port set" has "$FAKE_NFT_DIR/calls" "add element inet fw4 lv_watch_ports { 9443 }"
cp "$SUPPORT/fake-fw4" "$env_dir/bin/fw4"
check "ensure recovers after a failed reload" watch_ensure
check "recovery reloads once" equals "$(reloads)" "3"
uci_set infra-port-watch.main.enabled 0
check "ensure honours a disabled watch" watch_ensure
check "disabling reloads once" equals "$(reloads)" "4"
check "disabling removes the include" file_missing "$env_dir/include/table-pre/10-log-viewer.nft"
unset FAKE_NFT_NO_PROBE

group "watch: a rejected ruleset changes nothing"
new_env reject
uci_set infra-port-watch.main.enabled 1
uci_set infra-port-watch.main.mode probe
uci_set infra-port-watch.main.wan_interface eth2
uci_set infra-port-watch.main.ports "22"
FAKE_NFT_REJECT=1 watch_apply > "$env_dir/data/out" 2>&1
check "rejected ruleset exits non-zero" equals "$?" "1"
check "rejected ruleset explains itself" has "$env_dir/data/out" "rejected by nft"
check "rejected ruleset is never applied" file_missing "$FAKE_NFT_DIR/applied"

group "watch: disabling removes every artifact"
new_env disable
uci_set infra-port-watch.main.enabled 0
uci_set infra-port-watch.main.mode verdict
uci_set infra-port-watch.main.wan_zone wan
uci_set infra-port-watch.main.ports "22"
mkdir -p "$env_dir/include/chain-post/input_wan"
printf 'stale\n' > "$env_dir/include/chain-post/input_wan/10-log-viewer.nft"
watch_apply > "$env_dir/data/out" 2>&1
check "disabled apply succeeds" equals "$?" "0"
check "disabled apply reports disabled" has "$env_dir/data/out" "disabled"
check "disabled apply removes the include" file_missing "$env_dir/include/chain-post/input_wan/10-log-viewer.nft"

group "watch: a zone rename does not leave an orphaned include"
new_env orphan
uci_set infra-port-watch.main.enabled 1
uci_set infra-port-watch.main.mode verdict
uci_set infra-port-watch.main.wan_zone wan
uci_set infra-port-watch.main.ports "22"
watch_apply > /dev/null 2>&1
mkdir -p "$env_dir/include/chain-post/input_lan"
printf 'stale\n' > "$env_dir/include/chain-post/input_lan/10-log-viewer.nft"
uci_set infra-port-watch.main.wan_zone wan2
watch_apply > /dev/null 2>&1
check "the old zone include is gone after a rename" file_missing "$env_dir/include/chain-post/input_lan/10-log-viewer.nft"
check "the new zone include exists" file_exists "$env_dir/include/chain-post/input_wan2/10-log-viewer.nft"

group "watch: configuration writer validates and stores settings"
new_env config
sh "$ROOT/root/usr/sbin/infra-port-watch-config" set 1 verdict wan eth2 1 0 "22,80" > "$env_dir/data/out" 2>&1
writer_status=$?
if [ "$writer_status" -ne 0 ]; then
  printf 'writer exited %s\n' "$writer_status"
  sed -n '1,20p' "$env_dir/data/out"
fi
check "valid settings are accepted" equals "$writer_status" "0"
check "writer stores the mode" has "$env_dir/uci" "infra-port-watch.main.mode=verdict"
check "writer stores the zone" has "$env_dir/uci" "infra-port-watch.main.wan_zone=wan"
check "writer stores IPv6" has "$env_dir/uci" "infra-port-watch.main.ipv6=1"
check "writer stores ports" has "$env_dir/uci" "infra-port-watch.main.ports=22"
check "writer prints status JSON" json_ok "$env_dir/data/out"
sh "$ROOT/root/usr/sbin/infra-port-watch-config" set 1 verdict wan eth2 1 0 "22,99999" >/dev/null 2>&1
check "out-of-range port is rejected" equals "$?" "2"
sh "$ROOT/root/usr/sbin/infra-port-watch-config" set 1 later wan eth2 1 0 "22" >/dev/null 2>&1
check "unknown mode is rejected" equals "$?" "2"
sh "$ROOT/root/usr/sbin/infra-port-watch-config" set 1 verdict "bad zone" eth2 1 0 "22" >/dev/null 2>&1
check "invalid zone is rejected" equals "$?" "2"

# ---------------------------------------------------------------- history ---

make_logread() {
	dir="$1"
	shift
	mkdir -p "$dir/bin"
	{
		printf '#!/bin/sh\n'
		printf "cat <<'EOF'\n"
		for line in "$@"; do printf '%s\n' "$line"; done
		printf 'EOF\n'
	} > "$dir/bin/logread"
	chmod +x "$dir/bin/logread"
}

group "history: restarting does not duplicate the persisted tail"
new_env history
H="$env_dir"
make_logread "$env_dir" \
	"Oct 31 06:00:00 2026 router kernel: INFRA_PORT_HIT: IN=wan SRC=203.0.113.8 DST=192.0.2.1 PROTO=TCP DPT=22 SYN" \
	"Oct 31 06:00:01 2026 router kernel: INFRA_PORT_BLOCK: IN=wan SRC=203.0.113.9 DST=192.0.2.1 PROTO=UDP DPT=443"
export PATH="$H/bin:$PATH"
export LOG_VIEWER_RING="$H/data/events.ring"
export LOG_VIEWER_STATUS="$H/data/events.status"
export LOG_VIEWER_BUFFER="$H/data/buffer"
export LOG_VIEWER_STATE_DIR="$H/data"
export LOG_VIEWER_PERSIST=1
export LOG_VIEWER_PERSIST_TEST=1
export LOG_VIEWER_PERSIST_DIR="$H/data/persist"
export LOG_VIEWER_PERSIST_DAYS=7
export LOG_VIEWER_PERSIST_MAX_MB=8
HISTORY="$ROOT/root/usr/sbin/log-viewer-history"
sh "$HISTORY" update > "$H/data/state1.json" 2>/dev/null
sh "$HISTORY" update > "$H/data/state2.json" 2>/dev/null
COUNT=$(cat "$H/data"/persist/firewall-*.log | wc -l | tr -d ' ')
check "two runs keep two unique lines" equals "$COUNT" "2"
check "status JSON is valid after two runs" json_ok "$H/data/state2.json"
rm -f "$H/data/events.ring"
sh "$HISTORY" update > /dev/null 2>&1
COUNT=$(cat "$H/data"/persist/firewall-*.log | wc -l | tr -d ' ')
check "reboot rescan does not duplicate persisted lines" equals "$COUNT" "2"
check "ring is rebuilt after reboot" file_exists "$H/data/events.ring"
sh "$HISTORY" clear > "$H/data/cleared.json" 2>/dev/null
check "clear empties the ring" file_missing "$H/data/events.ring"
check "clear removes the daily files" equals "$(cat "$H/data"/persist/firewall-*.log 2>/dev/null | wc -w | tr -d ' ')" "0"

QUERY="$ROOT/root/usr/sbin/log-viewer-query"

group "history: a running collector persists, shares the lock and stops at once"
new_env follow
F="$env_dir"
LINE='INFRA_PORT_BLOCK: IN=wan SRC=203.0.113.9 DST=192.0.2.1 PROTO=TCP DPT=22 SYN'
cat > "$F/bin/logread" <<EOF
#!/bin/sh
# Replays two lines, then stays attached like the real \`logread -f\`.
[ "\$1" = -f ] || exit 0
echo "Thu Dec 17 09:24:43 2026 kern.warn kernel: [1.0] $LINE"
echo "Thu Dec 17 09:24:44 2026 kern.warn kernel: [2.0] $LINE"
exec sleep 30
EOF
chmod +x "$F/bin/logread"
export LOG_VIEWER_RING="$F/data/events.ring" LOG_VIEWER_STATUS="$F/data/events.status"
export LOG_VIEWER_BUFFER="$F/data/buffer" LOG_VIEWER_STATE_DIR="$F/data"
export LOG_VIEWER_PERSIST_DIR="$F/data/persist"
persisted() { cat "$F/data"/persist/firewall-*.log 2>/dev/null | wc -l | tr -d ' '; }
sh "$HISTORY" follow > /dev/null 2>&1 &
COLLECTOR=$!
sleep 1
sh "$HISTORY" status > "$F/data/status.json" 2>/dev/null
check "status flushes collected lines to disk" equals "$(persisted)" "2"
check "status counts the ring" has "$F/data/status.json" '"count":2'
sh "$HISTORY" clear > "$F/data/clear.json" 2>/dev/null
check "clear works while the collector runs" equals "$?" "0"
check "clear removes the persisted lines" equals "$(persisted)" "0"
printf '%s\n' "Thu Dec 17 09:24:45 2026 kern.warn kernel: [3.0] $LINE" > "$F/data/buffer"
CHILDREN=$(ps -o pid= --ppid "$COLLECTOR" 2>/dev/null | tr '\n' ' ')
kill -TERM "$COLLECTOR"
sleep 1
check "SIGTERM stops the collector" file_missing "$F/data/history.pid"
ALIVE=0
for child in $CHILDREN; do kill -0 "$child" 2>/dev/null && ALIVE=$((ALIVE + 1)); done
check "SIGTERM leaves no orphaned reader" equals "$ALIVE" "0"
check "SIGTERM flushes the buffer" equals "$(persisted)" "1"
kill -9 "$COLLECTOR" 2>/dev/null

group "history: an unavailable disk does not fill the RAM"
: > "$F/data/not-a-directory"
awk 'BEGIN { for (i = 1; i <= 900; i++) print "line " i }' > "$F/data/buffer"
LOG_VIEWER_PERSIST_DIR="$F/data/not-a-directory/x" sh "$HISTORY" status > /dev/null 2>&1
check "the buffer is trimmed to the ring size" equals "$(wc -l < "$F/data/buffer" | tr -d ' ')" "500"
check "the newest lines are kept" equals "$(tail -n 1 "$F/data/buffer")" "line 900"

group "query: streaming filters, paging and field anchoring"
new_env query
Q="$env_dir/query"
mkdir -p "$Q"
cat > "$Q/ring" <<'EOF'
Oct 31 06:00:01 2026 router kernel: INFRA_PORT_HIT: IN=wan SRC=203.0.113.8 DST=192.0.2.1 PROTO=TCP DPT=22 SYN
Oct 31 06:00:02 2026 router kernel: INFRA_PORT_BLOCK: MACSRC=198.51.100.77 IN=wan SRC=203.0.113.9 DST=192.0.2.1 PROTO=TCP DPT=443 SYN NOTE=pat\h
Oct 31 06:00:03 2026 router kernel: INFRA_PORT_OTHER: IN=wan SRC=203.0.113.10 DST=192.0.2.1 PROTO=UDP DPT=25125
Oct 31 06:00:04 2026 router kernel: INFRA_PORT_HIT: IN=wan SRC=203.0.113.11 DST=192.0.2.1 PROTO=TCP DPT=22 SYN
Oct 31 06:00:05 2026 router kernel: INFRA_PORT_HIT: IN=wan SRC=203.0.113.12 DST=192.0.2.1 PROTO=TCP DPT=22 SYN
EOF
export LOG_VIEWER_RING="$Q/ring"
export LOG_VIEWER_BUFFER="$Q/buffer"
export LOG_VIEWER_TMP="$Q"
export LOG_VIEWER_PERSIST=0
run_query() { sh "$QUERY" "$@"; }

run_query --limit 2 --offset 0 --order desc > "$Q/run1.json" 2>/dev/null
check "desc page is valid JSON" json_ok "$Q/run1.json"
check "desc counts every line" has "$Q/run1.json" '"total":5'
check "desc starts with the newest line" has "$Q/run1.json" "203.0.113.12"
check "desc honours the page size" has "$Q/run1.json" '"limit":2'

run_query --limit 2 --offset 2 --order desc > "$Q/run2.json" 2>/dev/null
check "desc second page skips the newest" hasnt "$Q/run2.json" "203.0.113.12"
check "desc second page has the third and fourth lines" has "$Q/run2.json" "203.0.113.10"
check "desc second page keeps the fourth line" has "$Q/run2.json" "203.0.113.9"

run_query --limit 2 --order asc > "$Q/asc.json" 2>/dev/null
check "asc starts with the oldest line" has "$Q/asc.json" "203.0.113.8"

run_query --source 198.51.100.77 > "$Q/mac.json" 2>/dev/null
check "source filter ignores MACSRC" has "$Q/mac.json" '"total":0'
run_query --source 203.0.113.9 > "$Q/src.json" 2>/dev/null
check "source filter matches the real SRC" has "$Q/src.json" '"total":1'

run_query --search 'pat\h' > "$Q/backslash.json" 2>/dev/null
check "search keeps a literal backslash" has "$Q/backslash.json" '"total":1'
check "search is not mangled by awk escapes" hasnt "$Q/backslash.json" '"total":0'

run_query --verdict blocked > "$Q/blocked.json" 2>/dev/null
check "blocked filter counts confirmed drops" has "$Q/blocked.json" '"total":1'
run_query --verdict probe > "$Q/probe.json" 2>/dev/null
check "probe filter counts undecided hits" has "$Q/probe.json" '"total":3'
run_query --protocol udp > "$Q/udp.json" 2>/dev/null
check "protocol filter works" has "$Q/udp.json" '"total":1'
run_query --port 22 --limit 10 > "$Q/port.json" 2>/dev/null
check "port filter works" has "$Q/port.json" '"total":3'

run_query --sort source --order asc --limit 2 > "$Q/sortsrc.json" 2>/dev/null
check "source sort is valid JSON" json_ok "$Q/sortsrc.json"
check "source sort orders by address" has "$Q/sortsrc.json" '203.0.113.10'
run_query --sort port --order desc --limit 1 > "$Q/sortport.json" 2>/dev/null
check "port sort puts the highest port first" has "$Q/sortport.json" "25125"

# 3,000 unique lines, then the newest line again. The ring repeats the tail of
# the daily files; once the window is full the newest line must still collapse.
awk 'BEGIN { for (i = 1; i <= 3001; i++)
  printf "Oct 31 06:00:01 2026 router kernel: INFRA_PORT_BLOCK: IN=wan SRC=203.0.113.9 DST=192.0.2.1 PROTO=TCP DPT=%d SYN\n", i
}' > "$Q/dedupe.ring"
# Read the last line, then append it. GNU tail follows
# `tail -n 1 file >> file` and writes until the disk is full.
last=$(awk 'END { print }' "$Q/dedupe.ring")
printf '%s\n' "$last" >> "$Q/dedupe.ring"
check "dedupe fixture repeats the newest line once" equals "$(wc -l < "$Q/dedupe.ring" | tr -d ' ')" "3002"
LOG_VIEWER_RING="$Q/dedupe.ring" run_query --limit 1 > "$Q/dedupe.json" 2>/dev/null
check "dedupe json is valid" json_ok "$Q/dedupe.json"
check "a repeated newest line is counted once past the dedupe window" has "$Q/dedupe.json" '"total":3001'

# Older than the sort window, then one newer event on a higher port. Sorting
# must keep that newest window, not the first 2,000 lines of the file.
awk 'BEGIN {
  for (i = 1; i <= 2000; i++)
    printf "Oct 31 06:00:01 2026 router kernel: INFRA_PORT_BLOCK: IN=wan SRC=198.51.100.1 DST=192.0.2.1 PROTO=TCP DPT=1 SYN id=%d\n", i
  printf "Oct 31 06:00:02 2026 router kernel: INFRA_PORT_BLOCK: IN=wan SRC=203.0.113.50 DST=192.0.2.1 PROTO=TCP DPT=9 SYN NEWEST\n"
}' > "$Q/newest.ring"
LOG_VIEWER_RING="$Q/newest.ring" run_query --sort port --order desc --limit 1 > "$Q/newest-port.json" 2>/dev/null
check "newest-window port sort is valid JSON" json_ok "$Q/newest-port.json"
check "port sort keeps the newest window" has "$Q/newest-port.json" "DPT=9"
check "port sort still counts every match" has "$Q/newest-port.json" '"total":2001'
check "port sort says the window was partial" has "$Q/newest-port.json" '"partial":true'
LOG_VIEWER_RING="$Q/newest.ring" run_query --sort source --order desc --limit 1 > "$Q/newest-source.json" 2>/dev/null
check "source sort keeps the newest address" has "$Q/newest-source.json" "203.0.113.50"

# A 5,000-line ring that repeats the tail of a daily file.
mkdir -p "$Q/disk"
awk 'BEGIN { for (i = 1; i <= 6000; i++)
  printf "Thu Dec 17 09:00:00 2026 kern.warn kernel: INFRA_PORT_BLOCK: IN=wan SRC=203.0.113.9 DST=192.0.2.1 PROTO=TCP DPT=22 ID=%d\n", i
}' > "$Q/disk/firewall-2026-12-17.log"
tail -n 5000 "$Q/disk/firewall-2026-12-17.log" > "$Q/big.ring"
LOG_VIEWER_PERSIST=1 LOG_VIEWER_PERSIST_DIR="$Q/disk" LOG_VIEWER_RING="$Q/big.ring" \
	run_query --limit 1 > "$Q/big.json" 2>/dev/null
check "the largest ring is still de-duplicated against the disk" has "$Q/big.json" '"total":6000'

# The age limit applies to lines, not to whole files.
NOW=$(date +%s)
for hours in 1 23 25 40; do
	printf '%s kern.warn kernel: INFRA_PORT_BLOCK: IN=wan SRC=203.0.113.%s DST=192.0.2.1 PROTO=TCP DPT=22\n' \
		"$(LC_ALL=C date -d "@$((NOW - hours * 3600))" '+%a %b %e %H:%M:%S %Y')" "$hours"
done > "$Q/days.ring"
LOG_VIEWER_RING="$Q/days.ring" run_query --days 1 > "$Q/days1.json" 2>/dev/null
check "one day keeps only the last 24 hours" has "$Q/days1.json" '"total":2'
check "one day keeps the 23-hour-old line" has "$Q/days1.json" 'SRC=203.0.113.23 '
LOG_VIEWER_RING="$Q/days.ring" run_query --days 2 > "$Q/days2.json" 2>/dev/null
check "two days keep all four lines" has "$Q/days2.json" '"total":4'

# Equal sort keys: newest first, whatever the weekday or direction.
cat > "$Q/ties.ring" <<'EOF'
Wed Dec 16 09:00:00 2026 kern.warn kernel: INFRA_PORT_BLOCK: IN=wan SRC=203.0.113.9 DST=192.0.2.1 PROTO=TCP DPT=22 OLD
Thu Dec 17 09:00:00 2026 kern.warn kernel: INFRA_PORT_BLOCK: IN=wan SRC=203.0.113.9 DST=192.0.2.1 PROTO=TCP DPT=22 NEW
EOF
for direction in asc desc; do
	LOG_VIEWER_RING="$Q/ties.ring" run_query --sort port --order "$direction" --limit 1 > "$Q/ties.json" 2>/dev/null
	check "$direction port sort lists the newest tie first" has "$Q/ties.json" "DPT=22 NEW"
done
# --------------------------------------------------------------- scanners ---

group "scanners: one row per scanner, and no clutter"
NOW=$(date +%s)
# ago_seconds address port source_port [protocol] [marker]
hit() {
	printf '%s kern.warn kernel: %s: IN=wan SRC=%s DST=192.0.2.1 PROTO=%s SPT=%s DPT=%s\n' \
		"$(LC_ALL=C date -d "@$((NOW - $1))" '+%a %b %e %H:%M:%S %Y')" "${5:-INFRA_PORT_BLOCK}" "$2" "${4:-TCP}" "$3" "$6"
}
at() { hit "$1" "$2" "$4" "${5:-TCP}" "${6:-INFRA_PORT_BLOCK}" "$3"; }
{
	# Slow: four ports, hours apart.
	at 80000 198.51.100.7 22 1001; at 60000 198.51.100.7 23 1002
	at 40000 198.51.100.7 80 1003; at 20000 198.51.100.7 443 1004
	# Quick: four ports within ten minutes.
	at 9000 203.0.113.5 22 2001; at 8900 203.0.113.5 23 2002
	at 8800 203.0.113.5 3389 2003; at 8700 203.0.113.5 445 2004
	# Hammering: twelve connections to one port.
	i=0; while [ "$i" -lt 12 ]; do at $((7000 - i * 100)) 192.0.2.33 23 $((3000 + i)); i=$((i + 1)); done
	# One connection repeated by TCP twelve times is a single try.
	i=0; while [ "$i" -lt 12 ]; do at $((5000 - i * 30)) 192.0.2.99 22 4000; i=$((i + 1)); done
	# Three addresses of one network share the work.
	at 4000 198.18.7.1 22 5001; at 3990 198.18.7.2 80 5002; at 3980 198.18.7.3 443 5003; at 3970 198.18.7.1 8080 5004
	# IPv6 addresses of one /48, as the kernel writes them.
	at 3500 2001:0db8:004c:0001:0000:0000:0000:0001 22 1; at 3490 2001:0db8:004c:0002:0000:0000:0000:0001 80 1
	at 3480 2001:0db8:004c:0003:0000:0000:0000:0001 443 1; at 3470 2001:0db8:004c:0003:0000:0000:0000:0001 21 1
	# UDP only: the sender can be forged.
	at 3000 203.0.114.8 53 1 UDP; at 2990 203.0.114.8 123 1 UDP; at 2980 203.0.114.8 161 1 UDP; at 2970 203.0.114.8 5060 1 UDP
	# Not scanners: a single knock, the local network, and an allowed visitor.
	at 2000 203.0.115.1 22 1
	for p in 22 23 80 443; do at 1900 192.168.1.9 "$p" 1; at 1800 203.0.116.1 "$p" 1 TCP WEB_ALLOW; done
} > "$Q/scan.ring"
scanners() { LOG_VIEWER_RING="$Q/scan.ring" run_query --scanners "$@" > "$Q/scan.json" 2> "$Q/scan.err"; }
row_of() { grep -F "\"id\":\"$1\"" "$Q/scan.json" > "$Q/row"; }

scanners
check "scanner list is valid JSON" json_ok "$Q/scan.json"
check "scanner list reports no errors" equals "$(cat "$Q/scan.err")" ""
row_of 198.51.100.7; check "ports hours apart are a slow scan" has "$Q/row" '"type":"slow"'
row_of 203.0.113.5; check "ports within minutes are a port scan" has "$Q/row" '"type":"scan"'
check "a port scan counts its ports" has "$Q/row" '"port_count":4'
check "confirmed drops are counted" has "$Q/row" '"blocked":4'
row_of 192.0.2.33; check "many tries on one port are hammering" has "$Q/row" '"type":"hammer"'
check "hammering lists the port with its tries" has "$Q/row" '"ports":[[23,12]]'
check "a repeated TCP connection is one try, not hammering" hasnt "$Q/scan.json" '192.0.2.99'
row_of 198.18.7.0/24; check "addresses of one network are one sweep" has "$Q/row" '"type":"sweep"'
check "a sweep counts its addresses" has "$Q/row" '"addresses":3'
check "a sweep lists its busiest address first" has "$Q/row" '"sources":[["198.18.7.1",2,2]'
row_of 2001:db8:4c::/48; check "IPv6 is grouped by /48" has "$Q/row" '"addresses":3'
row_of 203.0.114.8; check "a UDP-only scan is marked" has "$Q/row" '"udp_only":true'
check "a single knock is noise" hasnt "$Q/scan.json" '203.0.115.1'
check "noise is counted" has "$Q/scan.json" '"noise_addresses":2,"noise_events":13'
check "the local network is not a scanner" hasnt "$Q/scan.json" '192.168.1.9'
check "an allowed visitor is not a scanner" hasnt "$Q/scan.json" '203.0.116.1'
check "six scanners in total" has "$Q/scan.json" '"total":6'
check "the most recent scanner is listed first" equals \
	"$(sed -n 's/.*"scanners":\[{"type":"[a-z]*","id":"\([^"]*\)".*/\1/p' "$Q/scan.json")" 203.0.114.8

# Someone using a published service is not hammering it; probe mode logs both.
{
	i=0; while [ "$i" -lt 15 ]; do at $((900 - i * 10)) 203.0.113.77 443 $((6000 + i)) TCP INFRA_PORT_HIT; i=$((i + 1)); done
	for p in 22 23 443 3389 445; do at 500 203.0.114.78 "$p" "$p" TCP INFRA_PORT_HIT; done
} > "$Q/scan.ring"
scanners
check "without labels the visitor looks like hammering" has "$Q/scan.json" '203.0.113.77'
scanners --open 443,8443
check "a visitor of an open service is not a scanner" hasnt "$Q/scan.json" '203.0.113.77'
row_of 203.0.114.78; check "a scan that reached an open port says so" has "$Q/row" '"open":[443]'
check "the open port is not counted as a scanned port" has "$Q/row" '"port_count":4'
scanners --open '443;reboot'
check "an invalid port list is ignored" has "$Q/scan.json" '203.0.113.77'

: > "$Q/scan.ring"
scanners --days 1
check "an empty log is a valid empty list" json_ok "$Q/scan.json"
check "an empty log has no scanners" has "$Q/scan.json" '"total":0'

export LOG_VIEWER_RING="$Q/ring"

check "queries leave no temporary directory behind" equals "$(find "$Q" -maxdepth 1 -name 'log-viewer-query.*' | wc -l | tr -d ' ')" "0"

# ----------------------------------------------------------------- geoip ---

group "geoip: shell fallback emits newline-delimited JSON"
new_env geoip
G="$env_dir"
mkdir -p "$G/data/db" "$G/bin"
printf 'stub' > "$G/data/db/GeoLite2-Country.mmdb"
printf 'stub' > "$G/data/db/GeoLite2-ASN.mmdb"
cp "$SUPPORT/fake-mmdblookup" "$G/bin/mmdblookup"
chmod +x "$G/bin/mmdblookup"
export PATH="$G/bin:$PATH"
export GEOIP_DB_DIR="$G/data/db"
export LOG_VIEWER_GEOIP_HELPER="$G/bin/does-not-exist"
sh "$ROOT/root/usr/bin/flint4-geoip" --batch 1.2.3.4 not-an-ip > "$G/data/batch.ndjson" 2>/dev/null
check "batch emits two lines for two addresses" equals "$(wc -l < "$G/data/batch.ndjson" | tr -d ' ')" "2"
check "batch reports country" has "$G/data/batch.ndjson" '"country_code":"DE"'
check "batch reports the country name" has "$G/data/batch.ndjson" '"country_name":"Germany"'
check "batch reports the ASN" has "$G/data/batch.ndjson" '"asn":"3320"'
check "batch reports the ASN organisation" has "$G/data/batch.ndjson" '"asn_organization":"Deutsche Telekom AG"'
check "batch flags the invalid address" has "$G/data/batch.ndjson" '"error":"invalid ip"'
sh "$ROOT/root/usr/bin/flint4-geoip" --status > "$G/data/status.json" 2>/dev/null
check "status is valid JSON" json_ok "$G/data/status.json"
check "status reports availability" has "$G/data/status.json" '"available":true'
check "status exposes the database size" has "$G/data/status.json" '"country_bytes":4'

# ------------------------------------------------------------ geoip update ---

group "geoip: updater finishes on the shipped empty checksum defaults"
new_env geoipupdate
U="$env_dir"
mkdir -p "$U/data/geodb" "$U/data/scratch"
printf 'country-db' > "$U/data/country.mmdb"
printf 'asn-db' > "$U/data/asn.mmdb"
# The shipped configuration has empty sha256_country and sha256_asn values.
uci_set log-viewer.geoip.directory "$U/data/geodb"
uci_set log-viewer.geoip.url "https://example.invalid/geolite"
uci_set log-viewer.geoip.sha256_country ""
uci_set log-viewer.geoip.sha256_asn ""
cp "$SUPPORT/fake-mmdblookup" "$env_dir/bin/mmdblookup"
cp "$SUPPORT/fake-uclient-fetch" "$env_dir/bin/uclient-fetch"
chmod +x "$env_dir/bin/mmdblookup" "$env_dir/bin/uclient-fetch"
export FAKE_COUNTRY_FILE="$U/data/country.mmdb"
export FAKE_ASN_FILE="$U/data/asn.mmdb"
export GEOIP_DB_DIR="$U/data/geodb"
export GEOIP_UPDATE_TMP="$U/data/scratch"
export GEOIP_UPDATE_STATUS="$U/data/geo.status"
export GEOIP_UPDATE_LOCK="$U/data/geo.lock"
export FAKE_FETCH_FAIL=0
UPDATER="$ROOT/root/usr/bin/flint4-geoip-update"

sh "$UPDATER" > "$U/data/out" 2>&1
check "updater exits 0 with empty checksum options" equals "$?" "0"
check "updater writes a complete status" has "$U/data/geo.status" '"state":"complete"'
check "updater applies the country database" file_exists "$U/data/geodb/GeoLite2-Country.mmdb"
check "updater applies the ASN database" file_exists "$U/data/geodb/GeoLite2-ASN.mmdb"
check "updater leaves no staging files" file_missing "$U/data/geodb/GeoLite2-Country.mmdb.new"
check "update status is valid JSON" json_ok "$U/data/geo.status"

sh "$ROOT/root/usr/bin/flint4-geoip" --status > "$U/data/lookup-status.json" 2>/dev/null
check "lookup status is valid JSON" json_ok "$U/data/lookup-status.json"
check "lookup sees the installed databases" has "$U/data/lookup-status.json" '"available":true'

group "geoip: updater reports a failed download"
export FAKE_FETCH_FAIL=1
sh "$UPDATER" > "$U/data/fail.out" 2>&1
check "failed download exits non-zero" equals "$?" "1"
check "failed download records an error state" has "$U/data/geo.status" '"state":"error"'
check "failed download explains itself" has "$U/data/geo.status" "Could not download"
check "failed download keeps the previous database" equals "$(cat "$U/data/geodb/GeoLite2-Country.mmdb")" "country-db"
check "failed download prints the reason" has "$U/data/fail.out" "Could not download"
export FAKE_FETCH_FAIL=0

group "geoip: a checksum pin mismatch aborts before replacing anything"
export GEOIP_SHA256_COUNTRY="0000000000000000000000000000000000000000000000000000000000000000"
sh "$UPDATER" > "$U/data/sha.out" 2>&1
check "checksum mismatch exits non-zero" equals "$?" "1"
check "checksum mismatch records an error" has "$U/data/geo.status" 'checksum mismatch'
check "checksum mismatch keeps the previous database" equals "$(cat "$U/data/geodb/GeoLite2-Country.mmdb")" "country-db"
unset GEOIP_SHA256_COUNTRY

group "geoip: lookup works when the geoip UCI section is missing"
new_env geipnouci
L="$env_dir"
mkdir -p "$L/data/db"
printf 'x' > "$L/data/db/GeoLite2-Country.mmdb"
printf 'y' > "$L/data/db/GeoLite2-ASN.mmdb"
cp "$SUPPORT/fake-mmdblookup" "$env_dir/bin/mmdblookup"
cp "$SUPPORT/fake-geoip-helper" "$env_dir/bin/log-viewer-geoip"
chmod +x "$env_dir/bin/mmdblookup" "$env_dir/bin/log-viewer-geoip"
# PATH still has the fake uci, but the database has no log-viewer.geoip keys,
# which is what a half-migrated router looks like. The native helper keeps the
# test independent of the default database path.
unset GEOIP_DB_DIR
export LOG_VIEWER_GEOIP_HELPER="$env_dir/bin/log-viewer-geoip"
sh "$ROOT/root/usr/bin/flint4-geoip" --batch 1.2.3.4 > "$L/data/out.ndjson" 2>"$L/data/err"
check "lookup survives an empty geoip section" equals "$?" "0"
check "lookup still answers the address" has "$L/data/out.ndjson" '"country_code":"DE"'
check "lookup prints one line" equals "$(wc -l < "$L/data/out.ndjson" | tr -d ' ')" "1"

group "geoip: missing and unreadable databases are reported, not blank"
new_env geoipnone
N="$env_dir"
mkdir -p "$N/data/none"
cp "$SUPPORT/fake-mmdblookup" "$env_dir/bin/mmdblookup"
chmod +x "$env_dir/bin/mmdblookup"
GEOIP_DB_DIR="$N/data/none" sh "$ROOT/root/usr/bin/flint4-geoip" --status > "$N/data/status.json" 2>/dev/null
check "missing databases are unavailable" has "$N/data/status.json" '"available":false'
check "missing databases give a reason" has "$N/data/status.json" '"reason":"no database"'
GEOIP_DB_DIR="$N/data/none" sh "$ROOT/root/usr/bin/flint4-geoip" --batch 1.2.3.4 > "$N/data/batch.ndjson" 2>/dev/null
check "a lookup without databases explains itself" has "$N/data/batch.ndjson" '"error":"no database"'

new_env geoipbad
B="$env_dir"
mkdir -p "$B/data/db"
printf 'truncated' > "$B/data/db/GeoLite2-Country.mmdb"
printf '#!/bin/sh\nexit 1\n' > "$B/bin/mmdblookup"
chmod +x "$B/bin/mmdblookup"
GEOIP_DB_DIR="$B/data/db" sh "$ROOT/root/usr/bin/flint4-geoip" --status > "$B/data/status.json" 2>/dev/null
check "a corrupt database is not reported as available" has "$B/data/status.json" '"available":false'
check "a corrupt database gives a reason" has "$B/data/status.json" '"database unreadable"'

group "geoip: the page turns the status reason into a banner"
check "the view reads the status reason" grep -qF "geoStatus.reason" "$ROOT/htdocs/luci-static/resources/view/log-viewer/firewall.js"
check "the view has a banner text element" grep -qF "geoBannerText" "$ROOT/htdocs/luci-static/resources/view/log-viewer/firewall.js"

# -------------------------------------------------------------- migration ---



group "upgrade: 3.x configuration migrates without losing settings"
new_env migrate
uci_set log-viewer.main history
uci_set log-viewer.main.enabled 1
uci_set log-viewer.main.directory /mnt/usb/logs
uci_set log-viewer.main.days 30
uci_set log-viewer.main.max_mb 64
uci_set infra-port-watch.main.enabled 1
uci_set infra-port-watch.main.wan_interface pppoe-wan
uci_set infra-port-watch.main.ports 2222
sh "$ROOT/root/usr/sbin/log-viewer-migrate" > "$env_dir/data/out" 2>&1
check "migration succeeds" equals "$?" "0"
check "migration creates the history section" has "$env_dir/uci" "log-viewer.history=history"
check "migration carries the history switch" has "$env_dir/uci" "log-viewer.history.enabled=1"
check "migration carries the history directory" has "$env_dir/uci" "log-viewer.history.directory=/mnt/usb/logs"
check "migration carries retention" has "$env_dir/uci" "log-viewer.history.days=30"
check "migration adds the ring size" has "$env_dir/uci" "log-viewer.history.ring=500"
check "migration adds the geoip section" has "$env_dir/uci" "log-viewer.geoip=geoip"
check "migration sets the default mode" has "$env_dir/uci" "infra-port-watch.main.mode=verdict"
check "migration keeps the saved WAN device" has "$env_dir/uci" "infra-port-watch.main.wan_interface=pppoe-wan"
check "migration keeps the saved port" has "$env_dir/uci" "infra-port-watch.main.ports=2222"
if [ -f "$env_dir/uci" ]; then
	check "migration removes the old section" hasnt "$env_dir/uci" "log-viewer.main."
else
	no "uci database disappeared"
fi
sh "$ROOT/root/usr/sbin/log-viewer-migrate" > /dev/null 2>&1
check "migration is idempotent" has "$env_dir/uci" "log-viewer.history.enabled=1"

# ------------------------------------------------------------------ done ---

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
