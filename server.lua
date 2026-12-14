-- One character per session: chosen on join, kept until the player leaves.

local chosen = {} -- player id -> character id

local function find(id)
    for _, c in ipairs(Config.characters) do
        if c.id == id then
            return c
        end
    end
end

Net.expose("spawn:selected", { args = { "string" }, rate = "2/s" })

-- Core event: a player finished connecting.
Events.on("player:joining", function(_, player)
    Net.toClient(player, "spawn:choose", Config.characters)
end)

Events.on("spawn:selected", function(ctx, id)
    if chosen[ctx.source] then
        return -- already chosen this session
    end
    local character = find(id)
    if not character then
        return
    end
    chosen[ctx.source] = character.id
    local points = Config.spawnPoints
    local point = #points > 0 and points[math.random(#points)] or nil
    Net.toClient(ctx.source, "spawn:apply", character)
    if point then
        -- Jumps are the server's: a client moving itself would be refused.
        Players.teleport(ctx.source, point)
    end
    Events.emit("spawn:playerSpawned", ctx.source, character.id)
end)

Events.on("player:dropped", function(_, player)
    chosen[player] = nil
end)
