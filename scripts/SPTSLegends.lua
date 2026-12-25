--SPTS: Legends script (GameId 10148882036): orb collector, merchant, flags, Overseer boss, race rolls, death training, player stats, Discord. COMPACT: edit this file directly.
--FIND: grep "--##" for sections, "function name" for code. Read only the lines you need. Lines are packed to about 170 characters.
--STYLE: no spaces around operators, top-level statements start at column 0, everything inside them has one tab. Running it again replaces the old window.
--STATE is all in S (getgenv().SPTSSouls). Switches: auto train(death training) bt fs ps ms jf afk careful(no teleports while seen) respawn invisible watch boss(kills the Overseer) fort soulFlag tpmFlag(flags to capture) clearOnly(only unguarded flags) dodge(R attacks) under(capture from inside the ground) races esp(player tags on screen) discord server. Choices: pattern buy(stage cheapest nothing or a shop item id) tab x y w h key(shows or hides the window) minutes sight(studs) view angle viewFar(camera).
-- Live: status(text shown) busy stop returning once hold(mid-air spot to keep) zone deaths trainFrom visit(merchant position) note dead(closed) finished.
--ADD a switch: S.x default, name in TOGGLES (saves it and keeps it in sync), toggle(box,"x",text,tip) in GUI, which makes it ui.x, so give no other element that name. ADD a box: group(tab.Name,"Left",title,icon). ADD a tab: tab.Name=Window:AddTab(name,lucide icon).
--WINDOW: Obsidian library (Lib, Window; docs.mspaint.cc/obsidian), pinned by UI_COMMIT. ui=elements. refresh() copies S to them 5 times a second. S.status is the footer.
-- ADD a player stat: a line in STATS {label,attribute or function(p),format}. ADD an orb pattern: PATTERNS and PATTERN_ORDER.
--RULES: Luau allows 200 locals in the main chunk and about 110 are used, so put new things in S or a do...end block.
-- One loop (last section) does every movement job: merchant > stop training > flags > Overseer > sweep > train > hold. Don't move the player from anywhere else.
-- Move only with hop/travel/goHome (the Teleport skill), never flight. hop cancels fall speed: without that the player was kicked.
-- hop also waits while S.seenAt(where you are or where you're going), so it can take long (not for flags while clearOnly is off). S.pausedAt is the last time it waited. S.urgent skips that, only for S.evade.
-- Check alive() after anything that waits; call bindCharacter() first. Judge death with isDead, not Health. Buying sends one request, never retried blindly.
--GAME: remotes in RS.RemoteEvents: UseSkill(name,pos) RefreshCharacter BuyMerchantItem(id) OpenMerchantShop MerchantShopData RollRace. Stats are attributes on the Player.
-- Teleport: under 5000 studs, 0.5s cooldown, lands on the roof if the spot is occupied. Invisibility is a toggle; the character gets the tag "Invisibility".
-- Orbs: workspace.SoulOrbs. Merchant: workspace.TravelingMerchant, 20 minutes. Zones: workspace.Main.TrainingAreasHitBoxes.BT (also PS, FS), attributes
-- Requirement and Multiplier. Flags: workspace Flag/SoulFlag/TPMFlag. Boss: workspace.Overseer, health in RealHP and RealMaxHP, back 90 minutes after a kill (OverseerCountdown). RS.Modules.Data has the game's tables (FusionData, MerchantItems, RacesData).
--FILES in the executor's workspace: per account SPTSSouls_config_<UserId>.json, _status_<UserId>.txt, _alerts_<UserId>.txt (made with S.file);
-- shared by all accounts _webhook.txt (secret, never print it or put it here), _Obsidian_<commit>.lua (the library, downloaded once), _config.json (first settings of a new account).
local MAX_HOP=4800 --the skill's limit is 5000 studs
local SWEEP_PAUSE={15,45} --random wait between auto sweeps, seconds
--The window library, pinned to one reviewed version (raise UI_COMMIT to update it). Kept in a file so later runs don't download it again.
--Loaded before anything else: if it can't be, a script that is already running stays as it is.
local UI_COMMIT="94394938c3130a10dd5932dcf0e261224efc6cd6" local Lib
do local file="SPTSSouls_Obsidian_"..UI_COMMIT:sub(1,7)..".lua" local problem for attempt=1,4 do local cached=attempt==1 and isfile and isfile(file)
	local ok,source=pcall(function() if cached then return readfile(file) end return game:HttpGet("https://raw.githubusercontent.com/deividcomsono/Obsidian/"..UI_COMMIT.."/Library.lua") end)
	local run if ok and type(source)=="string" and #source>1e5 then run,problem=loadstring(source,"=Obsidian") else problem=ok and "unexpected download" or source end if run then
	local built,result=pcall(run) if built then Lib=result if not cached and writefile then pcall(writefile,file,source) end break end problem=result end if not cached then task.wait(1) end end
	if not Lib then warn("[Souls] Couldn't load the window library: "..tostring(problem)) pcall(function() game:GetService("StarterGui"):SetCore("SendNotification",
	{Title="Soul Collector",Text="Couldn't load the window library. Try again.",Duration=10}) end) return end end
local Players=game:GetService("Players") local lp=Players.LocalPlayer
local useSkill=game:GetService("ReplicatedStorage").RemoteEvents.UseSkill local rng=Random.new() local env=getgenv() local previous=env.SPTSSouls
if previous then previous.close() end
local S={auto=false,once=false,stop=false,busy=false,returning=false, dead=false,finished=false,status="Idle",pattern="Mixed",got={}}
env.SPTSSouls=S
--Each account has its own files, named after its player ID, so alts don't overwrite each other. Older versions shared one file: settings are copied from it, and
--with move=true (Discord messages, which only one account can own) the first account to run takes it over.
function S.file(kind,ext,move) local shared="SPTSSouls_"..kind.."."..ext local own="SPTSSouls_"..kind.."_"..lp.UserId.."."..ext
	if isfile and writefile and not isfile(own) and isfile(shared) then local ok,text=pcall(readfile,shared) if ok and #text>0 and pcall(writefile,own,text) and move then
	if not (delfile and pcall(delfile,shared)) then pcall(writefile,shared,"") end end end return own end
--## movement
local char,root,hum local lastHop=0
local function bindCharacter() char=lp.Character root=char and char:FindFirstChild("HumanoidRootPart") hum=char and char:FindFirstChildOfClass("Humanoid") end
--The game keeps raising a dead character's Health, so Health alone can't be trusted.
local function isDead(model) local h=model and model:FindFirstChildOfClass("Humanoid") return not h or not model:FindFirstChild("HumanoidRootPart")
	or h.Health<=0 or h:GetState()==Enum.HumanoidStateType.Dead end
local function alive() return root and root.Parent and lp.Character==char and not isDead(char) end
local function dist(p) return (root.Position-p).Magnitude end
local function falling() return root.AssemblyLinearVelocity.Y<-15 end
--Careful mode: no teleport while another player could see you where you are, or appear where you're going. The Invisibility skill hides you, but only from players with less Psychic Power than you.
--Only players your game has loaded can be checked. Which way they look isn't known, so anyone close enough with a clear line counts.
S.careful,S.sight=true,500 --sight: studs
local MAX_FALL=150 --fall speed limit while waiting in mid-air, far below what got the player kicked
--Name of a player who has a clear view of p, or nil.
function S.seenAt(p) if not S.careful or not char then return end local hidden,psychic=char:HasTag("Invisibility"),lp:GetAttribute("PsychicPower") or 0 local rays=RaycastParams.new() for _,other in ipairs(Players:GetPlayers()) do
	local model=other~=lp and not (hidden and psychic>(tonumber(other:GetAttribute("PsychicPower")) or 0)) and other.Character local head=model and model:FindFirstChild("Head") if head and (head.Position-p).Magnitude<=S.sight then
	--From their head and from above it, where the camera is.
	for _,eye in ipairs({head.Position,head.Position+Vector3.new(0,10,0)}) do local ignore,open={char,model},true for _=1,8 do rays.FilterDescendantsInstances=ignore
	local hit=workspace:Raycast(eye,p-eye,rays)
	--Something right at p, like the orb itself, doesn't hide it. See-through parts don't either.
	if not hit or (hit.Position-p).Magnitude<8 then break end local part=hit.Instance
	if part.Transparency<0.3 and part.Material~=Enum.Material.ForceField then open=false break end ignore[#ignore+1]=part end
	if open then return other.DisplayName end end end end end
local function limitFall() local v=root.AssemblyLinearVelocity if v.Y<-MAX_FALL then root.AssemblyLinearVelocity=Vector3.new(v.X,-MAX_FALL,v.Z) end end
--Waits until nobody has seen you or p for a second. False if the teleport isn't wanted anymore.
local function waitUnseen(p) if not (S.seenAt(root.Position) or S.seenAt(p)) then return true end local before,checkAt,clearSince=S.status,0,nil while true do
	if not alive() or S.stop and not S.returning or S.trainFrom and not S.busy and not S.training() or S.dead and os.clock()-S.closedAt>20 then S.status=before return false end
	if (S.raid or not S.train) and S.evade() then S.status=before return false end limitFall() S.pausedAt=os.clock() if S.pausedAt>=checkAt then checkAt=S.pausedAt+0.2 local me=S.seenAt(root.Position) local there=not me and S.seenAt(p) if me or there then
	clearSince=nil S.status=("Paused: %s can see %s"):format(me or there,me and "you" or "the next spot") else clearSince=clearSince or os.clock()
	if os.clock()-clearSince>=1 then S.status=before return true end end end task.wait() end end
--One use of the skill, never faster than its cooldown. S.urgent: getting away from an attack, so careful mode doesn't hold it up. Nor does it for flags, unless clearOnly is on.
local function hop(p) local cooldown=0.5*(lp:GetAttribute("CooldownMultiplier") or 1)+0.05 while os.clock()-lastHop<cooldown do task.wait() end
	if not alive() or not (S.urgent or S.raid and not S.clearOnly or waitUnseen(p)) then return end
	--Teleporting keeps your fall speed. Left to build up, it reached thousands of
	--studs per second and got the player kicked, so every hop starts from rest.
	if falling() then root.AssemblyLinearVelocity=Vector3.zero end local from=root.Position lastHop=os.clock() useSkill:FireServer("Teleport",p)
	while alive() and os.clock()-lastHop<1.5 do if dist(p)<6 or (root.Position-from).Magnitude>20 then break end task.wait() end end
--Chains hops until within `tolerance` studs of the goal. Gives up after two hops in a
--row that get no closer, which happens when the goal is inside a building.
local function travel(goal,tolerance,force) local stuck=0 for _=1,12 do if not alive() or (S.stop and not S.returning) then return false end local d=dist(goal)
	if d<=tolerance and not force then return true end force=false hop(d>MAX_HOP and root.Position+(goal-root.Position).Unit*MAX_HOP or goal)
	stuck=alive() and dist(goal)>tolerance and dist(goal)>d-5 and stuck+1 or 0 if stuck>=2 then return false end end return alive() and dist(goal)<=tolerance end
--Returns to the start and checks that the position holds.
--If the start was in mid-air you drop a little during the check, which is fine.
local function goHome(home) S.returning=true local ok=false for _=1,5 do travel(home,10) task.wait(0.5) if not alive() then break end local off=root.Position-home
	if off.Magnitude<=10 or falling() and off.Y<0 and off.Y>-60 and Vector2.new(off.X,off.Z).Magnitude<=10 then ok=true break end end S.returning=false return ok end
--Keeps you at a mid-air spot with Teleport, until you land or fly on your own.
local steadySince
local function holdStep() bindCharacter() if not alive() then S.hold=nil return end if falling() then steadySince=nil if S.seenAt(root.Position) then limitFall() else hop(S.hold) end else
	steadySince=steadySince or os.clock() if os.clock()-steadySince>2 then S.hold,steadySince=nil,nil end end end
--## respawning
local ALIVE_CHECK=10 --seconds between checks that you're alive
S.respawn,S.respawning,S.respawns=true,false,0
--Dying leaves the intro screen up, the camera detached and the menus hidden.
local function restoreScreen() local gui,starter=lp.PlayerGui,game:GetService("StarterGui") local intro=gui:FindFirstChild("IntroGui")
	if intro then intro.Enabled=false end workspace.CurrentCamera.CameraType=Enum.CameraType.Custom for _,name in ipairs({"MainGui","QuestsGui","SkillCooldowns"}) do
	if gui:FindFirstChild(name) then gui[name].Enabled=true end end for _,name in ipairs({"Backpack","PlayerList","Chat"}) do
	pcall(starter.SetCoreGuiEnabled,starter,Enum.CoreGuiType[name],true) end local blur=game:GetService("Lighting"):FindFirstChild("Blur") if blur then blur.Size=0 end end
--Sends the request behind the game's Spawn button, which itself tends to jam.
local function respawn() if S.respawning then return false end if not isDead(lp.Character) then return true end S.respawning=true local old=lp.Character pcall(function()
	game:GetService("ReplicatedStorage").RemoteEvents.RefreshCharacter:FireServer() local t=os.clock()
	while os.clock()-t<6 and (lp.Character==old or isDead(lp.Character)) do task.wait() end end) local ok=not isDead(lp.Character) if ok then S.respawns=S.respawns+1
	bindCharacter() pcall(restoreScreen)
	--The game's death animation lasts 3 seconds and shows the intro again at the end.
	task.delay(3.5,function() if not isDead(lp.Character) then pcall(restoreScreen) end end) end S.respawning=false return ok end
--After a job: back to where you were. Attacking ends invisibility, so that comes back on first. Training goes back to its zone by itself.
function S.comeBack(home,hidden,result) bindCharacter() if hidden and alive() then S.hide(char) end if S.training() then return end if not alive() then S.status=result return end
	S.status="Returning" if goHome(home) then S.status=result else S.auto=false S.status="Couldn't return, auto stopped" end end
--For jobs: true if you're alive. Otherwise respawns you or waits a second, so the main loop can't spin without a pause.
function S.ready() bindCharacter() if alive() then return true end if not ((S.respawn or S.training()) and respawn()) then task.wait(1) end return false end
--The game's Invisibility skill, used once per new character however you respawned.
--The same request turns it off again, so only send it while the game's tag is missing.
S.invisible=true
function S.hide(model) for _=1,4 do if S.dead or not lp:GetAttribute("Invisibility") or isDead(model) or model:HasTag("Invisibility") then break end
	useSkill:FireServer("Invisibility") local t=os.clock() while os.clock()-t<2 and not model:HasTag("Invisibility") do task.wait() end end end
task.spawn(function() local seen=not isDead(lp.Character) and lp.Character or nil while not S.dead do local model=lp.Character if model~=seen and not isDead(model) then
	seen=model if S.invisible then S.hide(model) end end task.wait(0.1) end end)
--## orbs
local KIND_NAMES={SoulOrb="Soul Orb",RareSoulOrb="Rare Soul Orb"}
local function kindName(name) return KIND_NAMES[name] or (name:gsub("(%l)(%u)","%1 %2")) end
--The game turns CanTouch off on pickup, about a second before removing the orb.
local function available(orb) return orb:IsA("BasePart") and orb:IsDescendantOf(workspace) and orb.CanTouch end
local function getOrbs() local list={} local folder=workspace:FindFirstChild("SoulOrbs") for _,orb in ipairs(folder and folder:GetChildren() or {}) do
	if available(orb) then list[#list+1]=orb end end return list end
--Any kind other than the two known ones counts as special and is always taken first.
local function rank(orb) return orb.Name=="SoulOrb" and 0 or orb.Name=="RareSoulOrb" and 1 or 2 end
local tried=setmetatable({},{__mode="k"})
local function findSpecial() for _,orb in ipairs(getOrbs()) do if rank(orb)==2 and not tried[orb] and not S.seenAt(orb.Position) then return orb end end end
local function between(a,b) return rng:NextNumber(a,b) end
--pick:  gets the remaining orbs sorted nearest first, returns an index.
--timer: seconds to wait after an orb. label: that range, shown in the window.
local PATTERNS={ Nearest={label="0-0.2s", pick=function() return 1 end, timer=function() return between(0,0.2) end},
	--Relaxed, with an occasional longer stop.
	Wander={label="0.3-3s", pick=function(list) return rng:NextInteger(1,math.min(4,#list)) end,
	timer=function() return rng:NextNumber()<0.12 and between(1.8,3) or between(0.3,1) end},
	--Anything goes.
	Shuffle={label="0-1.8s", pick=function(list) return rng:NextInteger(1,#list) end, timer=function() return between(0,1.8) end},
	--Alternates quick and slow.
	Zigzag={label="0.1-1.4s", pick=function(list,step) return step%2==1 and 1 or #list end,
	timer=function(step) return step%2==1 and between(0.1,0.3) or between(0.8,1.4) end},
	--Rushes the rares, then slows down.
	["Rare first"]={label="0-0.8s", pick=function(list) local best=1 for i,orb in ipairs(list) do if rank(orb)>rank(list[best]) then best=i end end return best end,
	timer=function(_,wasRare) return wasRare and 0 or between(0.3,0.8) end}, }
local PATTERN_ORDER={"Mixed","Nearest","Wander","Shuffle","Zigzag","Rare first"} local lastPattern
--"Mixed" draws a different pattern every sweep, never the same one twice in a row.
local function choosePattern() local name=S.pattern if name=="Mixed" then repeat name=PATTERN_ORDER[rng:NextInteger(2,#PATTERN_ORDER)] until name~=lastPattern end
	lastPattern=name return name end
local function sortByDistance(list) local d={} for _,orb in ipairs(list) do d[orb]=dist(orb.Position) end table.sort(list,function(a,b) return d[a]<d[b] end) end
--## merchant
local Remotes=game:GetService("ReplicatedStorage").RemoteEvents
local function level(attribute) return lp:GetAttribute(attribute) or 0 end
local function short(n) for _,unit in ipairs({{1e12,"T"},{1e9,"B"},{1e6,"M"},{1e3,"K"}}) do
	if n>=unit[1] then return (("%.1f"):format(n/unit[1]):gsub("%.0$",""))..unit[2] end end return tostring(math.floor(n)) end
--What the shop sells comes from the game's own table (RS.Modules.Data.MerchantItems), so new items, prices and levels show up by themselves.
--Item fields: id name type cost, stage (type soul_stage), levelStat baseCost costMultiplier maxLevel (levels), stat multiplier (type buff).
--S.buy: "stage"(the next Soul Stage) "cheapest"(the cheapest upgrade) "nothing"(only alert) or an item's id.
S.watch,S.buy,S.note,S.notSold=true,"stage",nil,{} --notSold: ids "cheapest" passes over this visit
local shopItem,itemPrice,itemAttribute,itemName,itemRepeats,merchantItem,buyChoices,buyLabel
do local SHOP,known,bought={},{},{} --bought: single items bought this session, in case the game doesn't show that you own them
function S.learnShop(list) if type(list)~="table" then return end for _,item in pairs(list) do if type(item)=="table" and type(item.id)=="string" and not known[item.id] then
	known[item.id]=item SHOP[#SHOP+1]=item end end end
local ok,data=pcall(function() return require(game:GetService("ReplicatedStorage").Modules.Data.MerchantItems) end) if ok and type(data)=="table" then S.learnShop(data.Shop) end
--The shop itself can add items the table doesn't have.
Lib:GiveSignal(Remotes.MerchantShopData.OnClientEvent:Connect(function(list) pcall(S.learnShop,list) end))
function itemAttribute(item) return item.levelStat or item.type=="soul_stage" and "SoulStage" or item.stat end
function itemRepeats(item) return item.type=="soul_stage" or item.levelStat~=nil end
local function count(attribute) return tonumber(level(attribute)) or 0 end
local function owned(item) if bought[item.id] then return true end if item.type=="soul_stage" then return count("SoulStage")>=(tonumber(item.stage) or 0) end
	if item.levelStat then return tonumber(item.maxLevel)~=nil and count(item.levelStat)>=tonumber(item.maxLevel) end
	return item.stat~=nil and tonumber(item.multiplier)~=nil and count(item.stat)>=tonumber(item.multiplier) end
--The most it may cost right now. The live shop price is checked against it.
function itemPrice(item) local base,growth=tonumber(item.baseCost),tonumber(item.costMultiplier) if item.levelStat and base and growth then
	return base*growth^count(item.levelStat) end return tonumber(item.cost) or math.huge end
function itemName(item) local name=tostring(item.name or item.id) return item.levelStat and ("%s, level %d"):format(name,count(item.levelStat)+1) or name end
local function nextStage() local best for _,item in ipairs(SHOP) do if item.type=="soul_stage" and not owned(item) and (not best or item.stage<best.stage) then best=item end end return best end
--The item to buy now, or nil and why not. Soul Stages have to be bought in order.
function shopItem(choice) if choice=="nothing" then return nil,"Only alerts you" end local stage=nextStage()
	if choice=="stage" then return stage,not stage and (#SHOP>0 and "You have every Soul Stage" or "The shop's list didn't load") or nil end if choice=="cheapest" then local best=stage and not S.notSold[stage.id] and stage or nil
	for _,item in ipairs(SHOP) do if (item.levelStat or item.type=="buff") and not owned(item) and not S.notSold[item.id] and (not best or itemPrice(item)<itemPrice(best)) then best=item end end
	return best,not best and "Nothing left to buy" or nil end local item=known[choice] if not item then return nil,"Not sold anymore" end
	if owned(item) then return nil,item.levelStat and "Already at the highest level" or "You already own this" end return item end
--The same, but only if you can afford it.
function merchantItem() local item=shopItem(S.buy) return item and level("Souls")>=itemPrice(item) and item or nil end
function S.gotItem(item) if not itemRepeats(item) then bought[item.id]=true end end
--Dropdown entries. Soul Stages are one entry, the rest are listed by id.
function buyChoices() local list={"stage","cheapest"} for _,item in ipairs(SHOP) do if item.type~="soul_stage" then list[#list+1]=item.id end end list[#list+1]="nothing" return list end
function buyLabel(choice,brief) if choice=="nothing" then return "Nothing (alert only)" end local item=shopItem(choice)
	local label=choice=="stage" and "Next Soul Stage" or choice=="cheapest" and "Cheapest upgrade" or known[choice] and tostring(known[choice].name or choice) or choice
	return brief and label or label..(item and " - "..short(itemPrice(item)) or " (done)") end
end
S.visit,S.tries,S.retryAt=nil,0,0
function S.sendBuy(id) Remotes.BuyMerchantItem:FireServer(id) end
--Discord alerts. The webhook URL lives in its own file so this script is safe to share.
local WEBHOOK_FILE="SPTSSouls_webhook.txt" local httpRequest=request or http_request local webhook
if httpRequest and isfile and isfile(WEBHOOK_FILE) then webhook=readfile(WEBHOOK_FILE):match("https://discord%.com/api/webhooks/%d+/[%w_%-]+") end
S.discord=webhook~=nil
local HttpService=game:GetService("HttpService")
--Returns ok, status code, body. Never prints the URL.
function S.send(method,path,embed) if not webhook then return false,0 end if embed then embed.footer={text="Account: "..lp.Name} end local payload=HttpService:JSONEncode({ username=method=="POST" and "SPTS Alerts" or nil,
	allowed_mentions={parse={}}, embeds={embed}, }) local code,body for _=1,3 do local ok,response=pcall(httpRequest,{Url=webhook..path,Method=method,
	Headers={["Content-Type"]="application/json"}, Body=method~="DELETE" and payload or nil}) code=ok and response and response.StatusCode or 0
	body=ok and response and response.Body or nil if code>=200 and code<300 then return true,code,body end if code>=400 and code<500 and code~=429 then break end task.wait(3)
	end return false,code,body end
--Sent alerts are remembered in a file so they can be deleted later, even after rejoining.
--Only messages listed there are ever deleted.
local ALERTS_FILE=S.file("alerts","txt",true) local ALERT_MIN_AGE=30 --seconds an alert stays up before a board update may clear it
local function loadAlerts() local ok,list=pcall(function() return HttpService:JSONDecode(readfile(ALERTS_FILE)) end) return ok and type(list)=="table" and list or {} end
local function saveAlerts(list) pcall(writefile,ALERTS_FILE,HttpService:JSONEncode(list)) end
function S.post(title,text,color) local ok,code,body=S.send("POST","?wait=true",{title=title,description=text,color=color}) if not ok then
	warn("[Discord] Message failed, code "..tostring(code)) return false end local decoded,message=pcall(function() return HttpService:JSONDecode(body) end)
	if decoded and message.id then local list=loadAlerts() list[#list+1]={id=tostring(message.id),at=os.time()} saveAlerts(list) end return true end
--Runs with each board update. Spaced out to stay under Discord's limits.
local function cleanAlerts() if not webhook then return end for _,alert in ipairs(loadAlerts()) do if S.dead then return end if os.time()-alert.at>=ALERT_MIN_AGE then
	local ok,code=S.send("DELETE","/messages/"..alert.id) if ok or code==404 then local list=loadAlerts() for i=#list,1,-1 do
	if list[i].id==alert.id then table.remove(list,i) end end saveAlerts(list) end task.wait(0.5) end end end
local function discord(title,text,color) if S.discord then task.spawn(function() S.post(title,text,color) end) end end
local function notify(text,title) pcall(function() Lib:Notify({Title=title or "Merchant",Description=text,Time=15}) end)
	print(("[%s] %s"):format(title or "Merchant",text)) end
local function findMerchant() local model=workspace:FindFirstChild("TravelingMerchant")
	local part=model and (model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Head")) if part then return model,part.Position end end
--Announces each new visit or move, and resets the attempts for it. Gone for 5 seconds means it left: a shorter gap can be the merchant moving.
--S: visit(position) visitAt leftAt(os.time) bought(names bought this visit).
-- "Watch merchant" is for the pop-ups and buying, "Merchant alerts" alone decides about Discord.
S.bought={}
function S.ago(at) local minutes=math.floor((os.time()-at)/60) return minutes<1 and "just now" or ("%d min ago"):format(minutes) end
local function trackMerchant() local model,pos=findMerchant() if not model then if not S.visit then return end S.goneAt=S.goneAt or os.clock() if os.clock()-S.goneAt<5 then return end
	local was=S.visit S.visit,S.goneAt,S.note,S.leftAt=nil,nil,nil,os.time()-5 if S.watch then notify("Left") end discord("The merchant left",("**Left:** <t:%d:t>\n**Was at:** %d, %d, %d\n**Bought:** %s\n**Souls:** %s")
	:format(S.leftAt,was.X,was.Y,was.Z,#S.bought>0 and table.concat(S.bought,", ") or "Nothing",short(level("Souls"))),0x95A5A6) S.bought={} return end
	S.goneAt=nil if not S.visit or (S.visit-pos).Magnitude>50 then
	S.visit,S.tries,S.retryAt,S.note,S.notSold=pos,0,0,nil,{} S.visitAt=os.time() local place=("%d, %d, %d"):format(pos.X,pos.Y,pos.Z) if S.watch then notify("Here at "..place) end
	local item,why=shopItem(S.buy) local plan=not S.watch and "Buying is off." or why and why.."." or level("Souls")<itemPrice(item)
	and ("Need %s more Souls for %s."):format(short(itemPrice(item)-level("Souls")),itemName(item)) or ("Buying %s for up to %s Souls."):format(itemName(item),short(itemPrice(item)))
	--Visits last 20 minutes, so this is the latest it can leave.
	discord("The merchant is here",("**Location:** %s\n**Gone by:** <t:%d:t> at the latest\n**Souls:** %s\n%s")
	:format(place,os.time()+1200,short(level("Souls")),plan),0xF1C40F) end end
--The purchase to make right now, if there is one.
local function merchantJob() if not S.watch or S.dead or not S.visit or S.tries>=3 or os.clock()<S.retryAt then return end local item=merchantItem()
	if not item then return end local model,pos=findMerchant()
	if not model or S.seenAt(pos) or alive() and S.seenAt(root.Position) then return end return item end
local function openShop(model) local items local connection=Remotes.MerchantShopData.OnClientEvent:Connect(function(list) items=list end)
	local function waitForItems(seconds) local t=os.clock() while not items and not S.stop and os.clock()-t<seconds do task.wait() end end
	local prompt=model:FindFirstChildWhichIsA("ProximityPrompt",true) if prompt and fireproximityprompt then fireproximityprompt(prompt) waitForItems(2) end
	if not items and not S.stop then Remotes.OpenMerchantShop:FireServer() waitForItems(3) end connection:Disconnect() return items end
--The merchant stands indoors, and teleporting into an occupied space puts you on the roof.
--Finds clear floor spots around the merchant, those in plain sight and closest first.
local function standingSpots(model,pos) local ignore={model} for _,p in ipairs(Players:GetPlayers()) do ignore[#ignore+1]=p.Character end
	local rays,overlap=RaycastParams.new(),OverlapParams.new() rays.FilterDescendantsInstances,overlap.FilterDescendantsInstances=ignore,ignore local spots={}
	for radius=4,16,2 do for angle=0,345,15 do local a=math.rad(angle) local at=pos+Vector3.new(math.cos(a)*radius,1,math.sin(a)*radius)
	local floor=workspace:Raycast(at,Vector3.new(0,-12,0),rays) if floor then local spot=floor.Position+Vector3.new(0,3.6,0) local clear=true
	for _,part in ipairs(workspace:GetPartBoundsInBox(CFrame.new(spot),Vector3.new(4,6,4),overlap)) do if part.CanCollide then clear=false break end end if clear then
	local wall=workspace:Raycast(spot,pos-spot,rays) spots[#spots+1]={pos=spot,score=radius+(wall and 100 or 0)} end end end end
	table.sort(spots,function(a,b) return a.score<b.score end) return spots end
local function reachMerchant(model,pos) travel(pos+Vector3.new(0,60,0),120) local spots=standingSpots(model,pos) for i=1,math.min(4,#spots) do
	if S.stop or not alive() then return false end hop(spots[i].pos) task.wait(0.2) if alive() and dist(spots[i].pos)<=6 then return true end end
	--The shop itself only closes beyond 40 studs, so nearby is still worth trying.
	return alive() and dist(pos)<=35 end
local function buyFrom(item) local model,pos=findMerchant() if not model then return "Merchant left" end
	if dist(pos)>12 and not reachMerchant(model,pos) then return "Couldn't reach merchant" end local items=openShop(model) if S.stop then return "Stopped" end
	if type(items)~="table" then return "Shop didn't open" end local offer for _,v in pairs(items) do if type(v)=="table" and v.id==item.id then offer=v end end
	local cost=offer and tonumber(offer.cost) if not cost then return "Not in the shop" end if cost>itemPrice(item) then return "Price is higher: "..short(cost) end
	if level("Souls")<cost then return "Not enough Souls" end
	--One request only. If it isn't confirmed, don't risk paying twice.
	local name,attribute,souls=itemName(item),itemAttribute(item),level("Souls") local before=attribute and level(attribute)
	local function confirmed() return attribute~=nil and level(attribute)>before or level("Souls")<=souls-cost/2 end S.tries=3 S.sendBuy(item.id) local t=os.clock()
	while not confirmed() and os.clock()-t<6 do task.wait() end if not confirmed() then return "Unconfirmed, check it" end S.gotItem(item) S.tries=0 S.bought[#S.bought+1]=name return "Bought "..name,true end
--Buys, then goes on with the next level while you can afford it.
local function runMerchant(item) if not S.ready() then return end local home=S.hold or root.Position S.tries,S.retryAt=S.tries+1,os.clock()+15
	for _=1,20 do local name=itemName(item) S.status="Buying "..name local ok,result,bought=pcall(buyFrom,item) S.note=ok and result or "Error, see console"
	if not ok then S.tries=3 warn("[Merchant] "..tostring(result)) end notify(S.note) discord(bought and S.note or "Purchase not made: "..name,
	(bought and "" or "**Reason:** "..S.note.."\n").."**Souls now:** "..short(level("Souls")),bought and 0x2ECC71 or 0xE74C3C)
	S.lastPurchase=("**Last purchase try:** %s (%s) <t:%d:R>"):format(name,S.note,os.time())
	--The cheapest one isn't here: try the next cheapest. An unconfirmed purchase ends the visit's buying.
	local missing=S.buy=="cheapest" and result=="Not in the shop" if missing then S.notSold[item.id]=true end item=ok and (bought or missing) and merchantItem() or nil
	if not item or S.stop or not alive() or not S.watch then break end task.wait(1) end if S.stop then S.tries=3 end S.status="Returning"
	if alive() and goHome(home) then S.status="Back from the merchant" else S.auto=false S.status="Couldn't return, auto stopped" end end
--## overseer
--The Overseer boss, killed with the Bullet Punch skill from a distance. That skill is a beam that stops at the first thing it hits, so it's only used with a clear line
--to the boss and nobody near that line. Measured: a punch takes at most 1% of its health, so a kill takes about 100. Every now and then it hits you for
-- about 60% of your health. bossRetry: no new try before this time. bossBack: when it returns. bossKilledAt: os.time of your last kill.
S.boss,S.bossRetry=false,0
do local GAP,DEATHS=0.55,5 --seconds between punches (the skill's cooldown is 0.5); deaths before giving up
	--How far from the boss to stand, studs: at most FAR, less if your beam is shorter. It walks towards you, so closer than CLOSE means moving away.
	local FAR,CLOSE=170,60 local okBeam,Beam=pcall(function() return require(game:GetService("ReplicatedStorage").Modules.Data.BulletPunchData) end)
	local function reach() local best,n=1,okBeam and #Beam or 0 if n<2 then return 45 end for i,tier in ipairs(Beam) do if level("FistStrength")>=tier.requirement then best=i end end
	local chosen=level("BulletPunchLevel") if chosen>0 and chosen<best then best=chosen end return math.min(75+2925*(best-1)/(n-1)-30,FAR) end
	local TOO_LONG,RETRY=300,600 --gives up if the fight would take longer than this, and tries again after this, seconds
	local countdown=Remotes:FindFirstChild("OverseerCountdown")
	if countdown then Lib:GiveSignal(countdown.OnClientEvent:Connect(function(n) n=tonumber(n) S.bossBack=n and n>0 and os.clock()+n or nil end)) end
	--The living boss: model, its body, health left, full health.
	function S.findBoss() local model=workspace:FindFirstChild("Overseer") local part=model and model:FindFirstChild("HumanoidRootPart") local hp=model and tonumber(model:GetAttribute("RealHP"))
	if part and hp and hp>0 then return model,part,hp,tonumber(model:GetAttribute("RealMaxHP")) or hp end end
	local function clearShot(from,model,at) local line,rays=at-from,RaycastParams.new() local main=workspace:FindFirstChild("Main")
	--Beams, yours included, are drawn as real parts.
	rays.FilterDescendantsInstances={char,main and main:FindFirstChild("MouseIgnoreGroup") or char,workspace:FindFirstChild("Effects") or char} local hit=workspace:Raycast(from,line*1.05,rays)
	if not hit or not hit.Instance:IsDescendantOf(model) then return false end for _,p in ipairs(Players:GetPlayers()) do
	local body=p~=lp and p.Character and p.Character:FindFirstChild("HumanoidRootPart") if body then local along=math.clamp((body.Position-from):Dot(line)/line:Dot(line),0,1)
	if (body.Position-from-line*along).Magnitude<12 then return false end end end return true end
	--Open ground around the boss with a clear shot.
	local function bossSpot(model,at,far) local rays,overlap=RaycastParams.new(),OverlapParams.new() rays.FilterDescendantsInstances,overlap.FilterDescendantsInstances={char,model},{char,model}
	rays.RespectCanCollide=true for _=1,80 do local a,d=rng:NextNumber(0,2*math.pi),rng:NextNumber(far*0.75,far)
	local floor=workspace:Raycast(at+Vector3.new(math.cos(a)*d,60,math.sin(a)*d),Vector3.new(0,-120,0),rays) if floor then local spot,open=floor.Position+Vector3.new(0,3.6,0),true
	for _,part in ipairs(workspace:GetPartBoundsInBox(CFrame.new(spot+Vector3.new(0,1,0)),Vector3.new(4,4,4),overlap)) do if part.CanCollide then open=false break end end
	if open and clearShot(spot,model,at) then return spot end end end end
	--Why you can't fight it, or nil.
	local function unable() return not lp:GetAttribute("Teleport") and "Needs the Teleport skill" or (not lp:GetAttribute("BulletPunch") or level("FistStrength")<1e5) and "Needs the Bullet Punch skill" or nil end
	function S.bossJob() if not S.boss or S.dead or os.clock()<S.bossRetry or unable() then return false end local _,part=S.findBoss()
	return part~=nil and not S.seenAt(part.Position) and not (alive() and S.seenAt(root.Position)) end
	local function fight() local startHp,blocked local shots,misses,deaths,far=0,0,0,reach() while true do local model,part,hp,max=S.findBoss() if not model then return shots>0 and "Killed the Overseer" or "Gone before you got there",shots>0 end
	if S.stop or not S.boss then return "Stopped" end if not alive() then deaths=deaths+1 if deaths>DEATHS or not (S.respawn or S.training()) then return "You died fighting it" end
	S.status="Overseer: respawning" for _=1,3 do if S.ready() then break end end elseif shots>=10 and (startHp<=hp or hp/(startHp-hp)*shots*GAP>TOO_LONG) then return "Too strong for you" end
	local at=part.Position local d=alive() and dist(at) if not d then task.wait() elseif d<=far+20 and (d>=CLOSE or far<=CLOSE) and clearShot(root.Position,model,at) then
	startHp,misses,blocked=startHp or hp,0,nil shots=shots+1 S.status=("Overseer: %d%% health left"):format(math.ceil(hp/max*100))
	useSkill:FireServer("BulletPunch",shots%2==0,at) task.wait(GAP)
	--Something passing through the line isn't worth a teleport.
	elseif d<=far+20 and d>=CLOSE and os.clock()-(blocked or os.clock())<0.4 then blocked=blocked or os.clock() task.wait() else blocked=nil misses=misses+1 if misses>8 then return "Couldn't get a clear shot" end
	S.status="Going for the Overseer" local spot=bossSpot(model,at,far) if spot then travel(spot,6) end task.wait(spot and 0.2 or 0.5) end end end
	function S.runBoss() if not S.ready() then return end local home,hidden=S.hold or root.Position,char:HasTag("Invisibility") S.bossRetry=os.clock()+RETRY local ok,result,killed=pcall(fight)
	if not ok then warn("[Overseer] "..tostring(result)) result="Error, see console" end if killed then S.bossKilledAt,S.bossRetry=os.time(),os.clock()+30 elseif result=="Stopped" then S.bossRetry=os.clock()+60 end
	S.bossNote=not killed and result or nil notify(result,"Overseer")
	S.comeBack(home,hidden,result) end
	--discordTime: Discord shows its own live countdown.
	function S.bossText(discordTime) local _,part,hp,max=S.findBoss() local left=S.bossBack and S.bossBack-os.clock() if part then return ("Alive, %d%% health"):format(math.ceil(hp/max*100)) end
	if not left or left<0 then return "Not on the map" end return discordTime and ("Back <t:%d:R>"):format(os.time()+left) or left<60 and "Back in under a minute" or ("Back in %d min"):format(math.ceil(left/60)) end
	function S.bossPlan() local why=unable() if why then return why end if S.bossNote and S.bossRetry>os.clock() then return ("%s, next try in %d min"):format(S.bossNote,math.ceil((S.bossRetry-os.clock())/60)) end
	return S.bossKilledAt and "Last kill: "..S.ago(S.bossKilledAt) or "No kills yet" end end
--## sweeping
local unreachable=setmetatable({},{__mode="k"}) --orbs that teleporting can't get to
local function collect(orb) for attempt=1,3 do if not travel(orb.Position,6,attempt>1) and available(orb) and alive() and not S.stop then unreachable[orb]=true
	return false end local t=os.clock() while available(orb) and not S.stop and os.clock()-t<0.6 do task.wait() end if not available(orb) then
	return alive() and dist(orb.Position)<30 end if S.stop or not alive() then return false end end return false end
local function sweep() bindCharacter() if not alive() then S.status="Waiting for your character" task.wait(1) return end if not lp:GetAttribute("Teleport") then
	S.auto=false S.status="Teleport skill not unlocked" return end local home=S.hold or root.Position local left=getOrbs() for i=#left,1,-1 do
	if unreachable[left[i]] then table.remove(left,i) end end local total,got,step=#left,0,0 local pattern=choosePattern()
	while alive() and not S.stop and not merchantJob() do for i=#left,1,-1 do if not available(left[i]) then table.remove(left,i) end end local orb=findSpecial()
	if not orb and #left==0 then break end step=step+1 S.status=("%s: %d/%d collected"):format(pattern,got,total) if orb then local i=table.find(left,orb)
	if i then table.remove(left,i) else total=total+1 end S.status="Going for "..kindName(orb.Name) else sortByDistance(left)
	orb=table.remove(left,PATTERNS[pattern].pick(left,step)) end
	--Orbs someone is watching are left for the next sweep.
	if not S.seenAt(orb.Position) then tried[orb]=true local kind,wasRare=orb.Name,rank(orb)>0 if collect(orb) then got=got+1
	S.got[kind]=(S.got[kind] or 0)+1 end local t,pause=os.clock(),PATTERNS[pattern].timer(step,wasRare) S.lastPause=pause
	while os.clock()-t<pause and not S.stop do task.wait() end end end if not alive() then S.status="Character died or reset" return end S.status="Returning" if goHome(home) then
	S.status=("Done: %d/%d (%s)"):format(got,total,pattern) else S.auto=false S.status="Couldn't return, auto stopped" end end
--## training
--Being inside a zone trains its stat about twice a second, no tool needed. Fist Strength and Psychic Power zones above your level kill you and give nothing.
--Body Toughness zones above your level train much faster but kill you. Measured: each tick costs 5% health x (zone requirement / your Body Toughness),
--you heal about 0.5% per tick, and the killing tick gives nothing. Dying costs nothing. Without death training only zones that can't kill you are used.
--Movement Speed rises while moving on the ground, Jump Force from JF_Train while in the air, both anywhere, so they train on top of the zone's stat.
--S: train(death training) bt fs ps ms jf(stats to train) minutes(per stat, when they take turns) afk turn(BT FS PS or GROUND) moveAt(next AFK move).
local training,trainStep,stopTraining,gains
do
local TICK,DAMAGE,HEAL=0.51,5,0.5 local ZONE_CHECK=5 --seconds between checks for a better zone
local BETTER=1.05 --how much better another zone must be to move to it
local FORGET=600 --measured trips and unreachable zones are retried after this
local AFK_EVERY,AFK_DISTANCE=15*60,100 --seconds between AFK moves, and how far they go
local ATTR={BT="BodyToughness",FS="FistStrength",PS="PsychicPower",MS="MovementSpeed",JF="JumpForce"} local ORDER={"BT","FS","PS","MS","JF"}
S.train,S.bt,S.fs,S.ps,S.ms,S.jf,S.afk,S.minutes=false,false,false,false,false,false,true,10 S.deaths,S.trainFrom,S.zone=0,nil,nil
local trainHome,trainSpot local spawnPoint --where you last respawned
local function on(kind) return S[kind:lower()] or kind=="BT" and S.train end
function training() for _,kind in ipairs(ORDER) do if on(kind) then return true end end return false end
S.training=training
function S.trainOff() S.train,S.bt,S.fs,S.ps,S.ms,S.jf=false,false,false,false,false,false end
--How much each trained stat has grown since training started.
function gains(separator) local parts={} for _,kind in ipairs(ORDER) do if on(kind) and S.trainFrom then local ratio=level(ATTR[kind])/math.max(S.trainFrom[kind],1)
	parts[#parts+1]=ATTR[kind]:gsub("(%l)(%u)","%1 %2").." "..(ratio<10 and ("+%.4g%%"):format((ratio-1)*100) or ("x%.3g"):format(ratio)) end end
	return table.concat(parts,separator) end
local trips,blocked={},{} --per zone: measured seconds lost per death; when it was unreachable
--Seconds lost per death in a zone, beyond its useful ticks: respawning and travelling
--back. Measured while training; until then guessed from the distance to the spawn.
local function tripTime(part) local trip=trips[part] if trip and os.clock()-trip.at<FORGET then return trip.seconds end
	return 0.6+0.55*math.ceil((part.Position-(spawnPoint or Vector3.new(0,250,0))).Magnitude/MAX_HOP) end
--Ticks you get per life, or nil if the zone can't kill you.
local function lifeTicks(requirement) local loss=DAMAGE*requirement/math.max(level("BodyToughness"),1)-HEAL return loss>0 and math.ceil(100/loss)-1 or nil end
--Nil if you shouldn't train there.
local function zoneInfo(part) local requirement=tonumber(part:GetAttribute("Requirement")) local multiplier=tonumber(part:GetAttribute("Multiplier"))
	if not (part:IsA("BasePart") and requirement and multiplier) then return end
	local zone={part=part,kind=S.turn,name=part.Name:match("^%s*(.-)%s*$"),requirement=requirement,safe=true,rate=multiplier/TICK}
	if S.turn~="BT" then return requirement<=level(ATTR[S.turn]) and zone or nil end local ticks=lifeTicks(requirement) if ticks then if not S.train then return end
	zone.safe,zone.rate=false,ticks*multiplier/(ticks*TICK+tripTime(part)) end return zone end
local function bestZone() local best for _,part in ipairs(workspace.Main.TrainingAreasHitBoxes[S.turn]:GetChildren()) do local zone=zoneInfo(part)
	if zone and not (blocked[part] and os.clock()-blocked[part]<FORGET) and (not best or zone.rate>best.rate) then best=zone end end return best end
--Your stats decide which zone is best, so the choice is repeated as they change.
--Without this you'd stay for good in a zone that has stopped killing you.
local zoneCheckAt=0 local entered,lifeStart --the zone and time of this life's start, for measuring trips
local function chooseZone() if S.zone and S.zone.part.Parent and (S.zone.safe or S.train) and os.clock()-zoneCheckAt<ZONE_CHECK then return end zoneCheckAt=os.clock()
	local current=S.zone and S.zone.part.Parent and not blocked[S.zone.part] and zoneInfo(S.zone.part) or nil local best=bestZone()
	if current and (not best or best.part==current.part or best.rate<current.rate*BETTER) then S.zone=current return end if S.zone and best then
	print(("[Training] Moving from %s to %s"):format(S.zone.name,best.name)) end S.zone,trainSpot,lifeStart=best,nil,nil
	--Nothing reachable at all: the teleports are failing, not the zones, so start over.
	if not best then table.clear(blocked) S.zone=bestZone() end end
--Which stats take turns. Movement Speed needs a floor: if none of the zones in use has one, it gets a turn of its own on the ground.
local skipped,hasFloor={},{} local turnAt,airTime=0,0
local function chooseTurn() local list,floor={},false for _,kind in ipairs({"BT","FS","PS"}) do
	if on(kind) and not (skipped[kind] and os.clock()-skipped[kind]<60) then list[#list+1]=kind floor=floor or hasFloor[kind]~=false end end
	if S.ms and not floor or S.jf and #list==0 then list[#list+1]="GROUND" end S.turns=#list local i=table.find(list,S.turn)
	if i and (#list==1 or os.clock()-turnAt<S.minutes*60) then return true end S.turn=list[i and i%#list+1 or 1] turnAt,airTime,zoneCheckAt=os.clock(),0,0
	S.zone,trainSpot,lifeStart=nil,nil,nil return S.turn~=nil end
local function inside(part,at) local p,half=part.CFrame:PointToObjectSpace(at),part.Size/2 return math.abs(p.X)<half.X and math.abs(p.Y)<half.Y and math.abs(p.Z)<half.Z end
local function inZone(part) return inside(part,root.Position) end
--Where you'd stand on the first floor at most `depth` below p.
local function floorUnder(p,depth) local params=RaycastParams.new() params.FilterDescendantsInstances={char} params.RespectCanCollide=true
	local hit=workspace:Raycast(p,Vector3.new(0,-math.max(depth,0.1),0),params) return hit and hit.Position+Vector3.new(0,3.2,0) end
--standing: allows sloped ground under your feet.
local function isClear(spot,standing) local overlap=OverlapParams.new() overlap.FilterDescendantsInstances={char}
	for _,other in ipairs(workspace:GetPartBoundsInBox(CFrame.new(spot+Vector3.new(0,standing and 1 or 0,0)),standing and Vector3.new(4,4,4) or Vector3.new(6,8,6),overlap)) do
	if other.CanCollide then return false end end return true end
--Half a zone's height. Some zones are tilted, so Size.Y isn't it.
local function halfHeight(part) local c,s=part.CFrame,part.Size return (math.abs(c.RightVector.Y)*s.X+math.abs(c.UpVector.Y)*s.Y+math.abs(c.LookVector.Y)*s.Z)/2 end
local function zoneFloor(part,from) local floor=floorUnder(from,from.Y-part.Position.Y+halfHeight(part)+3) return floor and inside(part,floor) and floor or nil end
--A random open spot in the zone, so the teleport isn't pushed onto a roof. Prefers somewhere to stand: half the tries look down from the zone's top,
--where the first surface is always open. isClear sees big rocks as full boxes.
--away: the spot closest to AFK_DISTANCE from where you are, or nil if there's none.
local function zoneSpot(part,away) local best,off local r=away and 0.45 or 0.3 for try=1,away and 120 or 40 do
	local spot=part.CFrame*Vector3.new(part.Size.X*rng:NextNumber(-r,r),part.Size.Y*rng:NextNumber(-r,r),part.Size.Z*rng:NextNumber(-r,r))
	if try%2==0 then spot=Vector3.new(spot.X,part.Position.Y+halfHeight(part)-1,spot.Z) end
	local floor=zoneFloor(part,spot) if try%2==0 and floor or try%2==1 and isClear(floor or spot,floor~=nil) then spot=floor or spot local score=floor and 0 or 60
	if away then score=score+math.abs(dist(spot)-AFK_DISTANCE) elseif floor then return spot end if not off or score<off then best,off=spot,score end end end
	return best or not away and part.Position or nil end
--Open ground around AFK_DISTANCE away, or as far as the ground goes, for training outside zones. Stays near where training was switched on.
local function groundAway() local best,off for _=1,120 do local a,far=rng:NextNumber(0,2*math.pi),AFK_DISTANCE*rng:NextNumber(0.1,1)
	local spot=floorUnder(root.Position+Vector3.new(math.cos(a)*far,30,math.sin(a)*far),90) if spot and (spot-(trainHome or spot)).Magnitude<AFK_DISTANCE*2 then
	local d=math.abs(dist(spot)-AFK_DISTANCE) if not off or d<off then best,off=spot,d end end end return best end
local function afkMove(find) if os.clock()<S.moveAt then return end local seen=S.afk and S.seenAt(root.Position) local spot=S.afk and not seen and find() or nil
	--Watched: keep it due and look again in 2 seconds.
	S.moveWaits=seen or spot and S.seenAt(spot) if S.moveWaits then S.moveAt=os.clock()+2 return end S.moveAt=os.clock()+AFK_EVERY if not spot then return end
	local from=root.Position trainSpot=spot hop(spot) if alive() then S.moved=dist(from) print(("[Training] AFK move, %d studs"):format(S.moved)) end end
--The heaviest weight you can use, which multiplies Movement Speed and Jump Force. What you wore before is put back.
local okWeights,WEIGHTS=pcall(function() return require(game:GetService("ReplicatedStorage").Modules.Data.Weights) end) local weighedAt,wore=0,nil
local function setWeight() if not okWeights then return end local has=char:GetAttribute("Weights") if not (S.ms or S.jf) then if wore==nil then return end
	local old="Unequip" for i,weight in ipairs(WEIGHTS) do if weight.Requirements==wore then old=i end end wore=nil Remotes.SetWeight:FireServer(old) return end
	local can=math.min(S.ms and level("MovementSpeed") or math.huge,S.jf and level("JumpForce") or math.huge) local best
	for i,weight in ipairs(WEIGHTS) do if weight.Requirements<=can then best=i end end if wore==nil then wore=has or false end
	if best and has~=WEIGHTS[best].Requirements and os.clock()-weighedAt>2 then weighedAt=os.clock() Remotes.SetWeight:FireServer(best) end end
--Runs in small circles and jumps while trainStep keeps activeUntil ahead. Your own movement keys come first. Speed is lowered so you stay in place.
local activeUntil,angle,jumpedAt,slowed=0,0,0,nil local okControls,controls=pcall(function() return require(lp.PlayerScripts.PlayerModule):GetControls() end)
local function exercise(dt) local active=not S.dead and not S.busy and os.clock()<activeUntil and (S.ms or S.jf) and alive()
	S.driving=okControls and controls:GetMoveVector().Magnitude>0 if not active or S.driving then if slowed then
	slowed.hum.WalkSpeed,slowed.hum.JumpPower,slowed=slowed.walk,slowed.jump,nil end if not active then return end end local air=hum.FloorMaterial==Enum.Material.Air
	if S.jf and air and os.clock()-jumpedAt>(lp:GetAttribute("TrainingCooldownMultiplier") or 1)+0.05 then jumpedAt=os.clock() Remotes.JF_Train:FireServer() end
	if S.driving then return end if not slowed or slowed.hum~=hum then slowed={hum=hum,walk=hum.WalkSpeed,jump=hum.JumpPower} end hum.WalkSpeed,hum.JumpPower=16,50
	if S.ms then angle=angle+dt*4 hum:Move(Vector3.new(math.cos(angle),0,math.sin(angle)),false) end
	--With both on the ground: 10 seconds running, 10 jumping.
	if S.jf and not air and (not S.ms or os.clock()%20<10) and hum:GetState()==Enum.HumanoidStateType.Running then hum:ChangeState(Enum.HumanoidStateType.Jumping) end end
--After the game's own controls, which would cancel the movement.
do local name="SPTSSouls"..os.clock() local run=game:GetService("RunService") run:BindToRenderStep(name,Enum.RenderPriority.Character.Value+5,function(dt)
	if S.finished then run:UnbindFromRenderStep(name) else pcall(exercise,dt) end end) end
--Fist Strength zones only train by themselves with the game's "Auto Train [FS]" setting on. Without it, use the tool like a player would.
local function punch() local needed=S.turn=="FS" and S.trainFrom and lp:GetAttribute("AutoTrain")~=true local held=char:FindFirstChild("FistStrength")
	if needed then local tool=held or lp.Backpack:FindFirstChild("FistStrength") if not tool then return end S.punching=true if not held then hum:EquipTool(tool) end tool:Activate()
	elseif S.punching then S.punching=nil if held then hum:UnequipTools() end end end
local trainedLife local misses=0
--One full life, from entering a zone to entering it again, shows what a death really costs.
local function measureTrip(zone) local now=os.clock() if zone.safe then return end if entered==zone.part and lifeStart and (S.pausedAt or 0)<lifeStart then local ticks=lifeTicks(zone.requirement)
	local seconds=ticks and now-lifeStart-ticks*TICK if seconds and seconds>0 and seconds<20 then local old=trips[zone.part]
	trips[zone.part]={at=now,seconds=old and (old.seconds+seconds)/2 or seconds} end end entered,lifeStart=zone.part,now end
--Only falling with no floor close below needs a teleport. A jump doesn't.
local function dropping(floor) return falling() and not (floor and root.Position.Y-floor.Y<15) end
local function groundStep() if S.driving then trainSpot=root.Position end trainSpot=trainSpot or floorUnder((trainHome or root.Position)+Vector3.new(0,2,0),3000)
	or spawnPoint or root.Position if dist(trainSpot)>60 or dropping(floorUnder(root.Position,60)) then S.status,S.stop="Heading to the ground",false
	if not travel(trainSpot,20) and alive() then trainSpot=nil task.wait(0.5) end return end afkMove(groundAway) return true end
local function zoneStep() chooseZone() local zone=S.zone if not zone then skipped[S.turn]=os.clock() return end if not inZone(zone.part) then
	S.status,S.stop="Heading to "..zone.name,false airTime=0
	--Low tolerance isn't needed: anywhere inside the zone counts.
	trainSpot=zoneSpot(zone.part) for _=1,10 do if not S.seenAt(trainSpot) then break end trainSpot=zoneSpot(zone.part) end
	--The whole zone is watched: another stat goes first. With no other, hop waits.
	if S.turns>1 and S.seenAt(trainSpot) then skipped[S.turn]=os.clock() return end for _=1,8 do if not alive() or not training() or inZone(zone.part) then break end local d=dist(trainSpot)
	hop(d>MAX_HOP and root.Position+(trainSpot-root.Position).Unit*MAX_HOP or trainSpot) end if not alive() then return end if not inZone(zone.part) then misses=misses+1
	if misses>=3 then misses,blocked[zone.part],zoneCheckAt=0,os.clock(),0 warn("[Training] Can't reach "..zone.name..", trying another zone") end return end misses=0
	elseif falling() then
	--The best zones have no floor, so teleport back up to stay inside.
	local floor=zoneFloor(zone.part,root.Position) if dropping(floor) then trainSpot=floor or trainSpot or zoneSpot(zone.part) hop(trainSpot) if not alive() then return end end end
	if hum.FloorMaterial~=Enum.Material.Air then hasFloor[S.turn],airTime=true,0 else airTime=airTime+math.min(os.clock()-(S.stepped or 0),1)
	if airTime>4 then hasFloor[S.turn]=false end end if not trainedLife then trainedLife=true measureTrip(zone) end afkMove(function() return zoneSpot(zone.part,true) end) return true end
function trainStep() bindCharacter() if not S.dead then S.stop=false end
	--A sweep or the merchant came in between, so this life can't be timed.
	if os.clock()-(S.stepped or 0)>0.5 then lifeStart=nil end if not alive() then if trainedLife then S.deaths,trainedLife=S.deaths+1,false end
	zoneCheckAt,trainSpot,S.status=0,nil,"Training: respawning" if not respawn() then task.wait(1) else spawnPoint=root and root.Position or spawnPoint end return end
	if not S.trainFrom then S.trainFrom,S.trainAt,S.deaths={},os.clock(),0 for kind,attribute in pairs(ATTR) do S.trainFrom[kind]=level(attribute) end
	trainHome,S.hold,S.moveAt,S.moveWaits=S.hold or root.Position,nil,os.clock()+AFK_EVERY,nil end if not S.train and S.evade() then return end setWeight() if not chooseTurn() then S.status="No training zone for your level yet" task.wait(1) return end
	punch() local there if S.turn=="GROUND" then there=groundStep() else there=zoneStep() end if not there or not alive() then return end activeUntil=os.clock()+2
	S.status=("%s: %s%s"):format(S.zone and S.zone.kind.." "..S.zone.name..(S.zone.safe and "" or " (deadly)") or "On the ground",S.train and S.deaths.." deaths, " or "",gains(", ")) task.wait(0.1)
	end
--Leaves the zone and goes back to where training was switched on.
function stopTraining() S.status="Leaving the training zone" activeUntil=0 bindCharacter() if not alive() then respawn() end if alive() then pcall(setWeight) S.turn=nil pcall(punch) end
	local back=alive() and trainHome and goHome(trainHome) if back then S.hold=trainHome end
	S.status=back and "Training done" or "Training stopped, couldn't return"
	S.trainFrom,S.zone,S.turn,trainHome,trainSpot,trainedLife,lifeStart=nil,nil,nil,nil,nil,false,nil table.clear(skipped) table.clear(hasFloor) end
end
--## races
--A roll spends Roll Tokens and adds a stack to a random race, up to that race's limit. The player has one attribute per race id holding its stacks, and
--RaceMultiplier is 1 plus every stack's bonus. RollRace takes no arguments (the game's Roll button sends the same). The server takes one roll per 0.77s,
--counting the game's auto roll, and ignores the rest: rolling beside the auto roll is no faster. A roll counts once a token is spent.
S.races,S.rolled=false,0 --rolled: tokens spent this session
do local ROLL_TIME=0.77 local RACES={} local ok,data=pcall(function() return require(game:GetService("ReplicatedStorage").Modules.Data.RacesData) end)
if ok and type(data)=="table" then for id,race in pairs(data) do if type(id)=="string" and type(race)=="table" then
	RACES[#RACES+1]={id=id,name=tostring(race.DisplayName or id),chance=tonumber(race.Chance) or 0,max=tonumber(race.MaxStacks) or math.huge,new=0} end end end
table.sort(RACES,function(a,b) if a.chance~=b.chance then return a.chance<b.chance end return a.name<b.name end) --rarest first
local function number(attribute) return tonumber(lp:GetAttribute(attribute)) or 0 end
--othersAt: the last time tokens arrived or were spent by something else, such as the game's own auto roll.
local last,spentAt,othersAt,rolling,rollAt,fails=number("RollTokens"),0,os.clock(),false,0,0
Lib:GiveSignal(lp:GetAttributeChangedSignal("RollTokens"):Connect(function() local now=number("RollTokens") if now<last then S.rolled=S.rolled+last-now spentAt=os.clock() end
	if not rolling and (now<last or last<1) then othersAt=os.clock() end last=now end))
--The chance, in percent, that a roll gives a race that isn't full yet.
local function useful() local sum=0 for _,race in ipairs(RACES) do if number(race.id)<race.max then sum=sum+race.chance end end return sum end
--One roll if it's time for one. Waits longer after each roll the game doesn't take.
function S.rollStep() local auto=lp:GetAttribute("AutoRaceEnabled")==true and os.clock()-othersAt<5
	if not S.races then S.rollNote,fails,rollAt=auto and number("RollTokens")>=1 and "The game's auto roll is rolling" or "Off",0,0 return end local remote=Remotes:FindFirstChild("RollRace")
	if not remote then S.rollNote="The game's roll request is gone" return end if #RACES>0 and useful()<=0 then S.rollNote="Every race is full" return end
	if number("RollTokens")<1 then S.rollNote,fails,rollAt="Waiting for Roll Tokens",0,0 return end if os.clock()<rollAt then return end
	--The game's auto roll goes first. This steps in when tokens are left lying around.
	if auto then S.rollNote="Left to the game's auto roll" return end
	local before,t=spentAt,os.clock() rolling=true remote:FireServer() while spentAt==before and os.clock()-t<3 and not S.dead do task.wait() end rolling=false
	if spentAt~=before then fails,rollAt,S.rollNote=0,t+ROLL_TIME,"Rolling" return end
	fails=fails+1 local wait=({5,15,60})[math.min(fails,3)] rollAt=os.clock()+wait S.rollNote=("The game didn't take the roll, next try in %d seconds"):format(wait) end
--What the window shows. new: stacks gained since the script started, also from the game's auto roll.
function S.raceText() local lines={} local loaded=lp:GetAttribute("RaceMultiplier")~=nil for _,race in ipairs(RACES) do local count=number(race.id) if loaded then
	race.new=race.new+math.max(count-(race.count or count),0) race.count=count end
	lines[#lines+1]=("%s: %d%s, %g%%%s"):format(race.name,count,race.max==math.huge and "" or count>=race.max and " (full)" or " of "..race.max,race.chance,race.new>0 and ", +"..race.new.." new" or "") end
	return #lines>0 and table.concat(lines,"\n") or "The race list didn't load" end
--How long the tokens last at the fastest speed the game allows.
local function timeLeft() local s=number("RollTokens")*ROLL_TIME if s<60 then return "under a minute" end if s<3600 then return ("%d min"):format(math.floor(s/60)) end
	return s<86400 and ("%.1f hours"):format(s/3600) or ("%.1f days"):format(s/86400) end
function S.rollText() return ("%s\nRoll Tokens: %s\nTime to use them: %s\nSpent this session: %s\nGame's auto roll: %s\nBonus from races: x%g%s"):format(S.rollNote or "Off",short(number("RollTokens")),timeLeft(),short(S.rolled),
	lp:GetAttribute("AutoRaceEnabled")==true and "on" or "off",number("RaceMultiplier"),#RACES>0 and ("\nChance a roll still helps: %.3g%%"):format(useful()) or "") end
end
--## players on screen
--The game doesn't use streaming, so every character is loaded wherever it is, invisible ones too.
--A tag through walls on each player: name, distance, place and the three main stats. Red: more Total Power than you, green: less, accent colour: your squad.
S.esp=true
do local KINDS={BT="Body Toughness",FS="Fist Strength",PS="Psychic Power"}
local LANDMARKS={Flag="the Fort",SoulFlag="the Soul flag",TPMFlag="the TPM flag",Overseer="the Overseer",TravelingMerchant="the merchant"}
function S.rootOf(p) local model=p.Character return model and model:FindFirstChild("HumanoidRootPart") end
--Where a position is, in words: the closest training zone or landmark.
function S.placeOf(at) local best,name=math.huge,nil local function consider(d,label) if d<best then best,name=d,label end end local main=workspace:FindFirstChild("Main")
	local boxes=main and main:FindFirstChild("TrainingAreasHitBoxes") for kind,label in pairs(KINDS) do local folder=boxes and boxes:FindFirstChild(kind)
	for _,part in ipairs(folder and folder:GetChildren() or {}) do if part:IsA("BasePart") then local q,half=part.CFrame:PointToObjectSpace(at),part.Size/2
	consider(Vector3.new(math.max(math.abs(q.X)-half.X,0),math.max(math.abs(q.Y)-half.Y,0),math.max(math.abs(q.Z)-half.Z,0)).Magnitude,label.." zone "..part.Name:match("^%s*(.-)%s*$")) end end end
	for object,label in pairs(LANDMARKS) do local model=workspace:FindFirstChild(object) if model and model:IsA("PVInstance") then consider(math.max((model:GetPivot().Position-at).Magnitude-30,0),label) end end
	local spawn=main and main:FindFirstChild("SpawnLocation") if spawn then consider(math.max((spawn.Position-at).Magnitude-60,0),"the spawn") end
	if best<=5 then return "At "..name end if best<=400 then return "Near "..name end return at.Y>1500 and "High in the sky" or "Out in the open" end
--Distance and place, e.g. "658 studs, near the Fort". Just the place for yourself.
function S.whereIs(p) local at,me=S.rootOf(p),S.rootOf(lp) if not at then return "Not spawned" end local place=S.placeOf(at.Position) if p==lp or not me then return place end
	return ("%s studs, %s"):format(short((at.Position-me.Position).Magnitude),place:sub(1,1):lower()..place:sub(2)) end
--The game's own number format, e.g. 5.589Uvg.
local okFormat,Format=pcall(function() return require(game:GetService("ReplicatedStorage").Modules.Helper.NumberFormatter) end)
function S.big(n) local ok,text=pcall(function() return Format:abbreviateNumber(n) end) return okFormat and ok and tostring(text) or n<1e15 and short(n) or ("%.2e"):format(n) end
--The three main stats on one line, e.g. "Body 1.2Uvg  Fist 3Nod  Psychic 5Qid".
local function mainStats(p) local parts={} for _,stat in ipairs({{"Body","BodyToughness"},{"Fist","FistStrength"},{"Psychic","PsychicPower"}}) do
	local n=tonumber(p:GetAttribute(stat[2])) parts[#parts+1]=stat[1].." "..(n and S.big(n) or "-") end return table.concat(parts,"  ") end
local tags,holder={},nil local function clear(p) local tag=tags[p] if tag then tag.gui:Destroy() tag.glow:Destroy() tags[p]=nil end end
local function colorOf(p) local gang=p:GetAttribute("Gang") if type(gang)=="string" and gang~="" and gang~="None" and gang==lp:GetAttribute("Gang") then return Lib.Scheme.AccentColor end
	return (tonumber(p:GetAttribute("TotalPower")) or 0)>level("TotalPower") and Color3.fromRGB(255,95,95) or Color3.fromRGB(110,230,130) end
local function addTag(p,at) if not holder then holder=Instance.new("Folder") holder.Name="SPTSPlayers" holder.Parent=gethui and gethui() or game:GetService("CoreGui") end
	local gui=Instance.new("BillboardGui") gui.Adornee,gui.AlwaysOnTop,gui.ResetOnSpawn,gui.Size,gui.StudsOffsetWorldSpace=at,true,false,UDim2.fromOffset(370,50),Vector3.new(0,3,0) gui.SizeOffset=Vector2.new(0,0.5) --grows upwards, so it never covers the head
	local text=Instance.new("TextLabel") text.BackgroundTransparency,text.Size,text.FontFace,text.TextSize,text.TextStrokeTransparency=1,UDim2.fromScale(1,1),Lib.Scheme.Font,13,0.4 text.Parent=gui
	local glow=Instance.new("Highlight") glow.Adornee,glow.FillTransparency,glow.OutlineTransparency,glow.DepthMode=p.Character,0.75,0.2,Enum.HighlightDepthMode.AlwaysOnTop
	gui.Parent,glow.Parent=holder,holder tags[p]={gui=gui,glow=glow,text=text,at=at} return tags[p] end
function S.espStep() for p,tag in pairs(tags) do if S.dead or not S.esp or p.Parent~=Players or S.rootOf(p)~=tag.at then clear(p) end end
	if S.dead then if holder then holder:Destroy() holder=nil end return end if not S.esp then return end
	for _,p in ipairs(Players:GetPlayers()) do local at=p~=lp and S.rootOf(p) if at then local tag=tags[p] or addTag(p,at) local color=colorOf(p)
	tag.text.Text=p.DisplayName.."\n"..S.whereIs(p).."\n"..mainStats(p) tag.text.TextColor3,tag.glow.FillColor,tag.glow.OutlineColor=color,color,color end end end
end
--## server monitor
--One Discord message, edited in place. Its ID is saved so re-running reuses it.
local STATUS_FILE=S.file("status","txt",true) local STATUS_EVERY=60 --seconds between updates
local FLAG_ALERT_GAP=30 --at most one flag alert in this many seconds
local FLAGS={ {object="Flag",name="Fort (2x stats)",key="fort",short="Fort"}, {object="SoulFlag",name="Soul flag (2x Souls)",key="soulFlag",short="Soul flag"},
	{object="TPMFlag",name="TPM flag (1.5x tokens)",key="tpmFlag",short="TPM flag"}, }
local okFusion,FusionData=pcall(function() return require(game:GetService("ReplicatedStorage").Modules.Data.FusionData) end)
S.server=webhook~=nil
S.flagOwners=nil
local function duration(seconds) local h,m=math.floor(seconds/3600),math.floor(seconds%3600/60) return h>0 and ("%dh %dm"):format(h,m) or ("%dm"):format(m) end
--Owner name, and whether it is your own squad or you.
local function flagOwner(flag) local object=workspace:FindFirstChild(flag.object) local name=object and object:GetAttribute("OwnerName")
	if not name or name=="" then return "Nobody",false end local key=tostring(object:GetAttribute("OwnerKey") or ""):lower()
	local mine=object:GetAttribute("OwnerIsGang") and key==tostring(lp:GetAttribute("Gang") or ""):lower() or name==lp.Name return tostring(name),mine and key~="" end
local lastFlagAlert=-math.huge
local function checkFlags() local now,changes,lost={},{},false for _,flag in ipairs(FLAGS) do local owner,mine=flagOwner(flag)
	--Remembered for the board, whether or not an alert goes out.
	if flag.owner and flag.owner~=owner then flag.from,flag.at=flag.owner,os.time() end flag.owner=owner now[flag.object]={owner=owner,mine=mine}
	local old=S.flagOwners and S.flagOwners[flag.object] if old and old.owner~=owner then lost=lost or old.mine
	changes[#changes+1]=("**%s:** %s → %s"):format(flag.name,old.owner,owner) ..(old.mine and " (you lost it)" or mine and " (you took it)" or "") end end
	if not S.flagOwners then S.flagOwners=now elseif #changes>0 and os.clock()-lastFlagAlert>=FLAG_ALERT_GAP then lastFlagAlert,S.flagOwners=os.clock(),now if S.server then
	S.post(lost and "Your squad lost a flag" or "A flag changed hands", table.concat(changes,"\n"),lost and 0xE74C3C or 0x3498DB) end end end
local firstPower,firstPowerAt
local function fusionLine() local nextTier=okFusion and FusionData[level("FusionTier")+1] if not nextTier then return nil end
	local power,need=level("TotalPower"),nextTier.RequiredTotalPower if power>=need then return ("**%s Fusion:** ready"):format(nextTier.Name) end
	local line=("**%s Fusion:** %d%%"):format(nextTier.Name,math.floor(power/need*100)) if not firstPower or power<firstPower then firstPower,firstPowerAt=power,os.clock()
	elseif power>firstPower and os.clock()-firstPowerAt>=30 then line=line..", about "..duration((need-power)/((power-firstPower)/(os.clock()-firstPowerAt))).." left" end
	return line end
local function statusEmbed() local lines={ ("**Players:** %d/%d"):format(#Players:GetPlayers(),Players.MaxPlayers),
	"**Server up:** "..duration(workspace.DistributedGameTime), "", } local held=0 for _,flag in ipairs(FLAGS) do local owner,mine=flagOwner(flag) held=held+(mine and 1 or 0)
	lines[#lines+1]=("**%s:** %s%s"):format(flag.name,owner,mine and " (yours)" or "") ..(flag.at and (", taken from %s <t:%d:R>"):format(flag.from,flag.at) or "") end
	lines[#lines+1]="" lines[#lines+1]="**Overseer:** "..S.bossText(true)..(S.bossKilledAt and (", you killed it <t:%d:R>"):format(S.bossKilledAt) or "")
	local _,at=findMerchant() lines[#lines+1]="**Merchant:** "..(at and ("Here at %d, %d, %d, gone by <t:%d:t> at the latest")
	:format(at.X,at.Y,at.Z,(S.visitAt or os.time())+1200) or S.leftAt and ("Away, left <t:%d:R>"):format(S.leftAt) or "Away") lines[#lines+1]=S.lastPurchase local rare,orbs=0,getOrbs()
	for _,orb in ipairs(orbs) do rare=rare+(rank(orb)>0 and 1 or 0) end lines[#lines+1]=("**Orbs:** %d (%d rare)"):format(#orbs,rare) lines[#lines+1]=""
	lines[#lines+1]="**Your Souls:** "..short(level("Souls")) lines[#lines+1]=fusionLine() if S.trainFrom and training() then
	lines[#lines+1]=("**Training:** %s in %s%s"):format(gains(", "),duration(os.clock()-S.trainAt),S.train and (", %d deaths"):format(S.deaths) or "") end
	lines[#lines+1]=("\nUpdated <t:%d:R>. If this gets old, you're no longer connected."):format(os.time())
	return {title="Server status",description=table.concat(lines,"\n"), color=held==#FLAGS and 0x2ECC71 or held>0 and 0xF1C40F or 0xE74C3C} end
local statusId=isfile and isfile(STATUS_FILE) and readfile(STATUS_FILE):match("%d+") or nil
local function updateStatus() local embed=statusEmbed() if statusId then local ok,code=S.send("PATCH","/messages/"..statusId,embed) if ok or code~=404 then return ok end
	statusId=nil --the message was deleted, so post a new one
	end local ok,_,body=S.send("POST","?wait=true",embed) local decoded,message=pcall(function() return HttpService:JSONDecode(body) end)
	if ok and decoded and message.id then statusId=tostring(message.id) if writefile then writefile(STATUS_FILE,statusId) end end return ok end
--## flags
--Capturing is a 5 second hold of the flag's prompt, from up to 18 studs from the pole and through walls, but only while the pole is on camera. Moving or teleporting
--inside that range doesn't interrupt it. The attacks people spam there, measured:
--R (Energy Sphere): a ball up to 200 studs wide that goes through walls in a straight line, at 85 + 2.25 x its size studs/s, for 3 seconds. The game tags each one, so
--S.evade sees it coming and teleports out of its path. F (Bullet Punch): an instant beam that stops at the first thing it hits. Too fast to dodge, so the hold is done
--where walls block it (the Fort has a closed room under its flag), and otherwise while running around.
--under: the whole capture, dodges included, happens inside the ground: out of sight, and F can't get there. low: that's going on now. It takes no collisions, on your
--side only, and S.low's step holding your body in place. The Teleport skill moves you up out of anything solid, so: wait and dodge at `den`, a free spot below the ground
--(under an island, or inside hollow rock), and for the hold teleport onto the ground at the flag and sink into it. Name tags don't show through walls.
--flagRetry: no new try before this time, per flag. raid: a capture is going on. dodged: balls dodged.
S.fort,S.soulFlag,S.tpmFlag,S.clearOnly,S.dodge,S.under=false,false,false,false,true,true S.flagRetry,S.dodged,S.raid,S.low={},0,false,false
do local Tags=game:GetService("CollectionService") local RANGE,HOLD,DEATHS=17.7,5,3 --studs from the pole; seconds; deaths before giving up
	local WEAK=1000 --someone whose attack stats are this many times below your Body Toughness is ignored (a careful guess, the game hides its damage formula)
	local GUARD,CLOSE=450,180 --a strong player this near the flag guards it; a ball thrown from closer than CLOSE hits at once
	local BALL_LIFE,DODGE_RANGE=3.5,1000 --seconds; the prompt's range on your side during a hold, studs
	local AWAY,STEP_OUT=1.15,0.35 --a dodge keeps you from the flag this long after a ball appears; how long before one from close by to step out, seconds
	local function strong(p) return p~=lp and math.max(tonumber(p:GetAttribute("FistStrength")) or 0,tonumber(p:GetAttribute("PsychicPower")) or 0)>=level("BodyToughness")/WEAK end
	local function friend(p) local gang=p:GetAttribute("Gang") return type(gang)=="string" and gang~="" and gang~="None" and gang==lp:GetAttribute("Gang") end
	--Underground: keeps your body at `keep` by its speed, so others see it there too. A teleport moves `keep` along.
	local keep,was,den do local steps steps=game:GetService("RunService").Stepped:Connect(function(_,dt) if S.finished then steps:Disconnect() end if not S.low or S.finished or not alive() then keep,was=nil,nil return end
	local p=root.Position if not keep or (p-was).Magnitude>8 then keep=p end was=p local v=(keep-p)*25 if v.Magnitude>350 then v=v.Unit*350 end hum.PlatformStand=true
	root.AssemblyLinearVelocity,root.AssemblyAngularVelocity=v+Vector3.new(0,workspace.Gravity*dt/2,0),Vector3.zero for _,part in ipairs(char:GetDescendants()) do if part:IsA("BasePart") and part.CanCollide then part.CanCollide=false end end end) end
	local function surface() S.low,den=false,nil local h=lp.Character and lp.Character:FindFirstChildOfClass("Humanoid") if h then h.PlatformStand=false end end
	--Teleports to p, and through the ground if the skill left you on top of it. True if you're there.
	local function dig(p) hop(p) local t=os.clock() while S.low and alive() and os.clock()-t<0.8 and dist(p)>1 do local off=root.Position-p if Vector2.new(off.X,off.Z).Magnitude>6 or off.Magnitude>30 then break end keep=p task.wait() end
	return alive() and dist(p)<4 end
	--Everything solid that touches a box at p.
	local box,overlap=nil,OverlapParams.new() local function touching(p,size) if not box or not box.Parent then box=Instance.new("Part") box.Anchored,box.CanCollide,box.CanTouch,box.CanQuery,box.Transparency=true,false,false,false,1 box.Parent=workspace end
	overlap.RespectCanCollide=true overlap.FilterDescendantsInstances={char,box} box.Size,box.CFrame=size,CFrame.new(p) return workspace:GetPartsInPart(box,overlap) end
	--How visible someone at p is: 0 fully inside something solid, otherwise 1 to 10, by how many of 9 directions are open.
	local function visible(p,rays) local covered=true for _,off in ipairs({Vector3.new(0,3,0),Vector3.new(0,-3,0),Vector3.new(2,0,0),Vector3.new(-2,0,0),Vector3.new(0,0,2),Vector3.new(0,0,-2)}) do local solid=false
	for _,part in ipairs(touching(p+off,Vector3.one)) do if part.Transparency<0.3 then solid=true break end end if not solid then covered=false break end end if covered then return 0 end
	--A ray only hits a surface from the front: outwards finds the walls of a room, inwards the outside of hollow rock.
	local open=1 for i=0,8 do local way=i==8 and Vector3.yAxis or Vector3.new(math.cos(math.rad(i*45)),0,math.sin(math.rad(i*45)))
	if not workspace:Raycast(p,way*60,rays) and not workspace:Raycast(p+way*500,way*-497,rays) then open=open+1 end end return open end
	local sightRays,exposed
	--ball -> when it appeared, or false if its thrower is too weak to matter. A new ball touches its thrower.
	--thrown: when balls aimed at the flag appeared, for predicting the next ones. lane: the last one's path. early: it was thrown from so close that there's no time to react.
	local balls,thrown,aimedAt,lane,early={},{},nil,nil,false local function track(ball) if not ball:IsA("BasePart") or balls[ball]~=nil then return end local found,threat=false,false for _,p in ipairs(Players:GetPlayers()) do local body=S.rootOf(p)
	if body and math.abs((body.Position-ball.Position).Magnitude-ball.Size.X/2)<40 then found=true threat=threat or strong(p) end end balls[ball]=(threat or not found) and os.clock()
	--Its speed arrives a moment after the ball.
	if balls[ball] and S.raidAt then local at,seen=S.raidAt,os.clock() task.delay(0.05,function() if aimedAt(ball,at) then thrown[#thrown+1]=seen
	local v=ball.AssemblyLinearVelocity lane={Position=ball.Position,AssemblyLinearVelocity=v,Size=ball.Size} early=(at-ball.Position):Dot(v.Unit)-ball.Size.X/2-10<v.Magnitude*0.35 end end) end end
	Lib:GiveSignal(Tags:GetInstanceAddedSignal("EnergySphere"):Connect(track))
	function aimedAt(ball,at) local v,to=ball.AssemblyLinearVelocity,at-ball.Position return v.Magnitude>1 and (to-v.Unit*math.max(to:Dot(v.Unit),0)).Magnitude<ball.Size.X/2+10 end
	--People leave R on a macro, so it comes at a steady pace. The time between balls and when the last one appeared, or nil without a rhythm.
	local function rhythm() local n,gap=#thrown,math.huge for i=math.max(n-2,2),n do gap=math.min(gap,thrown[i]-thrown[i-1]) end if n>1 and gap>0.8 and gap<8 and os.clock()-thrown[n]<gap*2 then return gap,thrown[n] end end
	--Seconds to wait before starting a hold, so that neither its start nor its end falls in a dodge.
	local function startDelay() local gap,last=rhythm() if not gap then return 0 end local from,to=early and 0.65 or AWAY,early and gap-STEP_OUT-0.05 or gap
	for wait=0,gap,0.05 do local a=(os.clock()+wait-last)%gap local b=(a+HOLD+0.1)%gap if a>from and a<to and b>from and b<to then return wait end end return 0 end
	--The first ball that will hit someone standing at `at`, and in how many seconds.
	local function incoming(at) local first,soonest for ball,born in pairs(balls) do if not ball.Parent then balls[ball]=nil elseif born then local v,to=ball.AssemblyLinearVelocity,at-ball.Position
	local speed,reach=v.Magnitude,ball.Size.X/2+10 local along=speed>1 and to:Dot(v.Unit) or 0 local far=speed*math.max(BALL_LIFE-(os.clock()-born),0)
	if (speed>1 and to-v.Unit*math.clamp(along,0,far) or to).Magnitude<reach then local when=speed>1 and math.max(along-reach,0)/speed or 0
	if not soonest or when<soonest then first,soonest=ball,when end end end end return first,soonest end
	--The best spot beside a ball's path, and not in another ball's path. Underground: the best hidden one. Otherwise the closest, preferably not lower than you and not inside something.
	local function beside(ball) local at,v=root.Position,ball.AssemblyLinearVelocity local axis=v.Magnitude>1 and v.Unit or Vector3.yAxis local center=ball.Position+axis*(at-ball.Position):Dot(axis)
	local side=at-center if side.Magnitude<1 then side=axis:Cross(math.abs(axis.Y)>0.9 and Vector3.xAxis or Vector3.yAxis) end side=side.Unit local best,off
	if S.low and den and not incoming(den) and not aimedAt(ball,den) then return den end local rays=sightRays() for turn=0,345,15 do local spot=center+CFrame.fromAxisAngle(axis,math.rad(turn)):VectorToWorldSpace(side)*(ball.Size.X/2+35) local score=(spot-at).Magnitude*(S.low and 0.1 or 1)+(incoming(spot) and 5000 or 0)
	if S.low then score=score+visible(spot,sightRays())*50+exposed(spot,rays)*500+(#touching(spot,Vector3.new(4,6,4))>0 and 1000 or 0) else score=score+(spot.Y<at.Y-5 and 400 or 0)+(#touching(spot,Vector3.new(4,6,4))>0 and 200 or 0) end if not off or score<off then best,off=spot,score end end return best end
	--Gets out of the way of a ball that would hit you and waits until it has passed. left: seconds you still need here, so a ball that comes later is ignored.
	--True if it moved you. Careful mode doesn't apply: whoever threw it knows where you are.
	function S.evade(left) if not S.dodge or S.urgent or not alive() then return false end local from=root.Position local ball,when=incoming(from) if not ball or left and when>left+0.1 then return false end
	local before,limit=S.status,os.clock()+6 S.status,S.urgent,S.dodged="Dodging an energy ball",true,S.dodged+1 local ok,err=pcall(function() while alive() and os.clock()<limit do ball=incoming(root.Position)
	if ball then hop(beside(ball)) elseif not incoming(from) then break end if alive() then limitFall() end task.wait() end end) S.status,S.urgent=before,false
	if not ok then warn("[Flags] "..tostring(err)) end return true end
	--Against balls from close by: leaves just before the next one is due and waits until it has passed. True if it did.
	local function stepOut(base) if not S.dodge or not early or not lane or not alive() then return false end local gap,last=rhythm() if not gap then return false end local due=last+gap*math.max(math.ceil((os.clock()-last)/gap),1)
	if due-os.clock()>STEP_OUT then return false end S.dodged=S.dodged+1 S.urgent=true local seen=#thrown local ok,err=pcall(function() hop(beside(lane)) while alive() and os.clock()<due+0.45 or alive() and incoming(base) and os.clock()<due+2 do
	if incoming(root.Position) then hop(beside(lane)) end limitFall() task.wait() end end) S.urgent=false if not ok then warn("[Flags] "..tostring(err)) end return true end
	--Name of the nearest strong player around p who isn't in your squad, or nil.
	local function guard(p,range) local name,near=nil,range for _,other in ipairs(Players:GetPlayers()) do local body=S.rootOf(other)
	if body and strong(other) and not friend(other) and not isDead(other.Character) then local d=(body.Position-p).Magnitude if d<near then name,near=other.DisplayName,d end end end return name end
	function sightRays() local main,rays=workspace:FindFirstChild("Main"),RaycastParams.new() rays.RespectCanCollide=true rays.FilterDescendantsInstances={char,main and main:FindFirstChild("MouseIgnoreGroup") or char} return rays end
	--How many strong players have a clear line to p, for F.
	function exposed(p,rays) local n=0 for _,other in ipairs(Players:GetPlayers()) do local body=S.rootOf(other) if body and strong(other) and not friend(other) and (body.Position-p).Magnitude<3000 then
	rays.FilterDescendantsInstances={char,other.Character} if not workspace:Raycast(body.Position,p-body.Position,rays) then n=n+1 end end end return n end
	--The best covered place to stand within range of the pole.
	local function cover(pole) local c,rays=pole.Position,sightRays() local best,off local ignore=rays.FilterDescendantsInstances pcall(function() for x=-15,15,3 do for z=-15,15,3 do for _,top in ipairs({5,-10}) do
	rays.FilterDescendantsInstances=ignore local floor=workspace:Raycast(c+Vector3.new(x,top,z),Vector3.new(0,-14,0),rays) local spot=floor and floor.Position+Vector3.new(0,3,0)
	if spot and (spot-c).Magnitude<=RANGE-0.4 and #touching(spot+Vector3.new(0,0.2,0),Vector3.new(2.5,5,2.5))==0 then
	local score=visible(spot,rays)+exposed(spot,rays)*10+rng:NextNumber() if not off or score<off then best,off=spot,score end end end end end end) return best end
	--The best hidden place below p, among those `spread` apart. With a range: within that many studs of p, to sink into. Without: a free one, that the Teleport skill can reach,
	--and far from strong players: R comes through the ground, and only distance gives time to dodge it.
	local function crowd(p) local near=400 for _,other in ipairs(Players:GetPlayers()) do local body=S.rootOf(other) if body and strong(other) then near=math.min(near,(body.Position-p).Magnitude) end end return (400-near)/15 end
	local function burrow(p,drops,spread,range) local rays=sightRays() local ignore=rays.FilterDescendantsInstances local best,off for _,drop in ipairs(drops) do for x=-3,3 do for z=-3,3 do local spot=p+Vector3.new(x*spread,-drop,z*spread)
	if range and (spot-p).Magnitude<=range or not range and #touching(spot,Vector3.new(4,6,4))==0 then rays.FilterDescendantsInstances=ignore local score=visible(spot,rays)+exposed(spot,rays)*10+(not range and (incoming(spot) or lane and aimedAt(lane,spot)) and 20 or 0)+(range and 0 or crowd(spot))+rng:NextNumber()*0.5
	if not off or score<off then best,off=spot,score end end end end end return best,off end
	--One try at the 5 seconds. The camera is pointed at the pole meanwhile, or the prompt wouldn't be there.
	local function hold(flag,prompt,pole) local done,near,base,range,cam,me,walk=false,false,root.Position,prompt.MaxActivationDistance,workspace.CurrentCamera,hum,hum.WalkSpeed
	local signal=prompt.Triggered:Connect(function(p) if p==lp then done,near=true,alive() and dist(pole.Position)<=RANGE+0.3 end end) prompt.MaxActivationDistance=DODGE_RANGE
	local start,pressed=nil,0 local began,ended=prompt.PromptButtonHoldBegan:Connect(function(p) if p==lp then start=os.clock() end end),prompt.PromptButtonHoldEnded:Connect(function(p) if p==lp then start=nil end end)
	local view,arrived=CFrame.lookAt(pole.Position+Vector3.new(30,22,30),pole.Position),os.clock() local startAt=arrived+startDelay() S.filming=true local ok,err=pcall(function() local rays,run,checkAt,goal,goalAt=sightRays(),false,0,nil,0
	while alive() and not done and not S.stop and S[flag.key] do local now=os.clock() local left=start and HOLD-(now-start) or HOLD if left<-0.7 or not start and now-arrived>8 then break end
	--Respawning resets the camera a few seconds later. The prompt needs a moment on camera before it can be pressed.
	if cam.CameraType~=Enum.CameraType.Scriptable then cam.CameraType=Enum.CameraType.Scriptable end cam.CFrame=view
	if not start and now>=startAt and now-pressed>0.3 and dist(pole.Position)<=RANGE then pressed=now prompt:InputHoldEnd() prompt:InputHoldBegin() end
	S.status=("Capturing the %s: %d"):format(flag.short,math.max(math.ceil(left),0)) if left>1 and S.clearOnly and guard(pole.Position,CLOSE) then break end
	--Dodging doesn't end the hold, as long as you're back before it's done.
	if (not (start and left<STEP_OUT) and stepOut(base) or S.evade(start and left)) and not start then startAt=os.clock()+0.2+startDelay() end if alive() and dist(pole.Position)>RANGE then S.urgent=true pcall(S.low and dig or hop,base) S.urgent=false end
	if now>=checkAt then checkAt=now+0.2 run=not S.low and exposed(root.Position,rays)>0 me.WalkSpeed=run and 60 or walk end
	--A new direction every fraction of a second, so nobody can lead their aim.
	if run then if now>=goalAt then goalAt=now+rng:NextNumber(0.15,0.4) local a,r=rng:NextNumber(0,2*math.pi),rng:NextNumber(3,10) goal=Vector3.new(pole.Position.X+math.cos(a)*r,root.Position.Y,pole.Position.Z+math.sin(a)*r) end me:MoveTo(goal) end task.wait() end end)
	prompt:InputHoldEnd() prompt.MaxActivationDistance=range signal:Disconnect() began:Disconnect() ended:Disconnect() S.filming=false cam.CameraType=Enum.CameraType.Custom if me.Parent then me.WalkSpeed=walk if alive() then me:MoveTo(root.Position) end end if not ok then warn("[Flags] "..tostring(err)) end
	--The owner changes a moment after the prompt is done.
	local t=os.clock() while near and os.clock()-t<2 and not select(2,flagOwner(flag)) do task.wait() end return near end
	local function promptOf(flag) local object=workspace:FindFirstChild(flag.object) local prompt=object and object:FindFirstChildWhichIsA("ProximityPrompt",true) return prompt,prompt and prompt.Parent end
	--Waits above the flag, or deep under it, out of the way, for a gap between balls. With a strong player around it first watches for a rhythm. False if you died or it should stop.
	local function approach(flag,pole,spot) if dist(spot)<=RANGE then return true end den=S.low and burrow(pole.Position,{120,180,260,340},90) or nil local stage=den or pole.Position+Vector3.new(0,320,0) if not travel(stage,60) then return false end local since=os.clock()
	local watch=guard(pole.Position,3000) and 5 or 0 local seen=#thrown while alive() and not S.stop and S[flag.key] and os.clock()-since<12 do
	if not S.evade() then if not incoming(spot) and (#thrown>=seen+2 or #thrown>seen and os.clock()-thrown[#thrown]>3 or os.clock()-since>=watch and #thrown==seen) then return true end
	if dist(stage)>70 then S.urgent=true pcall(hop,stage) S.urgent=false else limitFall() end end task.wait() end return alive() end
	local function capture(flag) local deaths,misses,tries,refused=0,0,0,0 while true do local prompt,pole=promptOf(flag) if not (prompt and pole:IsA("BasePart")) then return "The flag is gone" end
	if select(2,flagOwner(flag)) then return "Captured the "..flag.short,true end if S.stop or not S[flag.key] then return "Stopped" end
	if not alive() then deaths=deaths+1 if deaths>DEATHS or not (S.respawn or S.training()) then return "You died capturing it" end S.status=flag.short..": respawning" for _=1,3 do if S.ready() then break end end
	elseif not S.evade() then local who=S.clearOnly and guard(pole.Position,GUARD) if who then return who.." is guarding it" end S.status="Going for the "..flag.short
	local spot=S.low and burrow(pole.Position,{17,15.5,14},3.5,RANGE-0.5) or cover(pole) or pole.Position+Vector3.new(4,-4.8,0) S.raidAt=pole.Position
	if dist(spot)>4 and not (approach(flag,pole,spot) and (S.low and dig or travel)(spot,4)) then misses=misses+1 if misses>6 then return "Couldn't reach it" end task.wait(0.2)
	else tries=tries+1 if tries>10 then return "Kept getting chased off" end
	--The prompt finished, but the flag isn't yours.
	if hold(flag,prompt,pole) and not select(2,flagOwner(flag)) then refused=refused+1 if refused>=2 then return "The game didn't accept the capture" end end end end end end
	function S.forgetBalls() table.clear(thrown) lane,early=nil,false end
	--Why a flag isn't being captured right now, or nil.
	local function waiting(flag) local left=(S.flagRetry[flag.object] or 0)-os.clock() if left>0 then return ("%s, next try in %s"):format(flag.note or "Waiting",left<60 and math.ceil(left).."s" or math.ceil(left/60).." min") end
	local prompt,pole=promptOf(flag) if not prompt then return "not on the map" end if not prompt.Enabled then return "can't be captured now" end local who=S.clearOnly and guard(pole.Position,GUARD) if who then return who.." is guarding it" end
	who=S.clearOnly and S.seenAt(pole.Position) return who and who.." can see it, teleporting is paused" or nil end
	--True if there's a flag to capture now: S.nextFlag.
	function S.flagJob() if S.dead or not lp:GetAttribute("Teleport") then return false end for _,flag in ipairs(FLAGS) do if S[flag.key] and not select(2,flagOwner(flag)) and not waiting(flag)
	and not (S.clearOnly and alive() and S.seenAt(root.Position)) then S.nextFlag=flag return true end end return false end
	function S.runFlag(flag) if not S.ready() then return end local home,hidden=S.hold or root.Position,char:HasTag("Invisibility") if S.invisible then S.hide(char) end S.raid,S.low=true,S.under local ok,result,won=pcall(capture,flag)
	--The first teleport back is still part of it: careful mode would keep you standing in the line of fire. From underground it's needed anyway, or you'd fall.
	if S.low or not S.clearOnly then bindCharacter() if alive() then local way=home-root.Position pcall(hop,way.Magnitude>MAX_HOP and root.Position+way.Unit*MAX_HOP or home) end end S.raid,S.raidAt,S.filming=false,nil,false surface() S.forgetBalls() if box then box:Destroy() end
	if not ok then warn("[Flags] "..tostring(result)) result="Error, see console" end S.flagRetry[flag.object]=os.clock()+(won and 15 or result:find("guarding") and 20 or result:find("died") and 300 or 120) flag.note=not won and result or nil
	notify(won and result or flag.short..": "..result,"Flags") S.comeBack(home,hidden,result) end
	--One line per flag: whose it is and what the script is waiting for.
	function S.flagText() local lines={} for _,flag in ipairs(FLAGS) do local owner,mine=flagOwner(flag) local why=S[flag.key] and not mine and waiting(flag)
	lines[#lines+1]=("%s: %s%s"):format(flag.short,mine and "yours" or owner,why and " ("..why..")" or "") end if S.dodged>0 then lines[#lines+1]="Energy balls dodged: "..S.dodged end return table.concat(lines,"\n") end end
--## camera
--Watching other places. Only the camera moves: your character stays where it is and every job goes on. Everything is loaded at any distance, so any place can be shown.
--view: "you", "flag:<object>", "boss", "merchant" or "player:<name>", not saved. angle: free(the game's own camera around it: drag and scroll) circle above.
--viewFar: studs, for the last two. filming: a flag capture needs the camera for a moment.
S.view,S.angle,S.viewFar,S.filming="you","free",80,false
do local ANGLES={free="Free look",circle="Circling",above="From above"} S.angles={"free","circle","above"} function S.angleName(id) return ANGLES[id] or tostring(id) end
	function S.views() local list={"you"} for _,flag in ipairs(FLAGS) do list[#list+1]="flag:"..flag.object end list[#list+1]="boss" list[#list+1]="merchant"
	local names={} for _,p in ipairs(Players:GetPlayers()) do if p~=lp then names[#names+1]="player:"..p.Name end end table.sort(names) for _,id in ipairs(names) do list[#list+1]=id end return list end
	local function flagOf(id) for _,flag in ipairs(FLAGS) do if id=="flag:"..flag.object then return flag end end end
	local function playerOf(id) local name=id:match("^player:(.+)") return name and Players:FindFirstChild(name),name end
	function S.viewName(id) if type(id)~="string" then return "" end local flag,p,name=flagOf(id),playerOf(id) return flag and flag.short or p and (p.DisplayName==p.Name and p.Name or p.DisplayName.." @"..p.Name) or name
	or id=="boss" and "Overseer" or id=="merchant" and "Merchant" or "Yourself" end
	--The part to look at, or nil if it isn't there right now.
	local function target(id) local flag=flagOf(id) if flag then local object=workspace:FindFirstChild(flag.object) return object and object:FindFirstChild("FlagPole",true) end
	local model if id=="boss" then model=workspace:FindFirstChild("Overseer") elseif id=="merchant" then model=workspace:FindFirstChild("TravelingMerchant") else local p=playerOf(id) model=p and p.Character end
	return model and (model:FindFirstChild("HumanoidRootPart") or model:FindFirstChildWhichIsA("BasePart",true)) end
	function S.watchView(id) if S.view~=id then S.view=id or "you" end end
	local shown,at,turn="you",nil,0 --what the camera shows; the last place it was seen; circling angle
	local function home(cam) local h=lp.Character and lp.Character:FindFirstChildOfClass("Humanoid") if h then cam.CameraSubject=h end cam.CameraType=Enum.CameraType.Custom return h~=nil end
	function S.viewStep(dt) local cam=workspace.CurrentCamera if S.filming or not cam then return end if S.view:find("^player:") and not playerOf(S.view) then notify(S.viewName(S.view).." left the server","Camera") S.view="you" end
	if S.view=="you" then local subject=cam.CameraSubject
	--Also when you died while the script had the camera: it would stay with your old character.
	if (shown~="you" or not subject or not subject:IsDescendantOf(workspace)) and home(cam) then shown,at="you",nil end return end if S.view~=shown then shown,at=S.view,nil end
	local part=target(S.view) at=part and part.Position or at if not at then if cam.CameraType~=Enum.CameraType.Custom then home(cam) end return end
	if S.angle=="free" then if part then if cam.CameraType~=Enum.CameraType.Custom then cam.CameraType=Enum.CameraType.Custom end if cam.CameraSubject~=part then cam.CameraSubject=part end end return end
	if cam.CameraType~=Enum.CameraType.Scriptable then cam.CameraType=Enum.CameraType.Scriptable end turn=(turn+dt*0.25)%(2*math.pi) local d=S.viewFar
	cam.CFrame=CFrame.lookAt(at+(S.angle=="above" and Vector3.new(0,d,d*0.05) or Vector3.new(math.cos(turn)*d*0.9,d*0.43,math.sin(turn)*d*0.9)),at) cam.Focus=CFrame.new(at) end
	local name="SPTSCamera"..os.clock() local run=game:GetService("RunService") local failed=false
	run:BindToRenderStep(name,Enum.RenderPriority.Camera.Value+1,function(dt) if S.dead then run:UnbindFromRenderStep(name) if S.view~="you" then S.filming,S.view=false,"you" pcall(S.viewStep,0) end return end
	local ok,err=pcall(S.viewStep,dt) if not ok and not failed then failed=true warn("[Camera] "..tostring(err)) end end)
	--What's being watched, in words: its state and who is near it, closest first.
	function S.viewText() local id=S.view if id=="you" then return "Pick something to watch. Your character stays where it is." end local flag,p,part=flagOf(id),playerOf(id),target(id) local lines={} if flag then local owner,mine=flagOwner(flag)
	lines[1]="Held by: "..(mine and "you" or owner) elseif id=="boss" then lines[1]=S.bossText() elseif id=="merchant" then lines[1]=part and "Here now" or S.leftAt and "Away, left "..S.ago(S.leftAt) or "Away"
	elseif p then lines[1]=S.whereIs(p) end if not part then lines[#lines+1]="Not on the map right now" return table.concat(lines,"\n") end
	local close={} for _,other in ipairs(Players:GetPlayers()) do local body=other~=p and S.rootOf(other) local d=body and (body.Position-part.Position).Magnitude if d and d<=500 then close[#close+1]={p=other,d=d} end end table.sort(close,function(a,b) return a.d<b.d end)
	if #close==0 then lines[#lines+1]="Nobody within 500 studs" else lines[#lines+1]="Within 500 studs:" for i=1,math.min(#close,6) do local other=close[i].p
	lines[#lines+1]=("%s, %d studs%s"):format(other==lp and "You" or other.DisplayName,close[i].d,other==lp and "" or (tonumber(other:GetAttribute("TotalPower")) or 0)>level("TotalPower") and ", stronger" or ", weaker") end end
	return table.concat(lines,"\n") end end
--## saved settings
--What the window shows, saved whenever you change something or move or resize the window,
--and applied on every run. Closing the window doesn't change it.
local CONFIG_FILE=S.file("config","json") local TOGGLES={"auto","train","bt","fs","ps","ms","jf","afk","careful","respawn","invisible","watch","boss","fort","soulFlag","tpmFlag","clearOnly","dodge","under","races","esp","discord","server"}
S.w,S.h,S.key=720,520,"RightControl"
function S.save() if S.dead or not writefile then return end local config={pattern=S.pattern,buy=S.buy,tab=S.tab,x=S.x,y=S.y,width=S.w,height=S.h,key=S.key,minutes=S.minutes,sight=S.sight,angle=S.angle,viewFar=S.viewFar}
	for _,key in ipairs(TOGGLES) do config[key]=S[key]==true end local ok,err=pcall(function() writefile(CONFIG_FILE,HttpService:JSONEncode(config)) end)
	if not ok then warn("[Config] Couldn't save: "..tostring(err)) end end
--Anything missing or invalid in the file keeps its default.
local function loadConfig() if not (isfile and isfile(CONFIG_FILE)) then return end
	local ok,config=pcall(function() return HttpService:JSONDecode(readfile(CONFIG_FILE)) end) if not ok or type(config)~="table" then
	warn("[Config] Settings file is damaged, using the defaults") return end for _,key in ipairs(TOGGLES) do if type(config[key])=="boolean" then S[key]=config[key] end end
	if not webhook then S.discord,S.server=false,false end if table.find(PATTERN_ORDER,config.pattern) then S.pattern=config.pattern end
	--Older versions saved these names.
	local choice=({["Soul Stage IV"]="stage",["Soul Gain +1"]="MerchantSoulFlatBuff",["Soul Gain buff"]="MerchantSoulBuff",["Nothing (alert only)"]="nothing"})[config.buy] or config.buy
	if choice~=nil then S.buy=table.find(buyChoices(),choice) and choice or "nothing" end S.tab=config.tab if type(config.minutes)=="number" then S.minutes=math.clamp(math.floor(config.minutes),1,60) end
	if type(config.sight)=="number" then S.sight=math.clamp(math.floor(config.sight),100,2000) end
	if table.find(S.angles,config.angle) then S.angle=config.angle end if type(config.viewFar)=="number" then S.viewFar=math.clamp(math.floor(config.viewFar),20,400) end
	if type(config.key)=="string" and pcall(function() return Enum.KeyCode[config.key] end) then S.key=config.key end
	--Size and position are kept on screen, in case the game window is smaller now. The library limits the size itself.
	local screen=workspace.CurrentCamera.ViewportSize if type(config.width)=="number" and type(config.height)=="number" then S.w,S.h=config.width,config.height end
	if type(config.x)=="number" and type(config.y)=="number" then S.x=math.clamp(config.x,0,math.max(screen.X-S.w,0)) S.y=math.clamp(config.y,0,math.max(screen.Y-100,0)) end end
loadConfig()
--## GUI
--Made with Obsidian (docs.mspaint.cc/obsidian). S is the truth: elements write to S when used, and refresh() copies S back to them.
local Window=Lib:CreateWindow({Title="Soul Collector",Footer=S.status,Icon="gem",Size=UDim2.fromOffset(S.w,S.h),Center=S.x==nil,
	Position=UDim2.fromOffset(S.x or 6,S.y or 6),ToggleKeybind=Enum.KeyCode.RightControl,ShowCustomCursor=false,NotifySide="Right"})
S.lib,S.window=Lib,Window
local tab,ui={},{}
tab.Training=Window:AddTab("Training","dumbbell")
tab.Orbs=Window:AddTab("Orbs","gem")
tab.Races=Window:AddTab("Races","dices")
S.playersPage,tab.Players=Window:AddCustomTab("Players","users")
tab.Camera=Window:AddTab("Camera","video")
tab.Discord=Window:AddTab("Discord","bell")
tab.Settings=Window:AddTab("Settings","settings")
if tab[S.tab] then tab[S.tab]:Show() end
--Keeps a label readable at any window size: it wraps, and shrinks only when a single word is wider than the label. resized(height) runs after each fit.
local function fitText(label,resized) local base,busy,again=label.TextSize,false,false label.TextWrapped=true
	local function measure() local width=math.floor(label.AbsoluteSize.X/Lib.DPIScale)-1 if width<10 then return end local longest=1
	for word in label.Text:gmatch("%S+") do longest=math.max(longest,(Lib:GetTextBounds(word,label.FontFace,base))) end
	label.TextSize=math.clamp(math.floor(base*width/longest),8,base) local _,height=Lib:GetTextBounds(label.Text,label.FontFace,label.TextSize,width) resized(height) end
	--Measuring waits, so a change that arrives meanwhile is handled right after.
	local function fit() if busy then again=true return end busy=true repeat again=false pcall(measure) until not again or Lib.Unloaded busy=false end
	label:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit) task.spawn(fit) end
--A titled box on a tab. side: "Left" or "Right". The library doesn't make room for a longer title by itself.
local function group(page,side,name,icon) local box=page["Add"..side.."Groupbox"](page,name,icon) for _,label in ipairs(box.Holder:GetDescendants()) do
	if label:IsA("TextLabel") and label.Text==name then fitText(label,function() end) label:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
	task.defer(function() if not Lib.Unloaded then box:Resize(true) end end) end) break end end return box end
--A switch for S[key]. extra: more options for the library.
local function toggle(box,key,text,tip,extra) local info={Text=text,Tooltip=tip,Default=S[key],Callback=function(on) if S[key]==on then return end S[key]=on
	if key=="auto" and not on and S.busy then S.stop=true end S.save() end} for k,v in pairs(extra or {}) do info[k]=v end local new=box:AddToggle(key,info) ui[key]=new
	--The library gives a switch one line of text, so taller text needs a taller row, with the switch in the middle.
	for _,part in ipairs(new.Holder:GetChildren()) do if part:IsA("Frame") then part.AnchorPoint,part.Position=Vector2.new(1,0.5),UDim2.fromScale(1,0.5) end end
	fitText(new.TextLabel,function(height) new.Holder.Size=UDim2.new(1,0,0,math.max(18,height+2)) end) end
local function setText(label,text) if label.Text~=text then label:SetText(text) end end
do local box=group(tab.Training,"Left","Stats to train","dumbbell")
	toggle(box,"bt","Body Toughness","Trains in the best zone that can't kill you.")
	toggle(box,"train","Death training","Trains Body Toughness in the fastest zone for you, even one that kills you, and comes back each time.")
	toggle(box,"fs","Fist Strength","Trains in the best zone for your level.")
	toggle(box,"ps","Psychic Power","Trains in the best zone for your level.")
	toggle(box,"ms","Movement Speed","Runs in small circles with your heaviest weight while training the others. Zones without a floor don't count, so then it takes turns on the ground.")
	toggle(box,"jf","Jump Force","Jumps or falls with your heaviest weight while training the others.")
	box:AddSlider("minutes",{Text="Time per stat",Default=S.minutes,Min=1,Max=60,Rounding=0,Suffix=" min",Tooltip="Each zone stat gets this long before moving to the next one.",
	Callback=function(n) if S.minutes==n then return end S.minutes=n S.changedAt=os.clock() end})
	toggle(box,"afk","AFK move every 15 minutes","Teleports about 100 studs, staying in the same training zone.")
	box=group(tab.Training,"Right","Progress","trending-up") ui.zone=box:AddLabel("",true) ui.gains=box:AddLabel("",true) ui.deaths=box:AddLabel("",true) ui.move=box:AddLabel("",true)
	box=group(tab.Training,"Right","Respawning","heart")
	toggle(box,"respawn","Auto respawn","Checks every 10 seconds and respawns you if you're dead.")
	toggle(box,"invisible","Invisible on respawn","Uses the Invisibility skill each time you respawn.") end
do local box=group(tab.Orbs,"Left","Collecting","magnet")
	toggle(box,"auto","Auto collect","Collects every orb, waits 15 to 45 seconds, then goes again.")
	ui.pattern=box:AddDropdown("pattern",{Text="Pattern",Values=table.clone(PATTERN_ORDER),Default=S.pattern,Tooltip="The order orbs are taken in, and the wait after each one.",
	FormatValue=function(name) local info=PATTERNS[name] return ("%s (%s)"):format(name,info and info.label or "timers vary") end,
	Callback=function(name) if not name or S.pattern==name then return end S.pattern=name S.save() end})
	ui.once=box:AddButton({Text="Collect once",Func=function() if S.busy then S.auto,S.stop=false,true S.save() else S.once=true end end})
	box=group(tab.Orbs,"Left","Flags","flag") ui.flags=box:AddLabel("",true)
	toggle(box,"fort","Capture the Fort","Takes it whenever someone else has it, from the closed room under the flag, then comes back.")
	toggle(box,"soulFlag","Capture the Soul flag","Takes it whenever someone else has it, then comes back.") toggle(box,"tpmFlag","Capture the TPM flag","Takes it whenever someone else has it, then comes back.")
	toggle(box,"clearOnly","Only when unguarded","On: waits while someone strong enough to hurt you is near the flag, or anyone can see it. Off: goes anyway and dodges, even while seen.")
	toggle(box,"under","Hide underground","Captures and dodges from inside the ground, where nobody sees you and F can't reach you. R goes through the ground, so keep dodging on.")
	toggle(box,"dodge","Dodge energy balls (R)","While capturing or training: teleports out of the path of R attacks that would hit you, then goes back. Not used in death training.")
	ui.orbs=group(tab.Orbs,"Left","On the map","map") ui.total=ui.orbs:AddLabel("",true)
	box=group(tab.Orbs,"Right","Merchant","store") ui.merchant=box:AddLabel("Away",true)
	toggle(box,"watch","Watch merchant","Alerts you when the merchant appears and buys what's picked below, going on with the next level while you can afford it.")
	ui.buy=box:AddDropdown("buy",{Text="Buy",Values=buyChoices(),Default=S.buy,Tooltip="Bought by itself when the merchant is here and you have enough Souls. The list and prices come from the game.",
	FormatListValue=function(choice) return buyLabel(choice) end,FormatDisplayValue=function(choice) return buyLabel(choice,true) end,
	Callback=function(choice) if not choice or S.buy==choice then return end S.buy,S.note,S.tries,S.retryAt=choice,nil,0,0 S.save() end}) ui.price=box:AddLabel("",true)
	box=group(tab.Orbs,"Right","Overseer","skull") ui.bossState=box:AddLabel("",true)
	toggle(box,"boss","Kill Overseer","Teleports to the Overseer whenever it's alive, kills it from a distance with Bullet Punch and comes back. It returns 90 minutes after each kill.") ui.bossPlan=box:AddLabel("",true) end
do local box=group(tab.Races,"Left","Rolling","dices")
	toggle(box,"races","Roll races","Spends your Roll Tokens on race rolls as they come in. If the game's own auto roll is on, that goes first.") ui.rolls=box:AddLabel("",true)
	ui.raceList=group(tab.Races,"Right","Your races","users"):AddLabel("",true) end
do local box=group(tab.Camera,"Left","Camera","video")
	ui.view=box:AddDropdown("view",{Text="Watch",Values=S.views(),Default=S.view,Tooltip="Moves only the camera. Your movement keys still move your character.",FormatListValue=S.viewName,FormatDisplayValue=S.viewName,
	Callback=function(id) if id then S.watchView(id) end end})
	ui.angle=box:AddDropdown("angle",{Text="Angle",Values=S.angles,Default=S.angle,Tooltip="Free look: drag with the right mouse button to turn, scroll to zoom.",FormatValue=S.angleName,
	Callback=function(id) if not id or S.angle==id then return end S.angle=id S.save() end})
	box:AddSlider("viewFar",{Text="Distance",Default=S.viewFar,Min=20,Max=400,Rounding=0,Suffix=" studs",Tooltip="For Circling and From above. With Free look, scroll instead.",
	Callback=function(n) if S.viewFar==n then return end S.viewFar=n S.changedAt=os.clock() end})
	box:AddButton({Text="Next view",Func=function() local list=S.views() S.watchView(list[(table.find(list,S.view) or 1)%#list+1]) end}) box:AddButton({Text="Back to yourself",Func=function() S.watchView("you") end})
	ui.viewInfo=group(tab.Camera,"Right","What's there","eye"):AddLabel("",true) end
do local box=group(tab.Discord,"Left","Discord","bell") local extra={Disabled=not webhook,DisabledTooltip="No webhook found in "..WEBHOOK_FILE}
	toggle(box,"discord","Merchant alerts","Sends a message when the merchant appears or leaves, or something is bought. Works even with Watch merchant off.",extra)
	toggle(box,"server","Server monitor","Keeps one message up to date with the server, and alerts you when a flag changes hands.",extra)
	if not webhook then box:AddLabel("Put your webhook link in "..WEBHOOK_FILE.." in the executor's workspace folder, then run the script again.",true) end end
do local box=group(tab.Settings,"Left","Window","settings") box:AddLabel("Settings of "..lp.Name,true)
	box:AddLabel("Shows or hides the window:",true) box:AddLabel("Key"):AddKeyPicker("MenuKeybind",{Default=S.key,NoUI=true,Text="Show or hide the window"}) local picker=Lib.Options.MenuKeybind
	Lib.ToggleKeybind=picker picker:OnChanged(function() if S.key~=picker.Value then S.key=picker.Value S.save() end end)
	box:AddButton({Text="Close script",Risky=true,DoubleClick=true,Tooltip="Stops everything and brings you back. Click twice.",Func=function() S.close() end})
	box=group(tab.Settings,"Right","Teleporting","eye")
	toggle(box,"careful","Don't teleport while seen","Pauses every teleport while another player could see you or the place you're going to. Being invisible only hides you from players with less Psychic Power than you.")
	box:AddSlider("sight",{Text="Sight distance",Default=S.sight,Min=100,Max=2000,Rounding=0,Suffix=" studs",Tooltip="Players farther away than this don't count.",
	Callback=function(n) if S.sight==n then return end S.sight=n S.changedAt=os.clock() end})
	end
--One line per kind of orb, added when that kind is first seen.
local rows={}
local function row(name) rows[name]=rows[name] or ui.orbs:AddLabel("",true) return rows[name] end
row("SoulOrb")
row("RareSoulOrb")
--Every player's stats as a card, strongest first. A wider window fits more columns.
local updatePlayers
do local CELL_W,CELL_H,TOP=165,18,48 local scheme=Lib.Scheme
	local function new(class,props,parent) local o=Instance.new(class) for k,v in pairs(props) do o[k]=v end o.Parent=parent return o end
	local function label(props,parent) local base={BackgroundTransparency=1,FontFace=scheme.Font,TextSize=13,TextColor3=scheme.FontColor,TextXAlignment=Enum.TextXAlignment.Left,
	TextTruncate=Enum.TextTruncate.AtEnd} for k,v in pairs(props) do base[k]=v end return new("TextLabel",base,parent) end
	local big=S.big local function plain(n) return tostring(math.floor(n)) end local STATS={
	{"Total","TotalPower",big},{"Body","BodyToughness",big},{"Fist","FistStrength",big},{"Psychic","PsychicPower",big},
	{"Speed","MovementSpeed",big},{"Jump","JumpForce",big},{"Souls","Souls",big},{"Soul stage","SoulStage",plain},{"Tokens","Tokens",big},{"Tokens/min","TPM",big},
	--The last number is the name's share of the width: squad and fusion names are longer than numbers.
	{"Squad",function(p) local gang=p:GetAttribute("Gang") return type(gang)=="string" and gang~="" and gang or "None" end,tostring,0.3},
	{"Rank","Rank",plain},{"Fusion","FusionTier",function(n) local tier=okFusion and FusionData[n] return tier and tier.Name and tostring(tier.Name) or plain(n) end,0.25},
	{"Kills",function(p) return (p:GetAttribute("HeroKills") or 0)+(p:GetAttribute("VillainKills") or 0)+(p:GetAttribute("InnocentKills") or 0)
	end,plain},{"Survived","SurviveTime",duration},{"Played","Playtime",duration},}
	local page=new("ScrollingFrame",{Name="Cards",Position=UDim2.fromOffset(6,52),Size=UDim2.new(1,-12,1,-58),BackgroundTransparency=1,BorderSizePixel=0,CanvasSize=UDim2.new(),
	AutomaticCanvasSize=Enum.AutomaticSize.Y,ScrollingDirection=Enum.ScrollingDirection.Y,ScrollBarThickness=4,ScrollBarImageColor3=scheme.OutlineColor,
	VerticalScrollBarInset=Enum.ScrollBarInset.ScrollBar},S.playersPage) new("UIListLayout",{SortOrder=Enum.SortOrder.LayoutOrder,Padding=UDim.new(0,6)},page)
	--The switch for the tags. The library's own switches only fit its normal tabs, so this one has the same Value and SetValue.
	local bar=new("TextButton",{Name="ShowOnScreen",Text="",AutoButtonColor=false,Position=UDim2.fromOffset(7,6),Size=UDim2.new(1,-16,0,40),BackgroundColor3=scheme.MainColor,BorderSizePixel=0},S.playersPage)
	new("UICorner",{CornerRadius=UDim.new(0,Lib.CornerRadius)},bar) local edge=new("UIStroke",{Color=scheme.OutlineColor},bar)
	label({Position=UDim2.fromOffset(10,3),Size=UDim2.new(1,-60,0,18),TextSize=14,Text="Show players through walls"},bar)
	label({Position=UDim2.fromOffset(10,20),Size=UDim2.new(1,-60,0,16),TextSize=12,TextTransparency=0.4,Text="Red: stronger, green: weaker, purple: squad"},bar)
	local state=label({Position=UDim2.new(1,-50,0,0),Size=UDim2.new(0,40,1,0),TextSize=14,TextXAlignment=Enum.TextXAlignment.Right},bar)
	ui.esp={SetValue=function(self,value) self.Value=value state.Text,state.TextColor3=value and "On" or "Off",value and scheme.AccentColor or scheme.FontColor
	edge.Color=value and scheme.AccentColor or scheme.OutlineColor end} ui.esp:SetValue(S.esp)
	bar.MouseButton1Click:Connect(function() S.esp=not S.esp ui.esp:SetValue(S.esp) S.save() end)
	--Room for the card outlines, which would be cut off at the edge.
	new("UIPadding",{PaddingTop=UDim.new(0,1),PaddingBottom=UDim.new(0,1),PaddingLeft=UDim.new(0,1),PaddingRight=UDim.new(0,3)},page)
	local cards,columns={},0 local function arrange(card)
	for i,cell in ipairs(card.cells) do cell.Position=UDim2.new((i-1)%columns/columns,0,0,TOP+math.floor((i-1)/columns)*CELL_H) cell.Size=UDim2.new(1/columns,-10,0,CELL_H)
	end card.frame.Size=UDim2.new(1,0,0,TOP+math.ceil(#STATS/columns)*CELL_H+8) end local function reflow() local fit=math.max(1,math.floor((page.AbsoluteSize.X-18)/CELL_W))
	if fit==columns then return end columns=fit for _,card in pairs(cards) do arrange(card) end end page:GetPropertyChangedSignal("AbsoluteSize"):Connect(reflow) reflow()
	local function addCard(p) local card={cells={},values={}} card.frame=new("Frame",{Name=p.Name,BackgroundColor3=scheme.BackgroundColor,BorderSizePixel=0},page)
	new("UICorner",{CornerRadius=UDim.new(0,Lib.CornerRadius)},card.frame) new("UIStroke",{Color=p==lp and scheme.AccentColor or scheme.OutlineColor},card.frame)
	label({Position=UDim2.fromOffset(10,5),Size=UDim2.new(1,-120,0,20),TextSize=14,Text=(p.DisplayName==p.Name and p.Name or p.DisplayName.." @"..p.Name)
	..(p==lp and " (you)" or "")},card.frame) card.where=label({Position=UDim2.fromOffset(10,25),Size=UDim2.new(1,p==lp and -20 or -80,0,18),TextColor3=scheme.AccentColor},card.frame)
	--Moves the camera to this player, or back to you.
	if p~=lp then card.watch=new("TextButton",{Name="Watch",Text="Watch",Position=UDim2.new(1,-66,0,26),Size=UDim2.fromOffset(56,18),BackgroundColor3=scheme.MainColor,BorderSizePixel=0,FontFace=scheme.Font,TextSize=12,
	TextColor3=scheme.FontColor},card.frame) new("UICorner",{CornerRadius=UDim.new(0,Lib.CornerRadius)},card.watch) new("UIStroke",{Color=scheme.OutlineColor,ApplyStrokeMode=Enum.ApplyStrokeMode.Border},card.watch)
	card.watch.MouseButton1Click:Connect(function() S.watchView(S.view=="player:"..p.Name and "you" or "player:"..p.Name) end) end card.state=label({Position=UDim2.new(1,-110,0,5),Size=UDim2.fromOffset(100,20),
	TextTransparency=0.4,TextXAlignment=Enum.TextXAlignment.Right},card.frame) local grid=new("Frame",{Name="Stats",Position=UDim2.fromOffset(10,0),
	Size=UDim2.new(1,-10,1,0),BackgroundTransparency=1},card.frame) for i,stat in ipairs(STATS) do local cell=new("Frame",{Name=stat[1],BackgroundTransparency=1},grid)
	local share=stat[4] or 0.5 label({Size=UDim2.fromScale(share,1),TextTransparency=0.4,Text=stat[1]},cell) card.cells[i]=cell
	card.values[i]=label({Position=UDim2.fromScale(share,0),Size=UDim2.fromScale(1-share,1),TextXAlignment=Enum.TextXAlignment.Right},cell) end arrange(card)
	return card end local updatedAt=-math.huge function updatePlayers() for p,card in pairs(cards) do if p.Parent~=Players then card.frame:Destroy() cards[p]=nil end end
	if not Lib.Toggled or S.tab~="Players" or os.clock()-updatedAt<0.5 then return end updatedAt=os.clock() local list=Players:GetPlayers() table.sort(list,function(a,b)
	local x,y=tonumber(a:GetAttribute("TotalPower")) or 0,tonumber(b:GetAttribute("TotalPower")) or 0 if x~=y then return x>y end return a.Name<b.Name end)
	for order,p in ipairs(list) do local card=cards[p] or addCard(p) cards[p]=card card.frame.LayoutOrder=order card.where.Text=S.whereIs(p) if card.watch then local on=S.view=="player:"..p.Name card.watch.Text,card.watch.TextColor3=on and "Stop" or "Watch",on and scheme.AccentColor or scheme.FontColor end local stats=p:FindFirstChild("leaderstats")
	local state=stats and stats:FindFirstChild("Status") card.state.Text=state and tostring(state.Value) or "" for i,stat in ipairs(STATS) do local read=stat[2]
	local n=type(read)=="function" and read(p) or type(read)=="string" and tonumber(p:GetAttribute(read)) card.values[i].Text=n and stat[3](n) or "-" end end end end
--Also runs when something else unloads the library.
function S.close() if S.dead then return end S.dead,S.auto,S.once,S.stop,S.closedAt=true,false,false,true,os.clock() S.trainOff() if not Lib.Unloaded then Lib:Unload() end
	if env.SPTSSouls==S then env.SPTSSouls=nil end end
Lib:OnUnload(S.close)
--Moving, resizing and sliders are saved half a second after they stop.
for _,property in ipairs({"Position","Size"}) do Lib:GiveSignal(Window.MainFrame:GetPropertyChangedSignal(property):Connect(function() S.changedAt=os.clock() end)) end
local function refresh() for _,key in ipairs(TOGGLES) do if ui[key].Value~=S[key] then ui[key]:SetValue(S[key]) end end
	if ui.pattern.Value~=S.pattern then ui.pattern:SetValue(S.pattern) end
	if ui.angle.Value~=S.angle then ui.angle:SetValue(S.angle) end local views=S.views() local key=table.concat(views,"\n") if S.viewList~=key then S.viewList=key ui.view:SetValues(views) end
	if ui.view.Value~=S.view and table.find(views,S.view) then ui.view:SetValue(S.view) end if S.tab=="Camera" then setText(ui.viewInfo,S.viewText()) end
	--Prices, levels and items change while playing, so the list is rebuilt when its text does.
	local choices,labels=buyChoices(),{} for i,choice in ipairs(choices) do labels[i]=buyLabel(choice) end local text=table.concat(labels,"\n")
	if S.buyText~=text then S.buyText=text ui.buy:SetValues(choices) end if ui.buy.Value~=S.buy and table.find(choices,S.buy) then ui.buy:SetValue(S.buy) end
	if Window.Footer~=S.status then Window.Footer=S.status Window:SetFooter(S.status) end
	local shown=Lib.ActiveTab and Lib.ActiveTab.Name if shown and shown~=S.tab then S.tab=shown S.save() end
	if S.changedAt and os.clock()-S.changedAt>0.5 then S.changedAt=nil local frame=Window.MainFrame local at,size,area=frame.Position,frame.Size,Lib.ScreenGui.AbsoluteSize
	S.x,S.y,S.w,S.h=at.X.Scale*area.X+at.X.Offset,at.Y.Scale*area.Y+at.Y.Offset,size.X.Offset,size.Y.Offset S.save() end
	local orbs,counts=getOrbs(),{} for _,orb in ipairs(orbs) do counts[orb.Name]=(counts[orb.Name] or 0)+1 row(orb.Name) end
	for name,line in pairs(rows) do setText(line,("%s: %d up, %d got"):format(kindName(name),counts[name] or 0,S.got[name] or 0)) end setText(ui.total,("%d orbs"):format(#orbs))
	setText(ui.rolls,S.rollText()) setText(ui.raceList,S.raceText())
	setText(ui.once,S.busy and "Stop and return" or "Collect once")
	local active=S.trainFrom~=nil setText(ui.zone,not active and "Not training" or S.zone and ("Zone: %s %s%s"):format(S.zone.kind,S.zone.name,S.zone.safe and "" or " (deadly)") or "On the ground")
	setText(ui.gains,active and gains("\n") or "-") setText(ui.deaths,("Deaths: %d"):format(S.deaths))
	setText(ui.move,"Next AFK move: "..(active and S.afk and (S.moveWaits and "when unseen" or ("%d min"):format(math.max(math.ceil((S.moveAt-os.clock())/60),0))) or "-")) updatePlayers()
	setText(ui.bossState,S.bossText()) setText(ui.bossPlan,S.bossPlan()) setText(ui.flags,S.flagText())
	trackMerchant() local state=S.note or (S.visit and "Here now" or S.leftAt and "Away, left "..S.ago(S.leftAt) or "Away")
	local item,why=shopItem(S.buy) local cost=item and itemPrice(item)
	if not S.note and item and level("Souls")<cost then state=("%s, need %s more Souls"):format(state,short(cost-level("Souls"))) end
	setText(ui.merchant,state) setText(ui.price,item and ("Next: %s, %s Souls"):format(itemName(item),short(cost)) or why) end
--## loops
task.spawn(function() local lastStatus,failed=-math.huge,false while not S.dead do local ok,err=pcall(function() checkFlags() if os.clock()-lastStatus>=STATUS_EVERY then
	lastStatus=os.clock() if S.server then S.statusOk=updateStatus() end cleanAlerts() end end) if not ok and not failed then failed=true
	warn("[Discord] Server monitor: "..tostring(err)) end task.wait(5) end end)
task.spawn(function() while not S.dead do local ok,err=pcall(refresh) if not ok and not S.dead then warn("[Souls] GUI: "..tostring(err)) end task.wait(0.2) end end)
task.spawn(function()
	--Let a replaced window finish bringing you back first.
	while previous and not previous.finished do task.wait(0.1) end S.hold=previous and previous.hold local wake,result=0,nil while not S.dead do local job=merchantJob()
	if not S.auto then wake=0 end if job then S.stop,S.busy=false,true local ok,err=pcall(runMerchant,job) S.busy,S.returning=false,false if not ok then S.tries=3
	warn("[Merchant] "..tostring(err)) end elseif S.trainFrom and not training() then S.stop,S.busy=false,true pcall(stopTraining) S.busy,S.returning,S.trainFrom=false,false,nil
	result=S.status
	elseif S.flagJob() then S.stop,S.busy=false,true local ok,err=pcall(S.runFlag,S.nextFlag) S.busy,S.returning=false,false if not ok then
	S.flagRetry[S.nextFlag.object]=os.clock()+300 warn("[Flags] "..tostring(err)) end result=S.status
	elseif S.bossJob() then S.stop,S.busy=false,true local ok,err=pcall(S.runBoss) S.busy,S.returning=false,false if not ok then S.bossRetry=os.clock()+600
	warn("[Overseer] "..tostring(err)) end result=S.status
	--A special orb appearing cuts the wait between sweeps short.
	elseif S.once or S.auto and (os.clock()>=wake or findSpecial()) and not (alive() and S.seenAt(root.Position)) then S.once,S.stop,S.busy=false,false,true local ok,err=pcall(sweep) S.busy,S.returning=false,false
	if not ok then S.auto=false S.status="Error, see console" warn("[Souls] "..tostring(err)) end result=S.status
	wake=os.clock()+rng:NextNumber(SWEEP_PAUSE[1],SWEEP_PAUSE[2]) elseif training() then local ok,err=pcall(trainStep) S.stepped=os.clock() if not ok then
	S.trainOff() S.status="Error, see console" warn("[Training] "..tostring(err)) end else if result then
	S.status=S.auto and ("%s, next in %ds"):format(result,math.max(math.ceil(wake-os.clock()),0)) or result end if S.hold then pcall(holdStep) end task.wait(0.1) end end
	--Closing the window mid-training must not leave you in a lethal zone.
	if S.trainFrom then S.stop=false pcall(stopTraining) end S.finished=true end)
--The tags follow players 10 times a second, and go away with the window.
task.spawn(function() local failed=false while true do local ok,err=pcall(S.espStep) if not ok and not failed then failed=true warn("[Players] "..tostring(err)) end
	if S.dead then break end task.wait(0.1) end end)
--Rolling races doesn't move the player, so it runs beside everything else.
task.spawn(function() local failed=false while not S.dead do local ok,err=pcall(S.rollStep) if not ok and not failed then failed=true warn("[Races] "..tostring(err)) end task.wait(0.2) end end)
--Every 10 seconds: if you're dead, respawn you.
task.spawn(function() while not S.dead do local t=os.clock() while os.clock()-t<ALIVE_CHECK and not S.dead do task.wait(0.5) end
	if not S.dead and S.respawn and not training() and isDead(lp.Character) then local ok=respawn()
	print("[Respawn] "..(ok and "You were dead, respawned you" or "Respawn failed, trying again")) end end end)
