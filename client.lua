-- Client half of character select. Runs once the in-game client lands (M2.5);
-- the selection screen is drawn by the UI layer (M4).

Events.on("spawn:choose", function(_, characters)
    -- Until the UI layer exists, pick the first character.
    Net.toServer("spawn:selected", characters[1].id)
end)

Events.on("spawn:apply", function(_, character, point)
    local player = PLAYER.PlayerId()
    if character.model then
        PLAYER.SetPlayerModel(player, character.model) -- waits until the model is loaded
    end
    if point then
        ENTITY.SetEntityCoords(PLAYER.PlayerPedId(), point, false)
    end
end)
