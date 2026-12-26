local SOURCE = "https://raw.githubusercontent.com/ThisIsFair/Animation-Market/Dev/Stance_Mono_Experimental.lua"
print("[Stance Dev] StanceDev started")
local function launch()
    assert(type(httpget) == "function" and type(loadstring) == "function", "Matcha HTTP/loadstring unavailable")
    for attempt = 1, 2 do
        local ok, body = pcall(httpget, SOURCE)
        if ok and type(body) == "string" and not body:find("\n%s*<")
            and body:match("^%s*local Players%s*=")
            and body:find("_G.StanceDevStats = function", 1, true)
            and body:find("Scheduler.connect", 1, true) then
            local previous = _G.StanceDevStats
            loadstring(body, "Stance_Mono_Experimental.lua")()
            assert(type(_G.StanceDevStats) == "function" and _G.StanceDevStats ~= previous,
                "Stance_Mono_Experimental.lua did not initialize")
            return
        end
        if attempt == 1 then task.wait(0.4) end
    end
    assert(false, "Stance_Mono_Experimental.lua did not return the expected Lua source")
end
_G.StanceDevLoaderStatus = "Starting Stance Dev"
local ok, reason = pcall(launch)
_G.StanceDevLoaderStatus = ok and "Stance Dev launched" or tostring(reason)
if not ok then warn("[Stance] ".._G.StanceDevLoaderStatus) end
