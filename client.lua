-- Client half of character selection. The page (ui/select.html) is a black
-- cover while a known player gets their model and place back, and the list of
-- models for a new one. Without the page host (a headless client) the player
-- keeps the server's spawn model, or the one they had.

local RESTORE_MS = 20000 -- longest the cover stays after arriving
local PAGE_MS = 10000    -- longest to wait for the page to load
local SETTLE_MS = 500    -- for a new body to find its feet

local pageReady = false
local choosing           -- the open selection, or nil

-- This resource owns the player's character while it is running.
local storySwitch = Hash.joaat("INPUT_SWITCH_CHARACTER")
Thread.spawn(function()
    while true do
        PAD.DisableControlAction(0, storySwitch, false)
        Thread.sleep(0)
    end
end)

-- A model's key from its name or "0x...".
local function keyOf(model)
    if model:match("^0[xX]%x+$") then
        return math.tointeger(tonumber(model))
    end
    return Hash.modelKey(model)
end

-- What the player wears, or nil.
local function wearing()
    local ok, outfit = pcall(function()
        return Peds.outfit(PLAYER.PlayerPedId())
    end)
    return ok and outfit or nil
end

-- The outfits a model comes in. Without them (an older ViceHook) there is
-- none to choose: the game dresses the player.
local function outfitsOf(model)
    local ok, list = pcall(function()
        return Peds.outfits(keyOf(model))
    end)
    if ok then
        return list
    end
    Log.warn(("the outfits of %s: %s"):format(model, tostring(list)))
    return {}
end

local function cover(on)
    UI.send({ type = "cover", on = on })
end

local function say(text)
    Events.emit("chat:add", { author = "server", text = text })
end

-- The selection ------------------------------------------------------------

-- In front of where they stood when it opened. Turning turns them, not the
-- camera, so nothing around them gets in between.
local function aim(c)
    local at = c.at
    CAM.SetCamCoord(c.cam, {
        x = at.x - c.distance * math.sin(c.front),
        y = at.y + c.distance * math.cos(c.front),
        z = at.z + 0.15 * c.distance,
    }, false)
    CAM.PointCamAtCoord(c.cam, at)
end

-- Keeps the player still and safe while they choose.
local function hold(on)
    local ped = PLAYER.PlayerPedId()
    ENTITY.FreezeEntityPosition(ped, on)
    ENTITY.SetEntityInvincible(ped, on)
end

local function finish()
    local c = choosing
    choosing = nil
    if not c then
        return
    end
    UI.focus(false)
    UI.send({ type = "hide" })
    if c.cam then
        CAM.RenderScriptCams(false, false, 0, false, false, 0)
        CAM.DestroyCam(c.cam, false)
    end
    hold(false)
end

local function shown(c)
    UI.send({ type = "shown", model = c.model, outfit = c.outfit, outfits = c.outfits })
end

-- Becomes the last look asked for, one at a time; those asked for in between
-- are skipped. Without an outfit it is any of the model's.
local function change(c, model, outfit)
    c.wanted = { model = model, outfit = outfit }
    if c.busy then
        return
    end
    if model == c.model and (not outfit or outfit == c.outfit) then
        c.wanted = nil
        return shown(c)
    end
    c.busy = true
    while choosing == c and c.wanted do
        local now = c.wanted
        c.wanted = nil
        local ok, err = pcall(function()
            LocalPlayer.setModel(keyOf(now.model), now.outfit)
        end)
        if ok and choosing == c and not c.wanted then
            -- Bodies differ in height: left free, this one is put on the
            -- ground, and the camera follows its middle.
            Thread.sleep(SETTLE_MS)
        end
        if choosing ~= c then
            break
        end
        pcall(hold, true)
        if ok then
            if c.model ~= now.model then
                c.model, c.outfits = now.model, outfitsOf(now.model)
            end
            c.outfit = wearing()
            if c.cam and c.at then
                c.at.z = ENTITY.GetEntityCoords(PLAYER.PlayerPedId(), true).z
                aim(c)
            end
            shown(c)
        else
            UI.send({ type = "failed", model = now.model, outfit = now.outfit, error = tostring(err) })
        end
    end
    c.busy = false
end

local function choose(current)
    if choosing then
        return
    end
    local ped = PLAYER.PlayerPedId()
    if ENTITY.IsEntityDead(ped) or PED.IsPedInAnyVehicle(ped, false, false, false) then
        return say("You can only change character on foot.")
    end
    local c = { before = current, model = current, outfits = {}, distance = 3.2 }
    if current then
        c.outfit, c.outfits = wearing(), outfitsOf(current)
        c.outfitBefore = c.outfit
    end
    choosing = c
    local waited = 0
    while not pageReady do
        if waited >= PAGE_MS then
            choosing = nil
            Log.warn("the character page didn't load: keeping the current character")
            return
        end
        Thread.sleep(100)
        waited = waited + 100
    end
    local ok, err = pcall(function()
        hold(true)
        c.at = ENTITY.GetEntityCoords(ped, true)
        c.front = ENTITY.GetEntityHeading(ped)
        c.cam = CAM.CreateCamera(Hash.joaat("DEFAULT_SCRIPTED_CAMERA"), true)
        CAM.SetCamFov(c.cam, 45.0)
        aim(c)
        CAM.RenderScriptCams(true, false, 0, false, false, 0)
    end)
    if not ok then
        -- Choosing works without the camera.
        Log.warn("the character camera: " .. tostring(err))
    end
    UI.send({ type = "choose", current = current, outfit = c.outfit, outfits = c.outfits })
    UI.focus(true)
    cover(false)
end

local pageDid = {}

function pageDid.ready()
    pageReady = true
end

function pageDid.preview(data)
    if choosing and type(data.model) == "string" then
        local outfit = data.outfit
        change(choosing, data.model, math.type(outfit) == "integer" and outfit or nil)
    end
end

function pageDid.turn(data)
    local c = choosing
    if c and c.cam and c.at and math.type(data.angle) and math.type(data.zoom) then
        local me = PLAYER.PlayerPedId()
        ENTITY.SetEntityHeading(me, ENTITY.GetEntityHeading(me) + data.angle)
        c.distance = math.min(8.0, math.max(1.2, c.distance * data.zoom))
        aim(c)
    end
end

function pageDid.play(data)
    local c = choosing
    if c and not c.busy and c.model and c.model == data.model then
        finish()
        Net.toServer("spawn:chosen", c.model, c.outfit)
    end
end

-- Only someone who already has a character can leave without one.
function pageDid.cancel()
    local c = choosing
    if not c or not c.before then
        return
    end
    if c.busy or c.model ~= c.before or c.outfit ~= c.outfitBefore then
        change(c, c.before, c.outfitBefore)
        while choosing == c and c.busy do
            Thread.sleep(50)
        end
    end
    if choosing == c then
        finish()
    end
end

Events.on("ui:message", function(_, data)
    local act = type(data) == "table" and pageDid[data.type]
    if act then
        act(data)
    end
end)

Events.on("player:died", finish)
Events.on("resource:stopping", finish)

-- Arriving -----------------------------------------------------------------

UI.open("ui/select.html")
-- Started while the game loads, so the cover is there before the world is.
local known, loading = pcall(DLC.GetIsLoadingScreenActive)
if known and loading then
    cover(true)
end

Events.on("player:spawned", function()
    Net.toServer("spawn:ready")
    Thread.sleep(RESTORE_MS)
    cover(false)
end)

Events.on("spawn:choose", function(_, current)
    choose(type(current) == "string" and current or nil)
    cover(false)
end)

Events.on("spawn:restore", function(_, model, outfit)
    local function become(dressed)
        local ok, err = pcall(function()
            LocalPlayer.setModel(keyOf(model), dressed)
        end)
        if not ok then
            Log.warn(("can't be %s again%s: %s"):format(model, dressed and " in the same outfit" or "", tostring(err)))
        end
        return ok
    end
    -- One that isn't saved yet arrives as a null, which isn't nil.
    outfit = math.type(outfit) == "integer" and outfit or nil
    -- In other clothes rather than as someone else.
    local ok = become(outfit) or (outfit and become(nil))
    Net.toServer("spawn:restored", ok and wearing() or nil)
end)

-- The server has sent them to their place; a far one holds them until the
-- ground there has loaded.
Events.on("spawn:placed", function(_, pos)
    local waited = 0
    while pos and waited < RESTORE_MS do
        local at = ENTITY.GetEntityCoords(PLAYER.PlayerPedId(), true)
        if (at.x - pos.x) ^ 2 + (at.y - pos.y) ^ 2 < 25 then
            break
        end
        Thread.sleep(100)
        waited = waited + 100
    end
    Thread.sleep(pos and 2000 or 0)
    cover(false)
end)
