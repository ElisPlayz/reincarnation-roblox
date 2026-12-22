# reincarnation-roblox

A loader that detects the Roblox game you're in and runs the matching script.

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/ElisPlayz/reincarnation-roblox/main/loader.lua"))()
```

The repo has to be public for this link to work.

| Game | GameId | Script |
| --- | --- | --- |
| Malachite Miners 2 | 4052564609 | `scripts/MalachiteMiners2.lua` |
| SPTS: Legends | 10148882036 | `scripts/SPTSLegends.lua` |
| Azure Mines | 162580928 | `scripts/AzureMines.lua` |

## Adding a game

1. Put the script in `scripts/`.
2. Add a line to `GAMES` in `loader.lua` with the game's `GameId`. If you run the loader in an unsupported game, it shows you that number.

GitHub can take about 5 minutes to serve a changed file.
