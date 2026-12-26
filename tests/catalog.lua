-- Exercise the loader and catalog UI from the monolithic Dev script without
-- booting Roblox. The fake filesystem stores the original download verbatim.
local file = assert(io.open("Stance_Mono_Experimental.lua"))
local source = file:read("*a")
file:close()
local function section(first, after)
    local start = assert(source:find(first, 1, true))
    local finish = assert(source:find(after, start, true))
    return source:sub(start, finish-1)
end
local loader = assert(load(section("local SLOTS =", "if type(_G.StanceEngineUnload)") ..
    "return PACKS, catalogWarning"))
local function library(id, clip)
    return {packs={[id]={rows={{"walk","WalkAnim","123456"}}}},
        emotes={[id]={name="  Greeting ",creator="Maker",clipId=clip}}}
end
local data = {old=library("10","111111"), fresh=library("20","123456789012345"),
    invalid=library("30","broken"), partial={packs={},emotes={}}}
HttpService = {JSONDecode=function(_, body) return assert(data[body]) end}
local disk, response, folder, writes, corrupt
function httpget() return response end
function isfile() return disk~=nil end
function readfile() return assert(disk) end
function makefolder(name) assert(name=="SpooferConfig") folder=true end
function writefile(path, body)
    assert(folder and path=="SpooferConfig/MarketplaceResolved.json")
    writes=writes+1
    disk=corrupt and "truncated" or body
    corrupt=false
end
local function check(old, download, expectedDisk, expectedWrites, expectedId, warning, truncate)
    UI = {}
    disk,response,folder,writes,corrupt=old,download,false,0,truncate
    local packs, message = loader()
    assert(disk == expectedDisk and writes == expectedWrites)
    assert((message ~= nil)==warning)
    assert(#packs==1 and packs[1].id==expectedId)
    assert(#UI.catalogEmotes==1 and UI.catalogEmotes[1].id==expectedId)
end
check(nil,"fresh","fresh",1,"20",false)
check("fresh","fresh","fresh",0,"20",false)
for _,bad in ipairs({"","404","invalid","partial"}) do
    check("old",bad,"old",0,"10",true)
end
check("old","fresh","old",2,"20",true,true)
check("old","fresh","fresh",1,"20",false)

local function noop() end
local buttons,selected,filter = {},nil,nil
UI.button=function(_,_,_,_,_,id,fn) buttons[id]=fn end
UI.reg=function(_,_,_,_,id,fn) buttons[id]=fn end
UI.segmented=function(_,_,_,_,_,_,fn) filter=fn end
UI.input,UI.blur,UI.syncInput,UI.toast,UI.card,UI.circle,UI.emptyState,UI.footer =
    noop,noop,noop,noop,noop,noop,noop,noop
UI.hit=function() return false end
UI.emoteEngine={
    PlayId=function(id) selected=id return true,"Play" end,
    Stop=function() selected=nil return true,"Stop" end,
    Status=function() return {active=selected~=nil,lastAssetId=selected} end,
}
UI.emoteView="catalog"
State={emoteFavorites={}}
FS,TH,txt,fit,markDirty,alive=14,{},noop,tostring,noop,true
math.clamp=function(x,a,b) return math.max(a,math.min(x,b)) end
task={spawn=function(fn) fn() end}
assert(load(section("do\nlocal EMOTE_DEFAULTS =", "local PAGES =")))()
local function render()
    buttons={}
    UI.renderEmotes(0,0,610,400)
end
render()
buttons.catalogRow20()
assert(selected=="123456789012345")
render()
buttons.catalogUse20()
assert(selected==nil)
filter("saved")
render()
assert(not buttons.catalogRow20)
filter("all")
render()
buttons.catalogSave20()
filter("saved")
UI.catalogEmoteSearch="maker"
render()
assert(buttons.catalogRow20 and State.emoteFavorites["20"])
print("Catalog refresh and emote controls passed")

-- The overlay can block Roblox movement input. Typing in search must not
-- cancel a playing track even when the search contains WASD or spaces.
inputBlocked, wheel, State.binds, UI.bindGuard = true, {open=false}, {}, 0
UI.rbxActive=function() return true end
function tick() return 1 end
function iskeypressed(key) return key==0x57 end
assert(load(section("local emoteMoveKeys =", "local respawn =")))()
buttons.catalogRow20()
UI.focus="catalogEmoteSearchBox"
UI.processHotkeys()
assert(selected)
UI.focus=nil
UI.processHotkeys()
assert(not selected)
print("Overlay movement cancellation passed")

-- Missing track APIs should leave search, saving and /e copy accessible.
UI.emoteEngine.CanPlay=function() return false,"LoadAnimation unavailable" end
UI.emoteEngine.Command=function(name) return "/e "..name end
local copied
function setclipboard(s) copied=s end
render()
assert(UI.emoteBlocked and not buttons.emoteStopId)
buttons.catalogUse20()
assert(not selected and UI.emoteView=="test")
render()
assert(not buttons.emotePlayId and buttons.emoteInspect)
UI.emoteView,UI.emoteSearch,UI.emoteFilter="standard","","all"
render()
assert(not buttons.emotePlaywave)
buttons.emoteCopywave()
assert(copied=="/e wave")
UI.emoteEngine.CanPlay=function() return true end
function tick() return 3 end
render()
assert(not UI.emoteBlocked and buttons.emotePlaywave)
print("Unsupported runtime and recovery checks passed")
