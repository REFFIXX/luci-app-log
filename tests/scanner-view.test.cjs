const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const source = fs.readFileSync(path.join(__dirname, '../htdocs/luci-static/resources/view/log-viewer/firewall.js'), 'utf8');

function load(search = '', exec = async () => '') {
  const calls = [];
  const helpers = {};
  const node = () => ({
    innerHTML: '', textContent: '', hidden: false, children: [], attrs: {},
    setAttribute(name, value) { this.attrs[name] = value; }, focus() {},
    replaceChildren(...items) { this.children = items; }, querySelectorAll: () => []
  });
  const E = (tag, attrs, ...children) => ({tag, attrs: attrs || {}, children});
  const factory = new Function('view', 'fs', 'rpc', 'ui', 'E', '_', 'document', 'window', 'localStorage', 'URLSearchParams', 'history', 'location', 'helpers',
    source.replace('return view.extend({', 'Object.assign(helpers, {parseScanners, formatRange, formatAgo, isResearchScanner, esc});\nreturn view.extend({'));
  const obj = factory({extend: o => o},
    {exec_direct: async (command, args) => { calls.push([command, args]); return exec(command, args); }},
    {declare: () => async () => []}, {addNotification() {}}, E, v => v, {}, {}, {getItem: () => null, setItem() {}},
    URLSearchParams, {replaceState() {}}, {search, pathname: '/', hash: ''}, helpers);
  Object.assign(obj, {
    scannerList: node(), scannerStats: node(), scannerChips: node(), scannerStatus: node(), scannerNote: node(),
    tabs: {scanners: node(), events: node()}, panels: {scanners: node(), events: node()}, geoCache: {}
  });
  return {obj, calls, helpers};
}

const row = extra => Object.assign({
  type: 'scan', id: '203.0.113.5', addresses: 1, sources: [], ports: [[22, 3], [23, 1]], port_count: 9, tries: 12,
  events: 12, blocked: 12, udp_only: false, open: [], first: '20261226064400', last: '20261226122800', ago: 7200
}, extra);
const answer = (rows, extra) => JSON.stringify(Object.assign({
  total: rows.length, events: 40, addresses: 9, noise_addresses: 2, noise_events: 5, open_visits: 0,
  from: '20261225090000', to: '20261226122800', scanners: rows
}, extra));

test('a scanner row names the ports, the behaviour and the verdict', () => {
  const {obj, helpers} = load();
  obj.geoCache['203.0.113.5'] = {country_code: 'NL', country_name: 'Netherlands', asn_organization: 'Example BV'};
  obj.scannerData = helpers.parseScanners(answer([row()]));
  obj.renderScanners();
  const html = obj.scannerList.innerHTML;
  assert.match(html, /data-source="203\.0\.113\.5"/);
  assert.match(html, /Port scan/);
  assert.match(html, /<strong>22<\/strong> SSH/);
  assert.match(html, /\+7</, 'ports that are not shown are counted');
  assert.match(html, /9 ports · 12 tries · all blocked/);
  assert.match(html, /Netherlands · Example BV/);
  assert.match(html, /26 Dec 06:44 – 12:28/);
  assert.match(obj.scannerNote.textContent, /Covers 25 Dec 09:00 – 26 Dec 12:28 · 5 one-off knocks from 2 addresses not listed/);
});

test('probe mode never claims that a scanner was blocked', () => {
  const {obj, helpers} = load();
  obj.scannerData = helpers.parseScanners(answer([row({blocked: 0, open: [443], udp_only: true, ago: 30})]));
  obj.renderScanners();
  assert.match(obj.scannerList.innerHTML, /verdict not observed/);
  assert.doesNotMatch(obj.scannerList.innerHTML, /all blocked/);
  assert.match(obj.scannerList.innerHTML, /Reached open port :443/);
  assert.match(obj.scannerList.innerHTML, /UDP only/);
  assert.match(obj.scannerList.innerHTML, /Active now/);
});

test('research scanners can be hidden, and the note says so', () => {
  const {obj, helpers} = load();
  assert.ok(helpers.isResearchScanner('CENSYS-ARIN-01'));
  assert.ok(!helpers.isResearchScanner('Example Hosting BV'));
  obj.geoCache['198.18.40.11'] = {asn_organization: 'Censys, Inc.'};
  obj.scannerData = helpers.parseScanners(answer([row(),
    row({type: 'sweep', id: '198.18.40.0/24', addresses: 3, sources: [['198.18.40.11', 4, 2]]})]));
  obj.renderScanners();
  assert.match(obj.scannerList.innerHTML, /Research scanner/);
  obj.hideResearch = true;
  obj.renderScanners();
  assert.doesNotMatch(obj.scannerList.innerHTML, /198\.18\.40/);
  assert.match(obj.scannerNote.textContent, /1 research scanner hidden/);
});

test('text from the router is escaped', () => {
  const {obj, helpers} = load();
  obj.geoCache['203.0.113.5'] = {country_name: '<img src=x>', asn_organization: '"><script>'};
  obj.scannerData = helpers.parseScanners(answer([row(), row({id: '<b>x</b>'})]));
  obj.renderScanners();
  assert.doesNotMatch(obj.scannerList.innerHTML, /<script|<img src=x|<b>/);
});

test('an unreadable or unexpected answer is refused, not shown', async () => {
  const {obj, helpers} = load('', async () => 'Permission denied');
  assert.equal(helpers.parseScanners('nonsense'), null);
  assert.equal(helpers.parseScanners('{"lines":[]}'), null);
  assert.equal(helpers.parseScanners(answer([row(), {type: 'constructor', id: 'x'}, null])).scanners.length, 1);
  await obj.loadScanners(true);
  assert.match(obj.scannerStatus.textContent, /Could not look for scanners/);
});

test('an empty period says whether there was only noise', () => {
  const {obj, helpers} = load();
  obj.scannerData = helpers.parseScanners(answer([]));
  obj.renderScanners();
  assert.match(obj.scannerList.innerHTML, /Nobody is scanning you/);
  obj.scannerData = helpers.parseScanners(answer([], {events: 0}));
  obj.renderScanners();
  assert.match(obj.scannerList.innerHTML, /No firewall events/);
});

test('labelled open ports are sent to the router, and automatic updates pause', async () => {
  const {obj, calls} = load('', async () => answer([row()]));
  obj.exposedPorts = {443: 'Web', 51820: 'VPN'};
  await obj.loadScanners(false);
  assert.deepEqual(calls[0], ['/usr/sbin/log-viewer-query', ['--scanners', '--days', '1', '--open', '443,51820']]);
  await obj.loadScanners(false);
  assert.equal(calls.length, 1, 'the next automatic update waits');
  await obj.loadScanners(true);
  assert.equal(calls.length, 2, 'the Refresh button does not wait');
});

test('a slower answer for another period does not replace the newer one', async () => {
  const waiting = [];
  const {obj} = load('', () => new Promise(resolve => waiting.push(resolve)));
  const old = obj.loadScanners(true);
  const current = obj.loadScanners(true);
  waiting[1](answer([row({id: '203.0.113.200'})]));
  await current;
  waiting[0](answer([row({id: '203.0.113.100'})]));
  await old;
  assert.match(obj.scannerList.innerHTML, /203\.0\.113\.200/);
});

test('old links with filters still open the event list', () => {
  const view = search => { const {obj} = load(search); obj.loadUrlState(); return obj.activeView; };
  assert.equal(view(''), 'scanners');
  assert.equal(view('?port=22'), 'events');
  assert.equal(view('?view=scanners&port=22'), 'scanners');
  assert.equal(view('?view=bogus'), 'scanners');
});
