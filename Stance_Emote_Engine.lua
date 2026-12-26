-- One private track on the character's existing Animator. Roblox handles
-- replication when the Animator was created on the server and the clip is allowed.
local player = game:GetService("Players").LocalPlayer
local Emotes = {Version = "owned-track-4"}
local current, closed = nil, false
local lastId, lastName, lastError, detail
local FADE, LOAD_TIMEOUT = 0.12, 8
local standard = {
    wave="507770239", point="507770453", cheer="507770818", laugh="507770677",
    dance="507771019", dance2="507776043", dance3="507777268",
}

local function fail(message)
    lastError = tostring(message)
    return false, lastError
end

local function rig()
    local char = player and player.Character
    if not char then return nil, "Waiting for character" end
    if not char:FindFirstChild("UpperTorso") or not char:FindFirstChild("LowerTorso") then
        return nil, "Requires a loaded R15 character"
    end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    if not hum or not root or hum.Health <= 0 then return nil, "Waiting for a live character" end
    local animator = hum:FindFirstChildOfClass("Animator")
    if not animator then return nil, "Waiting for the character's Animator" end
    return {char=char, hum=hum, root=root, animator=animator}
end

local function interrupted(s)
    if player.Character ~= s.char or s.hum.Parent ~= s.char or s.root.Parent ~= s.char
        or s.animator.Parent ~= s.hum then return "Character changed" end
    if s.hum.Health <= 0 then return "Character died" end
    local ok, moving = pcall(function() return s.hum.MoveDirection.Magnitude > 0.09 end)
    if ok and moving then return "Movement" end
    local jumping, jump = pcall(function() return s.hum.Jump end)
    if jumping and jump then return "Jump" end
    local v = s.root.AssemblyLinearVelocity
    if v and (v.X*v.X + v.Z*v.Z > 4 or math.abs(v.Y) > 5) then return "Movement" end
end

local function destroy(obj)
    if obj then pcall(function() obj:Destroy() end) end
end

local function finish(s, message, failed)
    for _, connection in ipairs(s.connections) do
        pcall(function() connection:Disconnect() end)
    end
    s.connections = {}
    if current == s then
        current = nil
        detail = message
        lastError = failed and message or nil
    end
    local track, copy = s.track, s.copy
    s.track, s.copy = nil, nil
    -- Let Roblox blend the pose back to the normal character animations.
    if track and s.started then
        task.spawn(function()
            task.wait(FADE + 0.05)
            destroy(track)
            destroy(copy)
        end)
    else
        destroy(track)
        destroy(copy)
    end
end

local function playing(track)
    local ok, value = pcall(function() return track.IsPlaying end)
    if ok and type(value) == "boolean" then return value end
end

-- A failed Stop must retain the handle. Refuse overlapping playback and let
-- both the monitor and the Stop button retry the same track.
local function stop(s, reason)
    if current ~= s then return true, "Already stopped" end
    s.reason = s.reason or reason
    if s.loading then
        s.cancelled = true
        detail = "Cancelling load"
        return true, detail
    end
    pcall(function() s.track:Stop(FADE) end)
    if current ~= s then return true, "Already stopped" end
    if playing(s.track) == false then
        finish(s, s.reason, s.failed)
        return true, detail
    end
    local readable, removed = pcall(function()
        return player.Character ~= s.char or s.animator.Parent ~= s.hum or s.hum.Parent ~= s.char
    end)
    if readable and removed then
        finish(s, "Previous character removed")
        return true, detail
    end
    s.retryAt = tick() + 0.4
    detail = "Stop unconfirmed. Retrying before another emote can play."
    return fail(detail)
end

function Emotes.Stop()
    if not current then return true, "No active emote" end
    return stop(current, "Stopped")
end

-- Events catch quick taps between polls. Matcha builds without these
-- signals still use MoveDirection, Jump and root velocity in interrupted().
local function watchMovement(s)
    s.connections = {}
    local function watch(event, reason, triggered)
        pcall(function()
            local connection = s.hum[event]:Connect(function(value)
                if current == s and not s.reason and triggered(value) then stop(s, reason) end
            end)
            s.connections[#s.connections+1] = connection
        end)
    end
    watch("Running", "Movement", function(speed) return type(speed) == "number" and speed > 0.5 end)
    watch("Jumping", "Jump", function(active) return active == true end)
end

local function update(s)
    if s.reason then
        if tick() >= s.retryAt then stop(s, s.reason) end
        return
    end
    local reason = interrupted(s)
    if reason then stop(s, reason) return end
    local active = playing(s.track)
    if active == nil then
        s.failed = true
        stop(s, "Lost track status")
    elseif active and s.track.Length > 0 then
        if not s.observed then
            s.observed = true
            detail = "Playing "..s.name
        end
    elseif not active and s.observed then
        finish(s, "Finished "..s.name)
    elseif tick() - s.start >= LOAD_TIMEOUT then
        s.failed = true
        stop(s, "Clip failed to load. Check the ID and experience permissions.")
    end
end

local function monitor(s)
    while current == s do
        task.wait(0.06)
        if current ~= s then return end
        local ok, err = pcall(update, s)
        if not ok and current == s then
            s.failed = true
            stop(s, "Playback interrupted: "..tostring(err))
        end
    end
end

local function clipId(animation)
    local ok, uri = pcall(function() return animation.AnimationId end)
    if not ok or type(uri) ~= "string" then return nil end
    return uri:match("^rbxassetid://(%d+)$") or uri:match("[?&]id=(%d+)") or uri:match("^(%d+)$")
end

local function hasMethod(object, name)
    local ok, method = pcall(function() return object[name] end)
    return ok and type(method) == "function"
end

-- Use the Animation asset, never the game's track or a changed idle slot.
local function existingClip(s, id)
    local templates = {}
    for _, child in ipairs(s.char:GetDescendants()) do
        if child:IsA("Animation") then
            if id and clipId(child) == id then return child, templates end
            templates[#templates+1] = child
        end
    end
    if id then
        -- Some experiences already have a track for this clip. Load our
        -- own track from its source so stopping never affects the original.
        local ok, animation = pcall(function()
            local track = s.animator:GetTrackByAnimationId("rbxassetid://"..id)
            return track and track.Animation
        end)
        if ok and animation and clipId(animation) == id then return animation, templates end
        local found, shared = pcall(function()
            local storage = game:GetService("ReplicatedStorage")
            for _, name in ipairs({"Emotes", "Animations", "StanceEmotes"}) do
                local folder = storage:FindFirstChild(name)
                if folder then
                    for _, item in ipairs(folder:GetDescendants()) do
                        if item:IsA("Animation") and clipId(item) == id then return item end
                    end
                end
            end
        end)
        if found and shared then return shared, templates end
    end
    return nil, templates
end

local function findClip(s)
    local animate = s.char:FindFirstChild("Animate")
    local folder = animate and standard[s.name] and animate:FindFirstChild(s.name)
    local named = folder and folder:FindFirstChildOfClass("Animation")
    local namedId = named and clipId(named)
    if namedId then
        s.id = namedId
        return named
    end
    local existing, templates = existingClip(s, s.id)
    if existing then return existing end
    local reason = "No matching clip or Animation template"
    for _, template in ipairs(templates) do
        if s.cancelled then return nil, "Cancelled" end
        local ok, copy = pcall(function() return template:Clone() end)
        if ok and copy and copy ~= template then
            local changed = pcall(function() copy.AnimationId = "rbxassetid://"..s.id end)
            if changed and clipId(copy) == s.id then
                s.copy = copy
                return copy
            end
            destroy(copy)
            reason = "Cloned Animation rejected the requested clip ID"
        elseif not ok and not hasMethod(template, "Clone") then
            reason = "No matching clip. Matcha does not expose Animation:Clone."
        else
            reason = "No matching clip. Character animations could not be cloned."
        end
    end
    return nil, reason
end

local function prepare(s)
    local reason = interrupted(s)
    if reason then return false, "Stand still before playing an emote" end
    local clip, why = findClip(s)
    if not clip then return false, why end
    if s.cancelled then return false, "Cancelled" end
    -- Never borrow a track from Animate, even if it uses the same ID.
    local ok, track = pcall(function() return s.animator:LoadAnimation(clip) end)
    if not ok or not track then return false, "Animator:LoadAnimation unavailable or clip denied" end
    s.track = track
    if s.cancelled then return false, "Cancelled" end
    if playing(track) ~= false or type(track.Stop) ~= "function" or type(track.Length) ~= "number" then
        return false, "Runtime cannot monitor and stop animation tracks"
    end
    if Enum and Enum.AnimationPriority then track.Priority = Enum.AnimationPriority.Action end
    if standard[s.name] then track.Looped = s.name:sub(1,5) == "dance" end
    reason = interrupted(s)
    if reason or s.cancelled then return false, reason or "Cancelled" end
    s.start = tick()
    s.started = true
    track:Play(FADE)
    return true
end

local function playableRig()
    local s, why = rig()
    if not s then return nil, why end
    if not hasMethod(s.animator, "LoadAnimation") then
        return nil, "LoadAnimation unavailable"
    end
    return s
end

function Emotes.CanPlay()
    local s, why = playableRig()
    return s ~= nil, why
end

local function play(id, name)
    if closed then return fail("Emote player unloaded") end
    if current then
        if current.loading then return fail("An emote is loading") end
        local stopped, why = stop(current, "Switched emote")
        if not stopped then return false, why end
    end
    local s, why = playableRig()
    if not s then return fail(why) end
    s.id, s.name, s.loading = id, name or id, true
    current, lastError, detail = s, nil, "Loading "..s.name
    watchMovement(s)
    local ok, ready, problem = pcall(prepare, s)
    s.loading = false
    lastId, lastName = s.id, s.name
    if not ok or not ready or s.cancelled then
        local message = s.cancelled and "Cancelled" or tostring(ok and problem or ready)
        if not s.started then
            finish(s, message, not s.cancelled)
        else
            s.failed = not s.cancelled
            if not stop(s, message) then task.spawn(function() monitor(s) end) end
        end
        return false, message
    end
    task.spawn(function() monitor(s) end)
    return true, detail
end

function Emotes.PlayId(value)
    local id = tostring(value or ""):match("^%s*(%d+)%s*$")
    if not id or #id < 6 or #id > 17 then return fail("Enter a 6-17 digit animation clip ID") end
    return play(id)
end
Emotes.PlayIdAnimator = Emotes.PlayId

function Emotes.Play(value)
    local name = tostring(value or ""):lower():match("^%s*(.-)%s*$")
    if not standard[name] then return fail("Unknown standard emote") end
    return play(standard[name], name)
end

function Emotes.Command(value)
    local name = tostring(value or ""):lower()
    if not standard[name] then return nil, "Unknown standard emote" end
    return "/e "..name
end

function Emotes.Status()
    local s = current
    return {active=s ~= nil, busy=s and s.loading or false, lastAssetId=s and s.id or lastId,
        lastName=s and s.name or lastName, lastError=lastError, detail=detail,
        phase=not s and "idle" or s.reason and "stopping" or s.observed and "playing" or "loading"}
end

function Emotes.Inspect(value)
    local s, why = rig()
    if not s then return false, why end
    local id = tostring(value or ""):match("^%s*(%d+)%s*$")
    local load = hasMethod(s.animator, "LoadAnimation")
    local existing, templates = existingClip(s, id)
    local clone = false
    for _, template in ipairs(templates) do
        if hasMethod(template, "Clone") then clone = true break end
    end
    local source = existing and "matching clip" or ("Clone="..tostring(clone))
    local report = "LoadAnimation="..tostring(load)..", "..source
    print("[Stance/Emotes] "..report.." (clip "..(id or "unspecified")..")")
    return load and (existing ~= nil or clone), report
end

function Emotes.Unload()
    closed = true
    local ok, message = Emotes.Stop()
    if not ok then return false, message end
    if _G.StanceEmoteEngine == Emotes then
        _G.StanceEmoteEngine, _G.StanceEmoteEngineUnload = nil, nil
    end
    return true, message
end

-- A standalone legacy player may still own an idle override on hot reload.
local legacy = _G.StanceEmotesTEST
if legacy and legacy.Version ~= Emotes.Version and legacy.Unload then
    local ok, result = pcall(legacy.Unload)
    if not ok or result ~= true then
        warn("Previous emote player could not release its idle override")
        return
    end
end
if _G.StanceEmoteEngineUnload then
    local ok, result = pcall(_G.StanceEmoteEngineUnload)
    if not ok or result == false then return end
end
_G.StanceEmoteEngine = Emotes
_G.StanceEmoteEngineUnload = Emotes.Unload
return Emotes
