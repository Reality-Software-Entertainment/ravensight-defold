-- ravensight/playtest_web.lua: the 3D view on a web page (pause hook
-- contract section 10), for an HTML5 build.
--
-- A web build has no socket, so the pause hook never runs there. On a page
-- the playtest runner marked (window.__RAVENSIGHT_PLAYTEST__ is an object),
-- once the game registered its view provider, the SDK defines
-- window.__ravensightView3d (not enumerable): a function of no arguments that
-- answers the encoded view (as the pause hook encodes it), or null. A
-- player's page is never marked, so on it nothing is defined.
--
-- Defold's only bridge to the page is html5.run, which evaluates its text.
-- The SDK hands it fixed code with the view as a JSON string literal, never
-- the view as code; the page then answers JSON.parse of that text. A page
-- whose content policy refuses eval makes html5.run fail: the SDK catches it
-- and publishes nothing. Nothing here reaches the Ravensight API.
--
-- This file needs nothing from the engine: the caller passes html5.run.
local PlaytestControl = require('ravensight.playtest_control')

local M = {}

M.GLOBAL = '__ravensightView3d'
M.MARKER = '__RAVENSIGHT_PLAYTEST__'

--- The code that answers "1" on a marked page (the marker is an object, not
--- null), "0" otherwise.
M.MARKER_SCRIPT = '(function(m){return typeof m==="object"&&m!==null?"1":"0"})(window.' .. M.MARKER .. ')'

--- The code that publishes `text` (the encoded view as JSON, or "" for
--- none): the global becomes JSON.parse bound to it, as the Godot SDK does.
function M.publishScript(text)
  if text == '' then text = 'null' end
  return '(function(t){Object.defineProperty(window,"' .. M.GLOBAL
    .. '",{value:JSON.parse.bind(JSON,t),configurable:true,enumerable:false,writable:false});return"1"})('
    .. PlaytestControl.encode(text) .. ')'
end

--- The text the global answers for this provider now: the encoded view as
--- JSON, or "" when there is none (no view, a provider that failed, a view
--- that cannot be sent).
function M.viewText(provider)
  if type(provider) ~= 'function' then return '' end
  local view = PlaytestControl.readView3d(provider)
  if view == PlaytestControl.NULL then return '' end
  return PlaytestControl.encode(view)
end

--- A publisher for one page. run is html5.run (a function from code to the
--- string it evaluated to). tick(provider) once a frame: on a marked page,
--- publishes the provider's view whenever it changed; a provider cleared
--- after a view was published answers null. Returns the publisher.
function M.newPublisher(run)
  local self = { marked = nil, published = false, sent = nil }
  local function call(code)
    local ok, out = pcall(run, code)
    if not ok then return nil end
    return out
  end
  function self.tick(provider)
    if self.marked == false then return end
    if provider == nil and not self.published then return end
    if self.marked == nil then
      -- The runner marks the page before any page script runs, so one look is enough.
      self.marked = call(M.MARKER_SCRIPT) == '1'
      if not self.marked then return end
    end
    local text = M.viewText(provider)
    if self.published and text == self.sent then return end
    if call(M.publishScript(text)) == '1' then
      self.published = true
      self.sent = text
    end
  end
  return self
end

return M
