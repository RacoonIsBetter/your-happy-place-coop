-- Test driver, never shipped: plays the real game by itself. Copy this folder
-- to ue4ss/Mods with an empty enabled.txt, and start one game with the
-- environment variable YHPCOOP_ROLE=A and, for two players, another with B.
-- It only uses the game's own objects, so the co-op mod is tested as it ships.
local UEHelpers = require("UEHelpers")
local role = os.getenv("YHPCOOP_ROLE")
if not role then return end

local wait = role == "A" and 8 or 16 -- B reaches every exit later than A
local map, since, last, clock
local wasCaught = false
local file = os.getenv("YHPCOOP_LOG")
local function log(s)
    print(string.format("[YHPTest %s] %s\n", role, s))
    local f = file and io.open(file, "a")
    if f then f:write(os.date("%H:%M:%S "), "TEST ", s, "\n") f:close() end
end
local function one(class)
    for _, a in ipairs(FindAllOf(class) or {}) do
        if a:IsValid() and a:GetFullName():find("/Maps/" .. map .. ".", 1, true) then return a end
    end
end
local function report(pawn)
    local l, s = pawn:K2_GetActorLocation(), {}
    for class, flag in pairs({ PoolDrainValve_C = "Finished", ElevatorActivator_C = "Used" }) do
        for _, a in ipairs(FindAllOf(class) or {}) do s[#s + 1] = a:GetFName():ToString() .. "=" .. tostring(a[flag]) end
    end
    for _, a in ipairs(FindAllOf("SkeletalMeshActor") or {}) do
        local p = a:K2_GetActorLocation()
        s[#s + 1] = string.format("body@%.0f,%.0f,%.0f", p.X, p.Y, p.Z)
    end
    log(string.format("map %s t=%d me@%.0f,%.0f,%.0f %s", map, os.time() - since, l.X, l.Y, l.Z, table.concat(s, " ")))
end

LoopInGameThreadWithDelay(1000, function()
    local ok, err = pcall(function()
        local pc = UEHelpers.GetPlayerController()
        if not pc:IsValid() then return end
        local world = pc:GetWorld()
        local now = world:GetFullName():match("([^%./]+)$")
        local seconds = UEHelpers.GetGameplayStatics():GetTimeSeconds(world)
        local reloaded = clock and seconds < clock
        clock = seconds
        if now ~= map or reloaded then
            map, since, last = now, os.time(), nil
            log("entered " .. map)
        end
        local t = os.time() - since
        if map == "MainMenu" then
            if t == 5 then UEHelpers.GetGameplayStatics():OpenLevel(world, FName("0"), true, "") end
            return
        end
        local pawn = pc.Pawn
        if not pawn or not pawn:IsValid() then return end
        if t % 5 == 0 then report(pawn) end
        if t < wait or last == t then return end
        last = t
        -- A does every puzzle, B only checks that they arrive.
        if role == "A" and t == wait then
            for _, class in ipairs({ "PoolDrainValve_C", "ElevatorActivator_C" }) do
                for _, a in ipairs(FindAllOf(class) or {}) do log("using " .. a:GetFName():ToString()) a:Interact() end
            end
            if map == "11" and not wasCaught then
                local s = one("Shopper_C")
                if s then log("pretending the shopper caught us") wasCaught = true s.Caught = true return end
            end
        end
        if map == "11" and role == "A" and wasCaught and one("Shopper_C") == nil then return end -- spectating
        local trigger = one("LoadLevelTrigger_C")
        if trigger then
            pawn:K2_SetActorLocation(trigger.Box:K2_GetComponentLocation(), false, {}, true)
        else
            local lift = one("ElevatorLoadLevel_C")
            if not lift then
                for _, e in ipairs(FindAllOf("ElevatorInteract_C") or {}) do
                    if e:IsValid() and not e.Destination and e:GetFullName():find("/Maps/" .. map .. ".", 1, true) then lift = e end
                end
            end
            if not lift or lift.Used then return end
            -- Stand at the button first, as a player would. The mod listens for its sound.
            if t % 4 == 1 and lift.Button:IsValid() then
                pawn:K2_SetActorLocation(lift.Button:K2_GetActorLocation(), false, {}, true)
            elseif t % 4 == 3 then
                log("pressing the exit button")
                lift:Interact(pawn)
            end
        end
    end)
    if not ok then log("error: " .. tostring(err)) end
end)
log("driver loaded")
