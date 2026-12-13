-- Shared by server and client.
Config = {
    -- Characters offered on join. `model` is the game's 64-bit model key,
    -- filled in once the VODKA adapter can report them.
    characters = {
        { id = "jason", label = "Jason", model = nil },
        { id = "lucia", label = "Lucia", model = nil },
    },
    -- { x = ..., y = ..., z = ..., heading = ... }. Empty: spawn where the
    -- baseline save puts the player.
    spawnPoints = {},
}
