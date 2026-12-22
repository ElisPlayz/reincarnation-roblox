-- Detects the game you're in and runs the matching script from this repo.
-- To add a game: put its script in scripts/ and add a line to GAMES.

local BASE_URL = "https://raw.githubusercontent.com/ElisPlayz/reincarnation-roblox/main/scripts/"

-- Keyed by game.GameId (the whole experience), not PlaceId, so every place in a game matches.
local GAMES = {
	[4052564609] = { name = "Malachite Miners 2", file = "MalachiteMiners2.lua" },
	[10148882036] = { name = "SPTS: Legends", file = "SPTSLegends.lua" },
	[162580928] = { name = "Azure Mines", file = "AzureMines.lua" },
}

if not game:IsLoaded() then game.Loaded:Wait() end

local function notify(text)
	pcall(function()
		game:GetService("StarterGui"):SetCore("SendNotification", { Title = "Loader", Text = text, Duration = 8 })
	end)
end

local function fail(text, detail)
	warn("[Loader] " .. text .. (detail and "\n" .. tostring(detail) or ""))
	notify(text)
end

local entry = GAMES[game.GameId]
if not entry then
	fail(("This game isn't supported (GameId %d)"):format(game.GameId))
	return
end

local ok, source
for attempt = 1, 3 do
	ok, source = pcall(function() return game:HttpGet(BASE_URL .. entry.file) end)
	-- Some executors return the error page's text instead of raising an error.
	if ok and (type(source) ~= "string" or source == "" or source:find("^404: Not Found")) then
		ok, source = false, "Script not found. Is the repo public?"
	end
	if ok then break end
	if attempt < 3 then task.wait(2) end
end
if not ok then
	fail("Couldn't download the script for " .. entry.name, source)
	return
end

local run, syntaxError = loadstring(source, "=" .. entry.file)
if not run then
	fail("The script for " .. entry.name .. " has a syntax error", syntaxError)
	return
end

notify("Loading " .. entry.name)
local ran, runError = xpcall(run, function(err) return debug.traceback(tostring(err), 2) end)
if not ran then fail("The script for " .. entry.name .. " stopped with an error", runError) end
