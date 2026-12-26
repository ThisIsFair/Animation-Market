local url = "https://raw.githubusercontent.com/ThisIsFair/Animation-Market/Dev/StanceDev.lua"
print("[Stance Dev] StanceLoader started")
local function launch()
    assert(type(httpget) == "function" and type(loadstring) == "function", "Matcha HTTP/loadstring unavailable")
    for attempt = 1, 2 do
        local ok, body = pcall(httpget, url)
        if ok and type(body) == "string" and not body:find("\n%s*<")
            and body:match("^%s*local SOURCE = ")
            and body:find("_G.StanceDevLoaderStatus", 1, true) and body:find("Stance Dev launched", 1, true) then
            return loadstring(body, "StanceDev.lua")()
        end
        if attempt == 1 then task.wait(0.4) end
    end
    assert(false, "StanceDev.lua did not return the expected Lua source")
end
local ok, reason = pcall(launch)
if not ok then
    _G.StanceDevLoaderStatus = tostring(reason)
    warn("[Stance] ".._G.StanceDevLoaderStatus)
end
