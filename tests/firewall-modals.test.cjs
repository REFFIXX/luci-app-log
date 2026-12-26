const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const source = fs.readFileSync(path.join(__dirname, '../htdocs/luci-static/resources/view/log-viewer/firewall.js'), 'utf8');

function makeE() {
  function E(tag, attrs, ...children) {
    // Like LuCI: every attribute that is not null is written, so `disabled: false`
    // disables a button. A textarea does not read its value from an attribute.
    const on = name => !!attrs && attrs[name] != null;
    const node = {tag, attrs: attrs || {}, children: [], value: tag === 'textarea' ? '' : attrs && attrs.value,
      checked: on('checked'), disabled: on('disabled'), hidden: on('hidden'),
      addEventListener() {}, removeEventListener() {}, appendChild(child) { this.children.push(child); }};
    const add = child => {
      if (child == null) return;
      if (Array.isArray(child)) child.forEach(add);
      else node.children.push(child);
    };
    children.forEach(add);
    return node;
  }
  return E;
}

function walk(node, out = []) {
  if (Array.isArray(node)) {
    node.forEach(child => walk(child, out));
    return out;
  }
  if (!node || typeof node !== 'object') return out;
  out.push(node);
  (node.children || []).forEach(child => walk(child, out));
  return out;
}

async function load(watchJson, answers = {}) {
  let modal = null;
  const calls = [];
  const ui = {
    showModal(title, content, ...classes) {
      if (!classes.every(c => typeof c === 'string')) throw new Error('showModal classes must be strings');
      modal = {title, content, classes};
    },
    hideModal() {},
    addNotification() {}
  };
  const fsStub = {
    exec_direct: async (command, args) => { calls.push([command, args]); return command in answers ? answers[command] : watchJson; },
    read: async file => answers[file] || '',
    exec: async () => ''
  };
  const rpc = {declare: () => async () => answers.log || []};
  const view = {extend: obj => obj};
  const document = {createElement: tag => ({tag}), head: {appendChild() {}}, body: {}};
  const window = {URLSearchParams, location: {search: '', pathname: '/', hash: ''}, history: {replaceState() {}}};
  const localStorage = {getItem: () => null, setItem() {}};
  const _ = value => value;
  const factory = new Function('view', 'fs', 'rpc', 'ui', 'E', '_', 'document', 'window', 'localStorage', 'URLSearchParams', 'history',
    source + '\n//# sourceURL=firewall.js');
  return {
    obj: factory(view, fsStub, rpc, ui, makeE(), _, document, window, localStorage,
      URLSearchParams, window.history),
    getModal: () => modal,
    calls
  };
}

const textareas = nodes => nodes.filter(node => node.tag === 'textarea');
const textInputs = nodes => nodes.filter(node => node.tag === 'input' && node.attrs.type === 'text');
const buttonNamed = (nodes, label) => nodes.filter(node => node.tag === 'button').find(node => node.children.includes(label));

test('Firewall event details open with actions in the modal content', async () => {
  const {obj, getModal} = await load('{}');
  obj.showEventDetails({
    id: 1, timestamp: 'Sun Nov 1 06:41:40 2026', kind: 'Blocked', source: '159.223.98.51',
    destination: '5.103.97.94', protocol: 'TCP', sport: '20668', dport: 23, service: 'Telnet',
    iface: 'eth2', ttl: '50', flags: 'SYN', marker: 'INFRA_PORT_BLOCK', prefix: 'INFRA_PORT_BLOCK',
    verdictKnown: true, policyLabel: 'Confirmed drop', policyNote: 'Dropped by zone policy', rawLine: 'raw line'
  });
  const modal = getModal();
  assert.ok(modal, 'Details must call ui.showModal');
  assert.deepEqual(modal.classes, ['fw-modal', 'fw-details-modal']);
  assert.ok(walk(modal.content).some(node => node.attrs && node.attrs.class === 'fw-modal-actions'));
  const labels = walk(modal.content).filter(node => node.tag === 'dt').map(node => node.children[0]);
  assert.ok(labels.includes('Verdict source'), 'details must state whether the verdict was observed');
});

test('WAN watch settings expose mode, zone, IPv6 and the saved ports', async () => {
  const {obj, getModal} = await load(JSON.stringify({
    enabled: true, mode: 'verdict', wan_zone: 'wan', ipv6: 1, wan_interface: 'pppoe-wan',
    ports: '22 80 443', active_interface: 'pppoe-wan', installed: true, verdict: 'confirmed'
  }));
  await obj.openTrafficSettings();
  const modal = getModal();
  assert.equal(modal.title, 'WAN watch settings');
  assert.deepEqual(modal.classes, ['fw-modal', 'fw-wan-modal']);
  const nodes = walk(modal.content);
  const inputs = textInputs(nodes);
  assert.equal(inputs[0].value, 'wan', 'first field is the firewall zone');
  assert.equal(inputs[1].value, 'pppoe-wan', 'second field is the WAN device');
  const ports = textareas(nodes)[0];
  assert.equal(ports.value, '22 80 443');
  assert.equal(ports.attrs.class.includes('fw-port-list'), true);
  assert.ok(!nodes.some(node => node.value !== undefined && String(node.value).includes('undefined')));
  const mode = nodes.find(node => node.tag === 'select');
  assert.equal(mode.value, 'verdict');
});

test('missing WAN status falls back to the wan zone, auto device and an empty port list', async () => {
  const {obj, getModal} = await load('{}');
  await obj.openTrafficSettings();
  const nodes = walk(getModal().content);
  const inputs = textInputs(nodes);
  assert.equal(inputs[0].value, 'wan');
  assert.equal(inputs[1].value, 'auto');
  assert.equal(textareas(nodes)[0].value, '');
});

test('saving sends every setting in one validated command', async () => {
  const {obj, getModal, calls} = await load(JSON.stringify({
    enabled: true, mode: 'probe', wan_zone: 'wan', ipv6: 0, wan_interface: 'eth2',
    ports: '22', active_interface: 'eth2', installed: true
  }));
  await obj.openTrafficSettings();
  const nodes = walk(getModal().content);
  textareas(nodes)[0].value = '22 443';
  await buttonNamed(nodes, 'Save settings').attrs.click();
  const call = calls.find(([command]) => command === '/usr/sbin/infra-port-watch-config');
  assert.ok(call, 'the save must call the validated writer');
  assert.deepEqual(call[1], ['set', '1', 'probe', 'wan', 'eth2', '0', '0', '22 443']);
});

test('WAN watch saves reject invalid ports before calling the router', async () => {
  const {obj, getModal, calls} = await load(JSON.stringify({
    enabled: true, mode: 'verdict', wan_zone: 'wan', wan_interface: 'auto', ports: '22', installed: true
  }));
  await obj.openTrafficSettings();
  const nodes = walk(getModal().content);
  textareas(nodes)[0].value = '22 70000';
  await buttonNamed(nodes, 'Save settings').attrs.click();
  assert.equal(calls.filter(([command]) => command === '/usr/sbin/infra-port-watch-config').length, 0);
  assert.ok(nodes.some(node => node.attrs && node.attrs.class === 'fw-modal-error' && node.hidden === false));
});

test('retention settings include the in-memory ring size', async () => {
  const {obj, getModal, calls} = await load(JSON.stringify({
    count: 12, cap: 500, storage: 'tmpfs', persist_enabled: 0, persist_directory: '/srv/log-viewer',
    persist_days: 7, persist_max_mb: 32, persist_files: 0, persist_kb: 0
  }));
  await obj.openHistorySettings();
  const nodes = walk(getModal().content);
  const numbers = nodes.filter(node => node.tag === 'input' && node.attrs.type === 'number');
  assert.equal(numbers.length, 3, 'days, size and ring inputs');
  numbers[2].value = '800';
  await buttonNamed(nodes, 'Save history settings').attrs.click();
  const call = calls.find(([command, args]) => command === '/usr/sbin/log-viewer-history' && args[0] === 'configure');
  assert.deepEqual(call[1], ['configure', '0', '/srv/log-viewer', '7', '32', '800']);
});

test('adding a port keeps IPv6 and other-port sampling as the router reports them', async () => {
  for (const [ipv6, other] of [[false, true], [true, false]]) {
    const {obj, calls} = await load(JSON.stringify({
      enabled: true, mode: 'verdict', wan_zone: 'wan', wan_interface: 'auto',
      ipv6, log_other_ports: other, ports: '22', installed: true
    }));
    await obj.addWatchPort(8096);
    const call = calls.find(([command]) => command === '/usr/sbin/infra-port-watch-config');
    assert.deepEqual(call[1], ['set', '1', 'verdict', 'wan', 'auto', ipv6 ? '1' : '0', other ? '1' : '0', '22,8096']);
  }
});

test('router history opens filtered to the source it was opened from', async () => {
  const {obj, getModal, calls} = await load('{}', {'/usr/sbin/log-viewer-query': '{"total":0,"lines":[]}'});
  await obj.openServerHistory('203.0.113.9');
  await new Promise(setImmediate);
  const args = calls.find(([command]) => command === '/usr/sbin/log-viewer-query')[1];
  assert.equal(args[args.indexOf('--source') + 1], '203.0.113.9');
  const chip = walk(getModal().content).find(node => node.attrs && node.attrs.class === 'fw-chip active');
  assert.equal(chip.hidden, false);
  chip.attrs.click();
  await new Promise(setImmediate);
  const queries = calls.filter(([command]) => command === '/usr/sbin/log-viewer-query');
  assert.equal(queries.length, 2);
  assert.ok(!queries[1][1].includes('--source'));
});

test('saving the WAN watch without edits keeps the saved ports', async () => {
  const {obj, getModal, calls} = await load(JSON.stringify({
    enabled: true, mode: 'verdict', wan_zone: 'wan', ipv6: true, wan_interface: 'auto', ports: '22,8096', installed: true
  }));
  await obj.openTrafficSettings();
  await buttonNamed(walk(getModal().content), 'Save settings').attrs.click();
  const call = calls.find(([command]) => command === '/usr/sbin/infra-port-watch-config');
  assert.ok(call, 'the save must reach the router');
  assert.equal(call[1].at(-1), '22,8096');
});

test('the source panel can copy its latest log line', async () => {
  const {obj, getModal} = await load('{}');
  const open = events => {
    obj.openIpDrawer('203.0.113.9', events);
    return buttonNamed(walk(getModal().content), 'Copy latest log line');
  };
  assert.equal(open([{source: '203.0.113.9', dport: 22, kind: 'Probe', rawLine: 'x', timestamp: 't'}]).disabled, false);
  assert.equal(open([]).disabled, true);
});

test('only port forwards with a usable port can be imported as labels', async () => {
  const {obj, getModal} = await load(JSON.stringify({redirects: [
    {name: 'Jellyfin', source_zone: 'wan', source_ports: '8096'},
    {name: 'Broken', source_zone: 'wan', source_ports: 'x'}
  ]}));
  await obj.importFirewallForwards();
  const boxes = walk(getModal().content).filter(node => node.attrs.type === 'checkbox');
  assert.deepEqual(boxes.map(box => [box.checked, box.disabled]), [[true, false], [false, true]]);
});

test('one packet in the live log and the router ring is one event', async () => {
  const packet = id => `[ 12.${id}] INFRA_PORT_BLOCK: IN=wan SRC=203.0.113.9 DST=192.0.2.1 PROTO=TCP DPT=22 SYN ID=${id}`;
  const stamp = 'Thu Dec 17 09:24:43 2026';
  const {obj} = await load('{"router_offset":"+0000"}', {
    log: [{time: Date.UTC(2026, 11, 17, 9, 24, 43, 276), msg: packet(2)}],
    '/tmp/log-viewer/events.ring': `${stamp} kern.warn kernel: ${packet(1)}\n${stamp} kern.warn kernel: ${packet(2)}\n`
  });
  ['statusText', 'logStatus', 'historyStatusText'].forEach(name => { obj[name] = {}; });
  obj.renderRows = obj.renderInsightsPanel = obj.renderGeoStatus = () => {};
  await obj.refreshEvents();
  assert.equal(obj.events.length, 2, 'ring-only and shared packet, each once');
  await obj.refreshEvents();
  assert.equal(obj.events.length, 2, 'an unchanged ring gives the same result');
});

test('GeoIP keeps going until every loaded source was looked up once', async () => {
  const {obj, calls} = await load('{}', {'/usr/bin/flint4-geoip': ''});
  obj.tbody = {isConnected: true};
  obj.renderRows = obj.renderInsightsPanel = () => {};
  obj.events = Array.from({length: 300}, (_, i) => ({source: `8.8.${i >> 8}.${i & 255}`}));
  obj.enrichAndRender();
  for (let i = 0; i < 40; i++) await new Promise(setImmediate);
  const looked = calls.filter(([command]) => command === '/usr/bin/flint4-geoip').flatMap(([, args]) => args.slice(1));
  assert.equal(looked.length, 300);
  assert.equal(new Set(looked).size, 300);
});
