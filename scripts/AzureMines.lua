-- End's Utility for Azure Mines (Potassium), COMPACT copy. Same code as EndsAMUtility.lua, which has the line breaks and all the comments.
-- RightShift shows/hides the window. X unloads everything.
-- FIND: grep "--##" for sections, "function name" for code.
-- NAMES: RS ReplicatedStorage, UIS UserInputService, Win window frame, props properties, opts options, char character, hum humanoid,
--  pos position, conn connection.
-- GAME: ores are parts directly in workspace.Mine. The pickaxe takes SetTarget(ore), then Activation(true/false). RS.MoveAllItems deposits.
local env=getgenv() if type(env.EndsAMUtilityUnload)=="function" then pcall(env.EndsAMUtilityUnload) end if not game:IsLoaded() then game.Loaded:Wait() end
local Players=game:GetService("Players") local Lighting=game:GetService("Lighting") local RS=game:GetService("ReplicatedStorage")
local RunService=game:GetService("RunService") local UIS=game:GetService("UserInputService") local StarterGui=game:GetService("StarterGui") local Plr=Players.LocalPlayer
--## Game check
--Set getgenv().EndsAMUtilityUIOnly = true to open the window in another game (for looking at the UI; the features will not work there)
local uiOnly=env.EndsAMUtilityUIOnly==true
local Mine=workspace:WaitForChild("Mine",10) local missing={} if not Mine then table.insert(missing,"workspace.Mine") end
for _,name in ipairs({"MoveAllItems","ToSurface"}) do if not RS:WaitForChild(name,3) then table.insert(missing,"ReplicatedStorage."..name) end end
if #missing>0 and not uiOnly then local message="This isn't Azure Mines (missing "..table.concat(missing,", ")..")" warn("[AM Utility] "..message) pcall(function() StarterGui:SetCore("SendNotification",{
	Title="End's AM Utility",Text=message,Duration=10,}) end) return end
--## State and helpers
local SURFACE=CFrame.new(310,4979,-152)
local ALERT_SOUND="rbxasset://sounds/electronicpingshort.wav"
local ORES={"Ambrosia","Amethyst","Antimatter","Azure","Baryte","Boomite","Coal","Copper","Constellatium","Darkmatter","Diamond","Dragonglass","Dragonstone","Emerald","Firecrystal","Frightstone","Frostarium","Garnet","Gold","Illuminunium","Iron",
	"Kappa","Mithril","Moonstone","Newtonium","Nightmarium","Opal","Painite","Platinum","Plutonium","Pumpkinite","Promethium","Rainbonite","Ruby","Sapphire","Silver","Serendibite","Sinistyte L","Sinistyte M","Sinistyte S","Stellarite",
	"Stone","Sulfur","Symmetrium","Topaz","Twitchite","Unobtainium","Uranium",}
local alive=true local connections={} local originalGravity=workspace.Gravity
local state={ore=ORES[1],esp=false,farming=false,safeMode=true,deposit=false,raygun=false,noZombies=false,ghostCollect=false,fullBright=false,}
--Each loop remembers the number it started with, so switching a toggle off and on quickly can never leave two copies running
local runId={}
local function newRun(key) runId[key]=(runId[key] or 0)+1 return runId[key] end local function isCurrent(key,id) return alive and state[key] and runId[key]==id end
local function connect(signal,fn) local conn=signal:Connect(fn) table.insert(connections,conn) return conn end
local function getRoot() local char=Plr.Character local hum=char and char:FindFirstChildOfClass("Humanoid") if not hum or hum.Health<=0 then return nil end return char:FindFirstChild("HumanoidRootPart") end
local function findTool(name) local char=Plr.Character local backpack=Plr:FindFirstChildOfClass("Backpack") return (char and char:FindFirstChild(name)) or (backpack and backpack:FindFirstChild(name)) end
local function equipPickaxe() local pickaxe=findTool("Pickaxe") if not pickaxe or not Plr.Character then return nil end if pickaxe.Parent~=Plr.Character then pickaxe.Parent=Plr.Character
	task.wait(0.1) end local pickaxeScript=pickaxe:FindFirstChild("PickaxeScript") if pickaxeScript then pickaxeScript.Disabled=true end return pickaxe end
local noclipConnection
local function setNoclip(enabled) if noclipConnection then noclipConnection:Disconnect() noclipConnection=nil end if enabled then noclipConnection=RunService.Stepped:Connect(function()
	local char=Plr.Character if not char then return end for _,part in ipairs(char:GetDescendants()) do if part:IsA("BasePart") and part.CanCollide then part.CanCollide=false end end end) end end
local function restoreCharacter() setNoclip(false) workspace.Gravity=originalGravity local root=Plr.Character and Plr.Character:FindFirstChild("HumanoidRootPart") if root then
	root.Anchored=false end local pickaxe=findTool("Pickaxe") local pickaxeScript=pickaxe and pickaxe:FindFirstChild("PickaxeScript") if pickaxeScript then pickaxeScript.Disabled=false end end
--## UI
local COLORS={window=Color3.fromRGB(25,27,33),panel=Color3.fromRGB(35,38,46),control=Color3.fromRGB(46,50,60),accent=Color3.fromRGB(64,140,255),text=Color3.fromRGB(235,238,245),
	muted=Color3.fromRGB(150,156,170),}
local function create(className,props,parent) local instance=Instance.new(className) for key,value in pairs(props) do instance[key]=value end if instance:IsA("GuiObject") then
	instance.BorderSizePixel=0 end instance.Parent=parent return instance end
local function round(parent,radius) create("UICorner",{CornerRadius=UDim.new(0,radius or 6)},parent) end
local Gui=create("ScreenGui",{Name="EndsAMUtility",ResetOnSpawn=false,ZIndexBehavior=Enum.ZIndexBehavior.Sibling,DisplayOrder=100,},gethui and gethui() or Plr:WaitForChild("PlayerGui"))
local Win=create("Frame",{Size=UDim2.fromOffset(440,340),Position=UDim2.new(0.5,-220,0.5,-170),BackgroundColor3=COLORS.window,Active=true,},Gui)
round(Win,8) local TitleBar=create("Frame",{Size=UDim2.new(1,0,0,36),BackgroundTransparency=1,Active=true,},Win)
create("TextLabel",{Text="End's Azure Mines Utility",Size=UDim2.new(1,-60,1,0),Position=UDim2.fromOffset(12,0),BackgroundTransparency=1,TextColor3=COLORS.text,TextXAlignment=Enum.TextXAlignment.Left,
	Font=Enum.Font.GothamBold,TextSize=14,},TitleBar)
local CloseButton=create("TextButton",{Text="X",Size=UDim2.fromOffset(28,24),Position=UDim2.new(1,-36,0,6),BackgroundColor3=COLORS.control,TextColor3=COLORS.text,Font=Enum.Font.GothamBold,
	TextSize=13,},TitleBar)
round(CloseButton)
local TabBar=create("Frame",{Size=UDim2.new(1,-24,0,28),Position=UDim2.fromOffset(12,38),BackgroundTransparency=1,},Win)
create("UIListLayout",{FillDirection=Enum.FillDirection.Horizontal,Padding=UDim.new(0,6),SortOrder=Enum.SortOrder.LayoutOrder,},TabBar)
--Dragging
do local dragStart,startPosition connect(TitleBar.InputBegan,function(input) if input.UserInputType==Enum.UserInputType.MouseButton1 or input.UserInputType==Enum.UserInputType.Touch then
	dragStart,startPosition=input.Position,Win.Position end end) connect(UIS.InputChanged,function(input) if dragStart and (input.UserInputType==Enum.UserInputType.MouseMovement or input.UserInputType==Enum.UserInputType.Touch) then
	local delta=input.Position-dragStart Win.Position=UDim2.new(startPosition.X.Scale,startPosition.X.Offset+delta.X,startPosition.Y.Scale,startPosition.Y.Offset+delta.Y) end end)
	connect(UIS.InputEnded,function(input) if input.UserInputType==Enum.UserInputType.MouseButton1 or input.UserInputType==Enum.UserInputType.Touch then dragStart=nil end end)
	connect(UIS.InputBegan,function(input,processed) if not processed and input.KeyCode==Enum.KeyCode.RightShift then Win.Visible=not Win.Visible end end) end
local NoticeHolder=create("Frame",{Size=UDim2.new(0,280,1,-24),Position=UDim2.new(1,-292,0,12),BackgroundTransparency=1,},Gui)
create("UIListLayout",{VerticalAlignment=Enum.VerticalAlignment.Bottom,Padding=UDim.new(0,8),},NoticeHolder)
local function notify(title,content,duration) if not alive then return end local card=create("Frame",{Size=UDim2.new(1,0,0,58),BackgroundColor3=COLORS.panel,},NoticeHolder)
	round(card) create("TextLabel",{Text=title,Size=UDim2.new(1,-20,0,20),Position=UDim2.fromOffset(10,6),BackgroundTransparency=1,TextColor3=COLORS.text,TextXAlignment=Enum.TextXAlignment.Left,
	Font=Enum.Font.GothamBold,TextSize=13,},card) create("TextLabel",{Text=content,Size=UDim2.new(1,-20,0,26),Position=UDim2.fromOffset(10,27),BackgroundTransparency=1,TextColor3=COLORS.muted,
	TextXAlignment=Enum.TextXAlignment.Left,TextYAlignment=Enum.TextYAlignment.Top,TextWrapped=true,Font=Enum.Font.Gotham,TextSize=12,},card) task.delay(duration or 5,function()
	card:Destroy() end) end
local tabs={}
local function makeTab(name) local button=create("TextButton",{Text=name,Size=UDim2.fromOffset(90,28),BackgroundColor3=COLORS.panel,TextColor3=COLORS.text,Font=Enum.Font.GothamSemibold,
	TextSize=13,LayoutOrder=#tabs+1,},TabBar) round(button) local page=create("ScrollingFrame",{Size=UDim2.new(1,-24,1,-84),Position=UDim2.fromOffset(12,74),BackgroundTransparency=1,
	ScrollBarThickness=4,CanvasSize=UDim2.new(),AutomaticCanvasSize=Enum.AutomaticSize.Y,Visible=false,},Win) create("UIListLayout",{Padding=UDim.new(0,6),SortOrder=Enum.SortOrder.LayoutOrder,},page)
	local tab={button=button,page=page,order=0} table.insert(tabs,tab) function tab:Select() for _,other in ipairs(tabs) do other.page.Visible=other==self other.button.BackgroundColor3=other==self and COLORS.accent or COLORS.panel end end
	connect(button.MouseButton1Click,function() tab:Select() end) local function row(text) tab.order=tab.order+1 local item=create("TextButton",{Text="",AutoButtonColor=false,
	Size=UDim2.new(1,-8,0,36),BackgroundColor3=COLORS.panel,LayoutOrder=tab.order,},page) round(item) local label=create("TextLabel",{Text=text,Size=UDim2.new(1,-74,1,0),Position=UDim2.fromOffset(12,0),
	BackgroundTransparency=1,TextColor3=COLORS.text,TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd,Font=Enum.Font.Gotham,TextSize=13,},item) return item,label end
	function tab:AddButton(opts) local item=row(opts.Name) connect(item.MouseButton1Click,function() task.spawn(opts.Callback) end) end function tab:AddToggle(opts) local item=row(opts.Name)
	local track=create("Frame",{Size=UDim2.fromOffset(38,20),Position=UDim2.new(1,-50,0.5,-10),BackgroundColor3=COLORS.control,},item) round(track,10) local knob=create("Frame",{
	Size=UDim2.fromOffset(16,16),Position=UDim2.fromOffset(2,2),BackgroundColor3=COLORS.text,},track) round(knob,8) local toggle={Value=false} function toggle:Set(value) self.Value=value
	track.BackgroundColor3=value and COLORS.accent or COLORS.control knob.Position=UDim2.fromOffset(value and 20 or 2,2) task.spawn(opts.Callback,value) end connect(item.MouseButton1Click,function()
	toggle:Set(not toggle.Value) end) toggle:Set(opts.Default==true) return toggle end function tab:AddDropdown(opts) local item,label=row("") create("TextLabel",{Text="v",Size=UDim2.fromOffset(20,36),
	Position=UDim2.new(1,-32,0,0),BackgroundTransparency=1,TextColor3=COLORS.muted,Font=Enum.Font.GothamBold,TextSize=13,},item) tab.order=tab.order+1 local list=create("ScrollingFrame",{
	Size=UDim2.new(1,-8,0,140),BackgroundColor3=COLORS.panel,ScrollBarThickness=4,CanvasSize=UDim2.new(),AutomaticCanvasSize=Enum.AutomaticSize.Y,LayoutOrder=tab.order,Visible=false,},page)
	round(list) create("UIListLayout",{SortOrder=Enum.SortOrder.LayoutOrder},list) local function choose(value) label.Text=opts.Name..": "..value list.Visible=false task.spawn(opts.Callback,value) end
	for index,value in ipairs(opts.Options) do local option=create("TextButton",{Text=value,Size=UDim2.new(1,0,0,26),BackgroundTransparency=1,TextColor3=COLORS.text,Font=Enum.Font.Gotham,
	TextSize=13,LayoutOrder=index,},list) connect(option.MouseButton1Click,function() choose(value) end) end connect(item.MouseButton1Click,function() list.Visible=not list.Visible end)
	choose(opts.Default) end return tab end
local Main=makeTab("Main") local Misc=makeTab("Misc") Main:Select()
--## Ore ESP
local function clearEsp() if not Mine then return end for _,ore in ipairs(Mine:GetChildren()) do for _,name in ipairs({"AMU_Box","AMU_Name"}) do local gui=ore:FindFirstChild(name)
	if gui then gui:Destroy() end end end end
local function addEsp(part) local color=Color3.fromRGB(255,80,60) local box=create("BillboardGui",{Name="AMU_Box",Size=UDim2.fromScale(1,1),AlwaysOnTop=true,},part) create("Frame",{
	Size=UDim2.fromScale(1,1),BackgroundColor3=color,BackgroundTransparency=0.75,},box) local nameGui=create("BillboardGui",{Name="AMU_Name",Size=UDim2.fromScale(3,1.5),SizeOffset=Vector2.new(0,1),
	AlwaysOnTop=true,},part) create("TextLabel",{Text=part.Name,Size=UDim2.fromScale(1,1),BackgroundTransparency=1,TextColor3=color,TextTransparency=0.25,TextScaled=true,Font=Enum.Font.GothamSemibold,},nameGui) end
--## Mining
--The game puts parts under Terrain while the pickaxe is hitting something
local function isHitting(root) for _,part in ipairs(workspace.Terrain:GetChildren()) do if part:IsA("BasePart") and (part.Position-root.Position).Magnitude<=8 then return true end end return false end
--Mines one ore
local function mineOre(ore,shouldContinue) local root=getRoot() local pickaxe=root and equipPickaxe() if not pickaxe then return false end ore.CanCollide=false root.CFrame=ore.CFrame
	task.wait(0.1) root.Anchored=true if state.raygun then local raygun=findTool("RayGun") local gun=raygun and raygun:FindFirstChild("Gun") local func=gun and gun:FindFirstChild("Func")
	if func then local pos=ore.Position task.spawn(function() func:InvokeServer("Fire",{pos,661203044677.2754,pos-Vector3.new(0,4,0)}) end) end end pickaxe.SetTarget:InvokeServer(ore)
	task.wait(0.3) pickaxe.Activation:FireServer(true) local started=os.clock() local lastHit=started local ok=true while ore.Parent==Mine and shouldContinue() do if getRoot()~=root or pickaxe.Parent~=Plr.Character then
	ok=false break end root.CFrame=ore.CFrame if isHitting(root) then lastHit=os.clock() end if os.clock()-lastHit>5 or os.clock()-started>120 then break end task.wait(0.1) end
	if pickaxe.Parent then pickaxe.Activation:FireServer(false) end if root.Parent then root.Anchored=false end return ok end
local function playerNearby(pos) for _,player in ipairs(Players:GetPlayers()) do local head=player~=Plr and player.Character and player.Character:FindFirstChild("Head") if head and (pos-head.Position).Magnitude<=200 then return true end end return false end
--## Main tab
Main:AddDropdown({Name="Ore",Default=ORES[1],Options=ORES,Callback=function(value) state.ore=value clearEsp() end,})
Main:AddButton({Name="Teleport to Ore",Callback=function() local root=getRoot() local ore=Mine and Mine:FindFirstChild(state.ore) if root and ore and ore:IsA("BasePart") then
	ore.CanCollide=false root.CFrame=ore.CFrame else notify("Teleport","No "..state.ore.." is loaded in the mine right now.") end end,})
Main:AddToggle({Name="Ore ESP",Default=false,Callback=function(value) state.esp=value local id=newRun("esp") if not value then clearEsp() return end while isCurrent("esp",id) do
	for _,ore in ipairs(Mine and Mine:GetChildren() or {}) do if ore.Name==state.ore and ore:IsA("BasePart") and not ore:FindFirstChild("AMU_Box") then addEsp(ore) end end task.wait(1) end end,})
Main:AddToggle({Name="Autofarm SafeMode (skip ores near players)",Default=true,Callback=function(value) state.safeMode=value end,})
local farmToggle
farmToggle=Main:AddToggle({Name="Enable Autofarm",Default=false,Callback=function(value) local wasFarming=state.farming state.farming=value local id=newRun("farming") if not value then
	if wasFarming then restoreCharacter() end return end if not Mine then return end local function running() return isCurrent("farming",id) end workspace.Gravity=0 setNoclip(true)
	while running() do local root=getRoot() if not root then task.wait(1) continue end if not findTool("Pickaxe") then notify("Autofarm stopped","No pickaxe found.") farmToggle:Set(false) return end
	root.CFrame=SURFACE task.wait(0.6) for _,ore in ipairs(Mine:GetChildren()) do if not running() then break end if ore.Name==state.ore and ore.Parent==Mine and ore:IsA("BasePart") and ore.Anchored
	and not (state.safeMode and playerNearby(ore.Position)) then local called,result=pcall(mineOre,ore,running) if not called then warn("[AM Utility] Autofarm error: "..tostring(result))
	notify("Autofarm stopped","The game rejected a step. See the console.") if running() then farmToggle:Set(false) end return end if result==false then break end local currentRoot=getRoot()
	if currentRoot and running() then currentRoot.CFrame=SURFACE end end end task.wait(0.1) end if not state.farming then restoreCharacter() end end,})
Main:AddToggle({Name="Auto Deposit",Default=false,Callback=function(value) state.deposit=value local id=newRun("deposit") while isCurrent("deposit",id) do local remote=RS:FindFirstChild("MoveAllItems")
	if not remote then notify("Auto Deposit","MoveAllItems doesn't exist in this game.") return end pcall(remote.InvokeServer,remote) task.wait(5) end end,})
--## Misc tab
local function isZombie(instance) return instance.Name=="Zombie" or instance.Name=="Zwambie" end
Misc:AddToggle({Name="No Zombies",Default=false,Callback=function(value) state.noZombies=value if value and Mine then for _,child in ipairs(Mine:GetChildren()) do if isZombie(child) then
	child:Destroy() end end end end,})
local savedLighting
local function setFullBright(enabled) if enabled and not savedLighting then savedLighting={properties={FogEnd=Lighting.FogEnd,FogStart=Lighting.FogStart,Brightness=Lighting.Brightness,
	ClockTime=Lighting.ClockTime,},effects={},atmosphere=Lighting:FindFirstChildOfClass("Atmosphere"),} for _,effect in ipairs(Lighting:GetChildren()) do if effect:IsA("PostEffect") then
	savedLighting.effects[effect]=effect.Enabled effect.Enabled=false end end if savedLighting.atmosphere then savedLighting.atmosphere.Parent=nil end elseif not enabled and savedLighting then
	for key,value in pairs(savedLighting.properties) do Lighting[key]=value end for effect,wasEnabled in pairs(savedLighting.effects) do effect.Enabled=wasEnabled end if savedLighting.atmosphere then
	savedLighting.atmosphere.Parent=Lighting end savedLighting=nil end end
Misc:AddToggle({Name="FullBright",Default=false,Callback=function(value) state.fullBright=value setFullBright(value) end,})
connect(RunService.RenderStepped,function() if state.fullBright then Lighting.FogStart=0 Lighting.FogEnd=100000 Lighting.Brightness=2 Lighting.ClockTime=13 end end)
local raygunToggle
raygunToggle=Misc:AddToggle({Name="Autofarm with Raygun [GAMEPASS NEEDED]",Default=false,Callback=function(value) state.raygun=value local id=newRun("raygun") while isCurrent("raygun",id) do
	local raygun=findTool("RayGun") local gun=raygun and raygun:FindFirstChild("Gun") local func=gun and gun:FindFirstChild("Func") if func then pcall(func.InvokeServer,func,"Reload")
	elseif getRoot() then notify("Raygun","You don't have the RayGun.") raygunToggle:Set(false) return end task.wait(3) end end,})
Misc:AddToggle({Name="GhostCollect Ambrosia (not with autofarm)",Default=false,Callback=function(value) state.ghostCollect=value end,})
--## Ambrosia alert and spawn handling
local function ambrosiaAlert() notify("OH MA GAWD","Ambrosia just spawned!",13) local sound=create("Sound",{SoundId=ALERT_SOUND,Volume=3.5,},Gui) sound:Play() task.delay(5,function()
	sound:Destroy() end) end
if Mine then if Mine:FindFirstChild("Ambrosia") then ambrosiaAlert() end connect(Mine.ChildAdded,function(child) task.wait(0.1) if not alive then return end if child.Name=="Ambrosia" then
	ambrosiaAlert() if state.ghostCollect and not state.farming and child:IsA("BasePart") then workspace.Gravity=0 local ok,err=pcall(mineOre,child,function() return alive and state.ghostCollect and not state.farming end)
	if not ok then warn("[AM Utility] GhostCollect error: "..tostring(err)) end if not state.farming then restoreCharacter() local toSurface=RS:FindFirstChild("ToSurface") if toSurface then
	pcall(toSurface.InvokeServer,toSurface) end end end elseif isZombie(child) and state.noZombies then child:Destroy() end end) end
--## Unload
local function unload() if not alive then return end alive=false local wasFarming=state.farming for key,value in pairs(state) do if type(value)=="boolean" then state[key]=false end end
	for _,conn in ipairs(connections) do conn:Disconnect() end if wasFarming then restoreCharacter() end setFullBright(false) clearEsp() Gui:Destroy() env.EndsAMUtilityUnload=nil end
env.EndsAMUtilityUnload=unload CloseButton.MouseButton1Click:Connect(unload) print("[AM Utility] Loaded"..(uiOnly and " (UI only)" or ""))
