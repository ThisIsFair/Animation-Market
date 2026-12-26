-- Run from the repo root with Lua 5.3+ or texlua. No network or game required.
local now, queue = 0, {}
function tick() return now end
local function resume(co)
    local ok, wait = coroutine.resume(co)
    assert(ok, wait)
    if coroutine.status(co) ~= "dead" then
        queue[#queue+1] = {at=now+wait, co=co}
    end
end
task = {wait=coroutine.yield, spawn=function(fn) resume(coroutine.create(fn)) end}
local function advance(dt)
    local deadline = now + dt
    while true do
        local nextIndex
        for i, entry in ipairs(queue) do
            if entry.at <= deadline and (not nextIndex or entry.at < queue[nextIndex].at) then
                nextIndex = i
            end
        end
        if not nextIndex then break end
        local job = table.remove(queue, nextIndex)
        now = job.at
        resume(job.co)
    end
    now = deadline
end

local function destroy(self) self.destroyed = true end
local template = {AnimationId="rbxassetid://111111", Destroy=destroy}
function template:IsA(kind) return kind == "Animation" end
function template:Clone() return {Destroy=destroy} end
local tracks = {}
local function load(_, clip)
    local track = {clip=clip, IsPlaying=false, Length=2, Destroy=destroy, stops=0}
    function track:Play()
        self.IsPlaying = true
    end
    function track:Stop(fade)
        assert(fade > 0)
        self.stops = self.stops + 1
        self.stopFade = fade
        if self.broken then error("temporary failure") end
        if self.reject then return false end
        if not self.ignore then self.IsPlaying = false end
    end
    tracks[#tracks+1] = track
    return track
end
local player = {}
local function spawnRig()
    local char = {Parent={}, UpperTorso={}, LowerTorso={Position={Y=3}},
        LeftFoot={Position={Y=0.5}, Size={Y=1}}, RightFoot={Position={Y=0.5}, Size={Y=1}}}
    char.HumanoidRootPart = {Parent=char, Position={Y=3}, Size={Y=2}, AssemblyLinearVelocity={X=0,Y=0,Z=0}}
    local hum = {Parent=char, Health=100, MoveDirection={Magnitude=0}}
    local animator = {Parent=hum, LoadAnimation=load}
    function char:FindFirstChild(name) return self[name] end
    function char:FindFirstChildOfClass(kind) if kind=="Humanoid" then return hum end end
    function char:GetDescendants() return {template} end
    function hum:FindFirstChildOfClass(kind) if kind=="Animator" then return animator end end
    player.Character = char
    return char, hum, animator
end
game = {GetService=function() return {LocalPlayer=player} end}
Enum = {AnimationPriority={Action=2}, Material={Air="Air"}}
local char, hum, animator = spawnRig()
local e = dofile("Stance_Emote_Engine.lua")
local function play(id)
    assert(e.PlayId(id or "222222"))
    return tracks[#tracks]
end
local function idle()
    advance(0.35)
    assert(not e.Status().active and #queue==0, "leaked active track or task")
end

assert(not e.PlayId("bad"))
assert(e.Inspect())
-- No clone support on the first template must not block the others.
local originalList = char.GetDescendants
local blocked = {IsA=template.IsA, Clone=function() return nil end}
function char:GetDescendants() return {blocked, template} end
local other = play()
assert(other.clip.AnimationId=="rbxassetid://222222" and e.Stop())
idle()
assert(other.clip.destroyed)
function char:GetDescendants() return {blocked} end
assert(not e.PlayId("222222"))
assert(e.Status().lastError:find("could not be cloned",1,true))
blocked.Clone = nil
assert(not e.PlayId("222222"))
assert(e.Status().lastError:find("Animation:Clone",1,true))
animator.LoadAnimation = nil
assert(not e.CanPlay())
assert(not e.Inspect("222222"))
local before = #tracks
assert(not e.PlayId("222222"))
assert(#tracks == before and not e.Status().active)
assert(e.Status().lastError:find("LoadAnimation unavailable",1,true))
animator.LoadAnimation = load

-- A borrowed source must never be rewritten, stopped or destroyed.
local shared = {AnimationId="rbxassetid://222222",IsA=template.IsA,Destroy=destroy}
local borrowed = {Animation=shared,IsPlaying=true,Stop=function(self) self.IsPlaying=false end}
function animator:GetTrackByAnimationId() return borrowed end
assert(e.Inspect("222222"))
assert(play().clip==shared and e.Stop())
idle()
assert(borrowed.IsPlaying and not shared.destroyed)
animator.GetTrackByAnimationId=nil
local getService=game.GetService
function game:GetService(name)
    assert(name=="ReplicatedStorage")
    return {FindFirstChild=function(_,folder)
        if folder=="Emotes" then return {GetDescendants=function() return {shared} end} end
    end}
end
assert(not e.PlayId("333333"))
local fromFolder=play()
assert(fromFolder.clip==shared)
hum.MoveDirection.Magnitude=1
idle()
assert(fromFolder.stops==1 and not shared.destroyed and shared.AnimationId=="rbxassetid://222222")
hum.MoveDirection.Magnitude=0
game.GetService=getService
char.GetDescendants=originalList

local first = play("12345678901234567")
assert(first.clip.AnimationId == "rbxassetid://12345678901234567")
advance(0.1)
assert(e.Status().phase=="playing")
local second = play()
advance(0.3)
assert(first.stops==1 and first.destroyed and first.clip.destroyed)
assert(second.IsPlaying and second.stops==0)
assert(e.Stop() and e.Stop())
idle()
assert(second.stops==1)

for _, mode in ipairs({"walk","jump","velocity","death","end","respawn","airborne","seat"}) do
    local t = play()
    advance(0.1)
    if mode=="walk" then hum.MoveDirection.Magnitude=1
    elseif mode=="jump" then hum.Jump=true
    elseif mode=="velocity" then char.HumanoidRootPart.AssemblyLinearVelocity.X=4
    elseif mode=="death" then hum.Health=0
    elseif mode=="end" then t.IsPlaying=false
    elseif mode=="respawn" then spawnRig()
    elseif mode=="airborne" then hum.FloorMaterial=Enum.Material.Air
    elseif mode=="seat" then hum.Sit=true end
    idle()
    assert(t.destroyed and not t.IsPlaying and t.stops==1, mode)
    char, hum, animator = spawnRig()
end

-- A running or jumping event can start and end between velocity samples.
for _, event in ipairs({"Running", "Jumping"}) do
    local callback, disconnected
    hum[event] = {Connect=function(_, fn)
        callback = fn
        return {Disconnect=function() disconnected=true end}
    end}
    local t = play()
    callback(false)
    callback(0)
    assert(t.IsPlaying)
    callback(event=="Running" and 1 or true)
    assert(not t.IsPlaying and t.stops==1 and disconnected)
    hum[event] = nil
    local replay = play()
    callback(event=="Running" and 1 or true)
    assert(replay.IsPlaying and e.Stop())
    idle()
end

for _, part in ipairs({"HumanoidRootPart", "LowerTorso"}) do
    local t = play()
    local position = char[part].Position
    position.Y = 2.5
    advance(0.08)
    assert(t.IsPlaying, "ordinary pose change should play")
    local dippedY = part=="HumanoidRootPart" and 1.8 or -0.5
    position.Y = dippedY
    idle()
    assert(t.stops==1 and t.destroyed and position.Y==dippedY, "ground guard must only stop the emote")
    assert(e.Status().detail:find("dipped",1,true))
    position.Y = 3
end

local moveChanged, disconnected
function hum:GetPropertyChangedSignal(property)
    assert(property=="MoveDirection")
    return {Connect=function(_, fn)
        moveChanged = fn
        return {Disconnect=function() disconnected=true end}
    end}
end
local tapped = play()
hum.MoveDirection.Magnitude=1
moveChanged()
hum.MoveDirection.Magnitude=0
assert(not tapped.IsPlaying and tapped.stopFade==0.05 and disconnected)
hum.GetPropertyChangedSignal=nil
idle()

for _, fault in ipairs({"ignore","broken"}) do
    local t = play()
    t[fault] = true
    assert(not e.Stop() and e.Status().phase=="stopping")
    assert(not e.PlayId("333333") and tracks[#tracks]==t)
    t[fault] = false
    advance(0.6)
    idle()
    assert(t.destroyed and not t.IsPlaying)
end

-- Local playback can already look stopped when the runtime rejects Stop.
-- Keep the owned handle across a character swap until a Stop is accepted.
local rejected = play()
rejected.IsPlaying, rejected.reject = false, true
assert(not e.Stop() and e.Status().phase=="stopping")
char, hum, animator = spawnRig()
advance(0.2)
assert(e.Status().active and not rejected.destroyed and rejected.stops>1)
rejected.reject = false
advance(0.7)
idle()
assert(rejected.destroyed)

-- A yielding Play can start after the movement request. Stop must be sent
-- after Play completes and the next emote must wait for that result.
animator.LoadAnimation = function(a, clip)
    local track = load(a, clip)
    function track:Play()
        task.wait(0.2)
        assert(not self.destroyed and self.stops==0)
        self.IsPlaying = true
    end
    return track
end
task.spawn(function() assert(not e.PlayId("222222")) end)
local pendingPlay = tracks[#tracks]
hum.MoveDirection.Magnitude=1
advance(0.08)
hum.MoveDirection.Magnitude=0
assert(e.Status().phase=="stopping" and not e.PlayId("333333"))
idle()
assert(pendingPlay.destroyed and pendingPlay.stops==1 and not pendingPlay.IsPlaying)
animator.LoadAnimation = load

local failed = play()
failed.Length = 0
advance(8.5)
idle()
assert(e.Status().lastError and failed.stops==1)
animator.LoadAnimation = nil
assert(not e.PlayId("222222"))
idle()
animator.LoadAnimation = function(a, clip)
    task.wait(0.2)
    return load(a, clip)
end
task.spawn(function() assert(not e.PlayId("333333")) end)
assert(e.Status().busy and e.Stop())
idle()
assert(tracks[#tracks].destroyed and not tracks[#tracks].IsPlaying)
animator.LoadAnimation = load

assert(e.Play("dance2"))
assert(tracks[#tracks].Looped == nil)
dofile("StanceEmotesTEST.lua")
local standalone = _G.StanceEmotesTEST
assert(standalone.IsActive() and standalone.Stop())
idle()
assert(standalone.Play("111111"))
assert(tracks[#tracks].clip==template)
assert(e.Unload())
idle()
assert(not e.Play("wave") and not standalone.IsActive())
assert(not template.destroyed and template.AnimationId=="rbxassetid://111111")
print("Emote lifecycle tests passed")

local legacyUnloaded = false
_G.StanceEmotesTEST = {Unload=function()
    legacyUnloaded = true
    _G.StanceEmotesTEST = nil
    return true
end}
e = dofile("Stance_Emote_Engine.lua")
assert(legacyUnloaded)
local old = play()
old.ignore = true
assert(dofile("Stance_Emote_Engine.lua")==nil)
assert(_G.StanceEmoteEngine==e and old.IsPlaying)
old.ignore = false
advance(0.9)
idle()
local replacement = dofile("Stance_Emote_Engine.lua")
assert(replacement and replacement~=e and old.destroyed)
assert(replacement.Play("wave"))
assert(e.Unload() and _G.StanceEmoteEngine==replacement)
assert(replacement.Stop() and replacement.Unload())
idle()
print("Emote reload tests passed")

-- Reproduce delayed loads, a stalled load, and a track disappearing during
-- playback. Only the current request may start a track or update its status.
char, hum, animator = spawnRig()
e = dofile("Stance_Emote_Engine.lua")
local function delayed(seconds)
    animator.LoadAnimation = function(a, clip)
        task.wait(seconds)
        return load(a, clip)
    end
    task.spawn(function() assert(not e.PlayId("456789")) end)
    animator.LoadAnimation = load
end
delayed(0.2)
local replacementTrack = play("654321")
advance(0.4)
local late = tracks[#tracks]
assert(late ~= replacementTrack and late.destroyed and not late.IsPlaying)
assert(replacementTrack.IsPlaying and e.Status().lastAssetId=="654321")
assert(e.Stop())
idle()
delayed(9)
advance(8.2)
assert(not e.Status().active and e.Status().lastError:find("timed out"))
advance(1)
assert(tracks[#tracks].destroyed and not tracks[#tracks].IsPlaying)
idle()

local loop = play()
advance(35.4)
assert(loop.stops == 1 and loop.destroyed and not loop.IsPlaying)
idle()

local detached = play()
animator.Parent = nil
idle()
assert(detached.stops == 1 and detached.destroyed)
char, hum, animator = spawnRig()
animator.LoadAnimation = function(a, clip)
    local track = load(a, clip)
    track.Stop = nil
    return track
end
assert(not e.PlayId("222222"))
assert(tracks[#tracks].destroyed and not tracks[#tracks].IsPlaying)
idle()

-- Emulate the documented Matcha surface without Animator control or
-- Instance.new. No idle, pack, physics or game-owned track may be touched.
animator.LoadAnimation = nil
_G.StanceAnimationEngine = setmetatable({}, {__index=function() error("pack engine accessed") end})
local count = #tracks
assert(not e.CanPlay() and not e.PlayId("222222"))
assert(e.Command("wave")=="/e wave")
assert(not e.Play("wave",false) and not e.Status().busy)
function hum:PlayEmoteAsync(name) return name=="wave" end
assert(e.Play("wave",false))
assert(#tracks==count and hum.PlatformStand==nil and not e.Status().active)
assert(template.AnimationId=="rbxassetid://111111" and not template.destroyed)
assert(e.Unload())
idle()
print("Delayed loads, timeout and limited runtime checks passed")
