-- Client half of character select. Runs once the in-game client lands (M2.5);
-- the selection screen is drawn by the UI layer (M4).

Events.on("spawn:choose", function(_, characters)
    -- Until the UI layer exists, pick the first character.
    Net.toServer("spawn:selected", characters[1].id)
end)

-- The server places the player at a spawn point itself (Players.teleport) and
-- then sends "spawn:apply". Applying character.model there waits for N53: GTA VI
-- has no PLAYER_ID, and SET_PLAYER_MODEL is typed with a 32-bit Hash while model
-- keys are 64-bit, so the right call has to be found on the game PC first.
