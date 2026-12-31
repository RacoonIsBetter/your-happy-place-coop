local config = require("config")
local Net = require("net")
local Game = require("game")
local Coop = require("coop")

local game = Game.new(config)
local pipe = [[\\.\pipe\]] .. (os.getenv("YHPCOOP_PIPE") or "yhpcoop")
local coop = Coop.new(Net.new(pipe .. "-up", pipe .. "-down"), game)

local lastError
LoopInGameThreadWithDelay(config.tickMs, function()
    local ok, err = pcall(coop.tick, coop)
    if not ok and err ~= lastError then
        lastError = err
        game:log("error: " .. tostring(err))
    end
end)
RegisterInitGameStatePostHook(function() game:forgetMap() end)
RegisterKeyBind(Key.N, function() ExecuteInGameThread(function() coop:nextSpectate() end) end)
game:log("loaded")
