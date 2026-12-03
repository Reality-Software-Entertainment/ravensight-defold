// Runs the code the SDK hands html5.run (ravensight/playtest_web.lua) in a
// real JavaScript engine, for every `web.publish` row of
// spec/pause-hook-vectors.json: on a page with the row's marker, the global
// is defined, not enumerable, answers the vectors' view (numbers within
// 0.001), and is absent where the row says so. Also checks the code runs in
// strict mode and never evaluates the view as code.
//
//   node test/web-publish.mjs [luajit]
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const luajit = process.argv[2] || 'luajit';
const vectors = JSON.parse(readFileSync(path.join(root, 'spec/pause-hook-vectors.json'), 'utf8'));

// The Lua side: for each row, the marker code and the publish code the
// publisher hands the page after two ticks, as JSON on standard output.
const lua = `
package.path = './?.lua;' .. package.path
local P = require('ravensight.playtest_control')
local Web = require('ravensight.playtest_web')
local f = assert(io.open('spec/pause-hook-vectors.json', 'rb'))
local V = P.decode(f:read('*a')); f:close()
local function gameView(v)
  if v == 'NaN' then return 0 / 0 end
  if v == 'Infinity' then return math.huge end
  if v == P.NULL then return nil end
  if type(v) ~= 'table' then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = gameView(x) end
  return out
end
local out = {}
for i, row in ipairs(V.web.publish) do
  local provider
  if row.provider == 'view' then local view = gameView(row.view); provider = function() return view end
  elseif row.provider == 'no_view' then provider = function() return nil end
  elseif row.provider == 'throws' then provider = function() error('failed') end end
  local codes = {}
  -- The marker answer comes from the JavaScript side; here every page is asked as if marked,
  -- and the JavaScript side runs the marker code itself.
  local publisher = Web.newPublisher(function(code) codes[#codes + 1] = code; if code == Web.MARKER_SCRIPT then return '1' end; return '1' end)
  publisher.tick(provider); publisher.tick(provider)
  out[i] = codes
end
io.write(P.encode({ marker = Web.MARKER_SCRIPT, rows = out }))
`;
const res = spawnSync(luajit, ['-e', lua], { cwd: root, encoding: 'utf8', timeout: 30000 });
if (res.status !== 0) { console.error(res.stderr || res.error); process.exit(1); }
const { marker, rows } = JSON.parse(res.stdout);

const fail = [];
const close = (a, b) => (typeof b === 'number' ? typeof a === 'number' && Math.abs(a - b) <= 0.001
  : Array.isArray(b) ? Array.isArray(a) && a.length === b.length && b.every((x, i) => close(a[i], x))
  : b && typeof b === 'object' ? a && typeof a === 'object' && Object.keys(a).length === Object.keys(b).length && Object.keys(b).every(k => close(a[k], b[k]))
  : a === b);

vectors.web.publish.forEach((row, i) => {
  const window = {};
  if ('marker' in row) window.__RAVENSIGHT_PLAYTEST__ = row.marker;
  const context = vm.createContext({ window, JSON, Object });
  const run = code => vm.runInContext(`"use strict"; ${code}`, context);
  const marked = run(marker) === '1';
  const codes = Array.isArray(rows[i]) ? rows[i] : [];
  // The publisher looked at the marker first; on an unmarked page it would stop there.
  if (codes.length && codes[0] !== marker) fail.push(`${row.name}: the first code is not the marker check`);
  if (marked) for (const code of codes.slice(1)) if (run(code) !== '1') fail.push(`${row.name}: the publish code did not answer "1"`);
  const has = typeof window.__ravensightView3d === 'function';
  if (has !== row.expect.published) fail.push(`${row.name}: published ${has}, expected ${row.expect.published}`);
  if (has) {
    if (Object.keys(window).includes('__ravensightView3d')) fail.push(`${row.name}: the global is enumerable`);
    const got = window.__ravensightView3d();
    const want = row.expect.view3d ?? null;
    if (!close(got, want)) fail.push(`${row.name}: answered ${JSON.stringify(got)}, expected ${JSON.stringify(want)}`);
  }
});

// A name that looks like code is data: it comes back whole and runs nothing.
const probe = spawnSync(luajit, ['-e', `package.path = './?.lua;' .. package.path
local P = require('ravensight.playtest_control'); local Web = require('ravensight.playtest_web')
io.write(Web.publishScript(P.encode({ camera = { name = '"});globalThis.pwned=1;({"' } })))`], { cwd: root, encoding: 'utf8', timeout: 30000 });
const window = {};
const context = vm.createContext({ window, JSON, Object });
vm.runInContext(`"use strict"; ${probe.stdout}`, context);
if (context.pwned || window.__ravensightView3d().camera.name !== '"});globalThis.pwned=1;({"') fail.push('a view text ran as code or did not come back whole');

for (const f of fail) console.log(`FAIL ${f}`);
console.log(`${vectors.web.publish.length + 1} checks, ${fail.length} failed`);
process.exit(fail.length ? 1 : 0);
