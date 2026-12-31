-- Two Lua clients through two real helpers. Usage: net_test.lua SCRIPTS_DIR upA downA upB downB
package.path = arg[1] .. "/?.lua;" .. package.path
local Net = require("net")
local function client(up, down)
    local n = Net.new(up, down)
    n.log = {}
    for _, e in ipairs({ "welcome", "state", "join", "left", "event", "wait", "dead", "advance", "reload", "offline" }) do
        n:on(e, function(...) n.log[#n.log + 1] = { e, ... } end)
    end
    return n
end
local function open(n)
    for _ = 1, 300 do if n:open() then return true end os.execute("sleep 0.01") end
end
local a, b = client(arg[2], arg[3]), client(arg[4], arg[5])
local function find(n, e)
    for i, l in ipairs(n.log) do if l[1] == e then return table.remove(n.log, i) end end
end
local function await(n, e)
    local t = os.time()
    while os.time() - t < 10 do
        a:tick() if b.up then b:tick() end
        local l = find(n, e)
        if l then return l end
    end
    error("no " .. e)
end
assert(open(a)); await(a, "state")
a:sendEvent("Level 1/Valve A+B")
assert(await(a, "event")[4] == true)
assert(open(b))
assert(await(b, "event")[2] == "Level 1/Valve A+B")
assert(await(a, "join")[2].name == "Bo B")
b:sendPos(1, 2, 3, 0, 90, 0, 4)
local t = os.time()
repeat a:tick() b:tick() until (a.players[2].pos or {}).yaw == 90 or os.time() - t > 5
assert(a.players[2].pos.yaw == 90)
b:sendDied(); assert(await(a, "dead")[2] == 2); assert(await(b, "dead")[3])
a:sendGate("pool rooms")
assert(await(b, "advance")[2] == "pool rooms"); await(a, "advance")
assert(a.players[2].alive)
a:sendDied(); b:tick(); await(a, "dead"); b:sendDied(); await(a, "reload"); await(b, "reload")
assert(a.epoch == 3 and b.epoch == 3)
b:close(); await(a, "left")
assert(open(b)); await(b, "state"); assert(b.epoch == 3)
local c0 = os.clock(); for _ = 1, 1000 do a:tick() end
print(string.format("ok, 1000 ticks took %.0f ms cpu", (os.clock() - c0) * 1000))
