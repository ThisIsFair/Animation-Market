-- Run from the repo root with texlua or Lua 5.3+. Simulate Matcha's
-- dropped chunk results and the UI callbacks without launching the pack engine.
local function read(path)
    local handle = assert(io.open(path))
    local source = handle:read("*a")
    handle:close()
    return source
end
local mono = read("Stance_Mono_Experimental.lua")
local function section(first, after)
    local i = assert(mono:find(first, 1, true))
    local j = assert(mono:find(after, i, true))
    return assert(load(mono:sub(i, j-1)))
end
local loader = section("do\nlocal EMOTE_ENGINE_URL", "local PlaybackHealth")
local adapter = read("Stance_Emote_Engine.lua")
local body = adapter
game = {GetService=function() return {LocalPlayer={}} end}
function httpget() return body end
function loadstring(src)
    local chunk = load(src)
    return function() if chunk then chunk() end end
end
-- A failed legacy unload must leave the old UI and its cleanup handle intact.
local bootstrap = section("local Players", "local CENTER_BOTH_AXES")
local wrapper = assert(load(read("StanceDev.lua")))
local unloads, warning = 0, nil
function warn(message) warning=message end
_G.StanceUnload = function()
    assert(not _G.StanceEmotesTEST, "old UI unloaded before legacy cleanup")
    unloads = unloads + 1
end
local oldLoader = loadstring
function loadstring() return bootstrap end
for _, failure in ipairs({function() return false, "busy" end, function() error("busy") end}) do
    _G.StanceEmotesTEST = {Unload=failure}
    wrapper()
    assert(unloads==0 and _G.StanceEmotesTEST and warning:find("busy"))
    assert(_G.StanceDevLoaderStatus == warning)
end
_G.StanceEmotesTEST.Unload=function() _G.StanceEmotesTEST=nil return true end
_G.StanceEmoteEngine = {Stop=function() return false, "Wait for Play to finish" end}
wrapper()
assert(unloads==0 and warning:find("still stopping") and _G.StanceDevLoaderStatus==warning)
_G.StanceEmoteEngine.Stop=function() return true end
wrapper()
assert(unloads==1 and _G.StanceDevLoaderStatus=="Stance Dev launched")
_G.StanceEmoteEngine=nil
_G.StanceUnload=nil
loadstring=oldLoader
print("Legacy cleanup order and reload recovery passed")

UI = {}
loader()
local first = assert(UI.emoteEngine)
assert(first == _G.StanceEmoteEngine and not first.CanPlay())
for _, invalid in ipairs({"<html>not found</html>", "-- cached\nreturn Emotes",
                          "-- track-6\ninvalid syntax\nreturn Emotes"}) do
    body = invalid
    loader()
    assert(not UI.emoteEngine and UI.emoteEngineError and _G.StanceEmoteEngine == first)
end
body = adapter
loader()
assert(UI.emoteEngine and UI.emoteEngine ~= first and not UI.emoteEngineError)
assert(UI.emoteEngine.Unload())
dofile("StanceEmotesTEST.lua")
assert(_G.StanceEmotesTEST and _G.StanceEmotesTEST.Unload())
assert(not _G.StanceEmoteEngine)
print("Matcha loader tests passed")

local function noop() end
local buttons, tips, selected, supported, pending
local function render(view)
    buttons, tips = {}, {}
    UI.emoteView = view
    UI.renderEmotes(0, 0, 610, 400)
end
UI.button=function(_,_,_,_,_,id,fn) buttons[id]=fn end
UI.reg=function(_,_,_,_,id,fn,tip) tips[id]=tip end
UI.segmented,UI.input,UI.blur,UI.syncInput,UI.toast,UI.card = noop,noop,noop,noop,noop,noop
UI.catalogEmoteSearch,UI.emoteSearch,UI.emoteFilter,UI.visible = "","","all",true
UI.catalogEmotes = {{id="12",clip="12345678901234567",name="Hello",search="hello",creator="Maker"}}
UI.emoteEngine={
    PlayId=function(id) selected=id return true,"Requested" end,
    Stop=function() selected=nil return true,"Stopped" end,
    Status=function() return {active=selected~=nil,detail=selected and "Playing "..selected} end,
    CanPlay=function() return supported, "LoadAnimation unavailable" end,
}
State={emoteFavorites={},binds={}}
FS,TH,txt,fit,markDirty,alive=14,{},noop,tostring,noop,true
task={spawn=function(fn) pending=fn end}
section("do\nlocal EMOTE_DEFAULTS =", "local PAGES =")()
render("catalog")
buttons.catalogUse12()
assert(UI.emoteTestId=="12345678901234567")
render("test")
assert(not buttons.emotePlayId and tips.emoteTestStatus=="LoadAnimation unavailable")
supported=true
render("test")
buttons.emotePlayId()
buttons.emoteStopId()
pending()
assert(not selected and not UI.emoteBusy)
buttons.emotePlayId()
pending()
assert(UI.visible and selected=="12345678901234567")
for _, view in ipairs({"catalog","test","standard"}) do
    render(view)
    assert(buttons.emoteStop and tips.emoteActiveStatus=="Playing "..selected)
end
buttons.emoteStop()
assert(not selected)

-- A movement key should cancel playback even when the UI captures input.
-- Typing a name into search must not interrupt it.
inputBlocked, wheel, UI.bindGuard = true, {open=false}, 0
UI.rbxActive=function() return true end
function tick() return 1 end
function iskeypressed(key) return key==0x57 end
section("local emoteMoveKeys =", "local respawn =")()
selected="123456"
UI.focus="catalogEmoteSearchBox"
UI.processHotkeys()
assert(selected)
UI.focus=nil
UI.processHotkeys()
assert(not selected)
print("Menu, Stop and movement checks passed")
