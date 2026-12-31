-- Everything that touches Unreal objects of Your Happy Place (UE 5.1).
local UEHelpers = require("UEHelpers")
local Game = {}
Game.__index = Game

local SHOPPER_MESH = "/Game/Models/Shopper/ShopperWalk.ShopperWalk"
local SHOPPER_WALK = "/Game/Models/Shopper/ShopperWalk_Anim.ShopperWalk_Anim"
local CYLINDER = "/Engine/BasicShapes/Cylinder.Cylinder"
local EYE_HEIGHT = 64
local NO_COLLISION, MOVABLE = 0, 2
local NO_TURN = { Pitch = 0, Yaw = 0, Roll = 0 }

function Game.new(config)
    return setmetatable({ config = config, avatars = {}, found = {} }, Game)
end

local function valid(o) return o ~= nil and o:IsValid() end

-- YHPCOOP_LOG names an extra log file, for testing two games on one computer.
local extraLog = os.getenv("YHPCOOP_LOG")

function Game:log(text)
    print("[YHPCoop] " .. text .. "\n")
    local f = extraLog and io.open(extraLog, "a")
    if f then
        f:write(os.date("%H:%M:%S "), text, "\n")
        f:close()
    end
end

function Game:say(text)
    self:log(text)
    if not valid(self.world) then return end
    UEHelpers.GetKismetSystemLibrary():PrintString(self.world, text, true, false,
        { R = 1, G = 1, B = 1, A = 1 }, 5.0, FName("YHPCoop"))
end

-- Forgets the old map's objects as soon as a new map starts.
function Game:forgetMap() self.pc, self.world = nil, nil end

-- Returns the current map's short name, or nil while there is no usable player.
function Game:currentMap()
    if not valid(self.pc) or not valid(self.world) then
        self.pc = UEHelpers.GetPlayerController()
        if not valid(self.pc) then return nil end
        self.world = self.pc:GetWorld()
        if not valid(self.world) then self.pc = nil return nil end
        -- Every map load, a reload included, makes a new controller.
        self.worldAddress, self.changed = self.world:GetAddress(), true
        self.map = self.world:GetFullName():match("([^%./]+)$")
        self.avatars, self.found, self.camera, self.spectateReady = {}, {}, nil, false
        self:log("map " .. tostring(self.map))
    end
    return self.map
end

function Game:mapChanged()
    local changed = self.changed
    self.changed = false
    return changed
end

function Game:pawn()
    local pawn = self.pc.Pawn
    if valid(pawn) then return pawn end
end

-- Actors of a class in the current map, looked up once per map.
function Game:actors(class)
    if not self.found[class] then
        local list = {}
        for _, a in ipairs(FindAllOf(class) or {}) do
            if a:IsValid() and a:GetWorld():GetAddress() == self.worldAddress then list[#list + 1] = a end
        end
        self.found[class] = list
    end
    return self.found[class]
end

function Game:playerPos()
    local pawn = self:pawn()
    if not pawn then return nil end
    local l, r = pawn:K2_GetActorLocation(), self.pc:GetControlRotation()
    return { x = l.X, y = l.Y, z = l.Z, pitch = r.Pitch, yaw = r.Yaw, roll = 0 }
end

function Game:openLevel(name)
    self:log("opening " .. name)
    UEHelpers.GetGameplayStatics():OpenLevel(self.world, FName(name), true, "")
end

---------------------------------------------------------------- section exits

-- Stops the game's own exit from loading the next map until releaseExit.
function Game:holdExit(kind)
    if kind == "trigger" then
        local a = self:actors("LoadLevelTrigger_C")[1]
        if a then
            a.Box:SetCollisionEnabled(NO_COLLISION)
            return { kind = kind, actor = a, box = a.Box }
        end
    elseif kind == "timer" then
        local a = self:actors("LoadLevelTimer_C")[1]
        if a then
            local gate = { kind = kind, at = a.Time }
            a:K2_DestroyActor() -- also cancels its running delay
            return gate
        end
    else
        local a = self:actors("ElevatorLoadLevel_C")[1]
        if not a then
            -- Section 11 has no such elevator. There the exit is the one without
            -- a destination; those with one are rides inside the section.
            for _, e in ipairs(self:actors("ElevatorInteract_C")) do
                if not e.Destination then a = e end
            end
        end
        if a then
            local gate = { kind = kind, actor = a, ready = a.Active }
            a.Active = false -- pressing the button now only plays its error sound
            return gate
        end
    end
    self:log("no " .. kind .. " exit found in map " .. tostring(self.map))
end

function Game:exitReached(gate)
    if gate.kind == "timer" then
        return UEHelpers.GetGameplayStatics():GetTimeSeconds(self.world) >= gate.at
    end
    local pawn = self:pawn()
    if not pawn or not valid(gate.box) then return false end
    local p, c, e = pawn:K2_GetActorLocation(), gate.box:K2_GetComponentLocation(), gate.box:GetScaledBoxExtent()
    local dx, dy, dz = p.X - c.X, p.Y - c.Y, p.Z - c.Z
    local function within(axis, extent, radius)
        return math.abs(dx * axis.X + dy * axis.Y + dz * axis.Z) <= extent + radius
    end
    return within(gate.box:GetForwardVector(), e.X, 40) and within(gate.box:GetRightVector(), e.Y, 40)
        and within(gate.box:GetUpVector(), e.Z, 90)
end

function Game:exitPressed(gate)
    if not valid(gate.actor) then return false end
    if gate.actor.Active then -- a lever has just powered the elevator
        gate.ready = true
        gate.actor.Active = false
    end
    return gate.ready and gate.actor.ElevatorError:IsPlaying()
end

function Game:releaseExit(gate, next)
    local pawn = self:pawn()
    if gate.kind == "elevator" and valid(gate.actor) and pawn then
        gate.actor.Active = true
        gate.actor.ElevatorError:Stop()
        gate.actor:Interact(pawn) -- the game's own ride, which loads the next map
        return
    end
    if pawn then pawn:SceneTransitionCut() end
    ExecuteInGameThreadWithDelay(1500, function() self:openLevel(next) end)
end

--------------------------------------------------------------------- puzzles

-- Pool valves (section 7) and elevator power levers (sections 10 and 9).
function Game:puzzles()
    if not self.found.puzzles then
        local list = {}
        for class, flag in pairs({ PoolDrainValve_C = "Finished", ElevatorActivator_C = "Used" }) do
            for _, a in ipairs(self:actors(class)) do
                list[#list + 1] = { actor = a, flag = flag, name = a:GetFName():ToString() }
            end
        end
        self.found.puzzles = list
    end
    return self.found.puzzles
end

function Game:puzzleUsed(p) return valid(p.actor) and p.actor[p.flag] == true end
function Game:usePuzzle(p) if valid(p.actor) then p.actor:Interact() end end

----------------------------------------------------------------------- death

-- The shopper in section 11 is the only thing in the game that kills. After the
-- last elevator (CaughtEnd) being caught is the ending, not a death.
function Game:caught()
    local s = self:actors("Shopper_C")[1]
    return valid(s) and s.Caught == true and s.CaughtEnd ~= true
end

function Game:die()
    local s = self:actors("Shopper_C")[1]
    if valid(s) then s:K2_DestroyActor() end -- cancels its pending level reload
    self.pc:SetIgnoreMoveInput(true)
    self.pc:SetIgnoreLookInput(true)
end

function Game:spectate(pos)
    local at = { X = pos.x, Y = pos.y, Z = pos.z + EYE_HEIGHT }
    local rot = { Pitch = pos.pitch, Yaw = pos.yaw, Roll = pos.roll }
    if not valid(self.camera) then
        self.camera = self.world:SpawnActor(StaticFindObject("/Script/Engine.CameraActor"), at, rot)
        if not valid(self.camera) then return end
    end
    self.camera:K2_SetActorLocationAndRotation(at, rot, false, {}, true)
    if not self.spectateReady then
        self.spectateReady = true
        -- Undoes the black screen and mute from being caught.
        local pawn = self:pawn()
        if pawn then pawn:CutRespawn(pawn:GetTransform(), 0.0) end
        self.pc:SetViewTargetWithBlend(self.camera, 0.0, 0, 0.0, false)
    end
end

--------------------------------------------------------------------- avatars

local function asset(path)
    local o = StaticFindObject(path)
    if not valid(o) then
        LoadAsset(path)
        o = StaticFindObject(path)
    end
    if valid(o) then return o end
end

function Game:spawnHuman(at)
    local mesh = asset(SHOPPER_MESH)
    if not mesh then return nil end
    local actor = self.world:SpawnActor(StaticFindObject("/Script/Engine.SkeletalMeshActor"), at, NO_TURN)
    if not valid(actor) then return nil end
    local body = actor.SkeletalMeshComponent
    body:SetSkinnedAssetAndUpdate(mesh, true)
    local walk = asset(SHOPPER_WALK)
    if walk then body:PlayAnimation(walk, true) end
    return { actor = actor, body = body, z = self.config.avatarZ, yaw = self.config.avatarYaw, walks = walk ~= nil }
end

function Game:spawnCylinder(at)
    local actor = self.world:SpawnActor(StaticFindObject("/Script/Engine.StaticMeshActor"), at, NO_TURN)
    if not valid(actor) then return nil end
    actor:SetMobility(MOVABLE)
    actor.StaticMeshComponent:SetStaticMesh(asset(CYLINDER))
    actor:SetActorScale3D({ X = 0.5, Y = 0.5, Z = 1.8 })
    return { actor = actor, z = 0, yaw = 0 }
end

function Game:moveAvatar(id, pos, visible)
    local a = self.avatars[id]
    if not a or not valid(a.actor) then
        local at = { X = pos.x, Y = pos.y, Z = pos.z }
        if self.config.avatar == "human" then
            local ok, made = pcall(self.spawnHuman, self, at)
            a = ok and made or nil
            if not a then self:log("human model failed, using a cylinder: " .. tostring(made)) end
        end
        a = a or self:spawnCylinder(at)
        if not a then return end
        a.actor:SetActorEnableCollision(false) -- must not set off triggers or block doors
        a.x, a.y, a.h, a.shown, a.moving = pos.x, pos.y, pos.z, true, true
        self.avatars[id] = a
    end
    local dx, dy, dz = pos.x - a.x, pos.y - a.y, pos.z - a.h
    local k = dx * dx + dy * dy + dz * dz > 500 * 500 and 1 or 0.35 -- jump on teleports
    a.x, a.y, a.h = a.x + dx * k, a.y + dy * k, a.h + dz * k
    a.actor:K2_SetActorLocationAndRotation({ X = a.x, Y = a.y, Z = a.h + a.z },
        { Pitch = 0, Yaw = pos.yaw + a.yaw, Roll = 0 }, false, {}, true)
    local moving = dx * dx + dy * dy > 4
    if a.walks and moving ~= a.moving then
        a.moving = moving
        a.body:SetPlayRate(moving and 1.0 or 0.0)
    end
    if visible ~= a.shown then
        a.shown = visible
        a.actor:SetActorHiddenInGame(not visible)
    end
end

function Game:hideAvatar(id)
    local a = self.avatars[id]
    if a and a.shown and valid(a.actor) then
        a.shown = false
        a.actor:SetActorHiddenInGame(true)
    end
end

function Game:removeAvatar(id)
    local a = self.avatars[id]
    self.avatars[id] = nil
    if a and valid(a.actor) then a.actor:K2_DestroyActor() end
end

function Game:removeAvatars()
    for id in pairs(self.avatars) do self:removeAvatar(id) end
end

return Game
