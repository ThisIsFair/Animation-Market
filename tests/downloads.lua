-- Run with texlua from the repository root. Exercise actual source checks,
-- substituting module exports so no Roblox runtime or HTTP access is needed.
local function read(path)
    local f = assert(io.open(path))
    local text = f:read("*a")
    f:close()
    return text
end
local dev, ui = "StanceDev.lua", "Stance_Mono_Experimental.lua"
local animation, emote = "Stance_Animation_Engine.lua", "Stance_Emote_Engine.lua"
local files = {}
for _, name in ipairs({dev,ui,animation,emote}) do files[name]=read(name) end
local start = assert(files[ui]:find("if type(_G.StanceEngineUnload)",1,true))
local stop = assert(files[ui]:find("local PlaybackHealth",start,true))
local init = assert(load(files[ui]:sub(start,stop-1)))
ENGINE_URL, State = animation, {}
local attempts, compiled, replies, warnings
local function reset(fakes)
    attempts, compiled, replies, warnings = {}, {}, fakes, {}
    UI = {}
    _G.StanceDevLoaderStatus = nil
end
task = {wait=function(seconds) assert(seconds>0) end}
function warn(message) warnings[#warnings+1]=message end
function httpget(url)
    local name = assert(url:match("([%w_]+%.lua)"))
    attempts[name] = (attempts[name] or 0)+1
    local response = replies[name] and replies[name][attempts[name]]
    if response==false then error("network unavailable") end
    return response or files[name]
end
function loadstring(body,name)
    compiled[name]=(compiled[name] or 0)+1
    assert(body==files[name], "invalid response reached compiler")
    if name==dev then return assert(load(body)) end
    return function()
        if name==ui then
            init()
            _G.StanceDevStats=function() end
        elseif name==animation then
            _G.StanceAnimationEngine={ApplyRows=function() end}
        elseif name==emote then
            _G.StanceEmoteEngine={PlayId=function() end,Version="owned-track-4"}
        end
    end
end

local html="\n<!DOCTYPE html>\n"..string.rep("unavailable ",200).."owned-track-4"
reset({[dev]={html},[ui]={false},[animation]={""},[emote]={html}})
dofile("StanceLoader.lua")
assert(_G.StanceDevLoaderStatus=="Stance Dev launched")
assert(engine and UI.emoteEngine)
for name in pairs(files) do assert(attempts[name]==2 and compiled[name]==1,name) end

for name,source in pairs(files) do
    local mixed = source:gsub("\n","\n  <html>\n",1)
    for _,bad in ipairs({"",html,mixed,"503 Service Unavailable",source:sub(1,math.floor(#source/2))}) do
        reset({[name]={bad,bad}})
        dofile("StanceLoader.lua")
        assert(attempts[name]==2 and not compiled[name],name)
        if name==animation then
            assert(not engine and engineError:find(name,1,true) and UI.emoteEngine)
        elseif name==emote then
            assert(engine and not UI.emoteEngine and UI.emoteEngineError:find(name,1,true))
        else
            assert(_G.StanceDevLoaderStatus:find(name,1,true))
        end
    end
end
reset({[emote]={html}})
_G.StanceEmoteEngine=nil
dofile("StanceEmotesTEST.lua")
assert(not compiled[emote] and #warnings==1)
reset({})
loadstring=function() return function() end end
dofile("StanceDev.lua")
assert(_G.StanceDevLoaderStatus:find("did not initialize",1,true))
print("Download validation, retry, isolation and stale export tests passed")
