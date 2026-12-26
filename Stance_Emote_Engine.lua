-- One private track on the character's existing Animator. Roblox handles
-- replication when the Animator was created on the server and the clip is allowed.
local player = game:GetService("Players").LocalPlayer
local Emotes = {Version = "track-6"}
local current, closed, nativeBusy = nil, false, false
local lastId, lastName, lastError, detail
local FADE, LOAD_TIMEOUT, MAX_DURATION = 0.12, 8, 35
local MOVEMENT_FADE, POLL_INTERVAL = 0.05, 0.04
local standard = {
    wave="507770239", point="507770453", cheer="507770818", laugh="507770677",
    dance="507771019", dance2="507776043", dance3="507777268",
}

local function fail(message)
    lastError = tostring(message)
    return false, lastError
end

local function childOfClass(parent, name)
    local ok, child = pcall(function() return parent:FindFirstChildOfClass(name) end)
    if ok and child then return child end
    return parent:FindFirstChild(name)
end

local function rig()
    local char = player and player.Character
    if not char then return nil, "Waiting for character" end
    local torso = char:FindFirstChild("LowerTorso")
    if not char:FindFirstChild("UpperTorso") or not torso then
        return nil, "Requires a loaded R15 character"
    end
    local hum = childOfClass(char, "Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    if not hum or not root or hum.Health <= 0 then return nil, "Waiting for a live character" end
    local animator = childOfClass(hum, "Animator")
    if not animator then return nil, "Waiting for the character's Animator" end
    return {char=char, hum=hum, root=root, torso=torso, animator=animator}
end

local function interrupted(s)
    if player.Character ~= s.char or s.hum.Parent ~= s.char or s.root.Parent ~= s.char
        or s.animator.Parent ~= s.hum then return "Character changed" end
    if s.hum.Health <= 0 then return "Character died" end
    local ok, moving = pcall(function() return s.hum.MoveDirection.Magnitude > 0.09 end)
    if ok and moving then return "Movement" end
    local jumping, jump = pcall(function() return s.hum.Jump end)
    if jumping and jump then return "Jump" end
    local seated, sit = pcall(function() return s.hum.Sit end)
    if seated and sit then return "Seated" end
    local readableFloor, inAir = pcall(function()
        local air = Enum.Material.Air
        return air ~= nil and s.hum.FloorMaterial == air
    end)
    if readableFloor and inAir then return "Airborne" end
    local readable, fast = pcall(function()
        local v = s.root.AssemblyLinearVelocity
        return v.X*v.X + v.Z*v.Z > 4 or math.abs(v.Y) > 5
    end)
    if readable and fast then return "Movement" end
end

-- Estimate the standing floor from the rig before the emote moves its joints.
-- The torso check is relative to the root, so moving the whole rig does not
-- turn an otherwise safe torso pose into an apparent downward animation.
local function sampleStandingPose(s)
    local ok, y, height = pcall(function() return s.root.Position.Y, s.root.Size.Y end)
    if not ok or type(y) ~= "number" or type(height) ~= "number" or height <= 0 then return end
    s.standingY, s.rootHeight = y, height
    local measured, floor, torsoY = pcall(function()
        local left = s.char:FindFirstChild("LeftFoot")
        local right = s.char:FindFirstChild("RightFoot")
        local floorY = math.min(left.Position.Y-left.Size.Y/2, right.Position.Y-right.Size.Y/2)
        return floorY, s.torso.Position.Y
    end)
    if measured and torsoY > floor then s.floorOffset = floor-y end
end

local function sinking(s)
    if not s.standingY then return false end
    local ok, below = pcall(function()
        local y = s.root.Position.Y
        if y < s.standingY-s.rootHeight/2 then return true end
        return s.floorOffset ~= nil and s.torso.Position.Y-y < s.floorOffset-s.rootHeight*0.15
    end)
    return ok and below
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
        lastId, lastName = s.id, s.name
        current = nil
        detail = message
        lastError = failed and message or nil
    end
    local track, copy = s.track, s.copy
    s.track, s.copy = nil, nil
    -- Let Roblox blend the pose back to the normal character animations.
    if track and s.started then
        task.spawn(function()
            task.wait((s.stopFade or FADE) + 0.05)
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
local function stop(s, reason, fade)
    if current ~= s then return true, "Already stopped" end
    s.reason = s.reason or reason
    s.stopFade = s.stopFade or fade or FADE
    if s.loading and not s.started then
        -- LoadAnimation may return after Stop, a respawn or even a reload.
        -- The returning coroutine disposes of its own result without playing it.
        s.cancelled = true
        finish(s, s.reason, s.failed)
        return true, detail
    end
    if s.inPlay then
        detail = "Stopping "..s.name.." after Play returns"
        return false, detail
    end
    if s.inStop then return false, "Stop in progress" end
    s.inStop = true
    local ok, result = pcall(function() return s.track:Stop(s.stopFade) end)
    s.inStop = false
    if current ~= s then return true, "Already stopped" end
    s.stopAccepted = s.stopAccepted or (ok and result ~= false)
    if s.stopAccepted and playing(s.track) == false then
        finish(s, s.reason, s.failed)
        return true, detail
    end
    local readable, removed = pcall(function()
        return s.char.Parent == nil or s.animator.Parent ~= s.hum or s.hum.Parent ~= s.char
    end)
    if readable and removed then
        finish(s, "Previous character removed")
        return true, detail
    end
    s.retryDelay = math.min((s.retryDelay or 0.05) * 2, 2)
    s.retryAt = tick() + s.retryDelay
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
    local function watch(signal, reason, triggered)
        pcall(function()
            local connection = signal():Connect(function(value)
                if current == s and not s.reason and triggered(value) then stop(s, reason, MOVEMENT_FADE) end
            end)
            s.connections[#s.connections+1] = connection
        end)
    end
    watch(function() return s.hum.Running end, "Movement",
        function(speed) return type(speed) == "number" and speed > 0.5 end)
    watch(function() return s.hum.Jumping end, "Jump", function(active) return active == true end)
    watch(function() return s.hum.Died end, "Character died", function() return true end)
    watch(function() return s.hum:GetPropertyChangedSignal("MoveDirection") end, "Movement", function()
        local ok, moving = pcall(function() return s.hum.MoveDirection.Magnitude > 0.09 end)
        return ok and moving
    end)
end

local function update(s)
    if s.reason then
        if s.inPlay or s.inStop then return end
        if s.stopAccepted and playing(s.track) == false then
            finish(s, s.reason, s.failed)
        elseif s.retryAt and tick() >= s.retryAt then
            stop(s, s.reason)
        end
        return
    end
    local reason = interrupted(s)
    if reason then stop(s, reason, MOVEMENT_FADE) return end
    if s.started and sinking(s) then
        stop(s, "Emote stopped because the character dipped below its standing pose", MOVEMENT_FADE)
        return
    end
    local elapsed = tick() - s.start
    if s.loading then
        if elapsed >= LOAD_TIMEOUT then
            s.failed = true
            stop(s, "Animation load timed out")
        end
        return
    end
    local active = playing(s.track)
    if active == nil then
        s.failed = true
        stop(s, "Lost track status")
    elseif elapsed >= MAX_DURATION then
        stop(s, "Emote time limit reached")
    elseif active and s.track.Length > 0 then
        if not s.observed then
            s.observed = true
            detail = "Playing "..s.name
        end
    elseif not active and s.observed then
        stop(s, "Finished "..s.name)
    elseif elapsed >= LOAD_TIMEOUT then
        s.failed = true
        stop(s, "Clip failed to load. Check the ID and experience permissions.")
    end
end

local function monitor(s)
    while current == s do
        task.wait(POLL_INTERVAL)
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
    if not object then return false end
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
    if playing(track) ~= false or not hasMethod(track, "Stop") or not hasMethod(track, "Play")
        or type(track.Length) ~= "number" then
        return false, "Runtime cannot monitor and stop animation tracks"
    end
    if Enum and Enum.AnimationPriority then track.Priority = Enum.AnimationPriority.Action end
    -- Leave loop behavior at the asset default on both clients. Local
    -- Looped overrides need not replicate. Always stop long-running clips.
    sampleStandingPose(s)
    reason = interrupted(s)
    if reason or s.cancelled then return false, reason or "Cancelled" end
    -- A runtime call can yield. Keep the track until Play returns, then send
    -- any queued Stop so it cannot race ahead of a late Play on the same track.
    s.started, s.inPlay = true, true
    local played, result = pcall(function() return track:Play(FADE) end)
    s.inPlay = false
    if not played then return false, tostring(result) end
    if result == false then return false, "Animation play rejected" end
    return true
end

local function playableRig()
    local ok, s, why = pcall(rig)
    if not ok then return nil, "Character changing. Wait for your R15 character." end
    if not s then return nil, why end
    if not hasMethod(s.animator, "LoadAnimation") then
        return nil, "LoadAnimation unavailable in this runtime. Use Standard /e."
    end
    return s
end

function Emotes.CanPlay()
    if closed then return false, "Emote player unloaded" end
    local s, why = playableRig()
    return s ~= nil, why
end

local function play(id, name)
    if closed then return fail("Emote player unloaded") end
    if nativeBusy then return fail("Standard emote request in progress") end
    if current then
        if current.reason then return false, detail or "Stop in progress" end
        local stopped, why = stop(current, "Switched emote")
        if not stopped then return false, why end
    end
    local s, why = playableRig()
    if not s then return fail(why) end
    s.id, s.name, s.loading = id, name or id, true
    current, lastError, detail = s, nil, "Loading "..s.name
    s.start = tick()
    watchMovement(s)
    task.spawn(function() monitor(s) end)
    local ok, ready, problem = pcall(prepare, s)
    s.loading = false
    if current ~= s then
        finish(s, "Cancelled")
        return false, s.reason or "Cancelled"
    end
    if s.reason then
        stop(s, s.reason)
        return false, s.reason
    end
    if not ok or not ready then
        local message = tostring(ok and problem or ready)
        if not s.started then
            finish(s, message, true)
        else
            s.failed = true
            stop(s, message)
        end
        return false, message
    end
    return true, detail
end

function Emotes.PlayId(value)
    local id = tostring(value or ""):match("^%s*(%d+)%s*$")
    if not id or id:match("^0+$") or #id < 6 or #id > 17 then return fail("Enter a 6-17 digit animation clip ID") end
    return play(id)
end
Emotes.PlayIdAnimator = Emotes.PlayId

local function tap(vk)
    local pressed=keypress(vk)
    if pressed==false then return false end
    task.wait(0.035)
    keyrelease(vk)
    task.wait(0.045)
    return true
end
local function keyboardEmote(name)
    if not standard[name] then return false,"Only standard /e commands support the keyboard fallback" end
    if type(keypress)~="function" or type(keyrelease)~="function" or type(isrbxactive)~="function" then
        return false,"Keyboard input unavailable in Matcha"
    end
    if closed or not isrbxactive() then return false,"Focus the Roblox window first" end
    if not tap(0xBF) then return false,"Could not open Roblox chat" end
    task.wait(0.22)
    if closed or not isrbxactive() then return false,"Roblox lost focus before typing" end
    keypress(0x11)
    tap(0x41)
    keyrelease(0x11)
    local command="/e "..name
    for i=1,#command do
        local ch=command:sub(i,i)
        local vk=ch=="/" and 0xBF or (ch==" " and 0x20 or string.byte(ch:upper()))
        if closed or not isrbxactive() or not tap(vk) then return false,"Keyboard command was interrupted" end
    end
    task.wait(0.10)
    if closed or not isrbxactive() then return false,"Roblox lost focus before sending" end
    if not tap(0x0D) then return false,"Could not submit emote command" end
    return true,"Keyboard command sent (visual playback not verified)"
end
-- When a runtime lacks track controls, Roblox can still handle its own
-- standard emotes. A native /e has no owned track and ends on movement.
local function nativePlay(name, useKeyboard)
    local char = player and player.Character
    local hum = char and childOfClass(char, "Humanoid")
    if not hum or hum.Health <= 0 then return false, "Waiting for a live character" end
    for _, method in ipairs({"PlayEmoteAsync", "PlayEmote"}) do
        local ok, played = pcall(function() return hum[method](hum, name) end)
        if closed or player.Character ~= char then return false, "Cancelled" end
        if ok and played == true then return true, "Roblox started "..name..". Move to stop." end
    end
    if useKeyboard == true then return keyboardEmote(name) end
    return false, "Native emote unavailable. Try Copy /e."
end

function Emotes.Play(value, useKeyboard)
    local name = tostring(value or ""):lower():match("^%s*(.-)%s*$")
    if not standard[name] then return fail("Unknown standard emote") end
    if closed then return fail("Emote player unloaded") end
    if nativeBusy then return fail("Standard emote request in progress") end
    if current or Emotes.CanPlay() then return play(standard[name], name) end
    nativeBusy = true
    local ok, success, message = pcall(nativePlay, name, useKeyboard)
    nativeBusy = false
    if not ok or not success then return fail(ok and message or success) end
    lastId, lastName, lastError, detail = nil, name, nil, message
    return true, message
end

function Emotes.Command(value)
    local name = tostring(value or ""):lower()
    if not standard[name] then return nil, "Unknown standard emote" end
    return "/e "..name
end

function Emotes.Status()
    local s = current
    return {active=s ~= nil, busy=nativeBusy or (s and s.loading) or false, lastAssetId=s and s.id or lastId,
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
