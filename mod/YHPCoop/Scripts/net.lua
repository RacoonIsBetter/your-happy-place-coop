-- Talks to the yhpcoop helper. All calls are made from the game thread.
local Net = {}
Net.__index = Net

local function decode(s)
    return (s:gsub("+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- Puzzle and section names travel as single tokens.
local function encode(s)
    return (tostring(s):gsub("[^%w_%.%-/:]", function(c) return string.format("%%%02X", c:byte()) end))
end

function Net.new(upPath, downPath)
    return setmetatable({
        upPath = upPath, downPath = downPath, handlers = {},
        epoch = 0, id = nil, mode = nil, players = {},
    }, Net)
end

function Net:on(name, fn) self.handlers[name] = fn end

function Net:emit(name, ...)
    local fn = self.handlers[name]
    if fn then fn(...) end
end

-- Call every tick until it returns true. The helper may need a moment between
-- the two pipes, so "up" stays open while "down" is retried.
function Net:open()
    if self.up then return true end
    self.tries = (self.tries or 0) + 1
    if not self.half then
        if self.tries % 60 ~= 1 then return false end
        local up, err = io.open(self.upPath, "wb")
        if not up then return self:openFailed(err) end
        up:setvbuf("full", 4096)
        self.half, self.halfTries = up, 0
    end
    local down, err = io.open(self.downPath, "rb")
    if down then
        self.up, self.down, self.half, self.tries, self.openError = self.half, down, nil, nil, nil
        return true
    end
    self.halfTries = self.halfTries + 1
    if self.halfTries > 60 then
        self.half:close()
        self.half = nil
        return self:openFailed(err)
    end
    return false
end

-- Reports each reason once, not every retry.
function Net:openFailed(err)
    if err ~= self.openError then
        self.openError = err
        self:emit("unavailable", tostring(err))
    end
    return false
end

function Net:close()
    if self.up then pcall(self.up.close, self.up) end
    if self.down then pcall(self.down.close, self.down) end
    self.up, self.down, self.id = nil, nil, nil
    self.players = {}
end

function Net:connected() return self.id ~= nil end

function Net:write(line)
    if self.up then self.up:write(line, "\n") end
end

function Net:sendPos(x, y, z, pitch, yaw, roll, map)
    self:write(string.format("POS %.1f %.1f %.1f %.1f %.1f %.1f %d", x, y, z, pitch, yaw, roll, map))
end
function Net:sendEvent(key) self:write("EVENT " .. self.epoch .. " " .. encode(key)) end
function Net:sendGate(section) self:write("GATE " .. self.epoch .. " " .. encode(section)) end
function Net:sendUngate() self:write("UNGATE " .. self.epoch) end
function Net:sendDied() self:write("DIED " .. self.epoch) end

local function section(token) if token == "-" then return nil end return decode(token) end

function Net:revive() for _, p in pairs(self.players) do p.alive = true end end

local parse = {
    WELCOME = function(n, f)
        n.id, n.max, n.mode, n.players = tonumber(f[2]), tonumber(f[3]), f[4], {}
        n:emit("welcome", n.id, n.mode)
    end,
    STATE = function(n, f)
        n.epoch = tonumber(f[2])
        n:emit("state", section(f[3]))
    end,
    PLAYER = function(n, f)
        local id = tonumber(f[2])
        n.players[id] = { id = id, alive = f[3] == "1", name = decode(f[4]) }
        n:emit("join", n.players[id])
    end,
    LEFT = function(n, f)
        local p = n.players[tonumber(f[2])]
        n.players[tonumber(f[2])] = nil
        if p then n:emit("left", p) end
    end,
    POS = function(n, f)
        local p = n.players[tonumber(f[2])]
        if not p then return end
        p.pos = { x = tonumber(f[3]), y = tonumber(f[4]), z = tonumber(f[5]),
                  pitch = tonumber(f[6]), yaw = tonumber(f[7]), roll = tonumber(f[8]), map = tonumber(f[9]) }
    end,
    EVENT = function(n, f)
        local from = tonumber(f[2])
        n:emit("event", decode(f[3]), from, from == n.id)
    end,
    WAIT = function(n, f) n:emit("wait", tonumber(f[2]), tonumber(f[3])) end,
    DEAD = function(n, f)
        local id = tonumber(f[2])
        if n.players[id] then n.players[id].alive = false end
        n:emit("dead", id, id == n.id)
    end,
    ADVANCE = function(n, f)
        n.epoch = tonumber(f[2])
        n:revive()
        n:emit("advance", section(f[3]))
    end,
    RELOAD = function(n, f)
        n.epoch = tonumber(f[2])
        n:revive()
        n:emit("reload", section(f[3]), tonumber(f[4]))
    end,
    OFFLINE = function(n, f)
        n.id, n.players = nil, {}
        n:emit("offline", decode(f[2]))
    end,
}

-- Sends what was written since the last call and handles everything received.
function Net:tick()
    if not self.up then return false end
    local ok = self.up:write("TICK\n") and self.up:flush()
    while ok do
        local line = self.down:read("l")
        if not line then ok = false break end
        if line == "." then return true end
        local f = {}
        for w in line:gmatch("%S+") do f[#f + 1] = w end
        if parse[f[1]] then parse[f[1]](self, f) end
    end
    self:close()
    self:emit("offline", "helper closed")
    return false
end

return Net
