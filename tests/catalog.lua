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
    return {version=1,packs={[id]={menuName="Pack "..id,rows={{"walk","WalkAnim","123456"}}}},
        emotes={[id]={name="  Greeting ",creator="Maker",clipId=clip}}}
end
local data = {old=library("10","111111"), fresh=library("20","123456789012345"),
    invalid=library("30","broken"), partial={version=1,packs={},emotes={}},
    badPack=library("40","123456"), missingEmotes=library("50","123456"),
    wrongVersion=library("60","123456")}
data.badPack.packs["40"].rows[1][3]="broken"
data.missingEmotes.emotes=nil
data.wrongVersion.version=2
HttpService = {JSONDecode=function(_, body) return assert(data[body]) end}
local disk, response, folder, writes, corrupt
function httpget(url)
    assert(url:match("/Dev/SpooferConfig/MarketplaceResolved.json$"))
    if response=="offline" then error("offline") end
    return response
end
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
check("invalid","fresh","fresh",1,"20",false)
check("fresh","fresh","fresh",0,"20",false)
for _,bad in ipairs({"","404","offline","invalid","partial","missingEmotes","badPack","wrongVersion"}) do
    check("old",bad,"old",0,"10",true)
end
check("old","fresh","old",2,"20",true,true)
check("old","fresh","fresh",1,"20",false)
print("Catalog replacement, offline fallback and write recovery passed")
