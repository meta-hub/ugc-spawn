-- Who each player is, kept between visits: the model and outfit they picked
-- and where they were last, in one record per player identity. The server's [spawn]
-- puts them in the world; this decides who they are from there.

-- player id -> { identity, model, outfit, pos, active }. `active` once they are who
-- and where their record says: before that, where they stand isn't theirs.
local sessions = {}

-- A model's name, or its key as "0x...".
local function isModel(model)
    return type(model) == "string" and #model <= 64
        and (model:match("^0[xX]%x+$") and #model <= 18 or model:match("^[%a_][%w_]*$")) ~= nil
end

-- An outfit's hash, as the game gives it.
local function isOutfit(outfit)
    return math.type(outfit) == "integer" and outfit > 0 and outfit <= 0xFFFFFFFF
end

local function load(identity)
    local ok, record = pcall(function()
        local text = Storage.get(identity)
        return text and Json.decode(text)
    end)
    if not ok then
        Log.warn("a character can't be read: " .. tostring(record))
    elseif type(record) == "table" and isModel(record.model) then
        local p = record.pos
        local placed = type(p) == "table" and math.type(p.x) and math.type(p.y) and math.type(p.z)
        return {
            model = record.model,
            outfit = isOutfit(record.outfit) and record.outfit or nil,
            pos = placed and { x = p.x, y = p.y, z = p.z } or nil,
        }
    end
end

local function save(session)
    if not session.identity then
        return
    end
    local ok, err = pcall(function()
        Storage.set(session.identity, Json.encode({
            model = session.model,
            outfit = session.outfit,
            pos = session.pos,
        }))
    end)
    if not ok then
        Log.warn("a character can't be saved: " .. tostring(err))
    end
end

local function begin(player)
    local identity = Players.identity(player)
    local record = identity and load(identity) or {}
    local session = {
        identity = identity,
        model = record.model,
        outfit = record.outfit,
        pos = record.pos,
        active = false,
    }
    sessions[player] = session
    return session
end

Net.expose("spawn:ready", { args = {}, rate = "1/s" })
Net.expose("spawn:restored", { args = { "integer?" }, rate = "1/s" })
Net.expose("spawn:chosen", { args = { "string", "integer?" }, rate = "2/s" })

Events.on("player:joining", function(_, player)
    begin(player)
end)

-- Their game is in the world and this resource runs there.
Events.on("spawn:ready", function(ctx)
    local session = sessions[ctx.source] or begin(ctx.source)
    if session.active then
        return
    end
    if session.model then
        Net.toClient(ctx.source, "spawn:restore", session.model, session.outfit)
    else
        Net.toClient(ctx.source, "spawn:choose")
    end
end)

-- They have their model back (or can't have it): now their place.
Events.on("spawn:restored", function(ctx, outfit)
    local session = sessions[ctx.source]
    if not session or session.active or not session.model then
        return
    end
    session.active = true
    -- A character from before outfits were kept: these are its clothes now.
    if not session.outfit and isOutfit(outfit) then
        session.outfit = outfit
        save(session)
    end
    if session.pos then
        Players.teleport(ctx.source, session.pos)
    end
    Net.toClient(ctx.source, "spawn:placed", session.pos)
    Events.emit("spawn:playerSpawned", ctx.source, session.model)
end)

Events.on("spawn:chosen", function(ctx, model, outfit)
    local session = sessions[ctx.source]
    if not session or not isModel(model) then
        return
    end
    local first = not session.active
    session.model, session.outfit, session.active = model, isOutfit(outfit) and outfit or nil, true
    save(session)
    if first then
        Events.emit("spawn:playerSpawned", ctx.source, model)
    end
end)

Commands.register {
    name = "character",
    help = "Pick another character",
    run = function(ctx)
        local session = sessions[ctx.source]
        -- Not while they are getting the one they have back.
        if ctx.source ~= 0 and session and (session.active or not session.model) then
            Net.toClient(ctx.source, "spawn:choose", session.model)
        end
    end,
}

Events.on("player:checkpoint", function(_, player, pos)
    local session = sessions[player]
    if not session then
        -- This resource was restarted while they played: carry on.
        session = begin(player)
        session.active = session.model ~= nil
    end
    if session.active then
        session.pos = pos
        save(session)
    end
end)

Events.on("player:dropped", function(_, player, _, pos)
    local session = sessions[player]
    sessions[player] = nil
    if session and session.active and pos then
        session.pos = pos
        save(session)
    end
end)
