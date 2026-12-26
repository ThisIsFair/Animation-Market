-- Compatibility entry point for standalone Dev users. Share the UI's player.
local previous = _G.StanceEmotesTEST
if previous and previous.Unload then
    local ok, result = pcall(previous.Unload)
    if not ok or result == false then
        warn("Could not unload the previous emote player")
        return
    end
end
local function engine()
    local e = _G.StanceEmoteEngine
    if e and e.Version == "track-5" then return e end
end
local owned
if not engine() then
    local url = "https://raw.githubusercontent.com/ThisIsFair/Animation-Market/Dev/Stance_Emote_Engine.lua?v=track-5"
    local ok, problem = pcall(function()
        local source = httpget(url)
        assert(type(source) == "string" and source:match("^%s*%-%-") and not source:find("\n%s*<")
            and source:find("track-5", 1, true) and source:match("return Emotes%s*$"),
            "Stance_Emote_Engine.lua did not return the expected Lua source")
        local before = engine()
        loadstring(source, "Stance_Emote_Engine.lua")()
        owned = engine()
        assert(owned and owned ~= before, "Emote player failed to initialize")
    end)
    if not ok then warn(tostring(problem)) return end
end

local P = {Version="track-5"}
function P.Play(id)
    local e = engine()
    if not e then return false, "Player unloaded" end
    return e.PlayId(id)
end
function P.Stop()
    local e = engine()
    if not e then return true, "Player unloaded" end
    return e.Stop()
end
P.Restore = P.Stop
function P.Info()
    local e = engine()
    local status = e and e.Status() or {}
    return {active=status.active == true, phase=status.phase or "idle", clip=status.lastAssetId,
        last=status.lastError or status.detail or "Idle"}
end
function P.IsActive() return P.Info().active end
function P.Check()
    local info = P.Info()
    print("[Stance] "..info.phase.." - "..info.last)
    return true, info.last
end
function P.Report()
    local e = engine()
    if not e then return false, "Player unloaded" end
    return e.Inspect()
end
function P.Unload()
    if _G.StanceEmotesTEST ~= P then return true end
    local ok, message = true, nil
    if owned and owned == engine() then ok, message = owned.Unload()
    elseif engine() then ok, message = P.Stop() end
    if ok then _G.StanceEmotesTEST = nil end
    return ok, message
end
_G.StanceEmotesTEST = P
