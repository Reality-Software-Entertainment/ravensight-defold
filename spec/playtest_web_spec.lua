-- The 3D view on a web page (contract section 10) against the `web` section
-- of spec/pause-hook-vectors.json: the two global names, and every
-- `publish` row through the publisher with a stand-in for html5.run that
-- keeps the page's marker and the global the code defines. The code itself
-- is run in a real JavaScript engine by test/web-publish.mjs.

local P = require('ravensight.playtest_control')
local Web = require('ravensight.playtest_web')

local function readVectors()
  local sys = rawget(_G, 'sys')
  local root = '.'
  if sys and sys.get_config_string then
    local ok, value = pcall(sys.get_config_string, 'ravensight_test.root', '.')
    if ok and value ~= '' then root = value end
  end
  local f = assert(io.open(root .. '/spec/pause-hook-vectors.json', 'rb'))
  local text = f:read('*a')
  f:close()
  return assert(P.decode(text), 'vectors decode')
end
local V = readVectors()

local tests = {}
local function test(name, fn) tests[#tests + 1] = { name, fn } end
local function eq(a, b, msg)
  assert(a == b, (msg or '') .. ': expected ' .. tostring(b) .. ', got ' .. tostring(a))
end

local function gameView(v)
  if v == 'NaN' then return 0 / 0 end
  if v == 'Infinity' then return math.huge end
  if v == '-Infinity' then return -math.huge end
  if v == P.NULL then return nil end
  if type(v) ~= 'table' then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = gameView(x) end
  return out
end

local function sameView(got, want, msg)
  if type(want) == 'number' then
    assert(type(got) == 'number' and math.abs(got - want) <= 0.001, msg .. ': expected ' .. tostring(want) .. ', got ' .. tostring(got))
    return
  end
  if type(want) ~= 'table' then eq(got, want, msg) return end
  assert(type(got) == 'table', msg .. ': not a table')
  if P.isArray(want) then
    eq(#got, #want, msg .. ' length')
    for k = 1, #want do sameView(got[k], want[k], msg .. '[' .. k .. ']') end
    return
  end
  for k, v in pairs(want) do sameView(got[k], v, msg .. '.' .. k) end
  for k in pairs(got) do assert(want[k] ~= nil, msg .. ': unexpected key ' .. tostring(k)) end
end

--- A page: its marker (absent when the row has none) and what the code the
--- SDK hands html5.run does to it. The publish code is fixed text around one
--- JSON string literal, which is read back here as the page would.
local PREFIX = '(function(t){Object.defineProperty(window,"' .. Web.GLOBAL .. '"'
local function page(row)
  local p = { runs = 0, global = nil }
  function p.run(code)
    p.runs = p.runs + 1
    if code == Web.MARKER_SCRIPT then
      local m = row.marker
      return (P.isObject(m)) and '1' or '0'
    end
    assert(code:sub(1, #PREFIX) == PREFIX, 'only the publish code reaches the page: ' .. code:sub(1, 80))
    local literal = code:match('%)%((".*")%)$')
    assert(literal, 'the view goes in as one string literal')
    local text = P.decode(literal)
    assert(type(text) == 'string', 'the literal is a JSON string')
    p.global = text
    return '1'
  end
  function p.call()
    if p.global == nil then return nil, false end
    return P.decode(p.global), true
  end
  return p
end

test('web: the global and the marker match the vectors', function()
  eq(Web.GLOBAL, V.web.global, 'global')
  eq(Web.MARKER, V.web.marker, 'marker')
end)

test('web: every publish row defines what the vectors say', function()
  for _, row in ipairs(V.web.publish) do
    local p = page(row)
    local provider
    if row.provider == 'view' then
      local view = gameView(row.view)
      provider = function() return view end
    elseif row.provider == 'no_view' then
      provider = function() return nil end
    elseif row.provider == 'throws' then
      provider = function() error('provider failed') end
    end
    local publisher = Web.newPublisher(p.run)
    publisher.tick(provider)
    publisher.tick(provider)
    local value, published = p.call()
    eq(published, row.expect.published, row.name .. ': published')
    if row.expect.published then
      if row.expect.view3d == P.NULL or row.expect.view3d == nil then
        assert(value == P.NULL, row.name .. ': answers null')
      else
        sameView(value, row.expect.view3d, row.name)
      end
    end
  end
end)

test('web: the marker is read once, and an unchanged view is not published again', function()
  local row = { marker = setmetatable({}, getmetatable(P.decode('{}'))) }
  local p = page(row)
  local view = { camera = { position = { 0, 1, 2 }, forward = { 0, 0, -1 }, up = { 0, 1, 0 }, obstructed = false } }
  local publisher = Web.newPublisher(p.run)
  publisher.tick(function() return view end)
  eq(p.runs, 2, 'one look at the marker and one publish')
  publisher.tick(function() return view end)
  eq(p.runs, 2, 'the same view is not sent again')
  view.camera.position = { 0, 1, 3 }
  publisher.tick(function() return view end)
  eq(p.runs, 3, 'a changed view is sent')
  publisher.tick(nil)
  eq(p.runs, 4, 'a cleared provider is sent as null')
  assert(p.call() == P.NULL, 'the cleared view answers null')
  publisher.tick(nil)
  eq(p.runs, 4, 'and only once')
end)

test('web: a page that refuses the code publishes nothing and stays quiet', function()
  local runs = 0
  local publisher = Web.newPublisher(function() runs = runs + 1; error('EvalError: refused by the content policy') end)
  publisher.tick(function() return nil end)
  publisher.tick(function() return nil end)
  eq(runs, 1, 'an unreadable marker is not a playtest, and is not asked again')
end)

test('web: no provider and nothing published asks the page nothing', function()
  local runs = 0
  local publisher = Web.newPublisher(function() runs = runs + 1 return '1' end)
  publisher.tick(nil)
  eq(runs, 0, 'nothing asked')
end)

test('web: the code never carries the view as code', function()
  local nasty = '"});alert(1);({"'
  local code = Web.publishScript(P.encode({ camera = { name = nasty } }))
  local literal = code:match('%)%((".*")%)$')
  eq(P.decode(P.decode(literal)).camera.name, nasty, 'the text comes back whole')
  assert(not code:find('alert(1);', 1, true) or code:find('\\"', 1, true), 'quotes are escaped inside the literal')
end)

return tests
