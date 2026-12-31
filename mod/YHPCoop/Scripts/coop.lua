-- Applies the co-op rules to the game. All engine access goes through `game`
-- (see game.lua), so this file can be tested without Unreal.
local Coop = {}
Coop.__index = Coop

-- How each section ends, read from the game's own Blueprints. The first map is "0".
Coop.SECTIONS = {
    ["0"]   = { index = 1,  exit = "trigger",  next = "0_2" },
    ["0_2"] = { index = 2,  exit = "elevator", next = "2" },
    ["2"]   = { index = 3,  exit = "timer",    next = "3" },
    ["3"]   = { index = 4,  exit = "trigger",  next = "4" },
    ["4"]   = { index = 5,  exit = "timer",    next = "5" },
    ["5"]   = { index = 6,  exit = "elevator", next = "6" },
    ["6"]   = { index = 7,  exit = "trigger",  next = "7" },
    ["7"]   = { index = 8,  exit = "elevator", next = "8" },
    ["8"]   = { index = 9,  exit = "elevator", next = "10" },
    ["10"]  = { index = 10, exit = "elevator", next = "9" },
    ["9"]   = { index = 11, exit = "elevator", next = "11" },
    -- The last elevator starts the finale, where the shopper catches everyone.
    ["11"]  = { index = 12, exit = "elevator", next = "12" },
    ["12"]  = { index = 13 },
}
local FIRST, CREDITS, MENU = "0", "12", "MainMenu"
local LEAVE_DISTANCE = 600 -- walking this far from the button cancels waiting

function Coop.new(net, game)
    local c = setmetatable({ net = net, game = game, section = FIRST, events = {}, frame = 0 }, Coop)
    c:resetMap()
    net:on("welcome", function(id, mode)
        game:say("Connected as player " .. id .. (mode == "shareddeath" and " (shared death)" or ""))
    end)
    net:on("state", function(section) c:setSection(section) c:checkMap() end)
    net:on("join", function(p) game:say(p.name .. " is here") end)
    net:on("left", function(p)
        game:removeAvatar(p.id)
        if c.spectating == p.id then c.spectating = nil end
        game:say(p.name .. " left")
    end)
    net:on("event", function(key) c.events[key] = true end)
    net:on("wait", function(have, need)
        if have > 0 then game:say("Waiting for everyone: " .. have .. " of " .. need) end
    end)
    net:on("dead", function(id, me)
        local p = net.players[id]
        if net.mode == "shareddeath" then
            game:say((me and "You" or p and p.name or "Someone") .. " died. Everyone starts over.")
        elseif me then game:say("You died. Press N to watch another player.")
        elseif p then game:say(p.name .. " died") end
    end)
    net:on("advance", function(section) c:setSection(section) c:proceed() end)
    net:on("reload", function(section, by)
        c:setSection(section)
        c.finished = false
        if by == 0 then c:checkMap() elseif c.map ~= MENU then c:open(c.section) end
    end)
    net:on("unavailable", function(err)
        game:say("Co-op is off: start Host co-op.bat or Join co-op.bat (" .. err .. ")")
    end)
    net:on("offline", function(reason)
        c.events = {}
        game:removeAvatars()
        game:say("Co-op disconnected: " .. reason)
        if c.dead then c:open(c.map) end
    end)
    return c
end

function Coop:resetMap()
    self.gate, self.atGate, self.dead, self.spectating = nil, false, false, nil
    self.leaving, self.buttonAt, self.following = false, nil, false
end

function Coop:setSection(section)
    self.section = section or FIRST
    self.events = {}
end

function Coop:open(section)
    if self.leaving then return end
    self.leaving = true
    self.game:openLevel(section)
end

-- Called when a new map has loaded.
function Coop:mapLoaded(map)
    local last = self.map
    self.map = map
    self:resetMap()
    self.game:removeAvatars()
    if map == MENU then
        -- If the others are already done, the section is back at the first one.
        if last == CREDITS and self.section == CREDITS and self.net:connected() then
            self.finished = true
            self.net:sendGate("end")
        end
        return
    end
    self:checkMap()
end

-- Joins the others if they are in another section, otherwise holds the exit.
function Coop:checkMap()
    local s = Coop.SECTIONS[self.map]
    if not s or not self.net:connected() or self.leaving then return end
    -- After the credits, a player who starts again waits in the first section
    -- until the others have finished too.
    local early = self.finished and self.map == FIRST
    if self.map ~= self.section and not early then return self:open(self.section) end
    if s.exit and not self.gate then self.gate = self.game:holdExit(s.exit) end
end

-- Everyone is ready, or we are playing alone: leave through the real exit.
function Coop:proceed()
    self.atGate = false
    if self.leaving or self.map == MENU or self.map == self.section then return end
    local s = Coop.SECTIONS[self.map]
    if self.gate and not self.dead and s and s.next == self.section then
        self.leaving = true
        self.game:releaseExit(self.gate, s.next)
    elseif self.dead and self.net.players[self.spectating] then
        self.following = true -- watch the ending, then leave with that player
    else
        self:open(self.section)
    end
end

function Coop:updateGate()
    local here
    if self.gate.kind == "elevator" then
        if self.game:exitPressed(self.gate) then
            self.buttonAt = self.game:playerPos()
        elseif self.buttonAt then
            local a, b = self.buttonAt, self.game:playerPos()
            if not b or (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2 > LEAVE_DISTANCE ^ 2 then
                self.buttonAt = nil
            end
        end
        here = self.buttonAt ~= nil
    else
        here = self.game:exitReached(self.gate)
    end
    if not self.net:connected() then
        if here then -- the helper went away, so finish the section alone
            self.section = Coop.SECTIONS[self.map].next
            self:proceed()
        end
    elseif here ~= self.atGate then
        self.atGate = here
        if here then self.net:sendGate(Coop.SECTIONS[self.map].next) else self.net:sendUngate() end
    end
end

-- Puzzle objects only ever go from unused to used, so both sides converge.
function Coop:updatePuzzles()
    for _, puzzle in ipairs(self.game:puzzles()) do
        local key = self.map .. "/" .. puzzle.name
        local used = self.game:puzzleUsed(puzzle)
        if used and not self.events[key] then
            self.events[key] = true
            self.net:sendEvent(key)
        elseif self.events[key] and not used then
            self.game:usePuzzle(puzzle)
        end
    end
end

function Coop:updateDeath()
    if not self.dead and self.game:caught() then
        self.dead = true
        self.game:die()
        self.net:sendDied()
    end
end

function Coop:nextSpectate()
    if not self.dead or self.following then return end
    local ids = {}
    for id, p in pairs(self.net.players) do
        if id ~= self.net.id and p.alive then ids[#ids + 1] = id end
    end
    table.sort(ids)
    local pick = ids[1]
    for _, id in ipairs(ids) do
        if self.spectating and id > self.spectating then pick = id break end
    end
    self.spectating = pick
end

function Coop:updatePlayers()
    local mine = Coop.SECTIONS[self.map].index
    for id, p in pairs(self.net.players) do
        if id ~= self.net.id then
            local visible = p.alive and p.pos and p.pos.map == mine and self.map ~= CREDITS
            if visible then self.game:moveAvatar(id, p.pos, self.spectating ~= id)
            else self.game:hideAvatar(id) end
        end
    end
    if self.following then
        local t = self.net.players[self.spectating]
        if t and t.pos and t.pos.map == mine then self.game:spectate(t.pos)
        else self:open(self.section) end
    elseif self.dead then
        local t = self.net.players[self.spectating]
        if not (t and t.alive) then self:nextSpectate() t = self.net.players[self.spectating] end
        if t and t.pos and t.pos.map == mine then self.game:spectate(t.pos) end
    elseif self.frame % 2 == 0 then
        local p = self.game:playerPos()
        if p then self.net:sendPos(p.x, p.y, p.z, p.pitch, p.yaw, p.roll, mine) else self:sendNowhere() end
    end
end

-- Tells the others that we are not in any section, for example in the menu.
function Coop:sendNowhere() self.net:sendPos(0, 0, 0, 0, 0, 0, 0) end

function Coop:tick()
    self.frame = self.frame + 1
    if not self.net.up then self.net:open() end
    local map = self.game:currentMap()
    if not map then -- between maps, keep the connection served
        self.net:tick()
        return
    end
    if self.game:mapChanged() then self:mapLoaded(map) end
    self.net:tick()
    if not Coop.SECTIONS[self.map] then
        if self.net:connected() and self.frame % 15 == 0 then self:sendNowhere() end
        return
    end
    if self.net:connected() then
        if self.map == self.section and not self.leaving then
            self:updatePuzzles()
            self:updateDeath()
        end
        self:updatePlayers()
    end
    local waiting = self.net:connected() and self.map ~= self.section
    if self.gate and not self.leaving and not self.dead and not waiting then self:updateGate() end
end

return Coop
