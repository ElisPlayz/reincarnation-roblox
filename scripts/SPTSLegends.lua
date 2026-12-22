-- SPTS: Legends soul orb collector and merchant watcher (GUI)
-- Collects orbs with the game's own Teleport skill, then returns you to where you were.
-- When the travelling merchant appears it alerts you and buys the one item you picked.
-- Running it again replaces the old window.

local MAX_HOP = 4800             -- the skill's limit is 5000 studs
local SWEEP_PAUSE = { 15, 45 }   -- random wait between auto sweeps, seconds

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local lp = Players.LocalPlayer
local useSkill = game:GetService("ReplicatedStorage").RemoteEvents.UseSkill
local rng = Random.new()

local env = getgenv()
local previous = env.SPTSSouls
if previous then previous.close() end

local S = { auto = false, once = false, stop = false, busy = false, returning = false,
	dead = false, finished = false, status = "Idle", pattern = "Mixed", got = {} }
env.SPTSSouls = S

---------------------------------------------------------------- movement

local char, root, hum
local lastHop = 0

local function bindCharacter()
	char = lp.Character
	root = char and char:FindFirstChild("HumanoidRootPart")
	hum = char and char:FindFirstChildOfClass("Humanoid")
end

-- The game keeps raising a dead character's Health, so Health alone can't be trusted.
local function isDead(model)
	local h = model and model:FindFirstChildOfClass("Humanoid")
	return not h or not model:FindFirstChild("HumanoidRootPart")
		or h.Health <= 0 or h:GetState() == Enum.HumanoidStateType.Dead
end

local function alive()
	return root and root.Parent and lp.Character == char and not isDead(char)
end

local function dist(p)
	return (root.Position - p).Magnitude
end

local function falling()
	return root.AssemblyLinearVelocity.Y < -15
end

-- One use of the skill, never faster than its cooldown.
local function hop(p)
	local cooldown = 0.5 * (lp:GetAttribute("CooldownMultiplier") or 1) + 0.05
	while os.clock() - lastHop < cooldown do task.wait() end
	if not alive() then return end
	-- Teleporting keeps your fall speed. Left to build up, it reached thousands of
	-- studs per second and got the player kicked, so every hop starts from rest.
	if falling() then root.AssemblyLinearVelocity = Vector3.zero end
	local from = root.Position
	lastHop = os.clock()
	useSkill:FireServer("Teleport", p)
	while alive() and os.clock() - lastHop < 1.5 do
		if dist(p) < 6 or (root.Position - from).Magnitude > 20 then break end
		task.wait()
	end
end

-- Chains hops until within `tolerance` studs of the goal. Gives up after two hops in a
-- row that get no closer, which happens when the goal is inside a building.
local function travel(goal, tolerance, force)
	local stuck = 0
	for _ = 1, 12 do
		if not alive() or (S.stop and not S.returning) then return false end
		local d = dist(goal)
		if d <= tolerance and not force then return true end
		force = false
		hop(d > MAX_HOP and root.Position + (goal - root.Position).Unit * MAX_HOP or goal)
		stuck = alive() and dist(goal) > tolerance and dist(goal) > d - 5 and stuck + 1 or 0
		if stuck >= 2 then return false end
	end
	return alive() and dist(goal) <= tolerance
end

-- Returns to the start and checks that the position holds.
-- If the start was in mid-air you drop a little during the check, which is fine.
local function goHome(home)
	S.returning = true
	local ok = false
	for _ = 1, 5 do
		travel(home, 10)
		task.wait(0.5)
		if not alive() then break end
		local off = root.Position - home
		if off.Magnitude <= 10 or falling() and off.Y < 0 and off.Y > -60 and Vector2.new(off.X, off.Z).Magnitude <= 10 then
			ok = true
			break
		end
	end
	S.returning = false
	return ok
end

-- Keeps you at a mid-air spot with Teleport, until you land or fly on your own.
local steadySince
local function holdStep()
	bindCharacter()
	if not alive() then S.hold = nil return end
	if falling() then
		steadySince = nil
		hop(S.hold)
	else
		steadySince = steadySince or os.clock()
		if os.clock() - steadySince > 2 then S.hold, steadySince = nil, nil end
	end
end

---------------------------------------------------------------- respawning

local ALIVE_CHECK = 10        -- seconds between checks that you're alive
S.respawn, S.respawning, S.respawns = true, false, 0

-- Dying leaves the intro screen up, the camera detached and the menus hidden.
local function restoreScreen()
	local gui, starter = lp.PlayerGui, game:GetService("StarterGui")
	local intro = gui:FindFirstChild("IntroGui")
	if intro then intro.Enabled = false end
	workspace.CurrentCamera.CameraType = Enum.CameraType.Custom
	for _, name in ipairs({ "MainGui", "QuestsGui", "SkillCooldowns" }) do
		if gui:FindFirstChild(name) then gui[name].Enabled = true end
	end
	for _, name in ipairs({ "Backpack", "PlayerList", "Chat" }) do
		pcall(starter.SetCoreGuiEnabled, starter, Enum.CoreGuiType[name], true)
	end
	local blur = game:GetService("Lighting"):FindFirstChild("Blur")
	if blur then blur.Size = 0 end
end

-- Sends the request behind the game's Spawn button, which itself tends to jam.
local function respawn()
	if S.respawning then return false end
	if not isDead(lp.Character) then return true end
	S.respawning = true
	local old = lp.Character
	pcall(function()
		game:GetService("ReplicatedStorage").RemoteEvents.RefreshCharacter:FireServer()
		local t = os.clock()
		while os.clock() - t < 6 and (lp.Character == old or isDead(lp.Character)) do task.wait() end
	end)
	local ok = not isDead(lp.Character)
	if ok then
		S.respawns = S.respawns + 1
		bindCharacter()
		pcall(restoreScreen)
		-- The game's death animation lasts 3 seconds and shows the intro again at the end.
		task.delay(3.5, function()
			if not isDead(lp.Character) then pcall(restoreScreen) end
		end)
	end
	S.respawning = false
	return ok
end

-- The game's Invisibility skill, used once per new character however you respawned.
-- The same request turns it off again, so only send it while the game's tag is missing.
S.invisible = true
task.spawn(function()
	local seen = not isDead(lp.Character) and lp.Character or nil
	while not S.dead do
		local model = lp.Character
		if model ~= seen and not isDead(model) then
			seen = model
			for _ = 1, 4 do
				if not S.invisible or S.dead or not lp:GetAttribute("Invisibility")
					or isDead(model) or model:HasTag("Invisibility") then break end
				useSkill:FireServer("Invisibility")
				local t = os.clock()
				while os.clock() - t < 2 and not model:HasTag("Invisibility") do task.wait() end
			end
		end
		task.wait(0.1)
	end
end)

---------------------------------------------------------------- orbs

local KIND_NAMES = { SoulOrb = "Soul Orb", RareSoulOrb = "Rare Soul Orb" }

local function kindName(name)
	return KIND_NAMES[name] or (name:gsub("(%l)(%u)", "%1 %2"))
end

-- The game turns CanTouch off on pickup, about a second before removing the orb.
local function available(orb)
	return orb:IsA("BasePart") and orb:IsDescendantOf(workspace) and orb.CanTouch
end

local function getOrbs()
	local list = {}
	local folder = workspace:FindFirstChild("SoulOrbs")
	for _, orb in ipairs(folder and folder:GetChildren() or {}) do
		if available(orb) then list[#list + 1] = orb end
	end
	return list
end

-- Any kind other than the two known ones counts as special and is always taken first.
local function rank(orb)
	return orb.Name == "SoulOrb" and 0 or orb.Name == "RareSoulOrb" and 1 or 2
end

local tried = setmetatable({}, { __mode = "k" })
local function findSpecial()
	for _, orb in ipairs(getOrbs()) do
		if rank(orb) == 2 and not tried[orb] then return orb end
	end
end

local function between(a, b)
	return rng:NextNumber(a, b)
end

-- pick:  gets the remaining orbs sorted nearest first, returns an index.
-- timer: seconds to wait after an orb. label: that range, shown in the window.
local PATTERNS = {
	Nearest = { label = "0-0.2s",
		pick = function() return 1 end,
		timer = function() return between(0, 0.2) end },
	-- Relaxed, with an occasional longer stop.
	Wander = { label = "0.3-3s",
		pick = function(list) return rng:NextInteger(1, math.min(4, #list)) end,
		timer = function() return rng:NextNumber() < 0.12 and between(1.8, 3) or between(0.3, 1) end },
	-- Anything goes.
	Shuffle = { label = "0-1.8s",
		pick = function(list) return rng:NextInteger(1, #list) end,
		timer = function() return between(0, 1.8) end },
	-- Alternates quick and slow.
	Zigzag = { label = "0.1-1.4s",
		pick = function(list, step) return step % 2 == 1 and 1 or #list end,
		timer = function(step) return step % 2 == 1 and between(0.1, 0.3) or between(0.8, 1.4) end },
	-- Rushes the rares, then slows down.
	["Rare first"] = { label = "0-0.8s",
		pick = function(list)
			local best = 1
			for i, orb in ipairs(list) do
				if rank(orb) > rank(list[best]) then best = i end
			end
			return best
		end,
		timer = function(_, wasRare) return wasRare and 0 or between(0.3, 0.8) end },
}
local PATTERN_ORDER = { "Mixed", "Nearest", "Wander", "Shuffle", "Zigzag", "Rare first" }
local lastPattern

-- "Mixed" draws a different pattern every sweep, never the same one twice in a row.
local function choosePattern()
	local name = S.pattern
	if name == "Mixed" then
		repeat name = PATTERN_ORDER[rng:NextInteger(2, #PATTERN_ORDER)] until name ~= lastPattern
	end
	lastPattern = name
	return name
end

local function sortByDistance(list)
	local d = {}
	for _, orb in ipairs(list) do d[orb] = dist(orb.Position) end
	table.sort(list, function(a, b) return d[a] < d[b] end)
end

---------------------------------------------------------------- merchant

local Remotes = game:GetService("ReplicatedStorage").RemoteEvents

local function level(attribute)
	return lp:GetAttribute(attribute) or 0
end

local function short(n)
	for _, unit in ipairs({ { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }) do
		if n >= unit[1] then return (("%.1f"):format(n / unit[1]):gsub("%.0$", "")) .. unit[2] end
	end
	return tostring(math.floor(n))
end

-- price is the most it may cost; the live shop price is checked against it.
local BUYS = {
	{ name = "Soul Stage IV", id = "SoulStage4", attribute = "SoulStage",
		price = function() return 1e7 end,
		owned = function() return level("SoulStage") >= 4 end },
	{ name = "Soul Gain +1", id = "MerchantSoulFlatBuff", attribute = "MerchantSoulFlatLevel",
		price = function() return 10 * 10 ^ level("MerchantSoulFlatLevel") end,
		owned = function() return false end },
	{ name = "Soul Gain buff", id = "MerchantSoulBuff", attribute = "MerchantSoulMultiplierLevel",
		price = function() return 250000 * 10 ^ level("MerchantSoulMultiplierLevel") end,
		owned = function() return level("MerchantSoulMultiplierLevel") >= 5 end },
	{ name = "Nothing (alert only)" },
}
S.watch, S.buy, S.note = true, 1, nil
S.visit, S.tries, S.retryAt = nil, 0, 0

function S.sendBuy(id)
	Remotes.BuyMerchantItem:FireServer(id)
end

-- Discord alerts. The webhook URL lives in its own file so this script is safe to share.
local WEBHOOK_FILE = "SPTSSouls_webhook.txt"
local httpRequest = request or http_request
local webhook
if httpRequest and isfile and isfile(WEBHOOK_FILE) then
	webhook = readfile(WEBHOOK_FILE):match("https://discord%.com/api/webhooks/%d+/[%w_%-]+")
end
S.discord = webhook ~= nil

local HttpService = game:GetService("HttpService")

-- Returns ok, status code, body. Never prints the URL.
function S.send(method, path, embed)
	if not webhook then return false, 0 end
	local payload = HttpService:JSONEncode({
		username = method == "POST" and "SPTS Alerts" or nil,
		allowed_mentions = { parse = {} },
		embeds = { embed },
	})
	local code, body
	for _ = 1, 3 do
		local ok, response = pcall(httpRequest, { Url = webhook .. path, Method = method,
			Headers = { ["Content-Type"] = "application/json" },
			Body = method ~= "DELETE" and payload or nil })
		code = ok and response and response.StatusCode or 0
		body = ok and response and response.Body or nil
		if code >= 200 and code < 300 then return true, code, body end
		if code >= 400 and code < 500 and code ~= 429 then break end
		task.wait(3)
	end
	return false, code, body
end

-- Sent alerts are remembered in a file so they can be deleted later, even after rejoining.
-- Only messages listed there are ever deleted.
local ALERTS_FILE = "SPTSSouls_alerts.txt"
local ALERT_MIN_AGE = 30      -- seconds an alert stays up before a board update may clear it

local function loadAlerts()
	local ok, list = pcall(function() return HttpService:JSONDecode(readfile(ALERTS_FILE)) end)
	return ok and type(list) == "table" and list or {}
end

local function saveAlerts(list)
	pcall(writefile, ALERTS_FILE, HttpService:JSONEncode(list))
end

function S.post(title, text, color)
	local ok, code, body = S.send("POST", "?wait=true", { title = title, description = text, color = color })
	if not ok then
		warn("[Discord] Message failed, code " .. tostring(code))
		return false
	end
	local decoded, message = pcall(function() return HttpService:JSONDecode(body) end)
	if decoded and message.id then
		local list = loadAlerts()
		list[#list + 1] = { id = tostring(message.id), at = os.time() }
		saveAlerts(list)
	end
	return true
end

-- Runs with each board update. Spaced out to stay under Discord's limits.
local function cleanAlerts()
	if not webhook then return end
	for _, alert in ipairs(loadAlerts()) do
		if S.dead then return end
		if os.time() - alert.at >= ALERT_MIN_AGE then
			local ok, code = S.send("DELETE", "/messages/" .. alert.id)
			if ok or code == 404 then
				local list = loadAlerts()
				for i = #list, 1, -1 do
					if list[i].id == alert.id then table.remove(list, i) end
				end
				saveAlerts(list)
			end
			task.wait(0.5)
		end
	end
end

local function discord(title, text, color)
	if S.discord then task.spawn(function() S.post(title, text, color) end) end
end

local function notify(text)
	pcall(function()
		game:GetService("StarterGui"):SetCore("SendNotification",
			{ Title = "Merchant", Text = text, Duration = 15 })
	end)
	print("[Merchant] " .. text)
end

local function findMerchant()
	local model = workspace:FindFirstChild("TravelingMerchant")
	local part = model and (model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Head"))
	if part then return model, part.Position end
end

-- Announces each new visit or move, and resets the attempts for it.
local function trackMerchant()
	local model, pos = findMerchant()
	if not model then
		S.visit = nil
	elseif not S.visit or (S.visit - pos).Magnitude > 50 then
		S.visit, S.tries, S.retryAt, S.note = pos, 0, 0, nil
		S.visitAt = os.time()
		if S.watch then
			local place = ("%d, %d, %d"):format(pos.X, pos.Y, pos.Z)
			notify("Here at " .. place)

			local buy, plan = BUYS[S.buy], "Not buying anything (alert only)."
			if buy.id and buy.owned() then
				plan = "You already own " .. buy.name .. "."
			elseif buy.id and level("Souls") < buy.price() then
				plan = ("Need %s more Souls for %s."):format(short(buy.price() - level("Souls")), buy.name)
			elseif buy.id then
				plan = ("Buying %s for up to %s Souls."):format(buy.name, short(buy.price()))
			end
			-- Visits last 20 minutes, so this is the latest it can leave.
			discord("The merchant is here", ("**Location:** %s\n**Gone by:** <t:%d:t> at the latest\n**Souls:** %s\n%s")
				:format(place, os.time() + 1200, short(level("Souls")), plan), 0xF1C40F)
		end
	end
end

-- The purchase to make right now, if there is one.
local function merchantJob()
	if not S.watch or S.dead or not S.visit or S.tries >= 3 or os.clock() < S.retryAt then return end
	local buy = BUYS[S.buy]
	if not buy.id or buy.owned() or level("Souls") < buy.price() or not findMerchant() then return end
	return buy
end

local function openShop(model)
	local items
	local connection = Remotes.MerchantShopData.OnClientEvent:Connect(function(list) items = list end)
	local function waitForItems(seconds)
		local t = os.clock()
		while not items and not S.stop and os.clock() - t < seconds do task.wait() end
	end
	local prompt = model:FindFirstChildWhichIsA("ProximityPrompt", true)
	if prompt and fireproximityprompt then
		fireproximityprompt(prompt)
		waitForItems(2)
	end
	if not items and not S.stop then
		Remotes.OpenMerchantShop:FireServer()
		waitForItems(3)
	end
	connection:Disconnect()
	return items
end

-- The merchant stands indoors, and teleporting into an occupied space puts you on the roof.
-- Finds clear floor spots around the merchant, those in plain sight and closest first.
local function standingSpots(model, pos)
	local ignore = { model }
	for _, p in ipairs(Players:GetPlayers()) do ignore[#ignore + 1] = p.Character end
	local rays, overlap = RaycastParams.new(), OverlapParams.new()
	rays.FilterDescendantsInstances, overlap.FilterDescendantsInstances = ignore, ignore
	local spots = {}
	for radius = 4, 16, 2 do
		for angle = 0, 345, 15 do
			local a = math.rad(angle)
			local at = pos + Vector3.new(math.cos(a) * radius, 1, math.sin(a) * radius)
			local floor = workspace:Raycast(at, Vector3.new(0, -12, 0), rays)
			if floor then
				local spot = floor.Position + Vector3.new(0, 3.6, 0)
				local clear = true
				for _, part in ipairs(workspace:GetPartBoundsInBox(CFrame.new(spot), Vector3.new(4, 6, 4), overlap)) do
					if part.CanCollide then clear = false break end
				end
				if clear then
					local wall = workspace:Raycast(spot, pos - spot, rays)
					spots[#spots + 1] = { pos = spot, score = radius + (wall and 100 or 0) }
				end
			end
		end
	end
	table.sort(spots, function(a, b) return a.score < b.score end)
	return spots
end

local function reachMerchant(model, pos)
	travel(pos + Vector3.new(0, 60, 0), 120)
	local spots = standingSpots(model, pos)
	for i = 1, math.min(4, #spots) do
		if S.stop or not alive() then return false end
		hop(spots[i].pos)
		task.wait(0.2)
		if alive() and dist(spots[i].pos) <= 6 then return true end
	end
	-- The shop itself only closes beyond 40 studs, so nearby is still worth trying.
	return alive() and dist(pos) <= 35
end

local function buyFrom(buy)
	local model, pos = findMerchant()
	if not model then return "Merchant left" end
	if not reachMerchant(model, pos) then return "Couldn't reach merchant" end

	local items = openShop(model)
	if S.stop then return "Stopped" end
	if type(items) ~= "table" then return "Shop didn't open" end
	local item
	for _, v in pairs(items) do
		if type(v) == "table" and v.id == buy.id then item = v end
	end
	local cost = item and tonumber(item.cost)
	if not cost then return "Not in the shop" end
	if cost > buy.price() then return "Price is higher: " .. short(cost) end
	if level("Souls") < cost then return "Not enough Souls" end

	-- One request only. If it isn't confirmed, don't risk paying twice.
	local before = level(buy.attribute)
	S.tries = 3
	S.sendBuy(buy.id)
	local t = os.clock()
	while level(buy.attribute) <= before and os.clock() - t < 6 do task.wait() end
	if level(buy.attribute) <= before then return "Unconfirmed, check it" end
	S.buy = #BUYS
	S.save() -- so the next run doesn't buy it again
	return "Bought " .. buy.name
end

local function runMerchant(buy)
	bindCharacter()
	if not alive() then return end
	local home = S.hold or root.Position
	S.tries, S.retryAt = S.tries + 1, os.clock() + 15
	S.status = "Buying " .. buy.name
	local ok, result = pcall(buyFrom, buy)
	if S.stop then S.tries = 3 end
	S.note = ok and result or "Error, see console"
	if not ok then S.tries = 3 warn("[Merchant] " .. tostring(result)) end
	notify(S.note)
	local bought = S.note:sub(1, 6) == "Bought"
	discord(bought and S.note or "Purchase not made: " .. buy.name,
		(bought and "" or "**Reason:** " .. S.note .. "\n") .. "**Souls now:** " .. short(level("Souls")),
		bought and 0x2ECC71 or 0xE74C3C)
	S.lastPurchase = ("**Last purchase try:** %s (%s) <t:%d:R>"):format(buy.name, S.note, os.time())
	S.status = "Returning"
	if alive() and goHome(home) then
		S.status = "Back from the merchant"
	else
		S.auto = false
		S.status = "Couldn't return, auto stopped"
	end
end

---------------------------------------------------------------- sweeping

local unreachable = setmetatable({}, { __mode = "k" }) -- orbs that teleporting can't get to
local function collect(orb)
	for attempt = 1, 3 do
		if not travel(orb.Position, 6, attempt > 1) and available(orb) and alive() and not S.stop then
			unreachable[orb] = true
			return false
		end
		local t = os.clock()
		while available(orb) and not S.stop and os.clock() - t < 0.6 do task.wait() end
		if not available(orb) then
			return alive() and dist(orb.Position) < 30
		end
		if S.stop or not alive() then return false end
	end
	return false
end

local function sweep()
	bindCharacter()
	if not alive() then S.status = "Waiting for your character" task.wait(1) return end
	if not lp:GetAttribute("Teleport") then
		S.auto = false
		S.status = "Teleport skill not unlocked"
		return
	end

	local home = S.hold or root.Position
	local left = getOrbs()
	for i = #left, 1, -1 do
		if unreachable[left[i]] then table.remove(left, i) end
	end
	local total, got, step = #left, 0, 0
	local pattern = choosePattern()

	while alive() and not S.stop and not merchantJob() do
		for i = #left, 1, -1 do
			if not available(left[i]) then table.remove(left, i) end
		end
		local orb = findSpecial()
		if not orb and #left == 0 then break end
		step = step + 1
		S.status = ("%s: %d/%d collected"):format(pattern, got, total)

		if orb then
			local i = table.find(left, orb)
			if i then table.remove(left, i) else total = total + 1 end
			S.status = "Going for " .. kindName(orb.Name)
		else
			sortByDistance(left)
			orb = table.remove(left, PATTERNS[pattern].pick(left, step))
		end
		tried[orb] = true
		local kind, wasRare = orb.Name, rank(orb) > 0
		if collect(orb) then
			got = got + 1
			S.got[kind] = (S.got[kind] or 0) + 1
		end

		local t, pause = os.clock(), PATTERNS[pattern].timer(step, wasRare)
		S.lastPause = pause
		while os.clock() - t < pause and not S.stop do task.wait() end
	end

	if not alive() then S.status = "Character died or reset" return end
	S.status = "Returning"
	if goHome(home) then
		S.status = ("Done: %d/%d (%s)"):format(got, total, pattern)
	else
		S.auto = false
		S.status = "Couldn't return, auto stopped"
	end
end

---------------------------------------------------------------- death training

-- Zones above your level train much faster but kill you. Measured in game: each tick is
-- about half a second and costs 5% health x (zone requirement / your Body Toughness),
-- you heal about 0.5% per tick, and the killing tick gives nothing. Dying costs nothing.
local TICK, DAMAGE, HEAL = 0.51, 5, 0.5
local ZONE_CHECK = 5          -- seconds between checks for a better zone
local BETTER = 1.05           -- how much better another zone must be to move to it
local FORGET = 600            -- measured trips and unreachable zones are retried after this

S.train, S.deaths, S.trainFrom, S.zone = false, 0, nil, nil
local trainHome, trainSpot
local spawnPoint              -- where you last respawned
local trips, blocked = {}, {} -- per zone: measured seconds lost per death; when it was unreachable

-- Seconds lost per death in a zone, beyond its useful ticks: respawning and travelling
-- back. Measured while training; until then guessed from the distance to the spawn.
local function tripTime(part)
	local trip = trips[part]
	if trip and os.clock() - trip.at < FORGET then return trip.seconds end
	return 0.6 + 0.55 * math.ceil((part.Position - (spawnPoint or Vector3.new(0, 250, 0))).Magnitude / MAX_HOP)
end

-- Ticks you get per life, or nil if the zone can't kill you.
local function lifeTicks(requirement)
	local loss = DAMAGE * requirement / math.max(level("BodyToughness"), 1) - HEAL
	return loss > 0 and math.ceil(100 / loss) - 1 or nil
end

local function zoneInfo(part)
	local requirement = tonumber(part:GetAttribute("Requirement"))
	local multiplier = tonumber(part:GetAttribute("Multiplier"))
	if not (part:IsA("BasePart") and requirement and multiplier) then return end
	local ticks = lifeTicks(requirement)
	return { part = part, name = part.Name:match("^%s*(.-)%s*$"), requirement = requirement, safe = not ticks,
		rate = ticks and ticks * multiplier / (ticks * TICK + tripTime(part)) or multiplier / TICK }
end

local function bestZone()
	local best
	for _, part in ipairs(workspace.Main.TrainingAreasHitBoxes.BT:GetChildren()) do
		local zone = zoneInfo(part)
		if zone and not (blocked[part] and os.clock() - blocked[part] < FORGET)
			and (not best or zone.rate > best.rate) then best = zone end
	end
	return best
end

-- Your Body Toughness decides which zone is best, so the choice is repeated as it changes.
-- Without this you'd stay for good in a zone that has stopped killing you.
local zoneCheckAt = 0
local entered, lifeStart      -- the zone and time of this life's start, for measuring trips
local function chooseZone()
	if S.zone and S.zone.part.Parent and os.clock() - zoneCheckAt < ZONE_CHECK then return end
	zoneCheckAt = os.clock()
	local current = S.zone and S.zone.part.Parent and not blocked[S.zone.part] and zoneInfo(S.zone.part)
	local best = bestZone()
	if current and (not best or best.part == current.part or best.rate < current.rate * BETTER) then
		S.zone = current
		return
	end
	if S.zone and best then
		print(("[Training] Moving from %s to %s"):format(S.zone.name, best.name))
	end
	S.zone, trainSpot, lifeStart = best, nil, nil
	-- Nothing reachable at all: the teleports are failing, not the zones, so start over.
	if not best then table.clear(blocked) S.zone = bestZone() end
end

local function inZone(part)
	local p, half = part.CFrame:PointToObjectSpace(root.Position), part.Size / 2
	return math.abs(p.X) < half.X and math.abs(p.Y) < half.Y and math.abs(p.Z) < half.Z
end

-- A random open spot in the zone, so the teleport isn't pushed onto a roof.
local function zoneSpot(part)
	local overlap = OverlapParams.new()
	overlap.FilterDescendantsInstances = { char }
	for _ = 1, 40 do
		local spot = part.CFrame * Vector3.new(part.Size.X * rng:NextNumber(-0.3, 0.3),
			part.Size.Y * rng:NextNumber(-0.3, 0.3), part.Size.Z * rng:NextNumber(-0.3, 0.3))
		local clear = true
		for _, other in ipairs(workspace:GetPartBoundsInBox(CFrame.new(spot), Vector3.new(6, 8, 6), overlap)) do
			if other.CanCollide then clear = false break end
		end
		if clear then return spot end
	end
	return part.Position
end

local trainedLife
local misses = 0

-- One full life, from entering a zone to entering it again, shows what a death really costs.
local function measureTrip(zone)
	local now = os.clock()
	if entered == zone.part and lifeStart then
		local ticks = lifeTicks(zone.requirement)
		local seconds = ticks and now - lifeStart - ticks * TICK
		if seconds and seconds > 0 and seconds < 20 then
			local old = trips[zone.part]
			trips[zone.part] = { at = now, seconds = old and (old.seconds + seconds) / 2 or seconds }
		end
	end
	entered, lifeStart = zone.part, now
end

local function trainStep()
	bindCharacter()
	-- A sweep or the merchant came in between, so this life can't be timed.
	if os.clock() - (S.stepped or 0) > 0.5 then lifeStart = nil end
	if not alive() then
		if trainedLife then
			S.deaths, trainedLife = S.deaths + 1, false
		end
		zoneCheckAt, trainSpot, S.status = 0, nil, "Death training: respawning"
		if not respawn() then task.wait(1) else spawnPoint = root and root.Position or spawnPoint end
		return
	end
	if not S.trainFrom then
		S.trainFrom, S.trainAt, S.deaths = level("BodyToughness"), os.clock(), 0
		trainHome, S.hold = S.hold or root.Position, nil
	end
	chooseZone()
	if not S.zone then S.train, S.status = false, "No training zone found" return end

	if not inZone(S.zone.part) then
		S.status, S.stop = "Heading to " .. S.zone.name, false
		-- Low tolerance isn't needed: anywhere inside the zone counts.
		trainSpot = zoneSpot(S.zone.part)
		for _ = 1, 8 do
			if not alive() or not S.train or inZone(S.zone.part) then break end
			local d = dist(trainSpot)
			hop(d > MAX_HOP and root.Position + (trainSpot - root.Position).Unit * MAX_HOP or trainSpot)
		end
		if not alive() then return end
		if not inZone(S.zone.part) then
			misses = misses + 1
			if misses >= 3 then
				misses, blocked[S.zone.part], zoneCheckAt = 0, os.clock(), 0
				warn("[Training] Can't reach " .. S.zone.name .. ", trying another zone")
			end
			return
		end
		misses = 0
	elseif falling() then
		-- The best zones have no floor, so teleport back up to stay inside.
		trainSpot = trainSpot or zoneSpot(S.zone.part)
		hop(trainSpot)
		if not alive() then return end
	end
	if not trainedLife then
		trainedLife = true
		measureTrip(S.zone)
	end
	S.status = ("%s%s: %d deaths, +%.1f%%"):format(S.zone.name, S.zone.safe and " (safe)" or "",
		S.deaths, (level("BodyToughness") / math.max(S.trainFrom, 1) - 1) * 100)
	task.wait(0.1)
end

-- Leaves the lethal zone and goes back to where training was switched on.
local function stopTraining()
	S.status = "Leaving the training zone"
	bindCharacter()
	if not alive() then respawn() end
	local back = alive() and trainHome and goHome(trainHome)
	if back then S.hold = trainHome end
	S.status = back and ("Training done: %d deaths"):format(S.deaths) or "Training stopped, couldn't return"
	S.trainFrom, S.zone, trainHome, trainSpot, trainedLife, lifeStart = nil, nil, nil, nil, false, nil
end

---------------------------------------------------------------- server monitor

-- One Discord message, edited in place. Its ID is saved so re-running reuses it.
local STATUS_FILE = "SPTSSouls_status.txt"
local STATUS_EVERY = 60       -- seconds between updates
local FLAG_ALERT_GAP = 30     -- at most one flag alert in this many seconds

local FLAGS = {
	{ object = "Flag", name = "Fort (2x stats)" },
	{ object = "SoulFlag", name = "Soul flag (2x Souls)" },
	{ object = "TPMFlag", name = "TPM flag (1.5x tokens)" },
}
local okFusion, FusionData = pcall(function()
	return require(game:GetService("ReplicatedStorage").Modules.Data.FusionData)
end)

S.server = webhook ~= nil
S.flagOwners = nil

local function duration(seconds)
	local h, m = math.floor(seconds / 3600), math.floor(seconds % 3600 / 60)
	return h > 0 and ("%dh %dm"):format(h, m) or ("%dm"):format(m)
end

-- Owner name, and whether it is your own squad or you.
local function flagOwner(flag)
	local object = workspace:FindFirstChild(flag.object)
	local name = object and object:GetAttribute("OwnerName")
	if not name or name == "" then return "Nobody", false end
	local key = tostring(object:GetAttribute("OwnerKey") or ""):lower()
	local mine = object:GetAttribute("OwnerIsGang") and key == tostring(lp:GetAttribute("Gang") or ""):lower()
		or name == lp.Name
	return tostring(name), mine and key ~= ""
end

local lastFlagAlert = -math.huge
local function checkFlags()
	local now, changes, lost = {}, {}, false
	for _, flag in ipairs(FLAGS) do
		local owner, mine = flagOwner(flag)
		-- Remembered for the board, whether or not an alert goes out.
		if flag.owner and flag.owner ~= owner then
			flag.from, flag.at = flag.owner, os.time()
		end
		flag.owner = owner
		now[flag.object] = { owner = owner, mine = mine }
		local old = S.flagOwners and S.flagOwners[flag.object]
		if old and old.owner ~= owner then
			lost = lost or old.mine
			changes[#changes + 1] = ("**%s:** %s → %s"):format(flag.name, old.owner, owner)
				.. (old.mine and " (you lost it)" or mine and " (you took it)" or "")
		end
	end
	if not S.flagOwners then
		S.flagOwners = now
	elseif #changes > 0 and os.clock() - lastFlagAlert >= FLAG_ALERT_GAP then
		lastFlagAlert, S.flagOwners = os.clock(), now
		if S.server then
			S.post(lost and "Your squad lost a flag" or "A flag changed hands",
				table.concat(changes, "\n"), lost and 0xE74C3C or 0x3498DB)
		end
	end
end

local firstPower, firstPowerAt
local function fusionLine()
	local nextTier = okFusion and FusionData[level("FusionTier") + 1]
	if not nextTier then return nil end
	local power, need = level("TotalPower"), nextTier.RequiredTotalPower
	if power >= need then return ("**%s Fusion:** ready"):format(nextTier.Name) end
	local line = ("**%s Fusion:** %d%%"):format(nextTier.Name, math.floor(power / need * 100))
	if not firstPower or power < firstPower then
		firstPower, firstPowerAt = power, os.clock()
	elseif power > firstPower and os.clock() - firstPowerAt >= 30 then
		line = line .. ", about " .. duration((need - power) / ((power - firstPower) / (os.clock() - firstPowerAt))) .. " left"
	end
	return line
end

local function statusEmbed()
	local lines = {
		("**Players:** %d/%d"):format(#Players:GetPlayers(), Players.MaxPlayers),
		"**Server up:** " .. duration(workspace.DistributedGameTime),
		"",
	}
	local held = 0
	for _, flag in ipairs(FLAGS) do
		local owner, mine = flagOwner(flag)
		held = held + (mine and 1 or 0)
		lines[#lines + 1] = ("**%s:** %s%s"):format(flag.name, owner, mine and " (yours)" or "")
			.. (flag.at and (", taken from %s <t:%d:R>"):format(flag.from, flag.at) or "")
	end
	lines[#lines + 1] = ""

	local boss = workspace:FindFirstChild("Overseer")
	local hp, max = boss and boss:GetAttribute("RealHP"), boss and boss:GetAttribute("RealMaxHP")
	lines[#lines + 1] = "**Overseer:** " .. (not boss and "Not on the map"
		or hp and max and (hp <= 0 and "Defeated" or ("Alive, %d%% HP"):format(math.ceil(hp / max * 100)))
		or "On the map")
	local _, at = findMerchant()
	lines[#lines + 1] = "**Merchant:** " .. (at and ("Here at %d, %d, %d, gone by <t:%d:t> at the latest")
		:format(at.X, at.Y, at.Z, (S.visitAt or os.time()) + 1200) or "Away")
	lines[#lines + 1] = S.lastPurchase

	local rare, orbs = 0, getOrbs()
	for _, orb in ipairs(orbs) do rare = rare + (rank(orb) > 0 and 1 or 0) end
	lines[#lines + 1] = ("**Orbs:** %d (%d rare)"):format(#orbs, rare)
	lines[#lines + 1] = ""
	lines[#lines + 1] = "**Your Souls:** " .. short(level("Souls"))
	lines[#lines + 1] = fusionLine()
	if S.train and S.trainFrom then
		lines[#lines + 1] = ("**Death training:** %d deaths, Body Toughness +%.1f%% in %s"):format(S.deaths,
			(level("BodyToughness") / math.max(S.trainFrom, 1) - 1) * 100, duration(os.clock() - S.trainAt))
	end
	lines[#lines + 1] = ("\nUpdated <t:%d:R>. If this gets old, you're no longer connected."):format(os.time())
	return { title = "Server status", description = table.concat(lines, "\n"),
		color = held == #FLAGS and 0x2ECC71 or held > 0 and 0xF1C40F or 0xE74C3C }
end

local statusId = isfile and isfile(STATUS_FILE) and readfile(STATUS_FILE):match("%d+") or nil
local function updateStatus()
	local embed = statusEmbed()
	if statusId then
		local ok, code = S.send("PATCH", "/messages/" .. statusId, embed)
		if ok or code ~= 404 then return ok end
		statusId = nil -- the message was deleted, so post a new one
	end
	local ok, _, body = S.send("POST", "?wait=true", embed)
	local decoded, message = pcall(function() return HttpService:JSONDecode(body) end)
	if ok and decoded and message.id then
		statusId = tostring(message.id)
		if writefile then writefile(STATUS_FILE, statusId) end
	end
	return ok
end

---------------------------------------------------------------- saved settings

-- What the window shows, saved whenever you press a button or move or resize the window,
-- and applied on every run. Closing the window doesn't change it.
local CONFIG_FILE = "SPTSSouls_config.json"
local TOGGLES = { "auto", "train", "respawn", "invisible", "watch", "discord", "server", "minimized" }

function S.save()
	if S.dead or not writefile then return end
	local config = { pattern = S.pattern, buy = BUYS[S.buy].name, tab = S.tab, x = S.x, y = S.y,
		w = S.w, h = S.h }
	for _, key in ipairs(TOGGLES) do config[key] = S[key] == true end
	local ok, err = pcall(function() writefile(CONFIG_FILE, HttpService:JSONEncode(config)) end)
	if not ok then warn("[Config] Couldn't save: " .. tostring(err)) end
end

-- Anything missing or invalid in the file keeps its default.
local MIN_W, MIN_H = 280, 200  -- smallest window size
S.w, S.h = 300, 420
local function loadConfig()
	if not (isfile and isfile(CONFIG_FILE)) then return end
	local ok, config = pcall(function() return HttpService:JSONDecode(readfile(CONFIG_FILE)) end)
	if not ok or type(config) ~= "table" then
		warn("[Config] Settings file is damaged, using the defaults")
		return
	end
	for _, key in ipairs(TOGGLES) do
		if type(config[key]) == "boolean" then S[key] = config[key] end
	end
	if not webhook then S.discord, S.server = false, false end
	if table.find(PATTERN_ORDER, config.pattern) then S.pattern = config.pattern end
	for i, buy in ipairs(BUYS) do
		if buy.name == config.buy then S.buy = i end
	end
	S.tab = config.tab
	-- Size and position are kept on screen, in case the game window is smaller now.
	local screen = workspace.CurrentCamera.ViewportSize
	if type(config.w) == "number" and type(config.h) == "number" then
		S.w = math.clamp(config.w, MIN_W, math.max(screen.X, MIN_W))
		S.h = math.clamp(config.h, MIN_H, math.max(screen.Y, MIN_H))
	end
	if type(config.x) == "number" and type(config.y) == "number" then
		S.x = math.clamp(config.x, 0, math.max(screen.X - S.w, 0))
		S.y = math.clamp(config.y, 0, math.max(screen.Y - 100, 0))
	end
end
loadConfig()

---------------------------------------------------------------- GUI

local BG, PANEL = Color3.fromRGB(20, 21, 27), Color3.fromRGB(32, 34, 43)
local TEXT, MUTED = Color3.fromRGB(236, 237, 242), Color3.fromRGB(150, 153, 168)
local ACCENT, DANGER = Color3.fromRGB(62, 132, 92), Color3.fromRGB(150, 62, 66)

local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end

local function corner(parent, r)
	new("UICorner", { CornerRadius = UDim.new(0, r) }, parent)
end

local function label(props, parent)
	local base = { BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 13,
		TextColor3 = TEXT, TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd }
	for k, v in pairs(props) do base[k] = v end
	return new("TextLabel", base, parent)
end

local function button(name, order, parent, onClick)
	local b = new("TextButton", { Name = name, LayoutOrder = order, Size = UDim2.new(1, 0, 0, 30),
		BackgroundColor3 = PANEL, BorderSizePixel = 0, Font = Enum.Font.GothamMedium,
		TextSize = 13, TextColor3 = TEXT, Text = name }, parent)
	corner(b, 6)
	b.Activated:Connect(function() onClick() S.save() end)
	return b
end

local gui = new("ScreenGui", { Name = "SPTSSouls", ResetOnSpawn = false, DisplayOrder = 50 },
	gethui and gethui() or game:GetService("CoreGui"))
local win = new("Frame", { Name = "Window", Position = UDim2.fromOffset(S.x or 20, S.y or 200),
	BackgroundColor3 = BG, BorderSizePixel = 0, Active = true }, gui)
corner(win, 8)

local bar = new("Frame", { Name = "Bar", Size = UDim2.new(1, 0, 0, 34),
	BackgroundTransparency = 1, Active = true }, win)
label({ Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -80, 1, 0),
	Font = Enum.Font.GothamBold, TextSize = 14, Text = "Soul Collector" }, bar)

local function barButton(name, text, offset, onClick)
	local b = new("TextButton", { Name = name, Position = UDim2.new(1, offset, 0, 3),
		Size = UDim2.fromOffset(28, 28), BackgroundTransparency = 1, Font = Enum.Font.GothamBold,
		TextSize = 14, TextColor3 = MUTED, Text = text }, bar)
	b.Activated:Connect(onClick)
end

local body = new("Frame", { Name = "Body", Position = UDim2.fromOffset(0, 34),
	Size = UDim2.new(1, 0, 1, -34), BackgroundTransparency = 1 }, win)
new("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12),
	PaddingBottom = UDim.new(0, 12) }, body)
new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, body)

-- One page per tab; the status line under the tabs shows on all of them.
local TABS = { "Training", "Orbs", "Players", "Discord" }
local pages, tabButtons = {}, {}
local tabRow = new("Frame", { Name = "Tabs", LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 28),
	BackgroundTransparency = 1 }, body)

local function showTab(name)
	S.tab = name
	for _, tab in ipairs(TABS) do
		pages[tab].Visible = tab == name
		tabButtons[tab].BackgroundColor3 = tab == name and ACCENT or PANEL
		tabButtons[tab].TextColor3 = tab == name and TEXT or MUTED
	end
end

for i, name in ipairs(TABS) do
	local b = button(name, i, tabRow, function() showTab(name) end)
	b.Position = UDim2.new((i - 1) / #TABS, (i - 1) * 2, 0, 0)
	b.Size = UDim2.new(1 / #TABS, -4, 1, 0)
	tabButtons[name] = b
	-- Takes the height left under the tabs and status line, and scrolls if it needs more.
	pages[name] = new("ScrollingFrame", { Name = name, LayoutOrder = 3, Size = UDim2.new(1, 0, 1, -60),
		BackgroundTransparency = 1, BorderSizePixel = 0, CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 5, ScrollBarImageColor3 = MUTED,
		VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar }, body)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, pages[name])
end
showTab(table.find(TABS, S.tab) and S.tab or TABS[1])

local totalLabel = label({ Name = "Total", LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 18),
	TextColor3 = MUTED }, pages.Orbs)
local kinds = new("Frame", { Name = "Kinds", LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, pages.Orbs)
new("UIListLayout", { SortOrder = Enum.SortOrder.Name, Padding = UDim.new(0, 4) }, kinds)

local rows = {}
local function row(name, color)
	if not rows[name] then
		local f = new("Frame", { Name = name, Size = UDim2.new(1, 0, 0, 28),
			BackgroundColor3 = PANEL, BorderSizePixel = 0 }, kinds)
		corner(f, 6)
		local dot = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 9, 0.5, 0),
			Size = UDim2.fromOffset(10, 10), BackgroundColor3 = color, BorderSizePixel = 0 }, f)
		corner(dot, 5)
		label({ Position = UDim2.fromOffset(27, 0), Size = UDim2.new(0.5, -27, 1, 0),
			Text = kindName(name) }, f)
		rows[name] = label({ Name = "Count", Position = UDim2.fromScale(0.5, 0),
			Size = UDim2.new(0.5, -9, 1, 0), TextXAlignment = Enum.TextXAlignment.Right }, f)
	end
	return rows[name]
end
row("SoulOrb", Color3.fromRGB(255, 255, 255))
row("RareSoulOrb", Color3.fromRGB(255, 200, 0))

local statusLabel = label({ Name = "Status", LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 20),
	TextColor3 = MUTED }, body)

local patternButton = button("Pattern", 4, pages.Orbs, function()
	local i = table.find(PATTERN_ORDER, S.pattern)
	S.pattern = PATTERN_ORDER[i % #PATTERN_ORDER + 1]
end)
local autoButton = button("Auto", 5, pages.Orbs, function()
	S.auto = not S.auto
	if not S.auto and S.busy then S.stop = true end
end)
local onceButton = button("Once", 6, pages.Orbs, function()
	if S.busy then
		S.auto, S.stop = false, true
	else
		S.once = true
	end
end)

local trainButton = button("Train", 1, pages.Training, function() S.train = not S.train end)
local respawnButton = button("Respawn", 2, pages.Training, function() S.respawn = not S.respawn end)
local invisibleButton = button("Invisible", 3, pages.Training, function() S.invisible = not S.invisible end)

local merchantRow = new("Frame", { Name = "Merchant", LayoutOrder = 7, Size = UDim2.new(1, 0, 0, 28),
	BackgroundTransparency = 1 }, pages.Orbs)
label({ Size = UDim2.new(0.3, 0, 1, 0), Font = Enum.Font.GothamBold, Text = "Merchant" }, merchantRow)
local merchantLabel = label({ Name = "State", Position = UDim2.fromScale(0.3, 0),
	Size = UDim2.new(0.7, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Right }, merchantRow)
local watchButton = button("Watch", 8, pages.Orbs, function() S.watch = not S.watch end)
local buyButton = button("Buy", 9, pages.Orbs, function() S.buy = S.buy % #BUYS + 1 end)
local discordButton = button("Discord", 1, pages.Discord, function()
	S.discord = webhook ~= nil and not S.discord
end)
local serverButton = button("Server", 2, pages.Discord, function()
	S.server = webhook ~= nil and not S.server
end)

-- Every player's stats as a card, strongest first. A wider window fits more columns.
local updatePlayers
do
	local CELL_W, CELL_H, TOP = 135, 18, 30
	local okFormat, Format = pcall(function()
		return require(game:GetService("ReplicatedStorage").Modules.Helper.NumberFormatter)
	end)
	-- The game's own number format, e.g. 5.589Uvg.
	local function big(n)
		local ok, text = pcall(function() return Format:abbreviateNumber(n) end)
		return okFormat and ok and tostring(text) or n < 1e15 and short(n) or ("%.2e"):format(n)
	end
	local function plain(n) return tostring(math.floor(n)) end
	local STATS = {
		{ "Total", "TotalPower", big }, { "Body", "BodyToughness", big },
		{ "Fist", "FistStrength", big }, { "Psychic", "PsychicPower", big },
		{ "Speed", "MovementSpeed", big }, { "Jump", "JumpForce", big },
		{ "Souls", "Souls", big }, { "Soul stage", "SoulStage", plain },
		{ "Tokens", "Tokens", big }, { "Tokens/min", "TPM", big },
		{ "Rank", "Rank", plain }, { "Fusion", "FusionTier", function(n)
			local tier = okFusion and FusionData[n]
			return tier and tier.Name and tostring(tier.Name) or plain(n)
		end },
		{ "Kills", function(p)
			return (p:GetAttribute("HeroKills") or 0) + (p:GetAttribute("VillainKills") or 0)
				+ (p:GetAttribute("InnocentKills") or 0)
		end, plain }, { "Survived", "SurviveTime", duration },
		{ "Played", "Playtime", duration },
	}

	local page, cards, columns = pages.Players, {}, 0
	local function arrange(card)
		for i, cell in ipairs(card.cells) do
			cell.Position = UDim2.new((i - 1) % columns / columns, 0, 0, TOP + math.floor((i - 1) / columns) * CELL_H)
			cell.Size = UDim2.new(1 / columns, -10, 0, CELL_H)
		end
		card.frame.Size = UDim2.new(1, 0, 0, TOP + math.ceil(#STATS / columns) * CELL_H + 8)
	end
	local function reflow()
		local fit = math.max(1, math.floor((page.AbsoluteSize.X - 10) / CELL_W))
		if fit == columns then return end
		columns = fit
		for _, card in pairs(cards) do arrange(card) end
	end
	page:GetPropertyChangedSignal("AbsoluteSize"):Connect(reflow)
	reflow()

	local function addCard(p)
		local card = { cells = {}, values = {} }
		card.frame = new("Frame", { Name = p.Name, BackgroundColor3 = PANEL, BorderSizePixel = 0 }, page)
		corner(card.frame, 6)
		label({ Position = UDim2.fromOffset(10, 5), Size = UDim2.new(1, -110, 0, 20),
			Font = Enum.Font.GothamBold, Text = (p.DisplayName == p.Name and p.Name or p.DisplayName .. " @" .. p.Name)
				.. (p == lp and " (you)" or "") }, card.frame)
		card.state = label({ Position = UDim2.new(1, -100, 0, 5), Size = UDim2.fromOffset(90, 20),
			TextColor3 = MUTED, TextXAlignment = Enum.TextXAlignment.Right }, card.frame)
		local grid = new("Frame", { Name = "Stats", Position = UDim2.fromOffset(10, 0),
			Size = UDim2.new(1, -10, 1, 0), BackgroundTransparency = 1 }, card.frame)
		for i, stat in ipairs(STATS) do
			local cell = new("Frame", { Name = stat[1], BackgroundTransparency = 1 }, grid)
			label({ Size = UDim2.fromScale(0.5, 1), TextSize = 12, TextColor3 = MUTED, Text = stat[1] }, cell)
			card.cells[i] = cell
			card.values[i] = label({ Position = UDim2.fromScale(0.5, 0), Size = UDim2.fromScale(0.5, 1),
				TextSize = 12, TextXAlignment = Enum.TextXAlignment.Right }, cell)
		end
		arrange(card)
		return card
	end

	local updatedAt = -math.huge
	function updatePlayers()
		for p, card in pairs(cards) do
			if p.Parent ~= Players then card.frame:Destroy() cards[p] = nil end
		end
		if S.minimized or S.tab ~= "Players" or os.clock() - updatedAt < 0.5 then return end
		updatedAt = os.clock()
		local list = Players:GetPlayers()
		table.sort(list, function(a, b)
			local x, y = tonumber(a:GetAttribute("TotalPower")) or 0, tonumber(b:GetAttribute("TotalPower")) or 0
			if x ~= y then return x > y end
			return a.Name < b.Name
		end)
		for order, p in ipairs(list) do
			local card = cards[p] or addCard(p)
			cards[p] = card
			card.frame.LayoutOrder = order
			local stats = p:FindFirstChild("leaderstats")
			local state = stats and stats:FindFirstChild("Status")
			card.state.Text = state and tostring(state.Value) or ""
			for i, stat in ipairs(STATS) do
				local read = stat[2]
				local n = type(read) == "function" and read(p) or type(read) == "string" and tonumber(p:GetAttribute(read))
				card.values[i].Text = n and stat[3](n) or "-"
			end
		end
	end
end

-- Drag the right edge, the bottom edge or the corner to resize.
local handles = {}
for name, h in pairs({
	Right = { UDim2.new(1, -5, 0, 34), UDim2.new(0, 8, 1, -34), 1, 0 },
	Bottom = { UDim2.new(0, 0, 1, -5), UDim2.new(1, 0, 0, 8), 0, 1 },
	Corner = { UDim2.new(1, -16, 1, -16), UDim2.fromOffset(20, 20), 1, 1 },
}) do
	local corners = name == "Corner"
	handles[name] = new("TextLabel", { Name = "Resize" .. name, Position = h[1], Size = h[2], Active = true,
		BackgroundTransparency = 1, ZIndex = corners and 11 or 10, Text = "" }, win)
	if corners then
		-- Three short lines showing where to grab.
		for i = 1, 3 do
			new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(12 - i * 1.5, 12 - i * 1.5),
				Size = UDim2.fromOffset(i * 4, 1), Rotation = -45, BackgroundColor3 = MUTED,
				BorderSizePixel = 0, ZIndex = 11 }, handles[name])
		end
	end
end

local function applySize()
	win.Size = UDim2.fromOffset(S.w, S.minimized and 34 or S.h)
	body.Visible = not S.minimized
	for _, handle in pairs(handles) do handle.Visible = not S.minimized end
end
applySize()

barButton("Minimize", "-", -62, function()
	S.minimized = not S.minimized
	applySize()
	S.save()
end)

local dragConnections = {}
function S.close()
	S.dead, S.auto, S.once, S.stop, S.train = true, false, false, true, false
	for _, c in ipairs(dragConnections) do c:Disconnect() end
	gui:Destroy()
	if env.SPTSSouls == S then env.SPTSSouls = nil end
end
barButton("Close", "X", -32, S.close)

-- Moving the window (sx = sy = 0) and resizing it share one drag.
local drag
local function dragFrom(object, sx, sy)
	object.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			drag = { from = input.Position, pos = win.Position, w = S.w, h = S.h, sx = sx, sy = sy }
		end
	end)
end
dragFrom(bar, 0, 0)
dragFrom(handles.Right, 1, 0)
dragFrom(handles.Bottom, 0, 1)
dragFrom(handles.Corner, 1, 1)
local function endDrag()
	if not drag then return end
	drag = nil
	S.x, S.y = win.Position.X.Offset, win.Position.Y.Offset
	S.save()
end
dragConnections[1] = UserInputService.InputChanged:Connect(function(input)
	-- Letting go outside the game sends no release, so check the button itself.
	if drag and input.UserInputType == Enum.UserInputType.MouseMovement
		and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
		endDrag()
	end
	if drag and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		local d = input.Position - drag.from
		if drag.sx + drag.sy == 0 then
			win.Position = drag.pos + UDim2.fromOffset(d.X, d.Y)
		else
			local screen = workspace.CurrentCamera.ViewportSize
			S.w = math.clamp(drag.w + d.X * drag.sx, MIN_W, math.max(screen.X, MIN_W))
			S.h = math.clamp(drag.h + d.Y * drag.sy, MIN_H, math.max(screen.Y, MIN_H))
			applySize()
		end
	end
end)
dragConnections[2] = UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		endDrag()
	end
end)
local function refresh()
	local orbs, counts = getOrbs(), {}
	for _, orb in ipairs(orbs) do
		counts[orb.Name] = (counts[orb.Name] or 0) + 1
		row(orb.Name, orb.Color)
	end
	for name, count in pairs(rows) do
		count.Text = ("%d up | %d got"):format(counts[name] or 0, S.got[name] or 0)
	end
	totalLabel.Text = ("%d orbs on the map"):format(#orbs)
	statusLabel.Text = S.status
	local info = PATTERNS[S.pattern]
	patternButton.Text = ("Pattern: %s (%s)"):format(S.pattern, info and info.label or "timers vary")
	autoButton.Text = "Auto collect: " .. (S.auto and "ON" or "OFF")
	autoButton.BackgroundColor3 = S.auto and ACCENT or PANEL
	onceButton.Text = S.busy and "Stop and return" or "Collect once"
	onceButton.BackgroundColor3 = S.busy and DANGER or PANEL

	trainButton.Text = "Death training: " .. (S.train and "ON" or "OFF")
	trainButton.BackgroundColor3 = S.train and ACCENT or PANEL
	respawnButton.Text = "Auto respawn: " .. (S.respawn and "ON" or "OFF")
	respawnButton.BackgroundColor3 = S.respawn and ACCENT or PANEL
	invisibleButton.Text = "Invisible on respawn: " .. (S.invisible and "ON" or "OFF")
	invisibleButton.BackgroundColor3 = S.invisible and ACCENT or PANEL

	updatePlayers()

	trackMerchant()
	local buy = BUYS[S.buy]
	local state = S.note or (S.visit and "Here now" or "Away")
	if not S.note and buy.id and not buy.owned() and level("Souls") < buy.price() then
		state = ("%s, need %s more"):format(state, short(buy.price() - level("Souls")))
	end
	merchantLabel.Text = state
	merchantLabel.TextColor3 = S.visit and TEXT or MUTED
	watchButton.Text = "Watch merchant: " .. (S.watch and "ON" or "OFF")
	watchButton.BackgroundColor3 = S.watch and ACCENT or PANEL
	serverButton.Text = "Server monitor: " .. (not webhook and "no webhook" or S.server and "ON" or "OFF")
	serverButton.BackgroundColor3 = S.server and ACCENT or PANEL
	discordButton.Text = "Merchant to Discord: " .. (not webhook and "no webhook" or S.discord and "ON" or "OFF")
	discordButton.BackgroundColor3 = S.discord and ACCENT or PANEL
	buyButton.Text = "Buy: " .. buy.name
		.. (buy.id and (buy.owned() and " (owned)" or " (" .. short(buy.price()) .. ")") or "")
end

---------------------------------------------------------------- loops

task.spawn(function()
	local lastStatus, failed = -math.huge, false
	while not S.dead do
		local ok, err = pcall(function()
			checkFlags()
			if os.clock() - lastStatus >= STATUS_EVERY then
				lastStatus = os.clock()
				if S.server then S.statusOk = updateStatus() end
				cleanAlerts()
			end
		end)
		if not ok and not failed then
			failed = true
			warn("[Discord] Server monitor: " .. tostring(err))
		end
		task.wait(5)
	end
end)

task.spawn(function()
	while not S.dead do
		local ok, err = pcall(refresh)
		if not ok and not S.dead then warn("[Souls] GUI: " .. tostring(err)) end
		task.wait(0.2)
	end
end)

task.spawn(function()
	-- Let a replaced window finish bringing you back first.
	while previous and not previous.finished do task.wait(0.1) end
	S.hold = previous and previous.hold

	local wake, result = 0, nil
	while not S.dead do
		local job = merchantJob()
		if not S.auto then wake = 0 end
		if job then
			S.stop, S.busy = false, true
			local ok, err = pcall(runMerchant, job)
			S.busy, S.returning = false, false
			if not ok then
				S.tries = 3
				warn("[Merchant] " .. tostring(err))
			end
		elseif S.trainFrom and not S.train then
			S.stop, S.busy = false, true
			pcall(stopTraining)
			S.busy, S.returning, S.trainFrom = false, false, nil
			result = S.status
		-- A special orb appearing cuts the wait between sweeps short.
		elseif S.once or S.auto and (os.clock() >= wake or findSpecial()) then
			S.once, S.stop, S.busy = false, false, true
			local ok, err = pcall(sweep)
			S.busy, S.returning = false, false
			if not ok then
				S.auto = false
				S.status = "Error, see console"
				warn("[Souls] " .. tostring(err))
			end

			result = S.status
			wake = os.clock() + rng:NextNumber(SWEEP_PAUSE[1], SWEEP_PAUSE[2])
		elseif S.train then
			local ok, err = pcall(trainStep)
			S.stepped = os.clock()
			if not ok then
				S.train, S.status = false, "Error, see console"
				warn("[Training] " .. tostring(err))
			end
		else
			if result then
				S.status = S.auto and ("%s, next in %ds"):format(result, math.ceil(wake - os.clock())) or result
			end
			if S.hold then pcall(holdStep) end
			task.wait(0.1)
		end
	end
	-- Closing the window mid-training must not leave you in a lethal zone.
	if S.trainFrom then S.stop = false pcall(stopTraining) end
	S.finished = true
end)

-- Every 10 seconds: if you're dead, respawn you.
task.spawn(function()
	while not S.dead do
		local t = os.clock()
		while os.clock() - t < ALIVE_CHECK and not S.dead do task.wait(0.5) end
		if not S.dead and S.respawn and not S.train and isDead(lp.Character) then
			local ok = respawn()
			print("[Respawn] " .. (ok and "You were dead, respawned you" or "Respawn failed, trying again"))
		end
	end
end)
