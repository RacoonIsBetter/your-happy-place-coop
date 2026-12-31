-- Plays the whole game with two simulated copies of it, joined by real helpers.
package.path = arg[1] .. "/?.lua;" .. package.path
local Net, Coop = require("net"), require("coop")
local clock = 0

local function fakeGame(name)
    local g = { name = name, map = "MainMenu", changed = true, said = {}, avatars = {}, pos = { x = 0, y = 0, z = 0, pitch = 0, yaw = 0, roll = 0 } }
    function g:load(m)
        self.map, self.changed, self.pending = m, true, nil
        self.ready = m ~= "9" and m ~= "10" -- these elevators need their lever
        self.objs, self.press, self.reach, self.isCaught, self.rode = {}, false, false, false, false
        if m == "7" then for i = 1, 4 do self.objs[i] = { name = "Valve" .. i } end end
        if not self.ready then self.objs[1] = { name = "Lever", lever = true } end
    end
    function g:say(t) self.said[#self.said + 1] = t end
    function g:log() end
    function g:currentMap()
        if self.pending and clock >= self.pending[2] then self:load(self.pending[1]) end
        return self.map
    end
    function g:mapChanged() local c = self.changed self.changed = false return c end
    function g:playerPos() return self.pos end
    function g:openLevel(m) self.pending = { m, clock + 3 } end
    function g:holdExit(k) return { kind = k } end
    function g:exitPressed() local p = self.press and self.ready self.press = false return p end
    function g:exitReached() return self.reach end
    function g:releaseExit(_, n) self.rode = true self.pending = { n, clock + (n == "12" and 150 or 5) } end
    function g:puzzles() return self.objs or {} end
    function g:puzzleUsed(p) return p.used == true end
    function g:usePuzzle(p) p.used = true p.remote = true if p.lever then self.ready = true end end
    function g:caught() return self.isCaught end
    function g:die() self.isCaught = false end
    function g:spectate(p) self.watching = p end
    function g:moveAvatar(id, p, v) self.avatars[id] = { pos = p, visible = v } end
    function g:hideAvatar(id) if self.avatars[id] then self.avatars[id].visible = false end end
    function g:removeAvatar(id) self.avatars[id] = nil end
    function g:removeAvatars() self.avatars = {} end
    return g
end

local ga, gb = fakeGame("a"), fakeGame("b")
local a = Coop.new(Net.new(arg[2], arg[3]), ga)
local b = Coop.new(Net.new(arg[4], arg[5]), gb)
local shared = arg[6] == "shared"

local function run(n) for _ = 1, n do clock = clock + 1 a:tick() b:tick() os.execute("sleep 0.002") end end
local function await(what, f)
    for _ = 1, 1500 do run(1) if f() then return end end
    error("timed out: " .. what .. "\na: " .. ga.map .. " " .. table.concat(ga.said, " | ") .. "\nb: " .. gb.map .. " " .. table.concat(gb.said, " | "))
end
local function both(m) await("both in " .. m, function() return ga.map == m and gb.map == m and a.map == m and b.map == m end) end
local function goal(g) if Coop.SECTIONS[g.map].exit == "elevator" then g.press = true else g.reach = true end end
local function pass(to)
    local from = ga.map
    goal(ga) run(60)
    assert(ga.map == from and gb.map == from, "one player must not leave " .. from .. " alone")
    goal(gb) both(to)
end

await("connection", function() return a.net:connected() and b.net:connected() end)
ga:load("0") gb:load("0") both("0")
await("avatars", function() return ga.avatars[2] or ga.avatars[1] end)
pass("0_2")
goal(ga) run(30) ga.pos = { x = 5000, y = 0, z = 0, pitch = 0, yaw = 0, roll = 0 } run(30) -- walks off
goal(gb) run(60) assert(ga.map == "0_2" and gb.map == "0_2", "walking away must cancel waiting")
goal(ga) both("2")
pass("3") pass("4") pass("5") pass("6") pass("7")
ga.objs[2].used = true
await("valve shared", function() return gb.objs[2].used end)
assert(gb.objs[2].remote and not gb.objs[1].used)
-- A player who reloads the section catches up with the solved puzzles.
gb:load("7") await("valve after reload", function() return gb.objs[2].used end)
pass("8") pass("10")
goal(ga) goal(gb) run(60) assert(ga.map == "10", "the elevator has no power yet")
ga.objs[1].used = true ga.ready = true await("lever shared", function() return gb.ready end)
pass("9")
gb.objs[1].used = true gb.ready = true await("lever shared", function() return ga.ready end)
pass("11")
await("seen in 11", function() return gb.avatars[a.net.id] end)
ga.isCaught = true
if shared then
    both("0")
    print("shared death ok") os.exit(0)
end
await("spectating", function() return ga.watching end)
assert(ga.map == "11" and gb.map == "11")
await("body hidden", function() return not gb.avatars[a.net.id].visible end)
gb.isCaught = true await("retry", function() return ga.pending and gb.pending end) await("both reloaded", function() return not a.dead and not b.dead and not a.leaving and not b.leaving end)
assert(ga.map == "11" and gb.map == "11")
ga.isCaught = true run(60) ga.watching = nil goal(gb) run(100)
assert(ga.map == "11" and ga.watching and not ga.pending, "a dead player must watch the ending")
both("12")
assert(not a.dead)
ga:load("MainMenu") run(60) assert(gb.map == "12")
ga:load("0") goal(ga) run(60) -- starts again before the other one is done
assert(ga.map == "0" and gb.map == "12", "must wait for the other player to finish")
gb:load("MainMenu")
await("new game", function() return a.section == "0" and b.section == "0" end)
run(30) assert(ga.map == "0" and gb.map == "MainMenu" and a.gate)
-- Someone who leaves and comes back mid-game is taken to the others.
ga:load("0") gb:load("0") both("0") pass("0_2")
gb:load("MainMenu") run(30) gb:load("0") both("0_2")
-- Losing the friend lets the other one carry on.
b.net:close() b.net.open = function() return false end
goal(ga) await("solo", function() return ga.map == "2" end)
print("full playthrough ok")
