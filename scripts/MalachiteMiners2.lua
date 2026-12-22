-- End's Utility for Malachite Miners 2 (Potassium), COMPACT copy. Same code as MalachiteMiners2Utility.lua,
-- which has the line breaks and all the comments: look there for the reason behind something.
-- FIND: grep "--##" for sections, "function name" for code (most small functions are one line).
-- NAMES: RS ReplicatedStorage, UIS UserInputService, Win window frame, CATS the "All"/"Any rare" categories, def definition,
--  pos position, char character, hum humanoid, go() keep going?, orePos ore position, toGrid world->game coords, toWorld back,
--  selVer goes up when the selection changes, reqLevel required level, rad radiation, conn connection, cur current.
-- RULES: Luau allows 200 locals in the main chunk and this is close, so put new things in a table (watch, finish, deep, checklist,
--  medkit, chests, mined, leveling). Booleans in `state` save themselves; other settings go in saveConfig. One worker
--  (workerStep) does all mining; it must call watch.wait(kind) whenever it has a reason not to mine.
-- GAME: X=worldX/6, Y=(30000-worldY)/6 (down is +), Z=worldZ/6. Blocks are workspace.Mine.<chunk>.<ore>, loaded only near the
--  player. RS.MineConditions counts up to 250000, then the mine resets. A broken block shows up in workspace named after the UserId.
--  Teleporting/Full/Radiation/Level/Pinned are under the player. Barrier blocks take Strength seconds. Layer blocks fill one Y level.
--  Optimal depth = 100 + 300 * the level of "Data" in the player's base; standing deeper than that cuts mining power to a quarter.
local env=getgenv() if type(env.EndsMM2UtilityUnload)=="function" then pcall(env.EndsMM2UtilityUnload) end if not game:IsLoaded() then game.Loaded:Wait() end
local Players=game:GetService("Players") local Lighting=game:GetService("Lighting") local RS=game:GetService("ReplicatedStorage") local RunS=game:GetService("RunService")
local UIS=game:GetService("UserInputService") local StarterGui=game:GetService("StarterGui") local Http=game:GetService("HttpService") local Plr=Players.LocalPlayer
if game.GameId~=4052564609 then warn("[MM2 Utility] This script only works in Malachite Miners 2.") pcall(function() StarterGui:SetCore("SendNotification",{Title="End's MM2 Utility",
	Text="This script only works in Malachite Miners 2.",Duration=10,}) end) return end
local Mine=workspace:WaitForChild("Mine") local Ores=RS:WaitForChild("Ores")
--## State and helpers
local ALERT_SOUND="rbxasset://sounds/electronicpingshort.wav"
local ANY_RARE="Any rare ore" local ALL_EVENT="All event ores" local ALL_CRYSTAL="All crystal ores" local ALL_CRATES="All crates"
local CATS={ANY_RARE,ALL_EVENT,ALL_CRYSTAL,ALL_CRATES}
--These are only collected where they are already uncovered; no tunnels are dug for them
local UNCOVERED_ONLY={[ALL_EVENT]=true,[ALL_CRYSTAL]=true,[ALL_CRATES]=true}
local ALL_ORES="All ores" local FILLER={Stone=true,Cloud=true} local HOVER=Vector3.new(0,8,0) local SAFE_DISTANCE=200 local ESP_LIMIT=1000 local alive=true
local connections={}
--What was saved last time
local CONFIG_FILE="EndsMM2Utility.json"
local config={}
pcall(function() if isfile(CONFIG_FILE) then local data=Http:JSONDecode(readfile(CONFIG_FILE)) config=type(data)=="table" and data or {} end end)
local function saved(key,default) if type(config[key])==type(default) then return config[key] end return default end
local state={ores={},espOres={},needed={},leveling=saved("leveling",false),checklist=saved("checklist",false),esp=saved("esp",false),espFiller=saved("espFiller",false),farming=saved("farming",false),
	dig=saved("dig",true),digAlongX=saved("digAlongX",false),safeMode=saved("safeMode",true),deposit=saved("deposit",false),medkit=saved("medkit",true),unstuck=saved("unstuck",true),
	finish=saved("finish",true),chests=saved("chests",true),autoRare=saved("autoRare",false),noZombies=saved("noZombies",false),fullBright=saved("fullBright",false),}
--Each loop remembers the number it started with, so switching a toggle off and on quickly can never leave two copies running
local runId={}
local function newRun(key) runId[key]=(runId[key] or 0)+1 return runId[key] end local function isCurrent(key,id) return alive and state[key] and runId[key]==id end
local function connect(signal,fn) local conn=signal:Connect(fn) table.insert(connections,conn) return conn end
local function getRoot() local char=Plr.Character local hum=char and char:FindFirstChildOfClass("Humanoid") if not hum or hum.Health<=0 then return nil end return char:FindFirstChild("HumanoidRootPart") end
local function flag(name) local value=Plr:FindFirstChild(name) return value~=nil and value.Value==true end
local function orePos(ore) local hitbox=ore:IsA("Model") and ore:FindFirstChild("Hitbox") return hitbox and hitbox.Position or ore:GetPivot().Position end
--"1 in N" rarity, or nil for ordinary ores
local function oreRarity(name) local def=Ores:FindFirstChild(name) local outOf=def and def:FindFirstChild("OutOf") return outOf and outOf.Value end
--Real ores have spawn data; crates, furniture and dungeon pieces don't
local function isOre(name) local def=Ores:FindFirstChild(name) return def~=nil and def:FindFirstChild("SpawnData")~=nil end
--Chest, Shiny Chest, Christmas Chest and so on
local function isChest(name) return string.find(name,"Chest$")~=nil and Ores:FindFirstChild(name)~=nil and not isOre(name) end
--Crystal ores are the ones that give crystals, the game's currency, when mined
local function isCrystalOre(name) return isOre(name) and Ores[name]:FindFirstChild("MaxCrystal")~=nil end
local function isEventOre(name) return isOre(name) and Ores[name]:FindFirstChild("Event")~=nil end
--Basic Crate, Legendary Crate and so on
local function isCrate(name) local def=Ores:FindFirstChild(name) return def~=nil and def:FindFirstChild("Crate")~=nil end
local function isInCategory(cat,name) if cat==ANY_RARE then return oreRarity(name)~=nil elseif cat==ALL_EVENT then return isEventOre(name) elseif cat==ALL_CRYSTAL then return isCrystalOre(name)
	elseif cat==ALL_CRATES then return isCrate(name) end return false end
--Converts a world position to the coordinates the game shows at the top of the screen
local function toGrid(pos) return math.round(pos.X/6),math.round((pos.Y-30000)/-6),math.round(pos.Z/6) end
--The depths where an ore is most common along its spawn direction, as far as digging can reach
local function bestDepths(def) local data=def:FindFirstChild("SpawnData") local dir=data:GetAttribute("Direction") local low,high=data:GetAttribute("Min")[dir],data:GetAttribute("Max")[dir]
	local ranged=low~=high local points={} for _,point in ipairs(data:GetChildren()) do local depth,percent=tonumber(point:GetAttribute("Depth")),tonumber(point:GetAttribute("Percent"))
	if depth and percent then table.insert(points,{depth=depth,percent=percent}) end end table.sort(points,function(a,b) return a.depth<b.depth end) local first,last=points[1],points[#points]
	if first and first.depth==last.depth then local level=first.depth local beside={{depth=level-1,total=1},{depth=level+1,total=1}} return {level-1,level+1},function(depth) return math.abs(depth-level)<=1 and 1 or 0 end,1,beside end
	local function chance(depth) for index=2,#points do local a,b=points[index-1],points[index] if depth>=a.depth and depth<=b.depth then if a.depth==b.depth then return math.max(a.percent,b.percent) end return a.percent+(b.percent-a.percent)*(depth-a.depth)/(b.depth-a.depth) end end return 0 end
	local function total(depth) local sum=0 for offset=-2,2 do sum=sum+chance(depth+offset) end return sum end local scored,top={},0 local function consider(depth) depth=math.round(depth)
	if ranged and (depth<low or depth>high) then return elseif dir=="Y" and depth<5 then return elseif not ranged and math.abs(depth)>4000 then return end table.insert(scored,{depth=depth,total=total(depth)})
	top=math.max(top,scored[#scored].total) end for _,point in ipairs(points) do consider(point.depth-2) consider(point.depth) consider(point.depth+2) end if ranged then consider(dir=="Y" and math.max(low,5) or low)
	consider(high-2) consider(high) end local result={} if top<=0 then scored={} end for _,entry in ipairs(scored) do if entry.total>=top*0.98 then table.insert(result,entry.depth) end end return result,function(depth)
	if top<=0 or (ranged and (depth<low or depth>high)) then return 0 end return total(depth)/top end,top,scored end
--Where an ore spawns, in the game's coordinates: "Y 0 to 3000, best Y 120"
local function spawnText(def) local data=def:FindFirstChild("SpawnData") local low,high=data and data:GetAttribute("Min"),data and data:GetAttribute("Max") if not low or not high then return "spawn unknown" end
	local parts={} for _,axis in ipairs({"X","Y","Z"}) do if low[axis]~=high[axis] then table.insert(parts,string.format("%s %d to %d",axis,low[axis],high[axis])) end end local depths,_,_,compared=bestDepths(def)
	if #compared==2 and compared[2].depth-compared[1].depth==2 then table.insert(parts,string.format("only at %s %d",data:GetAttribute("Direction"),compared[1].depth+1)) elseif #depths>0 then
	table.insert(parts,string.format("best %s %d",data:GetAttribute("Direction"),depths[1])) else local aboveGround=data:GetAttribute("Direction")=="Y" and high.Y<5 table.insert(parts,aboveGround and "above ground" or "no best depth") end return #parts>0 and table.concat(parts,", ") or "spawn unknown" end
local function reqLevel(name) local def=Ores:FindFirstChild(name) local required=def and def:FindFirstChild("RequiredLevel") return required and required.Value or 0 end
local function canMine(name) local level=Plr:FindFirstChild("Level") return Ores:FindFirstChild(name)~=nil and (not level or level.Value>=reqLevel(name)) end
--Some layers are sealed off by a solid sheet of barrier blocks, such as the Enchanted Obsidian at Y 17000
local function isBarrier(name) local def=Ores:FindFirstChild(name) return def~=nil and def:FindFirstChild("Barrier")~=nil end
local function isPlaced(ore) return ore:FindFirstChild("Placed")~=nil end
--Ores live at workspace.Mine.<chunk>.<ore>
local function isMinable(ore) return ore.Parent~=nil and ore.Parent.Parent==Mine and (ore:IsA("BasePart") or ore:IsA("Model")) end
--The game's own copy of the player's data, or nil if it can't be read
local function playerData() local ok,data=pcall(function() return require(workspace.CurrentCamera.LocalPlayerData).Data end) return ok and type(data)=="table" and data or nil end
--How many of an ore the player has, counted the way the game's pinned list does
local function owned(name) local data=playerData() if not data or type(data.Inventory)~="table" or type(data.Storage)~="table" then return nil end return (tonumber(data.Inventory[name]) or 0)+(tonumber(data.Storage[name]) or 0) end
--"23/40", or nil for an ore without an amount
local function progText(name) local need=state.needed[name] return need and (owned(name) or "?").."/"..need end
--"Coal, Iron 5/20, Gold +2 more"
local function describe(set,withAmounts) local names={} for name in pairs(set) do table.insert(names,name) end table.sort(names) if #names==0 then return "none" end local parts={}
	for index=1,math.min(#names,3) do local progress=withAmounts and progText(names[index]) parts[index]=names[index]..(progress and " "..progress or "") end return table.concat(parts,", ")..(#names>3 and " +"..(#names-3).." more" or "") end
--Ticked ores from the saved settings, leaving out any the game no longer has
local function loadSelection(key,default) local set={} for _,name in ipairs(saved(key,{default})) do if table.find(CATS,name) or name==ALL_ORES or (type(name)=="string" and isOre(name)) then
	set[name]=true end end return set end
state.ores=loadSelection("ores",ANY_RARE) state.espOres=loadSelection("espOres",ALL_ORES)
for name,amount in pairs(saved("needed",{})) do if type(name)=="string" and isOre(name) and not isCrystalOre(name) and type(amount)=="number" and amount>=1 then state.needed[name]=math.floor(amount) end end
local function fmtNum(number) local text=string.format("%.0f",number) local count repeat text,count=string.gsub(text,"^(%d+)(%d%d%d)","%1,%2") until count==0 return text end
--## UI
local COLORS={window=Color3.fromRGB(25,27,33),panel=Color3.fromRGB(35,38,46),control=Color3.fromRGB(46,50,60),accent=Color3.fromRGB(64,140,255),text=Color3.fromRGB(235,238,245),
	muted=Color3.fromRGB(150,156,170),}
local function create(className,props,parent) local instance=Instance.new(className) for key,value in pairs(props) do instance[key]=value end if instance:IsA("GuiObject") then
	instance.BorderSizePixel=0 end instance.Parent=parent return instance end
local function round(parent,radius) create("UICorner",{CornerRadius=UDim.new(0,radius or 6)},parent) end
local Gui=create("ScreenGui",{Name="EndsMM2Utility",ResetOnSpawn=false,ZIndexBehavior=Enum.ZIndexBehavior.Sibling,DisplayOrder=100,},gethui and gethui() or Plr:WaitForChild("PlayerGui"))
--The size the player chose
local MIN_SIZE=Vector2.new(320,260)
local winSize=Vector2.new(math.max(saved("windowWidth",440),MIN_SIZE.X),math.max(saved("windowHeight",440),MIN_SIZE.Y))
local Win=create("Frame",{Size=UDim2.fromOffset(winSize.X,winSize.Y),Position=UDim2.new(0.5,-winSize.X/2,0.5,-winSize.Y/2),BackgroundColor3=COLORS.window,Active=true,},Gui)
round(Win,8)
do local x,y=saved("windowX",-1),saved("windowY",-1) local screen=workspace.CurrentCamera.ViewportSize if x>=0 and y>=0 and x<=screen.X-100 and y<=screen.Y-100 then Win.Position=UDim2.fromOffset(x,y) end end
local function fitWindow() local screen=workspace.CurrentCamera.ViewportSize Win.Size=UDim2.fromOffset(math.clamp(winSize.X,MIN_SIZE.X,math.max(screen.X-20,MIN_SIZE.X)),math.clamp(winSize.Y,MIN_SIZE.Y,math.max(screen.Y-80,MIN_SIZE.Y))) end
fitWindow()
connect(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"),function() fitWindow() local screen,pos=workspace.CurrentCamera.ViewportSize,Win.AbsolutePosition
	if pos.X>screen.X-100 or pos.Y>screen.Y-100 then Win.Position=UDim2.fromOffset(math.max(math.min(pos.X,screen.X-Win.AbsoluteSize.X),0),math.max(math.min(pos.Y,screen.Y-Win.AbsoluteSize.Y-60),0)) end end)
local menuKey=Enum.KeyCode.RightShift pcall(function() menuKey=Enum.KeyCode[saved("menuKey","RightShift")] end) local captureKey
local TitleBar=create("Frame",{Size=UDim2.new(1,0,0,36),BackgroundTransparency=1,Active=true,},Win)
create("TextLabel",{Text="End's Malachite Miners 2 Utility",Size=UDim2.new(1,-60,1,0),Position=UDim2.fromOffset(12,0),BackgroundTransparency=1,TextColor3=COLORS.text,TextXAlignment=Enum.TextXAlignment.Left,
	Font=Enum.Font.GothamBold,TextSize=14,},TitleBar)
local CloseButton=create("TextButton",{Text="X",Size=UDim2.fromOffset(28,24),Position=UDim2.new(1,-36,0,6),BackgroundColor3=COLORS.control,TextColor3=COLORS.text,Font=Enum.Font.GothamBold,
	TextSize=13,},TitleBar)
round(CloseButton)
local TabBar=create("Frame",{Size=UDim2.new(1,-24,0,28),Position=UDim2.fromOffset(12,38),BackgroundTransparency=1,},Win)
create("UIListLayout",{FillDirection=Enum.FillDirection.Horizontal,Padding=UDim.new(0,6),SortOrder=Enum.SortOrder.LayoutOrder,},TabBar)
--Dragging the title bar moves the window
do local dragStart,startPos local resizeStart,startSize,resizeX,resizeY local function addGrip(props,x,y) props.AutoButtonColor=false props.BackgroundTransparency=1 props.TextColor3=COLORS.muted
	props.TextSize=14 props.ZIndex=5 local grip=create("TextButton",props,Win) connect(grip.InputBegan,function(input) if input.UserInputType==Enum.UserInputType.MouseButton1 or input.UserInputType==Enum.UserInputType.Touch then
	resizeStart,startSize,resizeX,resizeY=input.Position,Win.AbsoluteSize,x,y end end) connect(grip.MouseEnter,function() grip.TextColor3=COLORS.accent end) connect(grip.MouseLeave,function()
	grip.TextColor3=COLORS.muted end) end addGrip({Name="ResizeRight",Text="",Size=UDim2.new(0,6,1,-56),Position=UDim2.new(1,-4,0,36)},1,0) addGrip({Name="ResizeBottom",Text="",Size=UDim2.new(1,-20,0,6),Position=UDim2.new(0,0,1,-4)},0,1)
	addGrip({Name="ResizeCorner",Text="\u{25E2}",Size=UDim2.fromOffset(18,18),Position=UDim2.new(1,-18,1,-18)},1,1) connect(TitleBar.InputBegan,function(input) if input.UserInputType==Enum.UserInputType.MouseButton1 or input.UserInputType==Enum.UserInputType.Touch then
	dragStart,startPos=input.Position,Win.Position end end) connect(UIS.InputChanged,function(input) if dragStart and (input.UserInputType==Enum.UserInputType.MouseMovement or input.UserInputType==Enum.UserInputType.Touch) then
	local delta=input.Position-dragStart Win.Position=UDim2.new(startPos.X.Scale,startPos.X.Offset+delta.X,startPos.Y.Scale,startPos.Y.Offset+delta.Y) elseif resizeStart and (input.UserInputType==Enum.UserInputType.MouseMovement or input.UserInputType==Enum.UserInputType.Touch) then
	local delta=input.Position-resizeStart winSize=Vector2.new(math.max(startSize.X+delta.X*resizeX,MIN_SIZE.X),math.max(startSize.Y+delta.Y*resizeY,MIN_SIZE.Y)) fitWindow() end end)
	connect(UIS.InputEnded,function(input) if input.UserInputType==Enum.UserInputType.MouseButton1 or input.UserInputType==Enum.UserInputType.Touch then if resizeStart then winSize=Win.AbsoluteSize end
	dragStart,resizeStart=nil,nil end end) connect(UIS.InputBegan,function(input,processed) if captureKey and input.UserInputType==Enum.UserInputType.Keyboard then captureKey(input.KeyCode)
	elseif not processed and input.KeyCode==menuKey then Win.Visible=not Win.Visible end end) end
local NoticeHolder=create("Frame",{Size=UDim2.new(0,280,1,-24),Position=UDim2.new(1,-292,0,12),BackgroundTransparency=1,},Gui)
create("UIListLayout",{VerticalAlignment=Enum.VerticalAlignment.Bottom,Padding=UDim.new(0,8),},NoticeHolder)
local function notify(title,content,duration) if not alive then return end local card=create("Frame",{Size=UDim2.new(1,0,0,58),BackgroundColor3=COLORS.panel,},NoticeHolder)
	round(card) create("TextLabel",{Text=title,Size=UDim2.new(1,-20,0,20),Position=UDim2.fromOffset(10,6),BackgroundTransparency=1,TextColor3=COLORS.text,TextXAlignment=Enum.TextXAlignment.Left,
	Font=Enum.Font.GothamBold,TextSize=13,},card) create("TextLabel",{Text=content,Size=UDim2.new(1,-20,0,26),Position=UDim2.fromOffset(10,27),BackgroundTransparency=1,TextColor3=COLORS.muted,
	TextXAlignment=Enum.TextXAlignment.Left,TextYAlignment=Enum.TextYAlignment.Top,TextWrapped=true,Font=Enum.Font.Gotham,TextSize=12,},card) task.delay(duration or 5,function()
	card:Destroy() end) end
local tabs={}
local function makeTab(name) local button=create("TextButton",{Text=name,Size=UDim2.new(0.25,-5,0,28),BackgroundColor3=COLORS.panel,TextColor3=COLORS.text,Font=Enum.Font.GothamSemibold,
	TextSize=13,LayoutOrder=#tabs+1,},TabBar) create("UISizeConstraint",{MaxSize=Vector2.new(90,28)},button) round(button) local page=create("ScrollingFrame",{Size=UDim2.new(1,-24,1,-84),
	Position=UDim2.fromOffset(12,74),BackgroundTransparency=1,ScrollBarThickness=4,CanvasSize=UDim2.new(),AutomaticCanvasSize=Enum.AutomaticSize.Y,Visible=false,},Win) create("UIListLayout",{
	Padding=UDim.new(0,6),SortOrder=Enum.SortOrder.LayoutOrder,},page) local tab={button=button,page=page,order=0} table.insert(tabs,tab) function tab:Select() for _,other in ipairs(tabs) do
	other.page.Visible=other==self other.button.BackgroundColor3=other==self and COLORS.accent or COLORS.panel end end connect(button.MouseButton1Click,function() tab:Select() end)
	local function row(text) tab.order=tab.order+1 local item=create("TextButton",{Text="",AutoButtonColor=false,Size=UDim2.new(1,-8,0,36),BackgroundColor3=COLORS.panel,LayoutOrder=tab.order,},page)
	round(item) local label=create("TextLabel",{Text=text,Size=UDim2.new(1,-74,1,0),Position=UDim2.fromOffset(12,0),BackgroundTransparency=1,TextColor3=COLORS.text,TextXAlignment=Enum.TextXAlignment.Left,
	TextTruncate=Enum.TextTruncate.AtEnd,Font=Enum.Font.Gotham,TextSize=13,},item) return item,label end function tab:AddButton(opts) local item,label=row(opts.Name) connect(item.MouseButton1Click,function()
	task.spawn(opts.Callback,label) end) end function tab:AddList() tab.order=tab.order+1 local panel=create("Frame",{Size=UDim2.new(1,-8,0,0),AutomaticSize=Enum.AutomaticSize.Y,
	BackgroundColor3=COLORS.panel,LayoutOrder=tab.order,},page) round(panel) create("UIListLayout",{SortOrder=Enum.SortOrder.LayoutOrder},panel) create("UIPadding",{PaddingTop=UDim.new(0,6),PaddingBottom=UDim.new(0,6),
	PaddingLeft=UDim.new(0,12),PaddingRight=UDim.new(0,12),},panel) local lines={} return function(entries) for index,entry in ipairs(entries) do local line=lines[index] if not line then
	line={frame=create("Frame",{Size=UDim2.new(1,0,0,22),AutomaticSize=Enum.AutomaticSize.Y,BackgroundTransparency=1,LayoutOrder=index},panel)} for _,side in ipairs({"Left","Right"}) do
	line[side]=create("TextLabel",{Size=side=="Left" and UDim2.new(1,-64,0,22) or UDim2.new(0,60,0,22),Position=side=="Left" and UDim2.new() or UDim2.new(1,-60,0,0),BackgroundTransparency=1,
	TextXAlignment=Enum.TextXAlignment[side],AutomaticSize=side=="Left" and Enum.AutomaticSize.Y or Enum.AutomaticSize.None,TextWrapped=side=="Left",Font=Enum.Font.Gotham,TextSize=13,},line.frame) end
	lines[index]=line end line.Left.Text,line.Right.Text=entry.text,entry.side or "" line.Left.TextColor3=entry.color or COLORS.text line.Right.TextColor3=entry.color or COLORS.muted
	line.frame.Visible=true end for index=#entries+1,#lines do lines[index].frame.Visible=false end end end function tab:AddToggle(opts) local item=row(opts.Name) local track=create("Frame",{
	Size=UDim2.fromOffset(38,20),Position=UDim2.new(1,-50,0.5,-10),BackgroundColor3=COLORS.control,},item) round(track,10) local knob=create("Frame",{Size=UDim2.fromOffset(16,16),
	Position=UDim2.fromOffset(2,2),BackgroundColor3=COLORS.text,},track) round(knob,8) local toggle={Value=false} function toggle:Set(value) self.Value=value track.BackgroundColor3=value and COLORS.accent or COLORS.control
	knob.Position=UDim2.fromOffset(value and 20 or 2,2) task.spawn(opts.Callback,value) end connect(item.MouseButton1Click,function() toggle:Set(not toggle.Value) end) toggle:Set(opts.Default==true) return toggle end
	function tab:AddLabel(text) local _,label=row(text) label.Size=UDim2.new(1,-24,1,0) label.TextColor3=COLORS.muted return label end
	function tab:AddNumber(opts) local item,label=row(opts.Name) label.Size=UDim2.new(1,-110,1,0) local box=create("TextBox",{Text=opts.Default and tostring(opts.Default) or "",PlaceholderText="",Size=UDim2.fromOffset(80,24),
	Position=UDim2.new(1,-92,0.5,-12),BackgroundColor3=COLORS.control,TextColor3=COLORS.text,PlaceholderColor3=COLORS.muted,ClearTextOnFocus=false,Font=Enum.Font.Gotham,TextSize=13,},item) round(box,4)
	connect(box.FocusLost,function() local digits=string.gsub(box.Text,"%D","") local number=tonumber(string.sub(digits,1,6)) if number and number<opts.Min then number=nil end box.Text=number and tostring(number) or "" task.spawn(opts.Callback,number) end) return box end
	function tab:AddTickbox(opts) local item,label=row(opts.Name)
	local box=create("TextLabel",{Text="",Size=UDim2.fromOffset(20,20),Position=UDim2.new(1,-32,0.5,-10),BackgroundColor3=COLORS.control,TextColor3=COLORS.text,Font=Enum.Font.GothamBold,
	TextSize=14,},item) round(box,4) label.Size=UDim2.new(1,-56,1,0) local tickbox={Value=false,Label=label} function tickbox:Set(value) self.Value=value box.Text=value and "\u{2713}" or ""
	box.BackgroundColor3=value and COLORS.accent or COLORS.control task.spawn(opts.Callback,value) end connect(item.MouseButton1Click,function() tickbox:Set(not tickbox.Value) end)
	tickbox:Set(opts.Default==true) return tickbox end function tab:AddKeybind(opts) local item,label=row("") local function show() label.Text=opts.Name..": "..menuKey.Name end
	connect(item.MouseButton1Click,function() label.Text=opts.Name..": press a key..." captureKey=function(key) if key==Enum.KeyCode.Unknown then return end captureKey=nil if key~=Enum.KeyCode.Escape then
	menuKey=key end show() end end) show() end function tab:AddOrePicker(opts) local sel=opts.Selected local item,label=row("") create("TextLabel",{Text="v",Size=UDim2.fromOffset(20,36),
	Position=UDim2.new(1,-32,0,0),BackgroundTransparency=1,TextColor3=COLORS.muted,Font=Enum.Font.GothamBold,TextSize=13,},item) tab.order=tab.order+1 local panel=create("Frame",{
	Size=UDim2.new(1,-8,0,230),BackgroundColor3=COLORS.panel,LayoutOrder=tab.order,Visible=false,},page) round(panel) local function fitPanel() panel.Size=UDim2.new(1,-8,0,math.max(230,page.AbsoluteSize.Y-130)) end
	connect(page:GetPropertyChangedSignal("AbsoluteSize"),fitPanel) fitPanel() local searchBox=create("TextBox",{Text="",PlaceholderText="Search ores...",Size=UDim2.new(1,-90,0,28),
	Position=UDim2.fromOffset(8,8),BackgroundColor3=COLORS.control,TextColor3=COLORS.text,PlaceholderColor3=COLORS.muted,ClearTextOnFocus=false,Font=Enum.Font.Gotham,TextSize=13,},panel)
	round(searchBox) local clearButton=create("TextButton",{Text="Clear",Size=UDim2.fromOffset(66,28),Position=UDim2.new(1,-74,0,8),BackgroundColor3=COLORS.control,TextColor3=COLORS.text,
	Font=Enum.Font.Gotham,TextSize=13,},panel) round(clearButton) local list=create("ScrollingFrame",{Size=UDim2.new(1,-16,1,-48),Position=UDim2.fromOffset(8,42),BackgroundTransparency=1,
	ScrollBarThickness=4,CanvasSize=UDim2.new(),AutomaticCanvasSize=Enum.AutomaticSize.Y,},panel) create("UIListLayout",{SortOrder=Enum.SortOrder.LayoutOrder},list) local shown={}
	local function showTicks() label.Text=opts.Name..": "..describe(sel,opts.Amounts~=nil) for value,entry in pairs(shown) do local ticked=sel[value]==true local progress=ticked and opts.Amounts and progText(value)
	entry.button.Text=(ticked and "\u{2713}  " or "      ")..(progress and progress.."  " or "")..entry.text entry.button.TextColor3=ticked and COLORS.accent or COLORS.text if entry.amount then
	entry.amount.Visible=ticked entry.button.Size=UDim2.new(1,ticked and -84 or 0,0,26) end end end local function changed(value) if opts.Everything and next(sel)==nil then sel[opts.Everything]=true end
	showTicks() task.spawn(opts.Callback,value) end local function addAmountBox(button,value) local amounts=opts.Amounts local box=create("TextBox",{Text=amounts[value] and tostring(amounts[value]) or "",
	PlaceholderText="no limit",Size=UDim2.fromOffset(70,22),Position=UDim2.new(1,4,0,2),BackgroundColor3=COLORS.control,TextColor3=COLORS.text,PlaceholderColor3=COLORS.muted,
	ClearTextOnFocus=false,Font=Enum.Font.Gotham,TextSize=13,},button) round(box,4) box.FocusLost:Connect(function() local digits=string.gsub(box.Text,"%D","") local amount=tonumber(string.sub(digits,1,9))
	amounts[value]=amount and amount>=1 and amount or nil box.Text=amounts[value] and tostring(amounts[value]) or "" changed() end) return box end local function tick(value) if sel[value] then
	sel[value]=nil changed() return end if value==opts.Everything then table.clear(sel) elseif opts.Everything then sel[opts.Everything]=nil end sel[value]=true changed(value) end
	local function refresh() for _,entry in pairs(shown) do entry.button:Destroy() end table.clear(shown) for index,entry in ipairs(opts.Search(searchBox.Text)) do local button=create("TextButton",{
	Size=UDim2.new(1,0,0,26),BackgroundTransparency=1,TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd,Font=Enum.Font.Gotham,TextSize=13,LayoutOrder=sel[entry.value] and index-10000 or index,},list)
	local amount=opts.Amounts and isOre(entry.value) and not isCrystalOre(entry.value) and addAmountBox(button,entry.value) or nil shown[entry.value]={button=button,text=entry.text,amount=amount}
	button.MouseButton1Click:Connect(function() tick(entry.value) end) end showTicks() end connect(searchBox:GetPropertyChangedSignal("Text"),refresh) connect(clearButton.MouseButton1Click,function()
	table.clear(sel) if opts.Amounts then table.clear(opts.Amounts) for value,entry in pairs(shown) do if entry.amount then entry.amount.Text="" end end end changed() end) connect(item.MouseButton1Click,function()
	panel.Visible=not panel.Visible if panel.Visible then refresh() end end) showTicks() return {Update=showTicks} end return tab end
local Main=makeTab("Main") local Esp=makeTab("ESP") local Mined=makeTab("Mined") local Misc=makeTab("Misc") Main:Select()
for _,tab in ipairs(tabs) do if tab.button.Text==saved("tab","Main") then tab:Select() end end
--## Block index
--Blocks sit on a 6 stud grid, in the same coordinates the game shows
local cells={}
local cellOf={} local oresByName={} local minedOut={} local solid={} local lastAdded=0 local onOreAdded
local chests={tries=setmetatable({},{__mode="k"}),spots={},loot={},}
--What the script has mined so far, kept between sessions
local mined={counts={},aimed=setmetatable({},{__mode="k"}),broken={},lastSwing=-math.huge,changed=true,}
for name,count in pairs(saved("mined",{})) do if type(name)=="string" and Ores:FindFirstChild(name) and type(count)=="number" and count>=1 then mined.counts[name]=math.floor(count) end end
--Notices when autofarm is stuck
local watch={LIMIT=40,WAIT_LIMITS={move=20,health=60,radiation=30,deposit=45},still=0,extra=0,speed=1,tries=0,since=0,helpedAt=0,moves=0,blocks=0,minute=os.clock(),hurts={},
	danger={},}
--Remembers where the player got hurt
function watch.hurt() local spot,now=watch.spot,os.clock() local last=watch.hurts[#watch.hurts] if not spot or (last and now-last.at<4) then return end table.insert(watch.hurts,{position=spot,at=now})
	local close=0 for index=#watch.hurts,1,-1 do local hurt=watch.hurts[index] if now-hurt.at>300 then table.remove(watch.hurts,index) elseif (hurt.position-spot).Magnitude<=60 then
	close=close+1 end end if close>=3 then table.insert(watch.danger,{position=spot,till=now+600}) table.clear(watch.hurts) watch.avoid=true end end
function watch.isDangerous(pos) for index=#watch.danger,1,-1 do local danger=watch.danger[index] if os.clock()>danger.till then table.remove(watch.danger,index) elseif (danger.position-pos).Magnitude<=60 then return true end end return false end
function watch.broke() watch.still,watch.extra=0,0 watch.blocks=watch.blocks+1 watch.since=watch.since+1 end
--The worker calls this when it has a reason not to mine
function watch.wait(kind,value) local waiting=watch.waiting if not waiting or waiting.kind~=kind then watch.waiting={kind=kind,best=value,since=os.clock()} elseif value and value>waiting.best then
	waiting.best,waiting.since=value,os.clock() end end
local function gridKey(x,y,z) return (x+65536)*17179869184+(y+65536)*131072+(z+65536) end local function toWorld(x,y,z) return Vector3.new(x*6,30000-y*6,z*6) end
--What to do when the mine is almost used up
local finish={MINE_SIZE=250000,START=10000,STONE=5000,seen=setmetatable({},{__mode="k"}),left={},count=0,visited={},choice=1,special={},}
function finish.isSpecial(name) if finish.special[name]==nil then finish.special[name]=false for _,cat in ipairs(CATS) do if isInCategory(cat,name) then finish.special[name]=true end end end return finish.special[name] end
function finish.remember(key,name,stand,cell) if not finish.left[key] and not finish.visited[key] and finish.count<500 then finish.left[key]={name=name,stand=stand,cell=cell}
	finish.count=finish.count+1 end end
function finish.forget(key) if finish.left[key] then finish.left[key]=nil finish.count=finish.count-1 end end
function finish.reset() finish.active,finish.swept,finish.route,finish.choice=false,false,nil,1 table.clear(finish.visited) end
--Blocks left before the mine resets, or nil if the game doesn't say
function finish.remaining() local used=RS:FindFirstChild("MineConditions") return used and finish.MINE_SIZE-used.Value end
--Open cells the player dug, one per 4x4x4 part of the mine, to travel through again
mined.holes,mined.holeCount,mined.stamp={},0,0
function mined.bucket(cell) return gridKey(cell.X//4,cell.Y//4,cell.Z//4) end
function mined.addHole(cell) local key=mined.bucket(cell) if not mined.holes[key] then mined.holeCount=mined.holeCount+1 end mined.stamp=mined.stamp+1 mined.holes[key]={cell=cell,at=mined.stamp}
	if mined.holeCount>3000 then local list={} for k,entry in pairs(mined.holes) do table.insert(list,{k,entry.at}) end table.sort(list,function(a,b) return a[2]<b[2] end)
	for index=1,1000 do mined.holes[list[index][1]]=nil end mined.holeCount=mined.holeCount-1000 end end
function mined.fillHole(cell) local key=mined.bucket(cell) local entry=mined.holes[key] if entry and entry.cell==cell then mined.holes[key]=nil mined.holeCount=mined.holeCount-1 end end
if saved("jobId","")==game.JobId and saved("holesLeft",-1)>=(finish.remaining() or math.huge) then pcall(function() for _,c in ipairs(saved("holes",{})) do mined.addHole(Vector3.new(c[1],c[2],c[3])) end end) end
if saved("jobId","")==game.JobId then pcall(function() for _,entry in ipairs(saved("left",{})) do local cell=Vector3.new(entry[2],entry[3],entry[4]) finish.remember(gridKey(cell.X,cell.Y,cell.Z),entry[1],Vector3.new(entry[5],entry[6],entry[7]),cell) end end) end
local function indexOre(ore) if cellOf[ore] or not (ore:IsA("BasePart") or ore:IsA("Model")) then return end local x,y,z=toGrid(orePos(ore)) local key=gridKey(x,y,z) cells[key]=ore minedOut[key]=nil if mined.holeCount>0 then mined.fillHole(Vector3.new(x,y,z)) end
	cellOf[ore]=key oresByName[ore.Name]=oresByName[ore.Name] or {} oresByName[ore.Name][ore]=true finish.forget(key) if finish.isSpecial(ore.Name) then local root=getRoot() finish.seen[ore]=root and root.Position or orePos(ore)+HOVER end
	if chests.spots[key] and not isChest(ore.Name) then chests.loot[ore]=true end lastAdded=os.clock() end
local function unindexOre(ore,near) local key=cellOf[ore] if not key then return end cellOf[ore]=nil if finish.seen[ore] and not near then finish.remember(key,ore.Name,finish.seen[ore],Vector3.new(toGrid(orePos(ore)))) end
	if cells[key]==ore then cells[key]=nil minedOut[key]=near solid[key]=nil if near then mined.addHole(Vector3.new(toGrid(orePos(ore)))) end end if oresByName[ore.Name] then oresByName[ore.Name][ore]=nil end end
--When the player breaks a block, the game puts a copy of it in the workspace, named after the player's ID, just before the block goes
connect(workspace.ChildAdded,function(copy) if copy.Name==tostring(Plr.UserId) and copy:IsA("PVInstance") then mined.broken[gridKey(toGrid(orePos(copy)))]=os.clock() watch.broke() end end)
function mined.count(ore,near) local now,key=os.clock(),gridKey(toGrid(orePos(ore))) local broken=mined.broken[key] and now-mined.broken[key]<1 and now-mined.lastSwing<10
	if broken or (near and mined.aimed[ore] and workspace.ImportantParts.Regen.Transparency==1) then mined.counts[ore.Name]=(mined.counts[ore.Name] or 0)+1 mined.changed=true
	if not broken then watch.broke() end end mined.broken[key],mined.aimed[ore]=nil,nil end
local chunkWatchers={}
local function unwatchChunk(chunk) for _,conn in ipairs(chunkWatchers[chunk] or {}) do conn:Disconnect() end chunkWatchers[chunk]=nil for _,ore in ipairs(chunk:GetChildren()) do
	unindexOre(ore) end end
local function watchChunk(chunk) if chunkWatchers[chunk] then return end chunkWatchers[chunk]={chunk.ChildAdded:Connect(function(ore) indexOre(ore) if onOreAdded then onOreAdded(ore) end end),
	chunk.ChildRemoved:Connect(function(ore) local root=getRoot() local near=root and (orePos(ore)-root.Position).Magnitude<60 or nil unindexOre(ore,near) mined.count(ore,near) end),}
	for _,ore in ipairs(chunk:GetChildren()) do indexOre(ore) if onOreAdded then task.spawn(onOreAdded,ore) end end end
connect(Mine.ChildAdded,watchChunk) connect(Mine.ChildRemoved,unwatchChunk) for _,chunk in ipairs(Mine:GetChildren()) do watchChunk(chunk) end
--## Finding ores
local function tpLevel() for _,tycoon in ipairs(workspace.Tycoons:GetChildren()) do local owner=tycoon:FindFirstChild("Owner") if owner and owner.Value==Plr then local items=tycoon:FindFirstChild("Items")
	local teleporter=items and items:FindFirstChild("Teleporter") local level=teleporter and teleporter:FindFirstChild("Level") return level and level.Value or 0 end end return 0 end
--Where an ore spawns and how common it is at each depth, worked out once per ore
local spawnInfos={}
local function spawnInfo(name) if spawnInfos[name]==nil then local def=Ores:FindFirstChild(name) local data=def and def:FindFirstChild("SpawnData") if data then local depths,coverage,top,compared=bestDepths(def)
	spawnInfos[name]={name=name,direction=data:GetAttribute("Direction"),low=data:GetAttribute("Min"),high=data:GetAttribute("Max"),depths=depths,coverage=coverage,top=top,compared=compared,}
	else spawnInfos[name]=false end end return spawnInfos[name] or nil end
--Keeps autofarm within the player's optimal depth, or within the player's own limit
local deep={warned={}} deep.override=saved("maxDepth",0)>=10 and saved("maxDepth",0) or nil
function deep.optimal() local tycoons=workspace:FindFirstChild("Tycoons") for _,tycoon in ipairs(tycoons and tycoons:GetChildren() or {}) do local owner=tycoon:FindFirstChild("Owner")
	if owner and (owner.Value==Plr or owner.Value==Plr.Name) then local items=tycoon:FindFirstChild("Items") local data=items and items:FindFirstChild("Data") local level=data and data:FindFirstChild("Level")
	if level then return 100+level.Value*300 end end end
	local gui=Plr:FindFirstChild("PlayerGui") gui=gui and gui:FindFirstChild("ScreenGui") gui=gui and gui:FindFirstChild("OptimalDepth") gui=gui and gui:FindFirstChild("Value") return gui and tonumber((string.gsub(gui.Text,"%D",""))) end
function deep.limit() return deep.override or deep.optimal() or math.huge end
function deep.name() return (deep.override and "your depth limit of " or "your optimal depth of ")..fmtNum(deep.limit()) end
--The shallowest Y where an ore can be found
function deep.start(info) if info.direction~="Y" then return info.low.Y~=info.high.Y and info.low.Y or 0 end local first=math.huge for _,point in ipairs(info.compared) do
	if info.coverage(point.depth)>0 then first=math.min(first,point.depth) end end return first end
function deep.startText(info) local a,b=info.compared[1],info.compared[2] local layer=#info.compared==2 and b.depth-a.depth==2 return "starts at Y "..fmtNum(deep.start(info)+(layer and 1 or 0)) end
--Why an ore can't be had within the limit, or nil if it can
function deep.reason(name) local info=spawnInfo(name) if not info or #info.depths==0 or deep.start(info)<=deep.limit() then return nil end return name.." is lower than "..deep.name().." (it "..deep.startText(info)..")" end
--Solarium burns anyone within about 10 studs, for up to 30 health a second
local BURNING_ORE="Solarium"
local BURN_RANGE=13 local canReach
--Ores a tunnel can count on finding: not rare, event, biome or cave ones
local function isOrdinary(name) local def=Ores:FindFirstChild(name) for _,marker in ipairs({"OutOf","Event","Unobtainable","Explosive","Barrier","BiomeOnly","Cave"}) do if def:FindFirstChild(marker) then return false end end
	local xp=def:FindFirstChild("XP") return xp~=nil and xp.Value>0 and not FILLER[name] end
--The layer where most of an ore spawns
local function homeLayer(info) if info.home==nil then local axis=info.direction local most=0 info.home=false for _,layer in ipairs(RS.Layers:GetChildren()) do local minimum,maximum=layer:FindFirstChild("MinDepth"),layer:FindFirstChild("MaxDepth")
	if minimum and maximum and layer:GetAttribute("Direction")==axis then local low=math.max(info.low[axis],minimum.Value[axis]) local high=math.min(info.high[axis],maximum.Value[axis])
	local sameHeight=axis~="X" or (info.low.Y<maximum.Value.Y and info.high.Y>minimum.Value.Y) if sameHeight and low<high then local amount=0 for step=0,8 do amount=amount+info.coverage(low+(high-low)*step/8)*(high-low) end
	if amount>most then most,info.home=amount,layer end end end end end return info.home or nil end
--For leveling: the last two ores of the last layer this level can mine in
local function levelingOres(level,teleporter) local layers={} for _,def in ipairs(Ores:GetChildren()) do local name=def.Name local info=isOre(name) and isOrdinary(name) and not deep.reason(name) and spawnInfo(name)
	local layer=info and #info.depths>0 and homeLayer(info) if layer then layers[layer]=layers[layer] or {ores={},gate=math.huge} local entry,required=layers[layer],reqLevel(name)
	if required>0 then entry.gate=math.min(entry.gate,required) end if required<=level then table.insert(entry.ores,{name=name,level=required,xp=def.XP.Value}) end end end local best
	for layer,entry in pairs(layers) do local checkpoint=layer:FindFirstChild("TPLevel") local reachable=layer:GetAttribute("Direction")=="Y" or (checkpoint and checkpoint.Value<=teleporter)
	if reachable and (entry.gate<=level or entry.gate==math.huge) then table.sort(entry.ores,function(a,b) if a.level~=b.level then return a.level>b.level end return a.xp>b.xp end)
	local first,second=entry.ores[1],entry.ores[2] if second and (not best or second.level>best.level or (second.level==best.level and second.xp>best.xp)) then best={layer=layer.Name:split("|")[1],level=second.level,xp=second.xp,ores={first.name,second.name}} end end end return best end
--The game's own checklist, where the player pins what a tool or building costs
local checklist={needed={},missing={},blocked={},}
--Reads the checklist
function checklist.read(finished) local needed,missing,blocked={},{},{} local pinned=state.checklist and Plr:FindFirstChild("Pinned") for _,pin in ipairs(pinned and pinned:GetChildren() or {}) do
	local name,def=pin.Name,Ores:FindFirstChild(pin.Name) needed[name]=pin.Value if (owned(name) or 0)>=pin.Value then if checklist.missing[name] then table.insert(finished,name) end
	elseif not isOre(name) or (def:FindFirstChild("Unobtainable") and def.Unobtainable.Value) then blocked[name]="can't be mined" elseif not canMine(name) then blocked[name]="needs level "..reqLevel(name)
	elseif isEventOre(name) and def.Event.Value~=RS.GameEvent.Value then blocked[name]="only during the "..def.Event.Value.." event" elseif deep.reason(name) then blocked[name]="too deep, "..deep.startText(spawnInfo(name)) else missing[name]=true end end checklist.needed,checklist.missing,checklist.blocked=needed,missing,blocked end
--"23/40", or nil for anything that isn't on the checklist
function checklist.progress(name) local need=checklist.needed[name] return need and (owned(name) or "?").."/"..need end
--What autofarm is after right now
local selVer=0
local leveling={} local targets,targetsKey={},nil
--Works out the targets again. Each one maps to its priority: 1 for ticked ores, 2 for the checklist, 3 for leveling
local function refreshTargets() local wanted,finished={},{} if state.leveling then local level=Plr:FindFirstChild("Level") and Plr.Level.Value or 0 local teleporter=tpLevel()
	local key=level..","..teleporter..","..deep.limit() if leveling.key~=key then local best=levelingOres(level,teleporter) leveling={key=key,layer=best and best.layer,set={}} for _,name in ipairs(best and best.ores or {}) do
	leveling.set[name]=true end end end checklist.read(finished) for name in pairs(state.ores) do local need=state.needed[name] if need and (owned(name) or 0)>=need then
	if targets[name]==1 then table.insert(finished,name) end else wanted[name]=1 end end for name in pairs(checklist.missing) do wanted[name]=wanted[name] or 2 end
	if state.leveling then for name in pairs(leveling.set) do wanted[name]=wanted[name] or 3 end end leveling.after=false for name,tier in pairs(wanted) do leveling.after=leveling.after or (tier<3 and not table.find(CATS,name)) end
	local names={} for name,tier in pairs(wanted) do table.insert(names,name..tier) end table.sort(names)
	local key=table.concat(names,"|") if key~=targetsKey then targets,targetsKey=table.clone(wanted),key end return finished end
refreshTargets()
local function matchesSelection(name) if targets[name] then return targets[name] elseif state.ores[name] and state.needed[name] and (owned(name) or 0)>=state.needed[name] then return false end
	for _,cat in ipairs(CATS) do if targets[cat] and isInCategory(cat,name) then return targets[cat] end end return false end
local function playerNearby(pos) for _,player in ipairs(Players:GetPlayers()) do local head=player~=Plr and player.Character and player.Character:FindFirstChild("Head") if head and (pos-head.Position).Magnitude<=SAFE_DISTANCE then return true end end return false end
local skipUntil={}
local function skipOre(ore,seconds) for other in pairs(skipUntil) do if not isMinable(other) then skipUntil[other]=nil end end skipUntil[ore]=os.clock()+seconds end
--Blocks directly under the spawn's decorations are usually protected by the game
local mapParams=RaycastParams.new()
mapParams.FilterType=Enum.RaycastFilterType.Include mapParams.FilterDescendantsInstances={workspace:FindFirstChild("Map")}
local function isCovered(ore) return workspace:Raycast(orePos(ore),Vector3.new(0,7,0),mapParams)~=nil end local rareOres={}
--Placed blocks belong to a player; Claimed ones are protected by the game
local function isProtected(ore) local claimed=ore:FindFirstChild("Claimed") return claimed~=nil and not (isBarrier(ore.Name) and claimed.Value==false) end
local function isAvailable(ore) return isMinable(ore) and not isPlaced(ore) and not isProtected(ore) and (skipUntil[ore] or 0)<os.clock() and canMine(ore.Name) and not (watch.danger[1] and watch.isDangerous(orePos(ore))) end
local function isTarget(ore) return isAvailable(ore) and not (state.safeMode and playerNearby(orePos(ore))) end
local function nearestOre(origin,accepts,maxDistance) local candidates={} for name,ores in pairs(oresByName) do local tier=accepts(name) if tier then tier=type(tier)=="number" and tier or 1 for ore in pairs(ores) do local dist=(orePos(ore)-origin).Magnitude
	if not maxDistance or dist<=maxDistance then table.insert(candidates,{ore=ore,distance=dist,tier=tier}) end end end end table.sort(candidates,function(a,b) if a.tier~=b.tier then return a.tier<b.tier end return a.distance<b.distance end)
	local covered local deepest=deep.limit()+1 for _,candidate in ipairs(candidates) do if select(2,toGrid(orePos(candidate.ore)))<=deepest and isTarget(candidate.ore) then if not isCovered(candidate.ore) then return candidate.ore end covered=covered or candidate.ore end end return covered end
local function nearestRare(origin) local best,bestDist for ore in pairs(rareOres) do if not isMinable(ore) then rareOres[ore]=nil elseif isTarget(ore) then local dist=(orePos(ore)-origin).Magnitude
	if not best or dist<bestDist then best,bestDist=ore,dist end end end return best end
function chests.nearestLoot(origin) local best,bestDist for ore in pairs(chests.loot) do if not isMinable(ore) then chests.loot[ore]=nil elseif isTarget(ore) then local dist=(orePos(ore)-origin).Magnitude
	if not best or dist<bestDist then best,bestDist=ore,dist end end end return best end
local diggable={}
local function isSafeToDig(name) if diggable[name]==nil then local def=Ores:FindFirstChild(name) local safe=def~=nil and name~="Lava" and name~="LavaParticleless" for _,marker in ipairs({"Explosive","Radioactive","Barrier","Unobtainable"}) do
	safe=safe and not def:FindFirstChild(marker) end diggable[name]=safe end return diggable[name] end
--## Mining
--session = { root, home, hold, pickaxe, active } while the script controls the character
local session
connect(RunS.Heartbeat,function() local root=session and session.root if root and root.Parent and not session.paused then root.CFrame=session.hold root.AssemblyLinearVelocity=Vector3.zero
	root.AssemblyAngularVelocity=Vector3.zero end end)
local function equipPickaxe() local char=Plr.Character local backpack=Plr:FindFirstChildOfClass("Backpack") local pickaxe=char:FindFirstChild("Pickaxe") or (backpack and backpack:FindFirstChild("Pickaxe"))
	if pickaxe and pickaxe.Parent~=char then char:FindFirstChildOfClass("Humanoid"):EquipTool(pickaxe) task.wait(0.2) end return pickaxe end
local function stopPickaxe() if session and session.active then session.active=false if session.pickaxe and session.pickaxe.Parent then session.pickaxe.Activation:FireServer(false,false) end end end
local interrupted local returned
local function endSession() if not session then if returned then if os.clock()-returned.at>2 or returned.root~=getRoot() then returned=nil elseif flag("Teleporting") then
	interrupted,returned={root=returned.root,home=returned.home},nil end end if interrupted and not flag("Teleporting") then if interrupted.root==getRoot() then interrupted.root.CFrame=interrupted.home
	interrupted.root.AssemblyLinearVelocity=Vector3.zero end interrupted=nil end return end stopPickaxe() local root,home=session.root,session.home session=nil returned={root=root,home=home,at=os.clock()}
	if root.Parent then root.CFrame=home root.AssemblyLinearVelocity=Vector3.zero end end
--Lets go of the character where it is, for when the game itself is moving it
local function releaseSession() stopPickaxe() if session then interrupted={root=session.root,home=session.home} end session=nil end
local function ensureSession(root) if not session or session.root~=root then session={root=root,home=root.CFrame,hold=root.CFrame,active=false} if interrupted and interrupted.root==root then
	session.home=interrupted.home end interrupted=nil end local pickaxe=equipPickaxe() if pickaxe~=session.pickaxe then session.pickaxe=pickaxe session.active=false end return pickaxe~=nil end
local function swing(ore) local pickaxe=session.pickaxe if not session.active then session.active=true pickaxe.Activation:FireServer(true,false,ore) end mined.aimed[ore],mined.lastSwing=true,os.clock()
	pickaxe.SetTarget:FireServer(ore) end
--Roughly how long this pickaxe needs for an ore, in seconds
local function expectedTime(ore,pickaxe) local def=Ores:FindFirstChild(ore.Name) local strength=def and def:FindFirstChild("Strength") if strength and isBarrier(ore.Name) then return strength.Value end
	local stats=pickaxe:FindFirstChild("Stats") local ok,values=pcall(require,stats) if not strength or not ok or type(values)~="table" or not tonumber(values.Eff) then return 5 end
	local hits=math.ceil(strength.Value/math.max(values.Eff,1)) return math.min(hits*(tonumber(values.Delay) or 0.1),60) end
--Where to stand to mine an ore: an open cell beside it
local SIDES={Vector3.new(0,-1,0),Vector3.new(1,0,0),Vector3.new(-1,0,0),Vector3.new(0,0,1),Vector3.new(0,0,-1),Vector3.new(0,1,0),}
local pushedOut={}
local function standingPlace(ore) local x,y,z=toGrid(orePos(ore)) local open={} for index,side in ipairs(SIDES) do local cx,cy,cz=x+side.X,y+side.Y,z+side.Z if not cells[gridKey(cx,cy,cz)] and not solid[gridKey(cx,cy,cz)] then
	local known=minedOut[gridKey(cx,cy,cz)] and 10 or 0 local walls=0 for _,next in ipairs(SIDES) do for step=1,25 do if cells[gridKey(cx+next.X*step,cy+next.Y*step,cz+next.Z*step)] then
	walls=walls+1 break end end end table.insert(open,{position=toWorld(cx,cy,cz),score=known+(y<4 and -walls or walls)-index/10}) end end if #open==0 then return orePos(ore)+HOVER end
	table.sort(open,function(a,b) return a.score>b.score end) return open[1].position end
--## Radiation
--Every second, each kind of radioactive ore in line of sight adds its strength to the player's radiation
local RADIATION_RANGE=100
local MINE_REACH=36 local cooling=false local radiationCache={}
local function radOf(name) if radiationCache[name]==nil then local def=Ores:FindFirstChild(name) local value=def and def:FindFirstChild("Radioactive") radiationCache[name]=value and math.max(value.Value,0) or 0 end return radiationCache[name] end
local function radNow() local value,maximum=Plr:FindFirstChild("Radiation"),Plr:FindFirstChild("RadiationMax") return value and value.Value or 0,maximum and math.max(maximum.Value,1) or 100 end
--The Radiohazard challenge hurts from half the maximum and counts every single ore
local function isHazard() local data=playerData() return data~=nil and type(data.Challenges)=="table" and data.Challenges.Radiohazard==true end
local mineParams=RaycastParams.new() mineParams.FilterType=Enum.RaycastFilterType.Include mineParams.FilterDescendantsInstances={Mine}
local function isInSight(ore,from) local pos=orePos(ore) for height=0,2,2 do local start=from+Vector3.new(0,height,0) local hit=workspace:Raycast(start,pos-start,mineParams)
	if not hit or hit.Instance==ore or hit.Instance:IsDescendantOf(ore) then return true end end return false end
--How much radiation per second someone standing here would get
local function radAt(pos) local total,hazard=0,nil for name,ores in pairs(oresByName) do local strength=radOf(name) if strength>0 then for ore in pairs(ores) do local near=isMinable(ore) and (orePos(ore)-pos).Magnitude<=RADIATION_RANGE
	if near and (ore:HasTag("NoRaycast") or isInSight(ore,pos)) then total=total+strength if hazard==nil then hazard=isHazard() end if not hazard then break end end end end end return total end
--Open cells connected to a position, nearest first, and the blocks around them
local function openCells(pos,limit) local queue={Vector3.new(toGrid(pos))} local seen={[gridKey(queue[1].X,queue[1].Y,queue[1].Z)]=true} local walls={} local index=1 while index<=#queue and #queue<limit do
	for _,side in ipairs(SIDES) do local cell=queue[index]+side local key=gridKey(cell.X,cell.Y,cell.Z) if not seen[key] then seen[key]=true if cells[key] then table.insert(walls,{ore=cells[key],cell=cell})
	elseif not solid[key] then table.insert(queue,cell) end end end index=index+1 end return queue,walls end
--Called when the game pushed the character out of a place: rock the game hasn't made yet looks just like an opening
local function markSolid(pos) local region=openCells(pos,300) for _,cell in ipairs(region) do if minedOut[gridKey(cell.X,cell.Y,cell.Z)] then region={region[1]} break end end
	for _,cell in ipairs(region) do local key=gridKey(cell.X,cell.Y,cell.Z) if not minedOut[key] then solid[key]=true end end end
--A place within reach of the ore that no radiation reaches
local function findCover(ore,from,pickaxe) local pos=orePos(ore) local open,walls=openCells(from,400) for _,cell in ipairs(open) do local place=toWorld(cell.X,cell.Y,cell.Z)
	if (place-pos).Magnitude<=MINE_REACH and radAt(place)==0 then return place end end for _,wall in ipairs(walls) do local place=toWorld(wall.cell.X,wall.cell.Y,wall.cell.Z)
	if wall.ore~=ore and wall.cell.Y>=1 and (place-pos).Magnitude<=MINE_REACH and (place-from).Magnitude<=MINE_REACH and isSafeToDig(wall.ore.Name) and isAvailable(wall.ore) and expectedTime(wall.ore,pickaxe)<1
	and radAt(place)==0 then return place,wall.ore end end return nil end
--True when staying another second could do harm
local function isRadiationHigh(perSec) local value,maximum=radNow() local limit=maximum*(isHazard() and 0.45 or 0.9) return perSec>0 and value>5 and value+perSec>=limit end
--After the game moved the character, takes hold of it again so it can be brought to safety
local function resumeSession() local root=getRoot() if not session and interrupted and root and interrupted.root==root then ensureSession(root) end return session~=nil end
--Waits out of sight of anything radioactive
local function coolDown() local value,maximum=radNow() if value<=maximum*0.1 then cooling=false return false elseif not resumeSession() then return true end stopPickaxe()
	if radAt(session.hold.Position)>0 then local refuge for _,cell in ipairs((openCells(session.hold.Position,1200))) do local place=toWorld(cell.X,cell.Y,cell.Z) if radAt(place)==0 then
	refuge=CFrame.new(place) break end end if not refuge then refuge=session.home session.leftTunnel=true end session.hold=refuge end return true end
local function burningOre(pos,range,accepts) for ore in pairs(oresByName[BURNING_ORE] or {}) do if isMinable(ore) and (orePos(ore)-pos).Magnitude<=range and (not accepts or accepts(ore)) then return ore end end return nil end
local recovering=false
local function health() local hum=Plr.Character and Plr.Character:FindFirstChildOfClass("Humanoid") return hum and hum.Health or 0,hum and math.max(hum.MaxHealth,1) or 1 end
--Low enough to leave
local function isHurt() local now,maximum=health() return now<maximum*0.45 end
--The HealthKit tool heals at once when activated, then needs time before the next use
local medkit={nextTry=0,lastHealth=0,lastDamage=0}
connect(RunS.Heartbeat,function() local now=health() if now<medkit.lastHealth-1 then medkit.lastDamage=os.clock() end medkit.lastHealth=now end)
function medkit.find() local char,backpack=Plr.Character,Plr:FindFirstChildOfClass("Backpack") return char and char:FindFirstChild("HealthKit") or (backpack and backpack:FindFirstChild("HealthKit")) end
function medkit.secondsLeft(kit) local handle=kit:FindFirstChild("Handle") local count=handle and handle:FindFirstChild("Count") local label=count and count:FindFirstChildOfClass("TextLabel") return label and tonumber(label.Text) or 0 end
--True when the medkit should be used right now
function medkit.isNeeded() if not state.medkit or not (session or state.farming) or os.clock()<medkit.nextTry then return false end local now,maximum=health() if now<=0 or now>=maximum*0.6 then return false end
	local calm=os.clock()-medkit.lastDamage>1.5 if not calm and now>maximum*0.25 then return false end local kit=medkit.find() if not kit or medkit.secondsLeft(kit)>0 then return false end
	local ok,stats=pcall(require,kit:FindFirstChild("Stats")) local limit=ok and type(stats)=="table" and tonumber(stats.Range) or maximum return now<math.min(limit,maximum)*0.8 end
function medkit.use() local char,kit=Plr.Character,medkit.find() local hum=char and char:FindFirstChildOfClass("Humanoid") if not hum or not kit then return end stopPickaxe()
	local held=char:FindFirstChildOfClass("Tool") local before=hum.Health hum:EquipTool(kit) kit:Activate() local deadline=os.clock()+1 while alive and os.clock()<deadline and hum.Health<before+10 and medkit.secondsLeft(kit)==0 do
	task.wait() end medkit.nextTry=os.clock()+3 if held and held~=kit and held.Parent and hum.Health>0 then hum:EquipTool(held) end end
--Waits where autofarm was turned on
local function recover() local now,maximum=health() if now>=maximum*0.7 then recovering=false return false end if resumeSession() then stopPickaxe() session.hold=session.home
	session.leftTunnel=true end return true end
--Returns true once the ore is gone
local function mineOre(ore,go,reach) local cur=session local root,pickaxe=cur.root,cur.pickaxe local expected=expectedTime(ore,pickaxe) local usual=isBarrier(ore.Name) and expected or math.max(expected*watch.speed,math.min(expected,1))
	watch.ore,watch.extra=ore,math.max(watch.extra,isBarrier(ore.Name) and expected*2.5 or math.min(usual*2.5,45)) local place=cur.hold.Position if (orePos(ore)-place).Magnitude>(reach or 24) then
	place=standingPlace(ore) end local perSec=radAt(place) local radiation,maximum=radNow() if radOf(ore.Name)>0 or (perSec>0 and radiation+perSec*expected>maximum*0.6) then local cover,nook=findCover(ore,place,pickaxe)
	if nook then cur.hold=CFrame.new(place) task.wait(0.2) local deadline=os.clock()+1.5 if session==cur then swing(nook) end while isMinable(nook) and os.clock()<deadline and session==cur and go() do
	task.wait() end if session~=cur or not go() then return false elseif isMinable(nook) then skipOre(nook,60) cover=nil end end if cover then place,perSec=cover,0 end end if (place-cur.hold.Position).Magnitude>1 then
	cur.hold=CFrame.new(place) task.wait(0.25) end watch.spot=place local sawMining,checked,started=false,0,0 for attempt=1,3 do if attempt==3 and not sawMining then break end
	if session~=cur then return false elseif not isMinable(ore) then if attempt==2 and expected>5 and not isBarrier(ore.Name) then local speed=math.clamp((os.clock()-started)/expected*1.5,0.01,1)
	watch.speed=watch.speed==1 and speed or math.max(speed,watch.speed*0.8) end return true end if attempt>1 then stopPickaxe() task.wait(0.1) end swing(ore) started=os.clock()
	local deadline,lastMining=started+0.5+usual*2*attempt,started while isMinable(ore) and os.clock()<deadline and os.clock()-lastMining<4 do task.wait() if pickaxe.IsMining.Value then
	sawMining,lastMining=true,os.clock() end if not alive or session~=cur or getRoot()~=root or pickaxe.Parent~=Plr.Character then return false end if not go() or flag("Full") or flag("Teleporting") then
	if flag("Teleporting") and isMinable(ore) then markSolid(cur.hold.Position) pushedOut[ore]=(pushedOut[ore] or 0)+1 if pushedOut[ore]>=3 then pushedOut[ore]=nil skipOre(ore,600) end end return not isMinable(ore) end
	if os.clock()-checked>0.3 then checked=os.clock() perSec=radAt(cur.hold.Position) if (isHurt() or medkit.isNeeded()) and isMinable(ore) then stopPickaxe() return false end end
	if isRadiationHigh(perSec) and isMinable(ore) then stopPickaxe() cooling=true return false end end end if isMinable(ore) then if sawMining then watch.speed=1 end skipOre(ore,sawMining and 30 or 600)
	stopPickaxe() return false end return true end
local function depositAll() RS.MoveItem:FireServer(nil,nil,nil) end
--## Main tab
--Every ore in the game, with its spawn range
local allOres={}
for _,def in ipairs(Ores:GetChildren()) do if isOre(def.Name) then table.insert(allOres,{name=def.Name,lower=string.lower(def.Name),spawn=spawnText(def)}) end end
local function searchOres(query,specials) query=string.lower(query) local counts={} for _,chunk in ipairs(Mine:GetChildren()) do for _,ore in ipairs(chunk:GetChildren()) do
	counts[ore.Name]=(counts[ore.Name] or 0)+1 end end local results={} for _,entry in ipairs(allOres) do if string.find(entry.lower,query,1,true) then local count=counts[entry.name] or 0
	table.insert(results,{value=entry.name,count=count,text=entry.name..(count>0 and " ("..count.." in mine)" or "").."  |  "..entry.spawn,}) end end table.sort(results,function(a,b)
	if (a.count>0)~=(b.count>0) then return a.count>0 end return a.value<b.value end) local pos=1 for _,special in ipairs(specials) do if string.find(string.lower(special),query,1,true) then
	table.insert(results,pos,{value=special,text=special}) pos=pos+1 end end return results end
local statusLabel=Main:AddLabel("Status: idle") local function setStatus(text) statusLabel.Text="Status: "..text end
--## Routes: checkpoint -> best depth -> sideways tunnel
local SURFACE_START=Vector3.new(13,1,13)
local SIDE_LIMIT=2300 local LANE_GAP=12 local routes={} local plan
--Tunnels from the last run
local oldRoutes=saved("jobId","")==game.JobId and saved("routes",{}) or {}
local savedRouteName=saved("currentRoute","")
for name in pairs(table.clone(oldRoutes)) do if string.find(name,ALL_EVENT,1,true) or string.find(name,ALL_CRYSTAL,1,true) then oldRoutes[name]=nil end end
local function forgetRoutes() table.clear(solid) table.clear(minedOut) table.clear(routes) oldRoutes={} plan=nil end
connect(workspace.ImportantParts.Regen:GetPropertyChangedSignal("Transparency"),function() if workspace.ImportantParts.Regen.Transparency~=1 then forgetRoutes() table.clear(mined.holes) mined.holeCount=0 end finish.reset()
	table.clear(finish.left) finish.count=0 end)
--The Defective Base challenge disables odd teleporter levels, and stepping on the pad with one selected jams it for the whole server
local function oddLevelsWork() local data=playerData() return data~=nil and type(data.Challenges)=="table" and not data.Challenges["Defective Base"] end
--Places a route can start from: every unlocked checkpoint, plus the top of the mine
local function routeStarts() local starts={{name="Surface",position=SURFACE_START}} local level,oddWorks=tpLevel(),oddLevelsWork() for _,layer in ipairs(RS.Layers:GetChildren()) do
	local required,pos=layer:FindFirstChild("TPLevel"),layer:FindFirstChild("TPPos") if required and pos and pos.Value.Y<=deep.limit() and required.Value<=level and (required.Value%2==0 or oddWorks) then table.insert(starts,{name=layer.Name,position=pos.Value,layer=layer}) end end return starts end
local function sidewaysAxes(dir) if dir=="Y" then if state.digAlongX then return "X","Z" end return "Z","X" elseif dir=="X" then return "Z","Y" end return "X","Y" end
local AXES={"X","Y","Z"}
--Sorts ores into as few tunnels as possible
local function groupOres(infos) local remaining,groups=table.clone(infos),{} while #remaining>0 do local best for _,seed in ipairs(remaining) do for _,depth in ipairs(seed.depths) do
	local group={names={seed.name},members={[seed]=true},score=seed.coverage(depth)} group.direction,group.depths,group.low,group.high=seed.direction,{depth},{},{} for _,axis in ipairs(AXES) do
	group.low[axis],group.high[axis]=seed.low[axis],seed.high[axis] end for _,other in ipairs(remaining) do local share=other~=seed and other.direction==seed.direction and other.coverage(depth) or 0
	if share>=0.4 then local low,high,fits={},{},true for _,axis in ipairs(AXES) do low[axis],high[axis]=group.low[axis],group.high[axis] if other.low[axis]~=other.high[axis] then
	if low[axis]==high[axis] then low[axis],high[axis]=other.low[axis],other.high[axis] else low[axis]=math.max(low[axis],other.low[axis]) high[axis]=math.min(high[axis],other.high[axis]) end
	fits=fits and low[axis]<high[axis] end end if fits then group.low,group.high=low,high group.members[other]=true group.score=group.score+share table.insert(group.names,other.name) end end end
	table.sort(group.names) group.name=table.concat(group.names," + ") if not best or group.score>best.score+0.02 then best=group elseif group.name==best.name and group.score>best.score-0.02 then
	table.insert(best.depths,depth) end end end table.insert(groups,best) for index=#remaining,1,-1 do if best.members[remaining[index]] then table.remove(remaining,index) end end end return groups end
--The sheets of barrier blocks, as { name, axis, position, low, high }
local barriers={}
for _,def in ipairs(Ores:GetChildren()) do local data=isBarrier(def.Name) and def:FindFirstChild("SpawnData") for _,point in ipairs(data and data:GetChildren() or {}) do if point:GetAttribute("Percent")==100 then
	table.insert(barriers,{name=def.Name,axis=data:GetAttribute("Direction"),position=point:GetAttribute("Depth"),low=data:GetAttribute("Min"),high=data:GetAttribute("Max"),}) end end end
--The barriers to break on the way from one place to another, as a set of names
local function barriersBetween(from,to) local found,locked={},nil for _,barrier in ipairs(barriers) do local axis=barrier.axis local between=(barrier.position-from[axis])*(to[axis]-barrier.position)>0
	if between and (axis=="Y" or (to.Y>=barrier.low.Y and to.Y<=barrier.high.Y)) then found[barrier.name]=true if not canMine(barrier.name) then locked=barrier.name end end end return found,locked end
function canReach(axis,depth) if axis~="Y" then return true end for _,start in ipairs(routeStarts()) do if math.abs(start.position.X)<2500 then local _,locked=barriersBetween(start.position,{X=start.position.X,Y=depth,Z=start.position.Z})
	if not locked then return true end end end return false end
--If an ore is most common behind a locked barrier or below the depth limit, looks for the best depth before that. The second result is how common it is there, if the limit is the reason
local function withinReach(info) local limit=info.direction=="Y" and deep.limit() or math.huge local opts,fine={},{} for _,depth in ipairs(info.depths) do if depth<=limit and canReach(info.direction,depth) then table.insert(fine,depth) end end
	if #fine==#info.depths then return info elseif #fine>0 then local other=table.clone(info) other.depths=fine return other end for _,point in ipairs(info.compared) do
	table.insert(opts,point.depth) end for _,barrier in ipairs(barriers) do if barrier.axis==info.direction then table.insert(opts,barrier.position-3) end end if limit<math.huge then table.insert(opts,limit-2) table.insert(opts,limit) end local best,most=nil,0
	for _,depth in ipairs(opts) do local coverage=info.coverage(depth) if coverage>most and depth<=limit and canReach(info.direction,depth) then best,most=depth,coverage end end if not best then return info end
	local other=table.clone(info) other.depths={best} return other,math.min(table.unpack(info.depths))>limit and most or nil end
--Returns nil and the reason if there is no way to get there
local function planRoute(group) local low,high,dir,depths=group.low,group.high,group.direction,group.depths local function clampToRange(axis,value) if low[axis]==high[axis] then return value end
	local margin=math.min(2,(high[axis]-low[axis])/2) return math.clamp(value,low[axis]+margin,high[axis]-margin) end local best,blocked for _,start in ipairs(routeStarts()) do
	if dir=="X" or low.X~=high.X or math.abs(start.position.X)<2500 then for _,depth in ipairs(depths) do local goal={} for _,axis in ipairs({"X","Y","Z"}) do goal[axis]=math.round(axis==dir and depth or clampToRange(axis,start.position[axis])) end
	local cost=math.abs(goal.X-start.position.X)+math.abs(goal.Y-start.position.Y)+math.abs(goal.Z-start.position.Z) local walls,locked=barriersBetween(start.position,goal) for name in pairs(walls) do
	cost=cost+Ores[name].Strength.Value*4 end if locked then blocked=locked elseif not best or cost<best.cost then best={start=start,goal=goal,cost=cost} end end end end if not best then return nil,blocked and "getting to "..group.name.." means breaking "..blocked..", which needs level "..reqLevel(blocked)
	or "no checkpoint leads to "..group.name end local sideways,shift=sidewaysAxes(dir) local limits={} for _,axis in ipairs({"X","Y","Z"}) do if low[axis]~=high[axis] then limits[axis]={low[axis],high[axis]}
	else limits[axis]=axis=="Y" and {5,20000} or {-SIDE_LIMIT,SIDE_LIMIT} end end limits.Y={math.min(limits.Y[1],deep.limit()),math.min(limits.Y[2],deep.limit())} return {name=group.name,start=best.start,goal=best.goal,depthAxis=dir,sideways=sideways,shift=shift,
	limits=limits,sign=best.goal[sideways]>0 and -1 or 1,phase="travel",failures=0,} end
--For "Any rare ore" there is no single best layer, so dig sideways from where you are
local function planFromHere(root) local x,y,z=toGrid(root.Position) local sideways,shift=sidewaysAxes("Y") local here={X=x,Y=math.max(math.min(y,deep.limit()),3),Z=z} return {name=ANY_RARE,start={name="here",position=Vector3.new(x,math.max(y,3),z)},
	goal=here,depthAxis="Y",sideways=sideways,shift=shift,limits={X={x-1000,x+1000},Y={3,30000},Z={z-1000,z+1000}},sign=here[sideways]>0 and -1 or 1,phase="sideways",failures=0,} end
--Puts a route back where it was when the script last ran in this server
local function restoreRoute(route) local old=oldRoutes[route.name] oldRoutes[route.name]=nil if type(old)=="table" then pcall(function() local tip=Vector3.new(old.tip[1],old.tip[2],old.tip[3])
	local goal,limits={},{} for _,axis in ipairs(AXES) do goal[axis]=old.goal[axis]+0 limits[axis]={old.limits[axis][1]+0,old.limits[axis][2]+0} end limits.Y[2]=math.min(limits.Y[2],deep.limit()) if tip.Y>deep.limit() then return end
	if old.replan or goal.Y>deep.limit() then route.tip,route.phase=tip,"travel" for _,axis in ipairs(AXES) do if axis~=route.depthAxis then route.goal[axis]=math.clamp(tip[axis],route.limits[axis][1],route.limits[axis][2]) end end return end route.tip,route.goal,route.limits=tip,goal,limits
	route.sign=old.sign==-1 and -1 or 1 route.phase=old.phase=="sideways" and "sideways" or "travel" end) end return route end
--The tunnel for a group of ores
local function routeFor(group) if routes[group.name] then return routes[group.name] elseif not oldRoutes[group.name] then for _,route in pairs(routes) do local axis=route.depthAxis
	local suits=route.tip~=nil and route.name~=ANY_RARE for info in pairs(group.members) do suits=suits and info.direction==axis and info.coverage(route.goal[axis])>=0.7 for _,other in ipairs(AXES) do
	if other~=axis and info.low[other]~=info.high[other] then suits=suits and route.tip[other]>=info.low[other] and route.tip[other]<=info.high[other] end end end if suits then
	local adopted=table.clone(route) adopted.name,adopted.goal=group.name,table.clone(route.goal) return adopted end end end local route,reason=planRoute(group) if not route then return nil,reason end return restoreRoute(route) end
--Every tunnel needed for these ores
local function makePlan(targets,root) local infos,problem,low={},nil,{} for name in pairs(targets) do if not table.find(CATS,name) then local info=spawnInfo(name) if not canMine(name) then
	problem=name.." needs level "..reqLevel(name) elseif not info then problem="the game has no spawn data for "..name elseif #info.depths==0 then problem=name.." has no depth underground to dig to"
	elseif deep.reason(name) then table.insert(low,(deep.reason(name))) else local near,common=withinReach(info) table.insert(infos,near) local key=name..deep.limit() if common and common<0.98 and not deep.warned[key] then
	deep.warned[key]=true notify(name.."'s best level is too deep",name.." is most common at Y "..fmtNum(info.depths[1])..", lower than "..deep.name()..". It's mined at Y "..fmtNum(near.depths[1]).." instead.",12) end end end end
	table.sort(infos,function(a,b) return a.name<b.name end) local result={targets=targets,version=selVer,routes={},index=1}
	for _,group in ipairs(groupOres(infos)) do local route,reason=routeFor(group) if route then routes[group.name]=route table.insert(result.routes,route) else problem=reason end end
	if #infos==0 and targets[ANY_RARE] then routes[ANY_RARE]=routes[ANY_RARE] or restoreRoute(planFromHere(root)) table.insert(result.routes,routes[ANY_RARE]) end local function rank(route) local best=math.huge for _,name in ipairs(string.split(route.name," + ")) do
	best=math.min(best,(type(targets[name])=="number" and targets[name] or 1)*100000+route.goal.Y) end return best end table.sort(result.routes,function(a,b) return rank(a)<rank(b) end) savedRouteName="" if #low>0 then table.sort(low) if problem then table.insert(low,1,problem) end problem=table.concat(low,"; ") end return result,problem end
--Plans again when the limit changes, through an upgrade or the override
function deep.check() local limit=deep.limit() if deep.box then local optimal=deep.optimal() deep.box.PlaceholderText=optimal and fmtNum(optimal) or "no limit" end if limit==math.huge then return end
	local last=deep.last or saved("depthLimit",0) deep.last=limit if last>0 and last~=limit then for name,route in pairs(routes) do if route.tip then
	oldRoutes[name]={replan=true,tip={route.tip.X,route.tip.Y,route.tip.Z},goal=route.goal,limits=route.limits} end end for _,old in pairs(oldRoutes) do old.replan=true end table.clear(routes) plan=nil selVer=selVer+1 end end
--Uses the game's own checkpoint: choose the layer, then step on the Teletron pad
local function travelToLayer(start,go) local teletron=workspace:FindFirstChild("Teletron") local teleporter=teletron and teletron:FindFirstChild("Teleporter") local pad=teletron and teletron:FindFirstChild("ChangeColour") and teletron.ChangeColour:FindFirstChild("teleport")
	local sel=Plr:FindFirstChild("LayerTeleport") if not teleporter or not pad or not sel then return false end local cur=session local root=cur.root local function waitFor(seconds,condition)
	local deadline=os.clock()+seconds while os.clock()<deadline do if condition() then return true end if not alive or session~=cur or getRoot()~=root or not go() then return false end
	task.wait() end return condition() end local original=sel.Value teleporter.FindPlayer:FireServer(start.name) local arrived=false if waitFor(3,function() return sel.Value==start.name end) then
	local destination=toWorld(start.position.X,start.position.Y,start.position.Z) cur.paused=true for _=1,2 do root.CFrame=pad.CFrame+Vector3.new(0,4,0) root.AssemblyLinearVelocity=Vector3.zero
	arrived=waitFor(5,function() return (root.Position-destination).Magnitude<60 end) if arrived or session~=cur or not go() then break end root.CFrame=pad.CFrame+Vector3.new(0,30,0)
	task.wait(0.3) end cur.hold=arrived and CFrame.new(destination) or cur.home cur.paused=false end if sel.Value~=original and original~="" then teleporter.FindPlayer:FireServer(original) end
	if arrived then waitFor(6,function() return not flag("Teleporting") end) end return arrived end
--A barrier is only worth breaking when the place to dig to is on the other side of it
local function isInTheWay(name,cell,route) if route.phase~="travel" or not isBarrier(name) then return false end local axis=Ores[name].SpawnData:GetAttribute("Direction") return (cell[axis]-route.tip[axis])*(route.goal[axis]-cell[axis])>0 end
local function canDig(ore,cell,route) return (isSafeToDig(ore.Name) or isInTheWay(ore.Name,cell,route)) and isAvailable(ore) and not ore:FindFirstChild("AntiGen") end
--The best uncovered block near the tip
local function nextBlock(route,reach) local tip,goal,sideways,sign=route.tip,route.goal,route.sideways,route.sign local traveling=route.phase=="travel" local deepest=math.min(tip.Y+reach,math.max(deep.limit(),tip.Y)) local best,bestScore,bestCell
	for x=tip.X-reach,tip.X+reach do for y=math.max(tip.Y-reach,1),deepest do for z=tip.Z-reach,tip.Z+reach do local ore=cells[gridKey(x,y,z)] if ore then local dx,dy,dz=x-goal.X,y-goal.Y,z-goal.Z
	local score if traveling then score=math.sqrt(dx*dx+dy*dy+dz*dz) else local along=(sideways=="X" and x or sideways=="Y" and y or z)*sign local drift=(sideways~="X" and math.abs(dx) or 0)
	+(sideways~="Y" and math.abs(dy) or 0)+(sideways~="Z" and math.abs(dz) or 0) score=drift*0.7-along end if route.stone and not FILLER[ore.Name] then score=score+8 end if (not bestScore or score<bestScore) and not (y<4 and isCovered(ore)) then
	local cell=Vector3.new(x,y,z) if canDig(ore,cell,route) then best,bestScore,bestCell=ore,score,cell end end end end end end return best,bestCell,bestScore end
local function blocksNear(route) return (nextBlock(route,6))~=nil end
--An old hole at least 20 blocks closer to where the route is going than "from", or nil
function mined.bestHole(route,from) local goal,limit=route.goal,deep.limit() local function away(c) return math.sqrt((c.X-goal.X)^2+(c.Y-goal.Y)^2+(c.Z-goal.Z)^2) end local best,dist=nil,away(from)-20
	for _,entry in pairs(mined.holes) do local c=entry.cell local d=away(c) if d<dist and c.Y>=3 and c.Y<=limit and not watch.isDangerous(toWorld(c.X,c.Y,c.Z)) then local _,locked=barriersBetween(c,goal)
	if not locked then best,dist=c,d end end end return best end
--Puts the character in the best old hole, at the route's tip, or at its starting point
local function enterRoute(route,go) local hole=route.phase=="travel" and route.start.name~="here" and mined.bestHole(route,route.tip or route.start.position) if hole then local before=route.tip
	session.hold=CFrame.new(toWorld(hole.X,hole.Y,hole.Z)) route.tip,route.closest=hole,nil setStatus(string.format("taking an old hole to %s %d",route.depthAxis,hole[route.depthAxis])) local deadline=os.clock()+4
	while os.clock()<deadline and alive and session and go() do if nextBlock(route,12) then route.session=session return true end task.wait(0.1) end route.tip=before if not (alive and session and go()) then return false end
	mined.holes[mined.bucket(hole)]=nil mined.holeCount=mined.holeCount-1 end if route.tip then session.hold=CFrame.new(toWorld(route.tip.X,route.tip.Y,route.tip.Z)) setStatus("going back to the tunnel") local deadline=os.clock()+4
	while os.clock()<deadline and alive and session and go() do if blocksNear(route) then route.session=session return true end task.wait(0.1) end route.tip=nil if not (alive and session and go()) then return false end end
	local start=route.start if start.layer then setStatus("going to the "..start.name.." checkpoint") if not travelToLayer(start,go) then return false end else session.hold=CFrame.new(toWorld(start.position.X,start.position.Y-2,start.position.Z)) end
	route.tip=start.position route.phase=start.name=="here" and "sideways" or "travel" local deadline=os.clock()+4 while os.clock()<deadline and alive and session and go() do
	if nextBlock(route,12) then route.session=session return true end task.wait(0.1) end return false end
local function reachedGoal(route) for _,axis in ipairs({"X","Y","Z"}) do local value=route.tip[axis] if axis==route.depthAxis then if math.abs(value-route.goal[axis])>1 then return false end
	elseif value<route.limits[axis][1] or value>route.limits[axis][2] then return false end end return true end
--Turns around at the edge of the layer and comes back along a fresh lane
local function updateLane(route) local limit=route.limits[route.sideways] local value=route.tip[route.sideways] if (route.sign>0 and value>=limit[2]-3) or (route.sign<0 and value<=limit[1]+3) then
	route.sign=-route.sign local shiftLimit=route.limits[route.shift] local lane=route.goal[route.shift]+LANE_GAP if lane>shiftLimit[2] then lane=shiftLimit[1]+2 end route.goal[route.shift]=lane end end
--Digs one block of the route
local function digRoute(route,go) if route.session~=session then if not enterRoute(route,go) then if alive and session and go() then route.failures=route.failures+1 setStatus("couldn't reach the "..route.start.name.." start, retrying")
	task.wait(2) end return route.failures<3 end end if route.phase=="travel" and reachedGoal(route) then route.phase="sideways" for _,axis in ipairs({"X","Y","Z"}) do if axis~=route.depthAxis then
	route.goal[axis]=route.tip[axis] end end end if route.phase=="sideways" then updateLane(route) end local tipPosition=toWorld(route.tip.X,route.tip.Y,route.tip.Z) local burning=burningOre(tipPosition,BURN_RANGE,function(other) return isAvailable(other) and (orePos(other)-session.hold.Position).Magnitude<=MINE_REACH end)
	if burning then setStatus("clearing "..burning.Name.." out of the way") mineOre(burning,go,MINE_REACH) return true end local ore,cell,score=nextBlock(route,5) if not ore then
	ore,cell,score=nextBlock(route,20) end if not ore then route.failures=route.failures+1 route.session,route.tip=nil,nil return route.failures<3 end if route.phase=="travel" then
	if not route.closest or score<route.closest-0.5 then route.closest,route.sinceCloser=score,0 else route.sinceCloser=route.sinceCloser+1 if route.sinceCloser>200 then local axis=route.depthAxis=="Z" and "X" or "Z"
	route.goal[axis]=route.goal[axis]+15 route.closest,route.sinceCloser=nil,0 end end end local axis=route.depthAxis if route.stone then setStatus("mining stone to reset the mine ("..fmtNum(math.max(finish.remaining() or 0,0)).." blocks left)")
	elseif isBarrier(ore.Name) then setStatus("breaking through the "..ore.Name.." barrier") elseif route.phase=="travel" then setStatus(string.format("digging to %s %d, now at %d",axis,route.goal[axis],route.tip[axis]))
	else setStatus(string.format("searching along %s at %s %d (%s %d)",route.sideways,axis,route.tip[axis],route.sideways,route.tip[route.sideways])) end local started=os.clock()
	local pos=toWorld(cell.X,cell.Y,cell.Z) local nearBurning=burningOre(pos,90)~=nil if mineOre(ore,go,nearBurning and MINE_REACH or nil) then route.tip=cell route.failures=0
	route.trail=route.trail or {} table.insert(route.trail,pos) if #route.trail>4 then table.remove(route.trail,1) end local place=pos if nearBurning then place=session.hold.Position
	for _,behind in ipairs(route.trail) do if (behind-pos).Magnitude<=24 and not burningOre(behind,BURN_RANGE) then place=behind break end end end session.hold=CFrame.new(place)
	while lastAdded<started and os.clock()-started<0.3 do task.wait() end end return true end
local orePicker=Main:AddOrePicker({Name="Ores",Selected=state.ores,Amounts=state.needed,Search=function(query) return searchOres(query,CATS) end,Callback=function(added) selVer=selVer+1
	if added and isOre(added) and not canMine(added) then notify("Ore",added.." needs level "..reqLevel(added)..", so autofarm will skip it.") elseif added and isOre(added) and deep.reason(added) then notify("Too deep",deep.reason(added)..", so autofarm will skip it.",10) end end,})
local levelingBox=Main:AddTickbox({Name="For Leveling",Default=state.leveling,Callback=function(value) if value~=state.leveling then state.leveling=value selVer=selVer+1 end end,})
--The list under the tickbox, with one line for everything leveling mines
levelingBox.List=Main:AddLabel("")
levelingBox.List.LineHeight=1.2 levelingBox.List.Parent.Visible=false
checklist.box=Main:AddTickbox({Name="From Checklist",Default=state.checklist,Callback=function(value) if value~=state.checklist then state.checklist=value selVer=selVer+1 end end,})
checklist.list=Main:AddLabel("") checklist.list.LineHeight=1.2 checklist.list.Parent.Visible=false
local function showLines(list,lines) list.Text=table.concat(lines,"\n") list.Parent.Size=UDim2.new(1,-8,0,#lines*16+12) list.Parent.Visible=true end
--Shows how far along everything on the checklist is, and says so when it's complete
function checklist.show() if not state.checklist then checklist.list.Parent.Visible=false checklist.working=false return end local missing,complete,blocked={},{},{} for name in pairs(checklist.needed) do
	local text=name.." "..checklist.progress(name) if checklist.missing[name] then table.insert(missing,"\u{2022} "..text) elseif checklist.blocked[name] then table.insert(blocked,"\u{2022} "..text.." ("..checklist.blocked[name]..")")
	else table.insert(complete,"\u{2713} "..text) end end local lines={} for _,group in ipairs({missing,blocked,complete}) do table.sort(group) table.move(group,1,#group,#lines+1,lines) end
	if #lines==0 then lines[1]="Your checklist is empty. Pin something in the game first." end showLines(checklist.list,lines) if #missing>0 then checklist.working=true elseif checklist.working then
	checklist.working=false if #blocked>0 then notify("Checklist","Autofarm can't get the rest of your checklist.",12) elseif #complete>0 then notify("Checklist complete","You have everything on your checklist.",12) end end end
--Shows which ores leveling picked, and says so when a new level changes them
local shownLeveling
local function updateLevelingBox() levelingBox.Label.Text="For Leveling"..(state.leveling and leveling.after and "  (after the ores above)" or "") checklist.box.Label.Text="From Checklist"..(state.checklist and next(checklist.missing) and next(targets,nil) and (function() for name,tier in pairs(targets) do if tier==1 and not table.find(CATS,name) then return true end end end)() and "  (after your ores)" or "") if not state.leveling then
	levelingBox.List.Parent.Visible=false shownLeveling=nil return end local ores=describe(leveling.set) local lines={} for name in pairs(leveling.set) do table.insert(lines,"\u{2022} "..name..(leveling.layer and " ("..leveling.layer..")" or "")) end
	table.sort(lines) for _,cat in ipairs(CATS) do if targets[cat] then table.insert(lines,"\u{2022} "..cat) end end if #lines==0 then lines[1]="Nothing to mine at your level yet" end
	showLines(levelingBox.List,lines) if shownLeveling and shownLeveling~=ores then notify("Leveling","Autofarm now mines "..ores..".",8) end shownLeveling=ores end
local farmToggle=Main:AddToggle({Name="Enable Autofarm",Default=state.farming,Callback=function(value) state.farming=value end,})
Main:AddToggle({Name="Dig at the ore's best layer when none are found",Default=state.dig,Callback=function(value) state.dig=value end,})
deep.box=Main:AddNumber({Name="Max depth (empty = optimal depth)",Min=10,Default=deep.override,Callback=function(value) deep.override=value local optimal=deep.optimal()
	if value and optimal and value>optimal then notify("Max depth","Deeper than your optimal depth of "..fmtNum(optimal)..", you mine at a quarter of your power.",10) end end,})
Main:AddToggle({Name="Dig sideways along X instead of Z",Default=state.digAlongX,Callback=function(value) if value~=state.digAlongX then state.digAlongX=value forgetRoutes() end end,})
Main:AddToggle({Name="SafeMode (skip ores near players)",Default=state.safeMode,Callback=function(value) state.safeMode=value end,})
Main:AddToggle({Name="Auto Deposit",Default=state.deposit,Callback=function(value) state.deposit=value local id=newRun("deposit") local last=os.clock() while isCurrent("deposit",id) do
	if flag("Full") or os.clock()-last>60 then last=os.clock() depositAll() task.wait(2) end task.wait(0.5) end end,})
Main:AddToggle({Name="Use the medkit when autofarm gets hurt",Default=state.medkit,Callback=function(value) state.medkit=value end,})
Main:AddToggle({Name="Mine chests during autofarm",Default=state.chests,Callback=function(value) state.chests=value end,})
Main:AddToggle({Name="Get autofarm going again when it's stuck",Default=state.unstuck,Callback=function(value) state.unstuck=value end,})
Main:AddToggle({Name="Reset the mine when it's almost used up",Default=state.finish,Callback=function(value) state.finish=value end,})
--nil while there is enough left of the mine, then "sweep", then "stone"
function finish.phase() local left=finish.remaining() if not state.finish or not left or left>finish.START then if finish.active then finish.reset() end return nil end if not finish.active then
	finish.active=true notify("The mine is almost used up","Autofarm now looks for missed ores, then mines stone until the mine resets.",12) end if left<=finish.STONE then finish.swept=true end return finish.swept and "stone" or "sweep" end
--Ores in the ticked "All" categories, unless they have reached their amount
function finish.wants(name) if state.ores[name] and state.needed[name] and (owned(name) or 0)>=state.needed[name] then return false end for _,cat in ipairs(CATS) do if targets[cat] and isInCategory(cat,name) then return true end end return false end
--The game only loads the mine around the player, so go back to where something was left behind
function finish.visitNext(root,go) local best,dist for key,entry in pairs(finish.left) do if finish.wants(entry.name) and canMine(entry.name) and entry.cell.Y<=deep.limit()+1 then local away=(entry.stand-root.Position).Magnitude
	if not best or away<dist then best,dist=key,away end end end if not best then return false end local entry=finish.left[best] setStatus("sweeping the mine for missed ores ("..finish.count.." to check)")
	finish.forget(best) finish.visited[best]=true stopPickaxe() session.hold=CFrame.new(entry.stand) watch.still=0 local deadline=os.clock()+4 while alive and session and go() and not cells[best] and os.clock()<deadline and not flag("Teleporting") do
	task.wait(0.1) end return true end
--Near the surface there is nothing dangerous
function finish.stoneRoute(root) local choice,route=(finish.choice-1)%3+1,nil if choice==1 then local sideways,shift=sidewaysAxes("Y") route={start={name="Surface",position=SURFACE_START},
	goal={X=SURFACE_START.X,Y=math.min(40,deep.limit()),Z=SURFACE_START.Z},depthAxis="Y",sideways=sideways,shift=shift,limits={X={-SIDE_LIMIT,SIDE_LIMIT},Y={5,20000},Z={-SIDE_LIMIT,SIDE_LIMIT}},sign=1,
	phase="travel",failures=0,} elseif choice==2 and plan and plan.routes[plan.index] and plan.routes[plan.index].tip then route=table.clone(plan.routes[plan.index]) route.goal,route.session,route.failures=table.clone(route.goal),nil,0
	else route=planFromHere(root) end route.name,route.stone="Stone",true return route end
function finish.step(phase,root,go) if phase=="sweep" then if not finish.visitNext(root,go) then finish.swept=true notify("Sweep done","Nothing is left to collect, so autofarm mines stone until the mine resets.",10) end return 0 end
	finish.route=finish.route or finish.stoneRoute(root) if not digRoute(finish.route,go) then finish.route,finish.choice=nil,finish.choice+1 return 0.5 end return 0 end
--One worker does all mining, so features can't fight over the character
local function workerStep() deep.check() local finished=refreshTargets() updateLevelingBox() checklist.show() for _,name in ipairs(finished) do notify("Got enough "..name,"You have "..(not checklist.missing[name] and checklist.progress(name) or progText(name))..".",8) end
	if not (state.farming or state.autoRare) then cooling,recovering=false,false endSession() watch.wait("idle") setStatus("idle") return 0.2 end local root=getRoot() if not root then
	if not watch.dead then watch.dead=true watch.hurt() end watch.wait("idle") setStatus("waiting to respawn") return 1 end watch.dead=false local regenerating=workspace.ImportantParts.Regen.Transparency~=1
	if flag("Teleporting") or regenerating then setStatus(regenerating and "waiting for the mine to reset" or "waiting for the game to finish moving you") releaseSession() watch.wait(regenerating and "idle" or "move")
	if regenerating then interrupted=nil table.clear(chests.spots) table.clear(chests.loot) end return 0.5 end if flag("Full") then stopPickaxe() if state.deposit then watch.wait("deposit")
	setStatus("depositing") return 0.5 end setStatus("inventory full") if state.farming then notify("Autofarm stopped","Your inventory is full. Deposit it or turn on Auto Deposit.",8)
	farmToggle:Set(false) end endSession() return 1 end if medkit.isNeeded() then setStatus("using the medkit") medkit.use() return 0 end if not recovering and isHurt() then recovering=true
	watch.hurt() end local radiation,most=radNow() if radiation>most*0.4 and (recovering or radiation>=most*(isHazard() and 0.45 or 0.85)) then cooling=true end if recovering and recover() then
	watch.wait("health",(health())) setStatus(string.format("recovering health (%d of %d)",health())) return 0.25 end if cooling and coolDown() then watch.wait("radiation",-radNow())
	setStatus(string.format("letting radiation wear off (%d of %d)",radNow())) return 0.25 end watch.waiting=nil if session and session.leftTunnel then session.leftTunnel=nil
	if finish.route then finish.route.session=nil end for _,route in pairs(routes) do route.session=nil end end if state.farming and not state.leveling and next(targets)==nil and (next(state.ores)~=nil or next(checklist.needed)~=nil) then
	notify("Autofarm finished",next(state.ores)==nil and "There is nothing left to get from your checklist." or "You have all the ores you asked for: "..describe(state.ores,true)..".",12)
	farmToggle:Set(false) return 0.2 end local origin=root.Position local targets,version=targets,selVer local farming=state.farming and next(targets)~=nil if plan and (plan.targets~=targets or plan.version~=version) then
	plan=nil end local phase=farming and finish.phase() or nil local rare=state.autoRare and nearestRare(origin) or nil local wantsChests=not rare and state.farming and state.chests and phase~="stone"
	local loot=wantsChests and chests.nearestLoot(origin) or nil local wantsCrates=not rare and farming and targets[ALL_CRATES] and phase~="stone" local chest=not loot and (wantsChests or wantsCrates) and nearestOre(origin,function(name) return (wantsChests and isChest(name)) or (wantsCrates and isCrate(name)) end) or nil
	local ore=rare or loot or chest if not ore and phase=="sweep" then ore=nearestOre(origin,finish.wants) elseif not ore and farming and not phase then local inTunnel=plan and state.dig and plan.routes[plan.index].tip
	ore=nearestOre(origin,matchesSelection,inTunnel and 360 or nil) end local function go() if rare then return state.autoRare elseif loot or (chest and isChest(chest.Name)) then return state.farming and state.chests end return state.farming and selVer==version end
	local digging=false for name in pairs(targets) do digging=digging or (farming and state.dig and not UNCOVERED_ONLY[name]) end if not ore and not digging and not phase then
	watch.wait("idle") if farming and state.dig then endSession() setStatus("waiting for "..string.lower(describe(targets)).." to be uncovered") elseif farming then setStatus("no match for "..describe(targets).." yet")
	stopPickaxe() else endSession() setStatus(state.farming and "tick an ore to mine first" or "watching for rare ores") end return 0.5 end if not ensureSession(root) then notify("Mining stopped","No pickaxe found.")
	farmToggle:Set(false) return 2 end if chest then chests.tries[chest]=(chests.tries[chest] or 0)+1 if chests.tries[chest]>3 then chests.tries[chest]=nil skipOre(chest,600) return 0 end
	if isChest(chest.Name) then chests.spots[gridKey(toGrid(orePos(chest)))]=true end end if ore then local progress=targets[ore.Name]==1 and progText(ore.Name) or checklist.progress(ore.Name)
	setStatus("mining "..ore.Name..(progress and " ("..progress..")" or loot and " from a chest" or "")) mineOre(ore,go) return 0 end if phase then return finish.step(phase,root,go) end
	local problem,failed if not plan then plan,problem=makePlan(targets,root) end local route=plan.routes[plan.index]
	if route and not digRoute(route,go) then problem,failed="there was no way to dig from the "..route.start.name.." start",true routes[route.name]=nil if plan then table.remove(plan.routes,plan.index)
	plan.index,plan.since=1,nil end end if problem then if plan and #plan.routes>0 then notify("Autofarm","Skipping some ores: "..problem..".",10) elseif failed and state.unstuck and watch.tries<3 then
	plan=nil watch.failed=true return 2 else plan=nil notify("Autofarm stopped","Can't dig: "..problem..".",10) farmToggle:Set(false) end end return 0 end
function watch.startWorker() watch.worker=task.spawn(function() while alive do local ok,result=pcall(workerStep) if not ok then if not alive then break end warn("[MM2 Utility] Mining error: "..tostring(result))
	watch.waiting=nil pcall(endSession) result=2 end task.wait(result) end end) end
watch.startWorker()
--Returns why autofarm is stuck and how strongly to step in, or nil while it's fine
function watch.problem(passed) local now,waiting=os.clock(),watch.waiting local patience=math.min(2^math.max(watch.tries-3,0),8) if watch.failed then return "it couldn't dig from there",2
	elseif watch.avoid then return "you kept getting hurt in one spot, so it avoids that for 10 minutes",2 elseif waiting then local limit=watch.WAIT_LIMITS[waiting.kind] if not limit or now-waiting.since<limit*patience then return nil
	elseif waiting.kind=="deposit" then return "the inventory stays full",0 end return waiting.kind=="move" and "the game kept holding the character" or waiting.kind=="health" and "health wasn't coming back"
	or "radiation wasn't wearing off",3 end watch.still=watch.still+passed if watch.still>=(watch.LIMIT+watch.extra)*patience then return "nothing was breaking",1 end if now-watch.minute>=60 then
	local pushed=watch.moves>=15 and watch.blocks<30 watch.minute,watch.moves,watch.blocks=now,0,0 if pushed then return "the game kept moving you away",2 end end return nil end
--Step 1: let go of everything, leave the block alone and go back in
function watch.help(reason,step) if step==0 then if watch.waiting then watch.waiting.since=os.clock()+300 end depositAll() notify("Autofarm is waiting","Your inventory stays full even after depositing.",12) return end
	watch.tries=watch.tries+1 step=math.clamp(math.max(step,watch.tries),1,3) if watch.worker then pcall(task.cancel,watch.worker) end setStatus("stuck, trying again") releaseSession()
	local char=Plr.Character local hum=char and char:FindFirstChildOfClass("Humanoid") if hum then hum:UnequipTools() end table.clear(solid) if watch.ore and isMinable(watch.ore) then
	skipOre(watch.ore,600) end if step>=2 then local route=plan and plan.routes[plan.index] if route then for axis,limit in pairs(route.limits) do if axis~=route.depthAxis then
	local low,high=math.min(limit[1]+2,limit[2]),math.max(limit[2]-2,limit[1]) route.goal[axis]=math.clamp(math.round(route.start.position[axis]+math.random(-40,40)),math.min(low,high),math.max(low,high)) end end
	route.tip,route.phase,route.failures=nil,"travel",0 route.closest,route.sinceCloser=nil,0 end end for _,route in pairs(routes) do route.session=nil end if finish.route then
	finish.route,finish.choice=nil,finish.choice+1 end if step==3 then interrupted=nil RS.TeleportTo:FireServer("Surface") local started=os.clock() repeat task.wait(0.2) until not alive or os.clock()-started>8 or (os.clock()-started>1.5 and not flag("Teleporting"))
	else task.wait(0.5) end notify("Autofarm was stuck",string.upper(string.sub(reason,1,1))..string.sub(reason,2)..". "..(watch.tries>3 and "It keeps trying, with longer breaks in between."
	or step==1 and "It left that block alone and went on." or step==2 and "It started a new tunnel." or "It went to the surface and started over."),10) watch.still,watch.extra,watch.since,watch.helpedAt=0,0,0,os.clock()
	watch.minute,watch.moves,watch.blocks=os.clock(),0,0 watch.waiting,watch.failed,watch.avoid,watch.ore=nil,nil,nil,nil if alive then watch.startWorker() end end
if Plr:FindFirstChild("Teleporting") then connect(Plr.Teleporting:GetPropertyChangedSignal("Value"),function() if Plr.Teleporting.Value then watch.moves=watch.moves+1 end end) end
task.spawn(function() local last=os.clock() while alive do task.wait(0.5) local now=os.clock() local passed=math.min(now-last,1) last=now if watch.tries>0 and watch.since>=20 and now-watch.helpedAt>60 then
	watch.tries=0 end if alive and state.unstuck and (state.farming or session) then local reason,step=watch.problem(passed) if reason then local ok,err=pcall(watch.help,reason,step)
	if not ok and alive then warn("[MM2 Utility] Couldn't restart autofarm: "..tostring(err)) watch.still,watch.waiting,watch.failed,watch.avoid=0,nil,nil,nil if not watch.worker or coroutine.status(watch.worker)=="dead" then
	watch.startWorker() end end end else watch.still,watch.failed=0,nil end end end)
--## Ore ESP
local EspFolder=create("Folder",{Name="EndsMM2UtilityESP"},Gui.Parent)
local espItems={}
local function removeEsp(ore) local item=espItems[ore] if item then espItems[ore]=nil item.box:Destroy() item.tag:Destroy() end end
local function clearEsp() for ore in pairs(espItems) do removeEsp(ore) end end
local function addEsp(ore) local def=Ores:FindFirstChild(ore.Name) local oreColor=def and def:FindFirstChild("OreColor") local color=oreColor and oreColor.Value or Color3.fromRGB(255,80,60)
	local adornee=ore:IsA("Model") and (ore.PrimaryPart or ore:FindFirstChildWhichIsA("BasePart",true)) or ore local box=create("BillboardGui",{Adornee=adornee,Size=UDim2.new(6,8,6,8),
	AlwaysOnTop=true,LightInfluence=0,},EspFolder) local fill=create("Frame",{Size=UDim2.new(1,-4,1,-4),Position=UDim2.fromOffset(2,2),BackgroundColor3=color,BackgroundTransparency=0.55,},box)
	create("UIStroke",{Color=Color3.new(0,0,0),Thickness=1.5},fill) local tag=create("BillboardGui",{Adornee=adornee,Size=UDim2.fromOffset(220,38),StudsOffsetWorldSpace=Vector3.new(0,5,0),
	SizeOffset=Vector2.new(0,0.5),AlwaysOnTop=true,LightInfluence=0,},EspFolder) local text=create("TextLabel",{Text=ore.Name,AnchorPoint=Vector2.new(0.5,0),Position=UDim2.fromScale(0.5,0),
	Size=UDim2.new(0,0,1,0),AutomaticSize=Enum.AutomaticSize.X,BackgroundColor3=Color3.fromRGB(15,16,20),BackgroundTransparency=0.25,TextColor3=color:Lerp(Color3.new(1,1,1),0.5),
	Font=Enum.Font.GothamBold,TextSize=14,},tag) round(text,4) create("UIPadding",{PaddingLeft=UDim.new(0,6),PaddingRight=UDim.new(0,6)},text) espItems[ore]={box=box,tag=tag,text=text} end
local function espAccepts(name) local wanted=state.espOres return wanted[name]==true or (wanted[ANY_RARE]==true and oreRarity(name)~=nil) or (wanted[ALL_CRATES]==true and isCrate(name))
	or (wanted[ALL_ORES]==true and isOre(name) and (state.espFiller or not FILLER[name])) end
local espStatus=Esp:AddLabel("ESP is off")
local function updateEsp() local camera=workspace.CurrentCamera local origin=camera and camera.CFrame.Position or Vector3.zero local found={} local accepted={} for _,chunk in ipairs(Mine:GetChildren()) do
	for _,ore in ipairs(chunk:GetChildren()) do local name=ore.Name if accepted[name]==nil then accepted[name]=espAccepts(name) end if accepted[name] and isMinable(ore) and not isPlaced(ore) then
	table.insert(found,{ore=ore,distance=(orePos(ore)-origin).Magnitude}) end end end table.sort(found,function(a,b) return a.distance<b.distance end) local keep={} for index=1,math.min(#found,ESP_LIMIT) do
	local ore,dist=found[index].ore,found[index].distance keep[ore]=true if not espItems[ore] then addEsp(ore) end local x,y,z=toGrid(orePos(ore)) espItems[ore].text.Text=string.format("%s [%dm]\nX %d  Y %d  Z %d",ore.Name,dist/6,x,y,z) end
	for ore in pairs(espItems) do if not keep[ore] then removeEsp(ore) end end if #found>0 then espStatus.Text="Showing "..math.min(#found,ESP_LIMIT).." uncovered: "..describe(state.espOres)
	else espStatus.Text="None uncovered right now: "..describe(state.espOres) end end
Esp:AddToggle({Name="Ore ESP",Default=state.esp,Callback=function(value) state.esp=value if not value then clearEsp() espStatus.Text="ESP is off" end end,})
Esp:AddOrePicker({Name="Show",Selected=state.espOres,Everything=ALL_ORES,Search=function(query) return searchOres(query,{ALL_ORES,ANY_RARE,ALL_CRATES}) end,Callback=function() end,})
Esp:AddToggle({Name="Include Stone and Cloud in All ores",Default=state.espFiller,Callback=function(value) state.espFiller=value end,})
task.spawn(function() while alive do if state.esp then local ok,err=pcall(updateEsp) if not ok then warn("[MM2 Utility] ESP error: "..tostring(err)) end end task.wait(0.5) end end)
--## Mined tab
do local summary=Mined:AddLabel("") Mined:AddButton({Name="Clear the list",Callback=function(label) if label.Text=="Clear the list" then label.Text="Click again to clear the list"
	task.wait(3) else table.clear(mined.counts) mined.changed=true end label.Text="Clear the list" end,}) local showList=Mined:AddList() local function update() local entries,total,rares={},0,0
	for name,count in pairs(mined.counts) do local rarity=oreRarity(name) total=total+count rares=rares+(rarity and count or 0) table.insert(entries,{name=name,count=count,rarity=rarity or 0,
	text=rarity and "\u{2605} "..name.." (1 in "..fmtNum(rarity)..")" or name,side=fmtNum(count),color=rarity and Color3.fromRGB(255,205,70) or nil,}) end table.sort(entries,function(a,b)
	if a.rarity~=b.rarity then return a.rarity>b.rarity elseif FILLER[a.name]~=FILLER[b.name] then return not FILLER[a.name] elseif a.count~=b.count then return a.count>b.count end return a.name<b.name end)
	if #entries==0 then entries[1]={text="Nothing mined yet",color=COLORS.muted} end summary.Text="Mined by autofarm: "..fmtNum(total)..(rares>0 and ", "..fmtNum(rares).." rare" or "")
	showList(entries) end task.spawn(function() while alive do if mined.changed then mined.changed=false update() end task.wait(0.5) end end) end
--## Rare ore alerts
local function rareAlert(ore) local root=getRoot() local where=root and string.format(", %d studs away",(orePos(ore)-root.Position).Magnitude) or "" notify("Rare ore: "..ore.Name,"1 in "..fmtNum(oreRarity(ore.Name))..where,13)
	local sound=create("Sound",{SoundId=ALERT_SOUND,Volume=3},Gui) sound:Play() task.delay(5,function() sound:Destroy() end) end
local function checkRare(ore) if not oreRarity(ore.Name) then return end task.wait(0.2) if alive and isMinable(ore) and not isPlaced(ore) and not rareOres[ore] then rareOres[ore]=true
	rareAlert(ore) end end
onOreAdded=checkRare for ore in pairs(table.clone(cellOf)) do task.spawn(checkRare,ore) end
--## Misc tab
Misc:AddToggle({Name="Auto-collect rare ores when they appear",Default=state.autoRare,Callback=function(value) state.autoRare=value end,})
local Zombies=workspace:FindFirstChild("Zombies")
Misc:AddToggle({Name="No Zombies",Default=state.noZombies,Callback=function(value) state.noZombies=value if value and Zombies then Zombies:ClearAllChildren() end end,})
if Zombies then connect(Zombies.ChildAdded,function(zombie) if state.noZombies then task.wait(0.1) zombie:Destroy() end end) end
local oldLight
local function setFullBright(enabled) local atmos=Lighting:FindFirstChildOfClass("Atmosphere") if enabled and not oldLight then oldLight={properties={FogEnd=Lighting.FogEnd,
	FogStart=Lighting.FogStart,Brightness=Lighting.Brightness,ClockTime=Lighting.ClockTime,Ambient=Lighting.Ambient,},density=atmos and atmos.Density,effects={},} for _,effect in ipairs(Lighting:GetChildren()) do
	if effect:IsA("PostEffect") then oldLight.effects[effect]=effect.Enabled effect.Enabled=false end end elseif not enabled and oldLight then for key,value in pairs(oldLight.properties) do
	Lighting[key]=value end for effect,wasEnabled in pairs(oldLight.effects) do effect.Enabled=wasEnabled end if atmos and oldLight.density then atmos.Density=oldLight.density end
	oldLight=nil end end
Misc:AddToggle({Name="FullBright",Default=state.fullBright,Callback=function(value) state.fullBright=value setFullBright(value) end,})
connect(RunS.RenderStepped,function() if state.fullBright then Lighting.FogStart=0 Lighting.FogEnd=100000 Lighting.Brightness=2 Lighting.ClockTime=13 Lighting.Ambient=Color3.fromRGB(170,170,170)
	local atmos=Lighting:FindFirstChildOfClass("Atmosphere") if atmos then atmos.Density=0 end end end)
Misc:AddButton({Name="Teleport to Ore",Callback=function() local root=getRoot() local ore=root and nearestOre(root.Position,matchesSelection) if ore and not session then root.AssemblyLinearVelocity=Vector3.zero
	root.CFrame=CFrame.new(orePos(ore)+Vector3.new(0,6.2,0)) elseif not ore then notify("Teleport","No match for "..describe(targets).." is uncovered in the mine right now.") end end,})
Misc:AddButton({Name="Return to Surface",Callback=function() if getRoot() and not session and not flag("Teleporting") then RS.TeleportTo:FireServer("Surface") end end,})
Misc:AddKeybind({Name="Show/hide menu key"})
--## Saving settings and progress
local function selectionList(set) local names={} for name in pairs(set) do table.insert(names,name) end table.sort(names) return names end
local lastSaved
local function saveConfig() local data={holesLeft=finish.remaining() or 0,holes={},maxDepth=deep.override or 0,depthLimit=deep.last or 0,ores=selectionList(state.ores),espOres=selectionList(state.espOres),needed=state.needed,mined=mined.counts,menuKey=menuKey.Name,windowX=Win.AbsolutePosition.X,
	windowY=Win.AbsolutePosition.Y,windowWidth=winSize.X,windowHeight=winSize.Y,jobId=game.JobId,currentRoute=plan and plan.routes[plan.index] and plan.routes[plan.index].name or savedRouteName,
	routes=table.clone(oldRoutes),} for key,value in pairs(state) do if type(value)=="boolean" then data[key]=value end end for _,tab in ipairs(tabs) do if tab.page.Visible then
	data.tab=tab.button.Text end end for name,route in pairs(routes) do if route.tip then data.routes[name]={tip={route.tip.X,route.tip.Y,route.tip.Z},goal=route.goal,limits=route.limits,
	sign=route.sign,phase=route.phase,} end end for _,entry in pairs(mined.holes) do table.insert(data.holes,{entry.cell.X,entry.cell.Y,entry.cell.Z}) end data.left={} for _,entry in pairs(finish.left) do local cell,stand=entry.cell,entry.stand table.insert(data.left,{entry.name,cell.X,cell.Y,cell.Z,math.round(stand.X),math.round(stand.Y),math.round(stand.Z)}) end
	table.sort(data.left,function(a,b) return a[2]*1e8+a[3]*1e4+a[4]<b[2]*1e8+b[3]*1e4+b[4] end) local text=Http:JSONEncode(data) if text~=lastSaved then writefile(CONFIG_FILE,text)
	lastSaved=text end end
task.spawn(function() local warned=false local lastSummary while alive do local summary=describe(state.ores,true) if summary~=lastSummary then lastSummary=summary orePicker.Update() end
	task.wait(3) local ok,err=pcall(function() if alive then saveConfig() end end) if not ok and not warned then warned=true warn("[MM2 Utility] Couldn't save settings: "..tostring(err)) end end end)
--## Unload
local function unload() if not alive then return end pcall(saveConfig) alive=false for key,value in pairs(state) do if type(value)=="boolean" then state[key]=false end end
	for _,conn in ipairs(connections) do conn:Disconnect() end for _,watchers in pairs(chunkWatchers) do for _,conn in ipairs(watchers) do conn:Disconnect() end end pcall(endSession)
	setFullBright(false) clearEsp() EspFolder:Destroy() Gui:Destroy() env.EndsMM2UtilityUnload=nil end
env.EndsMM2UtilityUnload=unload CloseButton.MouseButton1Click:Connect(unload) notify("End's MM2 Utility","Press "..menuKey.Name.." to show or hide the menu.",6)
print("[MM2 Utility] Loaded")
