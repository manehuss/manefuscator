--[[
	ANIMATION MENU: every animation bundle, mixes, saved combos and a pose studio

	HOW TO USE
	  Run this script in your executor. That's all.

	SAVING
	  Everything is saved in your executor's workspace folder "AnimMenu" (favorites, mixes, settings).

	AUTO RE-EXECUTE
	  - Server hops / teleports: handled for you (needs queue_on_teleport; this script saves a
	    copy of itself to AnimMenu/main.lua so it can start again in the next place).
	  - Leaving and re-joining a game: put this one line in your executor's auto-execute list/folder:
	        pcall(function() loadstring(readfile("AnimMenu/main.lua"))() end)
	    (run this full script once first so that file exists).
]]

local KEY = "AnimMenu"
local SRC = [==[
--[[
	ANIMATION MENU
	Bundles, search, filters, favorites, mixes, saved combos and a pose studio.
	Everything is saved to your executor's workspace folder "AnimMenu".
]]

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local AssetService = game:GetService("AssetService")
local AvatarEditorService = game:GetService("AvatarEditorService")

local player = Players.LocalPlayer
while not player do
	task.wait(0.1)
	player = Players.LocalPlayer
end

local KEY = "AnimMenu"
local GUI_NAME = "AnimMenuGui"

---------------------------------------------------------------------- previous run cleanup
-- Re-running the script first removes the old copy (GUI, connections), so nothing stacks up.
local genv = (type(getgenv) == "function" and getgenv()) or _G
do
	local prev = genv.__AnimMenuInstance
	if type(prev) == "table" and type(prev.destroy) == "function" then
		pcall(prev.destroy)
	end
end

local Inst = { alive = true, conns = {}, cleanups = {} }
genv.__AnimMenuInstance = Inst

local function track(conn)
	Inst.conns[#Inst.conns + 1] = conn
	return conn
end

local function onCleanup(fn)
	Inst.cleanups[#Inst.cleanups + 1] = fn
end

function Inst.destroy()
	if not Inst.alive then
		return
	end
	Inst.alive = false
	for i = #Inst.cleanups, 1, -1 do
		pcall(Inst.cleanups[i])
	end
	for _, c in ipairs(Inst.conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	if Inst.gui then
		pcall(function()
			Inst.gui:Destroy()
		end)
	end
	if genv.__AnimMenuInstance == Inst then
		genv.__AnimMenuInstance = nil
	end
end

-- late-bound functions that later parts of the script fill in
local A = {}

---------------------------------------------------------------------- constants / helpers
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local GOLD = Color3.fromRGB(255, 190, 0)
local DARK = Color3.fromRGB(18, 18, 24)
local GREEN = Color3.fromRGB(70, 200, 110)
local RED = Color3.fromRGB(235, 80, 80)
local GREY = Color3.fromRGB(120, 120, 130)
local CIRCLE = UDim.new(1, 0)
local HEADSHOT = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", player.UserId)

local function new(className, props, parent)
	local inst = Instance.new(className)
	if props then
		for k, v in pairs(props) do
			inst[k] = v
		end
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function corner(inst, radius)
	return new("UICorner", { CornerRadius = radius or UDim.new(0, 8) }, inst)
end

local function stroke(inst, color, thickness, transparency)
	return new("UIStroke", {
		Color = color,
		Thickness = thickness,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, inst)
end

local function pad(inst, l, r, t, b)
	return new("UIPadding", {
		PaddingLeft = UDim.new(0, l or 0),
		PaddingRight = UDim.new(0, r or 0),
		PaddingTop = UDim.new(0, t or 0),
		PaddingBottom = UDim.new(0, b or 0),
	}, inst)
end

local function tween(inst, duration, props, style, direction)
	local t = TweenService:Create(
		inst,
		TweenInfo.new(duration, style or Enum.EasingStyle.Quint, direction or Enum.EasingDirection.Out),
		props
	)
	t:Play()
	return t
end

local function label(parent, props)
	local base = {
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextColor3 = WHITE,
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Left,
	}
	for k, v in pairs(props or {}) do
		base[k] = v
	end
	return new("TextLabel", base, parent)
end

local function deepCopy(t)
	local ok, res = pcall(function()
		return HttpService:JSONDecode(HttpService:JSONEncode(t))
	end)
	if ok then
		return res
	end
	return nil
end

---------------------------------------------------------------------- GUI root
local parentGui
do
	local ok, hui = pcall(function()
		return gethui()
	end)
	if ok and typeof(hui) == "Instance" then
		parentGui = hui
	end
	if not parentGui then
		local ok2, core = pcall(function()
			local c = game:GetService("CoreGui")
			local t = Instance.new("Folder")
			t.Parent = c
			t:Destroy()
			return c
		end)
		if ok2 and typeof(core) == "Instance" then
			parentGui = core
		end
	end
	if not parentGui then
		parentGui = player:WaitForChild("PlayerGui")
	end
end

do
	local places = { parentGui, player:FindFirstChildOfClass("PlayerGui") }
	pcall(function()
		table.insert(places, game:GetService("CoreGui"))
	end)
	for _, place in ipairs(places) do
		local old = place and place:FindFirstChild(GUI_NAME)
		if old then
			pcall(function()
				old:Destroy()
			end)
		end
	end
end

local gui = new("ScreenGui", {
	Name = GUI_NAME,
	ResetOnSpawn = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 1000,
	IgnoreGuiInset = true,
}, parentGui)
Inst.gui = gui

---------------------------------------------------------------------- icons (drawn from shapes, no emoji, no images)
local Icons = { glyphs = {} }

local function rect(box, s, cx, cy, w, h, color, radius)
	local f = new("Frame", {
		BorderSizePixel = 0,
		BackgroundColor3 = color,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(cx * s, cy * s),
		Size = UDim2.fromOffset(math.max(1, w * s), math.max(1, h * s)),
	}, box)
	if radius then
		corner(f, UDim.new(0, radius * s))
	end
	return f
end

local function disc(box, s, cx, cy, d, color)
	local f = rect(box, s, cx, cy, d, d, color)
	corner(f, CIRCLE)
	return f
end

local function seg(box, s, x1, y1, x2, y2, th, color)
	local dx, dy = x2 - x1, y2 - y1
	local len = math.sqrt(dx * dx + dy * dy) + th
	local f = new("Frame", {
		BorderSizePixel = 0,
		BackgroundColor3 = color,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset((x1 + x2) / 2 * s, (y1 + y2) / 2 * s),
		Size = UDim2.fromOffset(math.max(1, len * s), math.max(1, th * s)),
		Rotation = math.deg(math.atan2(dy, dx)),
	}, box)
	corner(f, CIRCLE)
	return f
end

local function ring(box, s, cx, cy, d, th, color)
	local f = new("Frame", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(cx * s, cy * s),
		Size = UDim2.fromOffset(d * s, d * s),
	}, box)
	corner(f, CIRCLE)
	stroke(f, color, math.max(1, th * s), 0)
	return f
end

local function box_outline(box, s, cx, cy, w, h, th, color, radius)
	local f = new("Frame", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(cx * s, cy * s),
		Size = UDim2.fromOffset(w * s, h * s),
	}, box)
	corner(f, UDim.new(0, (radius or 2) * s))
	stroke(f, color, math.max(1, th * s), 0)
	return f
end

local G = Icons.glyphs

G.chevL = function(b, s, c)
	seg(b, s, 15, 5, 8, 12, 2.4, c)
	seg(b, s, 8, 12, 15, 19, 2.4, c)
end
G.chevR = function(b, s, c)
	seg(b, s, 9, 5, 16, 12, 2.4, c)
	seg(b, s, 16, 12, 9, 19, 2.4, c)
end
G.chevU = function(b, s, c)
	seg(b, s, 5, 15, 12, 8, 2.4, c)
	seg(b, s, 12, 8, 19, 15, 2.4, c)
end
G.chevD = function(b, s, c)
	seg(b, s, 5, 9, 12, 16, 2.4, c)
	seg(b, s, 12, 16, 19, 9, 2.4, c)
end
G.plus = function(b, s, c)
	seg(b, s, 12, 5, 12, 19, 2.4, c)
	seg(b, s, 5, 12, 19, 12, 2.4, c)
end
G.minus = function(b, s, c)
	seg(b, s, 5, 12, 19, 12, 2.4, c)
end
G.close = function(b, s, c)
	seg(b, s, 6, 6, 18, 18, 2.4, c)
	seg(b, s, 18, 6, 6, 18, 2.4, c)
end
G.check = function(b, s, c)
	seg(b, s, 5, 12.5, 10, 17.5, 2.6, c)
	seg(b, s, 10, 17.5, 19, 7, 2.6, c)
end
G.search = function(b, s, c)
	ring(b, s, 10.5, 10.5, 13, 2.4, c)
	seg(b, s, 15.5, 15.5, 20, 20, 2.6, c)
end
G.filter = function(b, s, c)
	seg(b, s, 4, 6.5, 20, 6.5, 2.4, c)
	seg(b, s, 7, 12, 17, 12, 2.4, c)
	seg(b, s, 10, 17.5, 14, 17.5, 2.4, c)
end
local function starPoints()
	local pts = {}
	for k = 0, 4 do
		local a = math.rad(-90 + k * 72)
		pts[k + 1] = { 12 + 10.5 * math.cos(a), 13 + 10.5 * math.sin(a) }
	end
	return pts
end
G.star = function(b, s, c)
	local pts = starPoints()
	local order = { 1, 3, 5, 2, 4, 1 }
	for i = 1, 5 do
		local p, q = pts[order[i]], pts[order[i + 1]]
		seg(b, s, p[1], p[2], q[1], q[2], 2.2, c)
	end
end
G.starFill = function(b, s, c)
	local pts = starPoints()
	local order = { 1, 3, 5, 2, 4, 1 }
	for i = 1, 5 do
		local p, q = pts[order[i]], pts[order[i + 1]]
		seg(b, s, p[1], p[2], q[1], q[2], 3.6, c)
	end
	disc(b, s, 12, 13.5, 9, c)
end
G.gear = function(b, s, c)
	ring(b, s, 12, 12, 12, 2.8, c)
	for k = 0, 7 do
		local a = math.rad(k * 45)
		seg(b, s, 12 + 7.2 * math.cos(a), 12 + 7.2 * math.sin(a), 12 + 10 * math.cos(a), 12 + 10 * math.sin(a), 3, c)
	end
end
G.trash = function(b, s, c)
	seg(b, s, 5, 7, 19, 7, 2.2, c)
	seg(b, s, 9.5, 4, 14.5, 4, 2, c)
	box_outline(b, s, 12, 14.5, 11, 11, 2, c, 2)
	seg(b, s, 10, 12, 10, 17, 1.6, c)
	seg(b, s, 14, 12, 14, 17, 1.6, c)
end
G.pencil = function(b, s, c)
	seg(b, s, 7, 17, 17, 7, 4, c)
	seg(b, s, 5, 19, 7, 17, 2, c)
	seg(b, s, 17.5, 6.5, 19, 5, 3, c)
end
G.play = function(b, s, c)
	for i = 0, 10 do
		local x = 8 + i + 0.5
		local h = 14 * (1 - i / 11.5)
		rect(b, s, x, 12, 1.2, h, c)
	end
end
G.pause = function(b, s, c)
	rect(b, s, 9, 12, 3.4, 13, c, 1)
	rect(b, s, 15, 12, 3.4, 13, c, 1)
end
G.stop = function(b, s, c)
	rect(b, s, 12, 12, 12, 12, c, 2)
end
G.person = function(b, s, c)
	disc(b, s, 12, 8, 8, c)
	disc(b, s, 12, 23, 17, c)
end
G.grid = function(b, s, c)
	rect(b, s, 7.5, 7.5, 6, 6, c, 1.5)
	rect(b, s, 16.5, 7.5, 6, 6, c, 1.5)
	rect(b, s, 7.5, 16.5, 6, 6, c, 1.5)
	rect(b, s, 16.5, 16.5, 6, 6, c, 1.5)
end
G.dots = function(b, s, c)
	disc(b, s, 5.5, 12, 4, c)
	disc(b, s, 12, 12, 4, c)
	disc(b, s, 18.5, 12, 4, c)
end
G.bundle = function(b, s, c)
	box_outline(b, s, 12, 13, 16, 13, 2, c, 2)
	seg(b, s, 4, 9, 20, 9, 2, c)
	seg(b, s, 12, 4.5, 12, 9, 2, c)
end
G.mix = function(b, s, c)
	ring(b, s, 9, 12, 11, 2, c)
	ring(b, s, 15, 12, 11, 2, c)
end
G.save = function(b, s, c)
	box_outline(b, s, 12, 12, 16, 16, 2, c, 2)
	rect(b, s, 12, 16.5, 8, 5, c, 1)
	rect(b, s, 10.5, 7.5, 6, 3.2, c, 1)
end
G.clock = function(b, s, c)
	ring(b, s, 12, 12, 17, 2.2, c)
	seg(b, s, 12, 12, 12, 7, 2, c)
	seg(b, s, 12, 12, 16, 14, 2, c)
end
G.undo = function(b, s, c)
	seg(b, s, 5, 10, 9.5, 5.5, 2.2, c)
	seg(b, s, 5, 10, 9.5, 14.5, 2.2, c)
	seg(b, s, 5, 10, 14, 10, 2.2, c)
	seg(b, s, 14, 10, 19, 13.5, 2.2, c)
	seg(b, s, 19, 13.5, 17, 19, 2.2, c)
end
G.dot = function(b, s, c)
	disc(b, s, 12, 12, 6, c)
end

function Icons.draw(parent, name, size, color)
	size = size or 18
	color = color or BLACK
	local box = new("Frame", {
		Name = "Icon",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(size, size),
		ClipsDescendants = true,
	}, parent)
	local fn = G[name] or G.dot
	fn(box, size / 24, color)
	return box
end

function Icons.tint(box, color)
	for _, d in ipairs(box:GetDescendants()) do
		if d:IsA("UIStroke") then
			d.Color = color
		elseif d:IsA("Frame") and d.BackgroundTransparency < 1 then
			d.BackgroundColor3 = color
		end
	end
end

-- swap which glyph an existing icon shows
function Icons.set(parent, box, name, size, color)
	if box then
		box:Destroy()
	end
	return Icons.draw(parent, name, size, color)
end

---------------------------------------------------------------------- toast
local toastLabel = new("TextLabel", {
	Name = "Toast",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -24),
	Size = UDim2.fromOffset(0, 28),
	AutomaticSize = Enum.AutomaticSize.X,
	BackgroundColor3 = BLACK,
	BackgroundTransparency = 0.25,
	TextColor3 = WHITE,
	Font = Enum.Font.GothamMedium,
	TextSize = 13,
	Text = "",
	Visible = false,
	ZIndex = 200,
}, gui)
corner(toastLabel, UDim.new(0, 14))
pad(toastLabel, 14, 14, 0, 0)

local toastToken = 0
local function toast(msg)
	toastToken = toastToken + 1
	local mine = toastToken
	toastLabel.Text = tostring(msg)
	toastLabel.Visible = true
	task.delay(2.6, function()
		if mine == toastToken and toastLabel.Parent then
			toastLabel.Visible = false
		end
	end)
end

---------------------------------------------------------------------- saved data
local Store = { ok = false }
local FOLDER = KEY
local hasFS = type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function"
local useFolder = false
if hasFS and type(makefolder) == "function" then
	pcall(function()
		if type(isfolder) ~= "function" or not isfolder(FOLDER) then
			makefolder(FOLDER)
		end
	end)
	if type(isfolder) == "function" then
		local okF, resF = pcall(isfolder, FOLDER)
		useFolder = okF and resF == true
	end
end

local function fpath(name)
	if useFolder then
		return FOLDER .. "/" .. name
	end
	return KEY .. "_" .. name
end
local SELF_FILE = fpath("main.lua")
local SAVE_FILE = fpath("Save_" .. player.UserId .. ".json")
local SAVE_BAK = fpath("Save_" .. player.UserId .. ".bak.json")
local CACHE_FILE = fpath("Cache.json")

local function readJson(path)
	local ok, raw = pcall(function()
		if isfile(path) then
			return readfile(path)
		end
		return nil
	end)
	if not ok or type(raw) ~= "string" or raw == "" then
		return nil
	end
	local ok2, data = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if ok2 and type(data) == "table" then
		return data
	end
	return nil
end

local function writeJson(path, tbl)
	local ok, json = pcall(function()
		return HttpService:JSONEncode(tbl)
	end)
	if not ok then
		return false
	end
	local ok2 = pcall(function()
		writefile(path, json)
	end)
	return ok2
end

if hasFS then
	local probe = fpath("probe.txt")
	local okW = pcall(function()
		writefile(probe, "ok")
	end)
	if okW then
		local okR, back = pcall(function()
			return readfile(probe)
		end)
		Store.ok = okR and back == "ok"
	end
end

local Save = {
	favorites = {}, -- [key] = true
	usage = {}, -- [key] = times used
	last = {}, -- [key] = os.time() of last use
	mix = {}, -- [slot] = { ids = {...}, from = "name" } or { studio = id, from = "name" }
	mixName = nil,
	combos = {}, -- { { id, name, mix } }
	customs = {}, -- { { id, name, kind } }
	studio = {}, -- saved studio animations
	draft = nil, -- studio work in progress
	nextId = 1,
	settings = { autoApply = true, opacity = 0.35, bubble = nil, moving = "auto" }, -- moving: auto / walk / run
}

local function mergeSave(d)
	if type(d) ~= "table" then
		return
	end
	for _, k in ipairs({ "favorites", "usage", "last", "mix", "combos", "customs", "studio" }) do
		if type(d[k]) == "table" then
			Save[k] = d[k]
		end
	end
	if type(d.draft) == "table" then
		Save.draft = d.draft
	end
	if type(d.mixName) == "string" then
		Save.mixName = d.mixName
	end
	if type(d.nextId) == "number" then
		Save.nextId = d.nextId
	end
	if type(d.settings) == "table" then
		if type(d.settings.autoApply) == "boolean" then
			Save.settings.autoApply = d.settings.autoApply
		end
		if d.settings.moving == "auto" or d.settings.moving == "walk" or d.settings.moving == "run" then
			Save.settings.moving = d.settings.moving
		end
		if type(d.settings.opacity) == "number" then
			Save.settings.opacity = math.clamp(d.settings.opacity, 0, 0.85)
		end
		if type(d.settings.bubble) == "table" and type(d.settings.bubble.x) == "number" and type(d.settings.bubble.y) == "number" then
			Save.settings.bubble = { x = d.settings.bubble.x, y = d.settings.bubble.y }
		end
	end
end

-- nothing is written until the saved file has been read, so a crashed or very quick
-- re-run can never overwrite your saves with an empty list
function Store.load()
	if not Store.ok then
		return
	end
	mergeSave(readJson(SAVE_FILE) or readJson(SAVE_BAK))
	Store.loaded = true
end

function Store.flush()
	if not Store.ok or not Store.loaded then
		return
	end
	local ok, json = pcall(function()
		return HttpService:JSONEncode(Save)
	end)
	if not ok then
		return
	end
	pcall(function()
		writefile(SAVE_FILE, json)
	end)
	pcall(function()
		writefile(SAVE_BAK, json)
	end)
end

local saveQueued = false
function Store.queueSave()
	if saveQueued or not Store.ok then
		return
	end
	saveQueued = true
	task.delay(0.6, function()
		saveQueued = false
		Store.flush()
	end)
end

onCleanup(function()
	Store.flush()
end)
track(Players.PlayerRemoving:Connect(function(p)
	if p == player then
		Store.flush()
	end
end))

local function genId(prefix)
	Save.nextId = (Save.nextId or 1) + 1
	return prefix .. tostring(Save.nextId)
end

---------------------------------------------------------------------- dragging
local function makeDraggable(handle, target, cfg)
	cfg = cfg or {}
	local dragging, moved = false, false
	local startIn, startPos
	track(handle.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		dragging, moved = true, false
		startIn = input.Position
		startPos = Vector2.new(target.Position.X.Offset, target.Position.Y.Offset)
		local c
		c = input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then
				c:Disconnect()
				if dragging then
					dragging = false
					if moved then
						if cfg.onDrop then
							cfg.onDrop()
						end
					elseif cfg.onTap then
						cfg.onTap()
					end
				end
			end
		end)
	end))
	track(UserInputService.InputChanged:Connect(function(input)
		if not dragging then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			local d = input.Position - startIn
			if not moved and d.Magnitude > (cfg.threshold or 6) then
				moved = true
			end
			if moved then
				local ss = gui.AbsoluteSize
				local sz = target.AbsoluteSize
				local x = math.clamp(startPos.X + d.X, 0, math.max(0, ss.X - sz.X))
				local y = math.clamp(startPos.Y + d.Y, 0, math.max(0, ss.Y - sz.Y))
				target.Position = UDim2.fromOffset(x, y)
			end
		end
	end))
end

---------------------------------------------------------------------- small widgets
local function makeChip(parent, text, onClick, order, fixed)
	local b = new("TextButton", {
		AutomaticSize = fixed and Enum.AutomaticSize.None or Enum.AutomaticSize.X,
		Size = fixed and UDim2.fromScale(1, 1) or UDim2.fromOffset(0, 24),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.8,
		Text = text,
		TextColor3 = WHITE,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		AutoButtonColor = false,
		LayoutOrder = order or 0,
	}, parent)
	corner(b, CIRCLE)
	if not fixed then
		pad(b, 10, 10, 0, 0)
	end
	local chip = { btn = b, on = false, enabled = true }
	function chip.setOn(on)
		chip.on = on and true or false
		b.BackgroundColor3 = chip.on and GOLD or WHITE
		b.BackgroundTransparency = chip.on and 0.1 or 0.8
		b.TextColor3 = chip.on and BLACK or WHITE
	end
	b.Activated:Connect(function()
		onClick(chip)
	end)
	return chip
end

-- round icon button; returns the button and its icon
local function iconButton(parent, iconName, size, opts)
	opts = opts or {}
	local b = new("TextButton", {
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = opts.bg or WHITE,
		BackgroundTransparency = opts.bgT or 0.45,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = opts.order or 0,
	}, parent)
	corner(b, opts.square and UDim.new(0, 8) or CIRCLE)
	if not opts.noStroke then
		stroke(b, BLACK, 1, 0.75)
	end
	local ic = Icons.draw(b, iconName, math.floor(size * 0.58), opts.color or BLACK)
	return b, ic
end

-- text button (rounded rectangle)
local function textButton(parent, text, w, h, opts)
	opts = opts or {}
	local b = new("TextButton", {
		Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = opts.bg or WHITE,
		BackgroundTransparency = opts.bgT or 0.45,
		AutoButtonColor = false,
		Text = text,
		TextColor3 = opts.color or BLACK,
		Font = Enum.Font.GothamMedium,
		TextSize = opts.textSize or 12,
		LayoutOrder = opts.order or 0,
	}, parent)
	corner(b, UDim.new(0, opts.radius or 8))
	if not opts.noStroke then
		stroke(b, BLACK, 1, 0.75)
	end
	return b
end

local function makeToggle(parent, initial, onChanged)
	local value = initial and true or false
	local sw = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.fromOffset(44, 22),
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = value and GREEN or GREY,
	}, parent)
	corner(sw, CIRCLE)
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, value and 24 or 3, 0.5, 0),
		Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = WHITE,
	}, sw)
	corner(knob, CIRCLE)
	local function apply(v)
		value = v and true or false
		tween(knob, 0.15, { Position = UDim2.new(0, value and 24 or 3, 0.5, 0) })
		tween(sw, 0.15, { BackgroundColor3 = value and GREEN or GREY })
	end
	sw.Activated:Connect(function()
		apply(not value)
		onChanged(value)
	end)
	return { set = apply }
end

-- slider with a typeable value box. cfg: min, max, value, step, decimals, onChange(v), unit
local function makeSlider(parent, cfg)
	local min, max = cfg.min, cfg.max
	local step = cfg.step or 1
	local decimals = cfg.decimals or 0
	local root = new("Frame", {
		BackgroundTransparency = 1,
		Size = cfg.size or UDim2.new(1, 0, 0, 24),
		LayoutOrder = cfg.order or 0,
	}, parent)
	local nameLbl
	local trackLeft = 0
	if cfg.label then
		nameLbl = label(root, {
			Size = UDim2.new(0, 22, 1, 0),
			Text = cfg.label,
			TextSize = 12,
			Font = Enum.Font.GothamBold,
		})
		trackLeft = 24
	end
	local trackF = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, trackLeft, 0.5, 0),
		Size = UDim2.new(1, -(trackLeft + 56), 0, 6),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.7,
		BorderSizePixel = 0,
	}, root)
	corner(trackF, CIRCLE)
	local fill = new("Frame", {
		BackgroundColor3 = GOLD,
		BorderSizePixel = 0,
		Size = UDim2.new(0, 0, 1, 0),
	}, trackF)
	corner(fill, CIRCLE)
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, trackF)
	corner(knob, CIRCLE)
	stroke(knob, BLACK, 1, 0.6)
	local box = new("TextBox", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(50, 20),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.8,
		TextColor3 = WHITE,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		Text = "",
		ClearTextOnFocus = false,
	}, root)
	corner(box, UDim.new(0, 6))
	local hit = new("TextButton", {
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, trackLeft - 6, 0.5, 0),
		Size = UDim2.new(1, -(trackLeft + 50), 1, 0),
		ZIndex = 3,
	}, root)

	local value = cfg.value or min
	local slider = { root = root }

	local function snap(v)
		v = math.clamp(v, min, max)
		v = math.floor(v / step + 0.5) * step
		return math.clamp(v, min, max)
	end
	local function show()
		local frac = (value - min) / (max - min)
		fill.Size = UDim2.new(frac, 0, 1, 0)
		knob.Position = UDim2.new(frac, 0, 0.5, 0)
		box.Text = string.format("%." .. decimals .. "f", value)
	end
	function slider.set(v, silent)
		value = snap(v)
		show()
		if not silent and cfg.onChange then
			cfg.onChange(value)
		end
	end
	function slider.get()
		return value
	end

	local dragging = false
	local function fromInput(input)
		local w = trackF.AbsoluteSize.X
		if w <= 0 then
			return
		end
		local frac = math.clamp((input.Position.X - trackF.AbsolutePosition.X) / w, 0, 1)
		slider.set(min + frac * (max - min))
	end
	hit.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			fromInput(input)
			local c
			c = input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
					c:Disconnect()
				end
			end)
		end
	end)
	track(UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			fromInput(input)
		end
	end))
	box.FocusLost:Connect(function()
		local n = tonumber(box.Text)
		if n then
			slider.set(n)
		else
			show()
		end
	end)

	show()
	return slider
end


---------------------------------------------------------------------- animation slots
local SLOTS = {
	{ key = "idle", label = "Idle" },
	{ key = "walk", label = "Walk" },
	{ key = "run", label = "Run" },
	{ key = "jump", label = "Jump" },
	{ key = "fall", label = "Fall" },
	{ key = "climb", label = "Climb" },
	{ key = "swim", label = "Swim" },
	{ key = "swimidle", label = "Swim idle" },
}
local SLOT_LABEL = {}
for _, s in ipairs(SLOTS) do
	SLOT_LABEL[s.key] = s.label
end

-- where each slot lives inside the character's "Animate" script
local MAP = {
	idle = { "idle", { "Animation1", "Animation2" } },
	walk = { "walk", { "WalkAnim" } },
	run = { "run", { "RunAnim" } },
	jump = { "jump", { "JumpAnim" } },
	fall = { "fall", { "FallAnim" } },
	climb = { "climb", { "ClimbAnim" } },
	swim = { "swim", { "Swim" } },
	swimidle = { "swimidle", { "SwimIdle" } },
}

local function toContent(id)
	if type(id) == "number" then
		return "rbxassetid://" .. tostring(id)
	end
	id = tostring(id)
	if id:match("^%d+$") then
		return "rbxassetid://" .. id
	end
	return id
end

---------------------------------------------------------------------- bundle data + disk cache
local Cache = readJson(CACHE_FILE) or {}
local Data = {
	bundles = {}, -- ordered list of { id, name }
	known = {}, -- [id] = true
	details = type(Cache.details) == "table" and Cache.details or {}, -- [tostring(id)] = { slot = { ids } }
	entryOf = {}, -- [id] = browser entry (kept so references stay stable)
	loading = false,
	harvested = {},
	resolving = {},
}

local function addBundle(id, name)
	if type(id) ~= "number" or type(name) ~= "string" or Data.known[id] then
		return false
	end
	Data.known[id] = true
	Data.bundles[#Data.bundles + 1] = { id = id, name = name }
	return true
end

if type(Cache.bundles) == "table" then
	for _, b in ipairs(Cache.bundles) do
		if type(b) == "table" then
			addBundle(b[1], b[2])
		end
	end
end

local Engine = { nextReq = 0, token = 0 }

function Engine.saveCache()
	if not Store.ok then
		return
	end
	local list = {}
	for i, b in ipairs(Data.bundles) do
		list[i] = { b.id, b.name }
	end
	writeJson(CACHE_FILE, { t = Cache.t or os.time(), bundles = list, details = Data.details })
end

-- keeps web requests spaced out so nothing lags or gets rate limited
local function throttle(gap)
	local now = os.clock()
	local slot = math.max(now, Engine.nextReq)
	Engine.nextReq = slot + (gap or 0.4)
	if slot > now then
		task.wait(slot - now)
	end
end

local function requestFn()
	if type(request) == "function" then
		return request
	end
	if type(http_request) == "function" then
		return http_request
	end
	if type(syn) == "table" and type(syn.request) == "function" then
		return syn.request
	end
	if type(http) == "table" and type(http.request) == "function" then
		return http.request
	end
	return nil
end

function Engine.httpJson(url)
	local req = requestFn()
	if not req then
		return nil
	end
	for try = 1, 3 do
		throttle(0.4)
		local ok, res = pcall(req, { Url = url, Method = "GET" })
		if not ok or type(res) ~= "table" then
			return nil
		end
		local status = res.StatusCode or res.status_code
		if status == 200 then
			local ok2, body = pcall(function()
				return HttpService:JSONDecode(res.Body)
			end)
			if ok2 then
				return body
			end
			return nil
		elseif status == 429 then
			task.wait(2 * try)
		else
			return nil
		end
	end
	return nil
end

---------------------------------------------------------------------- loading the list of every animation bundle
local function loadViaEditorService()
	local pages
	for _, method in ipairs({ "SearchCatalogAsync", "SearchCatalog" }) do
		local ok, res = pcall(function()
			local params = CatalogSearchParams.new()
			params.BundleTypes = { Enum.BundleType.Animations }
			pcall(function()
				params.IncludeOffSale = true
			end)
			pcall(function()
				params.SortType = Enum.CatalogSortType.MostFavorited
			end)
			pcall(function()
				params.Limit = 120
			end)
			return AvatarEditorService[method](AvatarEditorService, params)
		end)
		if ok and res then
			pages = res
			break
		end
	end
	if not pages then
		return false
	end
	local got = false
	for _ = 1, 60 do
		if not Inst.alive then
			return got
		end
		local okP, items = pcall(function()
			return pages:GetCurrentPage()
		end)
		if okP and type(items) == "table" then
			local changed = false
			for _, it in ipairs(items) do
				local t = tostring(it.ItemType or "Bundle")
				if t:find("Bundle") and addBundle(it.Id, it.Name) then
					changed = true
					got = true
				end
			end
			if changed and A.browseSoft then
				A.browseSoft()
			end
		end
		if pages.IsFinished then
			break
		end
		local advanced = false
		for attempt = 1, 4 do
			if pcall(function()
				pages:AdvanceToNextPageAsync()
			end) then
				advanced = true
				break
			end
			task.wait(2 * attempt)
		end
		if not advanced then
			break
		end
		task.wait(0.4)
	end
	return got
end

local function loadViaHttp()
	if not requestFn() then
		return false
	end
	for _, host in ipairs({ "https://catalog.roblox.com", "https://catalog.roproxy.com" }) do
		local cursor = ""
		local got = false
		for _ = 1, 40 do
			if not Inst.alive then
				return got
			end
			local url = host .. "/v1/search/items/details?Category=12&Subcategory=38&Limit=30&IncludeNotForSale=true"
			if cursor ~= "" then
				url = url .. "&cursor=" .. HttpService:UrlEncode(cursor)
			end
			local body = Engine.httpJson(url)
			if type(body) ~= "table" or type(body.data) ~= "table" then
				break
			end
			local changed = false
			for _, it in ipairs(body.data) do
				if tostring(it.itemType or "Bundle") == "Bundle" and addBundle(it.id, it.name) then
					changed = true
					got = true
				end
			end
			if changed and A.browseSoft then
				A.browseSoft()
			end
			cursor = body.nextPageCursor
			if type(cursor) ~= "string" or cursor == "" then
				break
			end
		end
		if got then
			return true
		end
	end
	return false
end

function Engine.refreshList(force)
	if Data.loading then
		return
	end
	local fresh = (os.time() - (Cache.t or 0)) < 12 * 3600
	if fresh and #Data.bundles > 0 and not force then
		return
	end
	Data.loading = true
	if A.browseSoft then
		A.browseSoft()
	end
	task.spawn(function()
		local before = #Data.bundles
		local ok = loadViaEditorService()
		if not ok then
			ok = loadViaHttp()
		end
		Data.loading = false
		if #Data.bundles > 0 then
			Cache.t = os.time()
			Engine.saveCache()
		end
		if A.browseRefresh then
			A.browseRefresh(false)
		end
		if not ok and #Data.bundles == 0 and Inst.alive then
			toast("Couldn't load the bundle list. You can still paste an animation ID into search.")
		elseif Inst.alive and #Data.bundles > before then
			toast(#Data.bundles .. " animation bundles loaded")
		end
	end)
end

---------------------------------------------------------------------- turning a bundle into real animation ids
-- Catalog item ids are packages. The real, playable animation ids live inside them.
local function hintSlot(name)
	local n = string.lower(name or "")
	if n:find("swim") and n:find("idle") then
		return "swimidle"
	end
	if n:find("swim") then
		return "swim"
	end
	for _, s in ipairs({ "idle", "walk", "run", "jump", "fall", "climb" }) do
		if n:find(s) then
			return s
		end
	end
	return nil
end

local function slotOfAnimation(a, hint)
	local n = string.lower(a.Name)
	local pn = a.Parent and string.lower(a.Parent.Name) or ""
	if pn == "idle" or n == "animation1" or n == "animation2" then
		return "idle", (n == "animation2") and 2 or 1
	end
	if n == "swimidle" or pn == "swimidle" then
		return "swimidle", 1
	end
	if n == "swim" or pn == "swim" then
		return "swim", 1
	end
	local simple = { walkanim = "walk", runanim = "run", jumpanim = "jump", fallanim = "fall", climbanim = "climb" }
	if simple[n] then
		return simple[n], 1
	end
	for _, s in ipairs({ "walk", "run", "jump", "fall", "climb" }) do
		if pn == s then
			return s, 1
		end
	end
	return hint, 1
end

-- loads one catalog item and returns { {slot, id, order}, ... }
function Engine.harvest(itemId, hint)
	local cached = Data.harvested[itemId]
	if cached then
		return cached
	end
	local out = {}
	local ok, objs = pcall(function()
		return game:GetObjects("rbxassetid://" .. tostring(itemId))
	end)
	if ok and type(objs) == "table" then
		for _, o in ipairs(objs) do
			local list = {}
			if o:IsA("Animation") then
				list[1] = o
			end
			for _, d in ipairs(o:GetDescendants()) do
				if d:IsA("Animation") then
					list[#list + 1] = d
				end
			end
			for _, a in ipairs(list) do
				local slot, order = slotOfAnimation(a, hint)
				if slot and a.AnimationId ~= "" then
					out[#out + 1] = { slot = slot, id = a.AnimationId, order = order }
				end
			end
			pcall(function()
				o:Destroy()
			end)
		end
	end
	if #out == 0 and hint then
		-- could not open the package: try the item id itself as an animation
		out[1] = { slot = hint, id = "rbxassetid://" .. tostring(itemId), order = 1, guess = true }
	end
	Data.harvested[itemId] = out
	return out
end

local function foldHarvest(found, slots)
	for _, f in ipairs(found) do
		local t = slots[f.slot]
		if not t then
			t = {}
			slots[f.slot] = t
		end
		t[#t + 1] = f
	end
end

local function finishSlots(slots)
	local out = {}
	local any = false
	for slot, t in pairs(slots) do
		table.sort(t, function(a, b)
			return a.order < b.order
		end)
		local ids = {}
		for _, f in ipairs(t) do
			ids[#ids + 1] = f.id
		end
		if slot == "idle" and #ids == 1 then
			ids[2] = ids[1]
		end
		out[slot] = ids
		any = true
	end
	if not any then
		return nil
	end
	return out
end

function Engine.bundleItems(id)
	local ok, d = pcall(function()
		return AssetService:GetBundleDetailsAsync(id)
	end)
	local out = {}
	if ok and type(d) == "table" then
		local items = d.Items or d.items
		if type(items) == "table" then
			for _, it in ipairs(items) do
				local iid = it.Id or it.id
				local nm = it.Name or it.name or ""
				local ty = it.Type or it.type
				if iid and (ty == nil or tostring(ty) == "Asset") then
					out[#out + 1] = { id = iid, name = nm }
				end
			end
		end
	end
	if #out == 0 then
		local body = Engine.httpJson("https://catalog.roblox.com/v1/bundles/" .. tostring(id) .. "/details")
		if type(body) == "table" and type(body.items) == "table" then
			for _, it in ipairs(body.items) do
				if it.id and (it.type == nil or tostring(it.type) == "Asset") then
					out[#out + 1] = { id = it.id, name = it.name or "" }
				end
			end
		end
	end
	return out
end

-- returns { slot = { ids } } for a bundle (cached on disk after the first time)
function Engine.resolveBundle(id)
	local key = tostring(id)
	if Data.details[key] then
		return Data.details[key]
	end
	while Data.resolving[key] do
		task.wait(0.15)
		if Data.details[key] then
			return Data.details[key]
		end
	end
	Data.resolving[key] = true
	local slots = {}
	local items = Engine.bundleItems(id)
	for _, it in ipairs(items) do
		if not Inst.alive then
			break
		end
		foldHarvest(Engine.harvest(it.id, hintSlot(it.name)), slots)
	end
	local result = finishSlots(slots)
	Data.resolving[key] = nil
	if result then
		Data.details[key] = result
		Engine.saveCache()
		return result
	end
	return nil, "Couldn't read this bundle's animations."
end

-- a single catalog animation item (not a whole bundle)
function Engine.resolveItem(id, name)
	local slots = {}
	foldHarvest(Engine.harvest(id, hintSlot(name)), slots)
	local result = finishSlots(slots)
	if result then
		return result
	end
	return nil, "Couldn't read that animation."
end

function Engine.resolveEntry(e)
	if e.kind == "bundle" then
		return Engine.resolveBundle(e.id)
	elseif e.kind == "item" then
		return Engine.resolveItem(e.id, e.name)
	end
	return nil, "That is a single animation."
end

-- what is this id? (animation, catalog item, or a bundle)
function Engine.lookupId(id)
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfo(id, Enum.InfoType.Asset)
	end)
	if ok and type(info) == "table" then
		local t = info.AssetTypeId
		local name = info.Name or ("Animation " .. id)
		if t == 24 then
			return { kind = "custom", id = id, name = name }
		elseif t == 48 or (t and t >= 50 and t <= 56) or t == 61 then
			return { kind = "item", id = id, name = name }
		end
		return { kind = "invalid", id = id, name = name, assetType = t }
	end
	local ok2, d = pcall(function()
		return AssetService:GetBundleDetailsAsync(id)
	end)
	if ok2 and type(d) == "table" then
		return { kind = "bundle", id = id, name = d.Name or d.name or ("Bundle " .. id) }
	end
	-- private or unknown: still allow it, it may work as a plain animation id
	return { kind = "custom", id = id, name = "Animation " .. id, unverified = true }
end

---------------------------------------------------------------------- applying animations to the character
-- The character's "Animate" script plays whatever Animation objects sit in its folders (idle, walk, ...).
-- Your avatar's own animations are written into those same objects by Roblox, so we write ours over them
-- and keep watching: if Roblox or the game puts yours back, ours are put back again.
local origIds = setmetatable({}, { __mode = "k" }) -- the animation that was there before we changed it
local ours = setmetatable({}, { __mode = "k" }) -- the id we want on each Animation object
local warnedR6 = setmetatable({}, { __mode = "k" })
local MOVE_FAST = 17.5 -- studs/second: "Auto" uses the run animation above this (sprinting)
local MOVE_SLOW = 15.5
Engine.fast = false

function Engine.entryIds(entry)
	if type(entry) ~= "table" then
		return nil
	end
	if entry.studio then
		local content = A.studioContent and A.studioContent(entry.studio)
		if content then
			return { content }
		end
		return nil
	end
	return entry.ids
end

local function wantedFor(slot)
	local entry = Save.mix[slot]
	return entry and Engine.entryIds(entry) or nil
end

-- the ids that should sit in a slot right now. The stock script only ever plays the "walk" set when you
-- move, so the Walk / Run choice (Settings > Moving uses) decides what goes into it.
function Engine.idsForSlot(slot)
	if slot == "walk" then
		local mode = Save.settings.moving or "auto"
		local run = wantedFor("run")
		if run and (mode == "run" or (mode == "auto" and Engine.fast)) then
			return run
		end
		return wantedFor("walk")
	end
	return wantedFor(slot)
end

-- writes our ids into the Animate script; returns true when something changed
local function writeIds(animate)
	local changed = false
	for slot, def in pairs(MAP) do
		local folder = animate:FindFirstChild(def[1])
		if folder then
			local ids = Engine.idsForSlot(slot)
			for i, nm in ipairs(def[2]) do
				local a = folder:FindFirstChild(nm)
				if a and a:IsA("Animation") then
					if ids and #ids > 0 then
						local want = toContent(ids[i] or ids[1])
						if origIds[a] == nil then
							origIds[a] = a.AnimationId
						end
						ours[a] = want
						if a.AnimationId ~= want then
							a.AnimationId = want
							changed = true
						end
					elseif ours[a] then
						ours[a] = nil
						local back = origIds[a]
						if back and a.AnimationId ~= back then
							a.AnimationId = back
							changed = true
						end
					end
				end
			end
		end
	end
	return changed
end

local function restartAnimate(animate, hum)
	if A.liveBlocksRestart and A.liveBlocksRestart() then
		return
	end
	local animator = hum:FindFirstChildOfClass("Animator")
	animate.Disabled = true
	if animator then
		for _, t in ipairs(animator:GetPlayingAnimationTracks()) do
			pcall(function()
				t:Stop(0)
			end)
		end
	end
	task.wait(0.05)
	animate.Disabled = false
end

-- watchers: put our animations back when something else changes them
local lockConns = {}
local fixWin = { t0 = 0, n = 0 }
local fixPending = false
local lastFlip = 0

local function unlock()
	for _, c in ipairs(lockConns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(lockConns)
end
onCleanup(unlock)

local function wantFix()
	if not Inst.alive or fixPending then
		return
	end
	local now = os.clock()
	if now - fixWin.t0 > 10 then
		fixWin.t0, fixWin.n = now, 0
	end
	if fixWin.n >= 12 then
		return -- the game keeps changing them back; stop here so nothing loops
	end
	fixWin.n = fixWin.n + 1
	fixPending = true
	task.delay(0.25, function()
		fixPending = false
		if Inst.alive then
			Engine.applyNow()
		end
	end)
end

-- "Auto": walk animation normally, run animation while sprinting
local function onRunning(speed)
	if (Save.settings.moving or "auto") ~= "auto" or not Save.mix.run then
		return
	end
	local fast = Engine.fast
	if not fast and speed > MOVE_FAST then
		fast = true
	elseif fast and speed < MOVE_SLOW then
		fast = false
	end
	if fast ~= Engine.fast and os.clock() - lastFlip > 0.7 then
		lastFlip = os.clock()
		Engine.fast = fast
		Engine.applyNow()
	end
end

local function lock(char, animate, hum)
	unlock()
	local function hook(signal, fn)
		lockConns[#lockConns + 1] = signal:Connect(fn)
	end
	hook(animate.ChildAdded, wantFix)
	hook(char.ChildAdded, function(c)
		if c.Name == "Animate" then
			wantFix()
		end
	end)
	for _, def in pairs(MAP) do
		local folder = animate:FindFirstChild(def[1])
		if folder then
			hook(folder.ChildAdded, wantFix)
			for _, nm in ipairs(def[2]) do
				local a = folder:FindFirstChild(nm)
				if a and a:IsA("Animation") then
					hook(a:GetPropertyChangedSignal("AnimationId"), function()
						if ours[a] and a.AnimationId ~= ours[a] then
							wantFix()
						end
					end)
				end
			end
		end
	end
	hook(hum.Running, onRunning)
end

function Engine.applyNow(forceRestart)
	local char = player.Character
	if not char then
		return
	end
	Engine.token = Engine.token + 1
	local my = Engine.token
	task.spawn(function()
		local animate = char:FindFirstChild("Animate") or char:WaitForChild("Animate", 6)
		local hum = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 6)
		if not Inst.alive or my ~= Engine.token or player.Character ~= char then
			return
		end
		if not animate or not hum then
			if next(Save.mix) ~= nil or forceRestart then
				toast("This game has no standard Animate script, so bundles can't be applied.")
			end
			return
		end
		local changed = writeIds(animate)
		lock(char, animate, hum)
		if hum.RigType == Enum.HumanoidRigType.R6 and next(Save.mix) ~= nil and not warnedR6[char] then
			warnedR6[char] = true
			toast("This game uses R6 bodies. Bundles are R15 animations, so they may not show.")
		end
		if changed or forceRestart then
			-- restart the Animate script so the new animations take effect right away
			restartAnimate(animate, hum)
		end
	end)
end

-- your avatar's own animations are applied a little after spawning: keep putting yours back for a while
function Engine.holdSpawn(char)
	task.spawn(function()
		for _ = 1, 10 do
			task.wait(1.5)
			if not Inst.alive or player.Character ~= char or next(Save.mix) == nil then
				return
			end
			Engine.applyNow()
		end
	end)
end

-- prints what was applied and checks that Roblox can load each animation (helps to find a bad id)
function Engine.check(slots, label)
	task.spawn(function()
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local animator = hum and hum:FindFirstChildOfClass("Animator")
		local bad, pending = {}, 0
		for slot, ids in pairs(slots) do
			local first = type(ids) == "table" and ids[1]
			if first then
				print(string.format("[AnimMenu] %s: %s -> %s", tostring(label), slot, tostring(first)))
				if animator then
					pending = pending + 1
					task.spawn(function()
						local anim = Instance.new("Animation")
						anim.AnimationId = toContent(first)
						local ok, tr = pcall(function()
							return animator:LoadAnimation(anim)
						end)
						local good = false
						if ok and tr then
							local t0 = os.clock()
							while tr.Length <= 0 and os.clock() - t0 < 6 and Inst.alive do
								task.wait(0.1)
							end
							good = tr.Length > 0
							pcall(function()
								tr:Destroy()
							end)
						end
						anim:Destroy()
						if not good then
							bad[#bad + 1] = SLOT_LABEL[slot] or slot
							print("[AnimMenu] could not confirm: " .. slot .. " " .. tostring(first))
						end
						pending = pending - 1
					end)
				end
			end
		end
		local t0 = os.clock()
		while pending > 0 and os.clock() - t0 < 8 and Inst.alive do
			task.wait(0.2)
		end
		if #bad > 0 and Inst.alive then
			table.sort(bad)
			toast("Couldn't confirm these loaded: " .. table.concat(bad, ", ") .. ". Try another bundle if they look wrong.")
		end
	end)
end

function Engine.touchUsage(key)
	if not key then
		return
	end
	Save.usage[key] = (Save.usage[key] or 0) + 1
	Save.last[key] = os.time()
end

-- puts a whole bundle/item in the mix (replaceAll = true clears the other slots)
function Engine.useEntry(e, replaceAll)
	task.spawn(function()
		toast("Loading " .. e.name .. "...")
		local slots, err = Engine.resolveEntry(e)
		if not slots then
			toast(err or "Couldn't load that animation.")
			return
		end
		if replaceAll then
			Save.mix = {}
			Save.mixName = nil
		end
		for slot, ids in pairs(slots) do
			Save.mix[slot] = { ids = ids, from = e.name }
		end
		Engine.touchUsage(e.key)
		Store.queueSave()
		Engine.applyNow()
		Engine.check(slots, e.name)
		if A.builderRefresh then
			A.builderRefresh()
		end
		if A.browseSoft then
			A.browseSoft()
		end
		toast("Applied " .. e.name)
	end)
end

-- puts selected slots of an entry in the mix
-- selected = { slotKey = true }, for a plain animation every selected slot gets that animation
function Engine.assign(e, selected)
	task.spawn(function()
		local count = 0
		if e.kind == "custom" then
			for slot in pairs(selected) do
				Save.mix[slot] = { ids = { toContent(e.id), toContent(e.id) }, from = e.name }
				count = count + 1
			end
		else
			toast("Loading " .. e.name .. "...")
			local slots, err = Engine.resolveEntry(e)
			if not slots then
				toast(err or "Couldn't load that animation.")
				return
			end
			for slot in pairs(selected) do
				if slots[slot] then
					Save.mix[slot] = { ids = slots[slot], from = e.name }
					count = count + 1
				end
			end
		end
		if count == 0 then
			toast("Nothing to assign.")
			return
		end
		Save.mixName = nil
		Engine.touchUsage(e.key)
		Store.queueSave()
		Engine.applyNow()
		if e.kind ~= "custom" then
			local picked = {}
			for slot in pairs(selected) do
				picked[slot] = Save.mix[slot] and Save.mix[slot].ids
			end
			Engine.check(picked, e.name)
		end
		if A.builderRefresh then
			A.builderRefresh()
		end
		toast("Added " .. count .. " slot" .. (count == 1 and "" or "s") .. " from " .. e.name)
	end)
end

function Engine.resetAll()
	Save.mix = {}
	Save.mixName = nil
	Store.queueSave()
	Engine.applyNow()
	if A.builderRefresh then
		A.builderRefresh()
	end
	toast("Back to the default animations")
end

-- play an animation once (for custom ids / studio animations)
local onceTrack, onceConn
function Engine.stopOnce()
	if onceConn then
		pcall(function()
			onceConn:Disconnect()
		end)
		onceConn = nil
	end
	if onceTrack then
		pcall(function()
			onceTrack:Stop(0.2)
		end)
		onceTrack = nil
	end
end

function Engine.playOnce(content, looped)
	Engine.stopOnce()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then
		toast("No character to animate.")
		return false
	end
	local animator = hum:FindFirstChildOfClass("Animator")
	if not animator then
		animator = new("Animator", nil, hum)
	end
	local anim = new("Animation", { AnimationId = toContent(content) })
	local ok, tr = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	if not ok or not tr then
		toast("Couldn't load that animation.")
		return false
	end
	tr.Priority = Enum.AnimationPriority.Action
	tr.Looped = looped and true or false
	tr:Play()
	onceTrack = tr
	onceConn = hum.Running:Connect(function(speed)
		if speed > 0.5 and not looped then
			Engine.stopOnce()
		end
	end)
	return true
end
onCleanup(Engine.stopOnce)

---------------------------------------------------------------------- keep the mix on every respawn
track(player.CharacterAdded:Connect(function(char)
	Engine.fast = false
	if Save.settings.autoApply and next(Save.mix) ~= nil then
		task.delay(0.8, function()
			if Inst.alive and player.Character == char then
				Engine.applyNow()
			end
		end)
		Engine.holdSpawn(char)
	end
end))


---------------------------------------------------------------------- window shell, bubble, popups
local UI = { built = false, open = false, tab = "Browse", pages = {}, pageBuilt = {}, tabs = {}, glass = {} }
A.buildPage = {}

local function glass(frame, extra)
	extra = extra or 0
	frame.BackgroundTransparency = math.clamp(Save.settings.opacity + extra, 0, 1)
	UI.glass[#UI.glass + 1] = { frame = frame, extra = extra }
end

function UI.applyOpacity()
	-- forget frames that were destroyed (rebuilt rows) so this list can't keep growing
	for i = #UI.glass, 1, -1 do
		local g = UI.glass[i]
		if g.frame.Parent then
			g.frame.BackgroundTransparency = math.clamp(Save.settings.opacity + g.extra, 0, 1)
		else
			table.remove(UI.glass, i)
		end
	end
end

function UI.size()
	local ss = gui.AbsoluteSize
	local w = math.clamp(ss.X * 0.94, 300, 660)
	local h = math.clamp(ss.Y * 0.86, 250, 440)
	return w, h
end

---------------------------------------------------------------------- popups
local Pop = { overlay = nil }

function Pop.close()
	if Pop.overlay then
		Pop.overlay:Destroy()
		Pop.overlay = nil
	end
end

-- returns the content frame to fill in
function Pop.open(titleText, w, h)
	Pop.close()
	local overlay = new("TextButton", {
		Name = "PopupOverlay",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = BLACK,
		BackgroundTransparency = 0.5,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 50,
	}, UI.win)
	local panel = new("Frame", {
		Active = true,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(math.min(w, UI.win.Size.X.Offset - 20), math.min(h, UI.win.Size.Y.Offset - 16)),
		BackgroundColor3 = DARK,
		BackgroundTransparency = 0.12,
	}, overlay)
	corner(panel, UDim.new(0, 12))
	stroke(panel, WHITE, 1, 0.75)
	label(panel, {
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -50, 0, 32),
		Text = titleText,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local closeBtn = iconButton(panel, "close", 22, { bgT = 0.6 })
	closeBtn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.Position = UDim2.new(1, -8, 0, 5)
	closeBtn.Activated:Connect(Pop.close)
	overlay.Activated:Connect(Pop.close)
	local content = new("Frame", {
		Position = UDim2.fromOffset(10, 36),
		Size = UDim2.new(1, -20, 1, -44),
		BackgroundTransparency = 1,
	}, panel)
	Pop.overlay = overlay
	return content, panel
end

---------------------------------------------------------------------- window
function UI.highlight(name)
	for key, t in pairs(UI.tabs) do
		local on = key == name
		t.btn.BackgroundTransparency = on and 0.15 or 0.8
		t.btn.BackgroundColor3 = on and GOLD or WHITE
		t.label.TextColor3 = on and BLACK or WHITE
		Icons.tint(t.icon, on and BLACK or WHITE)
	end
end

local TAB_DEFS = {
	{ name = "Browse", icon = "bundle", page = "browse" },
	{ name = "Favorites", icon = "star", page = "browse" },
	{ name = "Combos", icon = "save", page = "combos" },
	{ name = "Builder", icon = "mix", page = "builder" },
	{ name = "Studio", icon = "pencil", page = "studio" },
}

function UI.showTab(name)
	UI.tab = name
	local pageKey
	for _, d in ipairs(TAB_DEFS) do
		if d.name == name then
			pageKey = d.page
		end
	end
	pageKey = pageKey or "browse"
	for k, p in pairs(UI.pages) do
		p.Visible = (k == pageKey)
	end
	UI.highlight(name)
	if not UI.pageBuilt[pageKey] then
		UI.pageBuilt[pageKey] = true
		local build = A.buildPage[pageKey]
		if build then
			local ok, err = pcall(build, UI.pages[pageKey])
			if not ok then
				warn("[AnimMenu] page build failed: " .. tostring(err))
				toast("Something went wrong building that tab.")
			end
		end
	end
	if name == "Browse" then
		if A.browseShow then
			A.browseShow(A.browseShowIs and A.browseShowIs("Favorites") and "All" or nil)
		end
	elseif name == "Favorites" then
		if A.browseShow then
			A.browseShow("Favorites")
		end
	elseif name == "Combos" then
		if A.combosRefresh then
			A.combosRefresh()
		end
	elseif name == "Builder" then
		if A.builderRefresh then
			A.builderRefresh()
		end
	end
	if name == "Studio" then
		if A.studioEnter then
			A.studioEnter()
		end
	elseif A.studioLeave then
		A.studioLeave()
	end
end

function UI.openSettings()
	local content = Pop.open("Settings", 330, 290)
	local list = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, content)
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, list)

	local function row(order)
		local r = new("Frame", {
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, 34),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 0.88,
		}, list)
		corner(r, UDim.new(0, 8))
		return r
	end

	local r1 = row(1)
	label(r1, { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -70, 1, 0), Text = "Auto-apply on respawn / rejoin" })
	makeToggle(r1, Save.settings.autoApply, function(v)
		Save.settings.autoApply = v
		Store.queueSave()
	end)

	local r2 = row(2)
	r2.Size = UDim2.new(1, 0, 0, 44)
	label(r2, { Position = UDim2.fromOffset(10, 2), Size = UDim2.new(1, -20, 0, 16), Text = "Window transparency", TextSize = 12 })
	local sl = makeSlider(r2, {
		min = 0,
		max = 85,
		step = 1,
		value = math.floor(Save.settings.opacity * 100 + 0.5),
		size = UDim2.new(1, -20, 0, 22),
		onChange = function(v)
			Save.settings.opacity = v / 100
			UI.applyOpacity()
			Store.queueSave()
		end,
	})
	sl.root.Position = UDim2.fromOffset(10, 20)

	-- which animation plays while you move (the game's own script only ever plays the walk one)
	local rm = row(3)
	rm.Size = UDim2.new(1, 0, 0, 52)
	label(rm, { Position = UDim2.fromOffset(10, 4), Size = UDim2.new(0, 100, 0, 22), Text = "Moving uses" })
	local chipBox = new("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 4),
		Size = UDim2.fromOffset(190, 24),
		BackgroundTransparency = 1,
	}, rm)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, chipBox)
	local movingChips = {}
	for i, m in ipairs({ { "auto", "Auto" }, { "walk", "Walk" }, { "run", "Run" } }) do
		movingChips[m[1]] = makeChip(chipBox, m[2], function()
			Save.settings.moving = m[1]
			for key, chip in pairs(movingChips) do
				chip.setOn(key == m[1])
			end
			Engine.fast = false
			Store.queueSave()
			Engine.applyNow()
		end, i)
	end
	for key, chip in pairs(movingChips) do
		chip.setOn(key == (Save.settings.moving or "auto"))
	end
	label(rm, {
		Position = UDim2.fromOffset(10, 30),
		Size = UDim2.new(1, -20, 0, 16),
		Text = "Auto: walk, and run while sprinting. Walk / Run: always that one.",
		TextSize = 10,
		TextColor3 = Color3.fromRGB(190, 190, 200),
	})

	local r3 = row(4)
	label(r3, {
		Position = UDim2.fromOffset(10, 0),
		Size = UDim2.new(1, -20, 1, 0),
		Text = Store.ok and "Saving: ON (workspace/AnimMenu)" or "Saving: OFF (no file access here)",
		TextColor3 = Store.ok and GREEN or RED,
	})

	local r4 = row(5)
	r4.BackgroundTransparency = 1
	local layout = new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 8),
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, r4)
	local b1 = textButton(r4, "Refresh bundles", 130, 28)
	b1.Activated:Connect(function()
		Pop.close()
		toast("Refreshing the bundle list...")
		Engine.refreshList(true)
	end)
	local b2 = textButton(r4, "Reset animations", 130, 28)
	b2.Activated:Connect(function()
		Pop.close()
		Engine.resetAll()
	end)
end

function UI.build()
	if UI.built then
		return
	end
	UI.built = true
	local w, h = UI.size()
	local ss = gui.AbsoluteSize
	local win = new("Frame", {
		Name = "Window",
		Position = UDim2.fromOffset(math.max(0, (ss.X - w) / 2), math.max(0, math.min(40, (ss.Y - h) / 2))),
		Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = DARK,
		Visible = false,
		ClipsDescendants = true,
	}, gui)
	corner(win, UDim.new(0, 14))
	stroke(win, WHITE, 1, 0.8)
	glass(win, 0)
	UI.win = win
	UI.scale = new("UIScale", { Scale = 1 }, win)

	-- title bar (drag handle)
	local title = new("TextButton", {
		Name = "Title",
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
	}, win)
	local av = new("ImageLabel", {
		Position = UDim2.fromOffset(8, 5),
		Size = UDim2.fromOffset(22, 22),
		BackgroundTransparency = 1,
		Image = HEADSHOT,
	}, title)
	corner(av, CIRCLE)
	label(title, {
		Position = UDim2.fromOffset(38, 0),
		Size = UDim2.new(1, -110, 1, 0),
		Text = "Animations",
		Font = Enum.Font.GothamBold,
		TextSize = 14,
	})
	local bClose = iconButton(title, "close", 24, { bgT = 0.6 })
	bClose.AnchorPoint = Vector2.new(1, 0)
	bClose.Position = UDim2.new(1, -8, 0, 4)
	bClose.Activated:Connect(function()
		UI.setOpen(false)
	end)
	local bSet = iconButton(title, "gear", 24, { bgT = 0.6 })
	bSet.AnchorPoint = Vector2.new(1, 0)
	bSet.Position = UDim2.new(1, -38, 0, 4)
	bSet.Activated:Connect(UI.openSettings)
	makeDraggable(title, win)

	-- tab bar
	local bar = new("Frame", {
		Name = "Tabs",
		Position = UDim2.fromOffset(6, 32),
		Size = UDim2.new(1, -12, 0, 28),
		BackgroundTransparency = 1,
	}, win)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, bar)
	for i, d in ipairs(TAB_DEFS) do
		local btn = new("TextButton", {
			LayoutOrder = i,
			Size = UDim2.new(1 / #TAB_DEFS, -4, 1, 0),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 0.8,
			Text = "",
			AutoButtonColor = false,
		}, bar)
		corner(btn, CIRCLE)
		local ic = Icons.draw(btn, d.icon, 14, WHITE)
		ic.AnchorPoint = Vector2.new(0, 0.5)
		ic.Position = UDim2.new(0, 8, 0.5, 0)
		local lb = label(btn, {
			Position = UDim2.fromOffset(26, 0),
			Size = UDim2.new(1, -30, 1, 0),
			Text = d.name,
			TextScaled = true,
			Font = Enum.Font.GothamMedium,
		})
		new("UITextSizeConstraint", { MaxTextSize = 12, MinTextSize = 7 }, lb)
		UI.tabs[d.name] = { btn = btn, label = lb, icon = ic }
		btn.Activated:Connect(function()
			UI.showTab(d.name)
		end)
	end

	-- page area
	local body = new("Frame", {
		Name = "Body",
		Position = UDim2.fromOffset(6, 64),
		Size = UDim2.new(1, -12, 1, -70),
		BackgroundTransparency = 1,
	}, win)
	for _, key in ipairs({ "browse", "combos", "builder", "studio" }) do
		UI.pages[key] = new("Frame", {
			Name = key,
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Visible = false,
		}, body)
	end
	UI.body = body
end

function UI.resize()
	if not UI.built then
		return
	end
	local w, h = UI.size()
	UI.win.Size = UDim2.fromOffset(w, h)
	local ss = gui.AbsoluteSize
	local x = math.clamp(UI.win.Position.X.Offset, 0, math.max(0, ss.X - w))
	local y = math.clamp(UI.win.Position.Y.Offset, 0, math.max(0, ss.Y - h))
	UI.win.Position = UDim2.fromOffset(x, y)
	if A.browseRelayout then
		A.browseRelayout()
	end
end
track(gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(UI.resize))

function UI.setOpen(open)
	if open then
		UI.build()
		UI.win.Visible = true
		UI.scale.Scale = 0.88
		tween(UI.scale, 0.22, { Scale = 1 }, Enum.EasingStyle.Back)
		UI.open = true
		if not UI.shown then
			UI.shown = true
			UI.showTab("Browse")
		elseif UI.tab == "Studio" and A.studioEnter then
			A.studioEnter()
		end
	else
		UI.open = false
		Pop.close()
		if A.studioLeave then
			A.studioLeave()
		end
		if UI.win then
			tween(UI.scale, 0.15, { Scale = 0.9 })
			task.delay(0.16, function()
				if not UI.open and UI.win then
					UI.win.Visible = false
				end
			end)
		end
	end
end

---------------------------------------------------------------------- floating avatar bubble (draggable, toggles the window)
local bubble = new("ImageButton", {
	Name = "Bubble",
	Position = UDim2.fromOffset(14, 170),
	Size = UDim2.fromOffset(48, 48),
	BackgroundColor3 = BLACK,
	BackgroundTransparency = 0.45,
	Image = HEADSHOT,
	ImageTransparency = 0.05,
	AutoButtonColor = false,
	ZIndex = 80,
}, gui)
corner(bubble, CIRCLE)
stroke(bubble, WHITE, 2, 0.4)
do
	local badge = new("Frame", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, 2, 1, 2),
		Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = GOLD,
		BorderSizePixel = 0,
		ZIndex = 81,
	}, bubble)
	corner(badge, CIRCLE)
	stroke(badge, BLACK, 1, 0.4)
	Icons.draw(badge, "play", 11, BLACK)
end

local function placeBubble()
	local p = Save.settings.bubble
	local ss = gui.AbsoluteSize
	local x, y = 14, 170
	if p then
		x, y = p.x, p.y
	end
	-- only clamp once the screen size is known, otherwise the bubble would jump to the corner
	if ss.X > 100 and ss.Y > 100 then
		x = math.clamp(x, 0, math.max(0, ss.X - 48))
		y = math.clamp(y, 0, math.max(0, ss.Y - 48))
	end
	bubble.Position = UDim2.fromOffset(x, y)
end

makeDraggable(bubble, bubble, {
	onTap = function()
		UI.setOpen(not UI.open)
	end,
	onDrop = function()
		Save.settings.bubble = { x = bubble.Position.X.Offset, y = bubble.Position.Y.Offset }
		Store.queueSave()
	end,
})


---------------------------------------------------------------------- browse / favorites tab
local Browse = {
	built = false,
	page = 1,
	pageSize = 12,
	show = "All",
	sort = "Popular",
	query = "",
	list = {},
	cards = {},
	pickSlot = nil,
	lookupEntry = nil,
	lookupToken = 0,
	lookupBusy = false,
	softPending = false,
	showChips = {},
	sortChips = {},
}

local function trim(s)
	return (tostring(s or ""):match("^%s*(.-)%s*$")) or ""
end

local function entryForBundle(b)
	local e = Data.entryOf[b.id]
	if not e then
		e = { kind = "bundle", id = b.id, key = "b" .. b.id, name = b.name, lname = string.lower(b.name) }
		Data.entryOf[b.id] = e
	end
	return e
end

local function customKey(kind, id)
	return (kind == "bundle" and "b" or "c") .. tostring(id)
end

local function findCustom(key)
	for i, c in ipairs(Save.customs) do
		if customKey(c.kind or "custom", c.id) == key then
			return i, c
		end
	end
	return nil
end

local function saveCustom(e)
	if findCustom(e.key) then
		e.saved = true
		return
	end
	Save.customs[#Save.customs + 1] = { id = e.id, name = e.name, kind = e.kind }
	e.saved = true
	Store.queueSave()
end

local function removeCustom(e)
	local i = findCustom(e.key)
	if i then
		table.remove(Save.customs, i)
	end
	Save.favorites[e.key] = nil
	e.saved = false
	Store.queueSave()
end

local function passes(e, q)
	if q ~= "" and not string.find(e.lname, q, 1, true) and not (q:match("^%d+$") and tostring(e.id) == q) then
		return false
	end
	local show = Browse.show
	if show == "Favorites" then
		return Save.favorites[e.key] == true
	elseif show == "Custom" then
		return e.custom == true
	elseif show == "Recent" then
		return Save.last[e.key] ~= nil
	end
	return true
end

function Browse.compute()
	local q = string.lower(trim(Browse.query))
	local all = {}
	for i, b in ipairs(Data.bundles) do
		local e = entryForBundle(b)
		e.order = i
		all[#all + 1] = e
	end
	for i, c in ipairs(Save.customs) do
		local kind = c.kind or "custom"
		if not (kind == "bundle" and Data.known[c.id]) then
			all[#all + 1] = {
				kind = kind,
				id = c.id,
				key = customKey(kind, c.id),
				name = c.name,
				lname = string.lower(c.name),
				order = 100000 + i,
				custom = true,
				saved = true,
			}
		end
	end
	local out = {}
	for _, e in ipairs(all) do
		if passes(e, q) then
			out[#out + 1] = e
		end
	end
	if Browse.show == "Recent" then
		table.sort(out, function(a, b)
			local la, lb = Save.last[a.key] or 0, Save.last[b.key] or 0
			if la ~= lb then
				return la > lb
			end
			return a.order < b.order
		end)
	elseif Browse.sort == "A-Z" then
		table.sort(out, function(a, b)
			if a.lname ~= b.lname then
				return a.lname < b.lname
			end
			return a.order < b.order
		end)
	elseif Browse.sort == "Z-A" then
		table.sort(out, function(a, b)
			if a.lname ~= b.lname then
				return a.lname > b.lname
			end
			return a.order < b.order
		end)
	elseif Browse.sort == "Most used" then
		table.sort(out, function(a, b)
			local ua, ub = Save.usage[a.key] or 0, Save.usage[b.key] or 0
			if ua ~= ub then
				return ua > ub
			end
			return a.order < b.order
		end)
	else
		table.sort(out, function(a, b)
			return a.order < b.order
		end)
	end
	local le = Browse.lookupEntry
	if le and q:match("^%d+$") and tostring(le.id) == q then
		local dup = false
		for _, e in ipairs(out) do
			if e.key == le.key then
				dup = true
			end
		end
		if not dup then
			table.insert(out, 1, le)
		end
	end
	return out
end

---------------------------------------------------------------------- slot picker popup (add single slots to the mix)
function Browse.slotPicker(e)
	local content = Pop.open("Add to mix: " .. e.name, 330, 262)
	local myOverlay = Pop.overlay
	local isCustom = e.kind == "custom"
	local info = label(content, {
		Size = UDim2.new(1, 0, 0, 16),
		Text = isCustom and "Choose which slots use this animation." or "Reading the animations in this bundle...",
		TextSize = 12,
	})
	local gridF = new("Frame", {
		Position = UDim2.fromOffset(0, 22),
		Size = UDim2.new(1, 0, 0, 70),
		BackgroundTransparency = 1,
	}, content)
	new("UIGridLayout", {
		CellSize = UDim2.new(0.25, -6, 0, 30),
		CellPadding = UDim2.fromOffset(6, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, gridF)

	local selected = {}
	local chips = {}
	local resolved = nil
	for i, s in ipairs(SLOTS) do
		local chip
		chip = makeChip(gridF, s.label, function(c)
			if not c.enabled then
				return
			end
			if selected[s.key] then
				selected[s.key] = nil
			else
				selected[s.key] = true
			end
			c.setOn(selected[s.key] == true)
		end, i, true)
		chip.btn.TextSize = 11
		chips[s.key] = chip
		if not isCustom then
			chip.enabled = false
			chip.btn.TextTransparency = 0.6
		end
	end

	local btnArea = new("Frame", {
		Position = UDim2.fromOffset(0, 100),
		Size = UDim2.new(1, 0, 0, 100),
		BackgroundTransparency = 1,
	}, content)
	new("UIGridLayout", {
		CellSize = UDim2.new(0.5, -4, 0, 28),
		CellPadding = UDim2.fromOffset(8, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, btnArea)

	local order = 0
	local function action(text, fn, color)
		order = order + 1
		local b = textButton(btnArea, text, 100, 28, { bg = color, order = order })
		b.Activated:Connect(fn)
		return b
	end

	action("Add selected", function()
		if next(selected) == nil then
			toast("Tap the slots you want first.")
			return
		end
		Pop.close()
		Engine.assign(e, selected)
	end, GOLD)

	if not isCustom then
		action("Use whole bundle", function()
			Pop.close()
			Engine.useEntry(e, true)
		end)
	end

	if isCustom then
		action("Play once", function()
			Engine.touchUsage(e.key)
			Store.queueSave()
			Engine.playOnce(e.id, false)
		end)
	elseif e.kind == "item" then
		action("Play once", function()
			if resolved then
				for _, s in ipairs(SLOTS) do
					if resolved[s.key] then
						Engine.playOnce(resolved[s.key][1], false)
						return
					end
				end
			end
			toast("Still loading...")
		end)
	end

	if e.custom or e.kind == "custom" or e.kind == "item" then
		if e.saved then
			action("Remove from my list", function()
				removeCustom(e)
				Pop.close()
				Browse.refresh(false)
				toast("Removed")
			end, RED)
		else
			action("Save to my list", function()
				saveCustom(e)
				Pop.close()
				Browse.refresh(false)
				toast("Saved. Find it under Custom.")
			end)
		end
	end

	if not isCustom then
		task.spawn(function()
			local slots, err = Engine.resolveEntry(e)
			if Pop.overlay ~= myOverlay or not Inst.alive then
				return
			end
			if not slots then
				info.Text = err or "Couldn't read that animation."
				return
			end
			resolved = slots
			local n = 0
			for _, s in ipairs(SLOTS) do
				local chip = chips[s.key]
				if slots[s.key] then
					chip.enabled = true
					chip.btn.TextTransparency = 0
					selected[s.key] = true
					chip.setOn(true)
					n = n + 1
				end
			end
			info.Text = "Found " .. n .. " slot" .. (n == 1 and "" or "s") .. ". Tap to choose."
		end)
	end
end

---------------------------------------------------------------------- cards
local function setStar(card, on)
	if card.starOn == on and card.starIcon then
		return
	end
	card.starOn = on
	if card.starIcon then
		card.starIcon:Destroy()
	end
	if on then
		card.starIcon = Icons.draw(card.starBtn, "starFill", 13, GOLD)
	else
		card.starIcon = Icons.draw(card.starBtn, "star", 13, WHITE)
	end
end

local function onUse(e)
	if Browse.pickSlot then
		local slot = Browse.pickSlot
		Browse.setPick(nil)
		Engine.assign(e, { [slot] = true })
		UI.showTab("Builder")
	elseif e.kind == "custom" then
		Engine.touchUsage(e.key)
		Store.queueSave()
		Engine.playOnce(e.id, false)
	else
		Engine.useEntry(e, true)
	end
end

local function onFav(e)
	if e.kind ~= "bundle" and not e.saved then
		saveCustom(e)
	elseif e.kind == "bundle" and e.custom and not e.saved then
		saveCustom(e)
	end
	if Save.favorites[e.key] then
		Save.favorites[e.key] = nil
	else
		Save.favorites[e.key] = true
	end
	Store.queueSave()
	if Browse.show == "Favorites" then
		Browse.refresh(false)
	else
		Browse.render()
	end
end

local function bindCard(card, e)
	card.entry = e
	card.name.Text = e.name
	if e.kind == "bundle" then
		card.thumb.Image = "rbxthumb://type=BundleThumbnail&id=" .. e.id .. "&w=150&h=150"
		card.fallback.Visible = false
	else
		card.thumb.Image = ""
		card.fallback.Visible = true
	end
	if Browse.pickSlot then
		card.useBtn.Text = "Pick"
	elseif e.kind == "custom" then
		card.useBtn.Text = "Play"
	else
		card.useBtn.Text = "Use"
	end
	setStar(card, Save.favorites[e.key] == true)
	local using = false
	for _, s in ipairs(SLOTS) do
		local m = Save.mix[s.key]
		if m and m.from == e.name then
			using = true
		end
	end
	card.stroke.Color = using and GOLD or WHITE
	card.stroke.Transparency = using and 0.1 or 0.85
end

local function buildCard(parent, idx)
	local f = new("Frame", {
		LayoutOrder = idx,
		BackgroundColor3 = DARK,
		Visible = false,
	}, parent)
	corner(f, UDim.new(0, 10))
	local st = stroke(f, WHITE, 1, 0.85)
	glass(f, 0.1)
	local thumb = new("ImageLabel", {
		Position = UDim2.fromOffset(4, 4),
		Size = UDim2.new(1, -8, 0, 62),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		Image = "",
	}, f)
	local fallback = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, thumb)
	Icons.draw(fallback, "person", 34, WHITE)
	local name = label(f, {
		Position = UDim2.fromOffset(4, 68),
		Size = UDim2.new(1, -8, 0, 26),
		TextSize = 11,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local starBtn = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -3, 0, 3),
		Size = UDim2.fromOffset(20, 20),
		BackgroundColor3 = BLACK,
		BackgroundTransparency = 0.55,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 3,
	}, f)
	corner(starBtn, CIRCLE)
	local useBtn = textButton(f, "Use", 40, 18, { textSize = 11, bgT = 0.3, radius = 6, bg = GOLD })
	useBtn.Position = UDim2.fromOffset(4, 96)
	local mixBtn = textButton(f, "Mix", 40, 18, { textSize = 11, bgT = 0.45, radius = 6 })
	mixBtn.Position = UDim2.new(1, -44, 0, 96)

	local card = { frame = f, thumb = thumb, fallback = fallback, name = name, starBtn = starBtn, useBtn = useBtn, stroke = st }
	starBtn.Activated:Connect(function()
		if card.entry then
			onFav(card.entry)
		end
	end)
	useBtn.Activated:Connect(function()
		if card.entry then
			onUse(card.entry)
		end
	end)
	mixBtn.Activated:Connect(function()
		if card.entry then
			Browse.slotPicker(card.entry)
		end
	end)
	return card
end

---------------------------------------------------------------------- rendering
function Browse.render()
	if not Browse.built then
		return
	end
	local total = #Browse.list
	local pages = math.max(1, math.ceil(total / Browse.pageSize))
	Browse.page = math.clamp(Browse.page, 1, pages)
	local first = (Browse.page - 1) * Browse.pageSize
	for i = 1, Browse.pageSize do
		local card = Browse.cards[i]
		local e = Browse.list[first + i]
		if e then
			bindCard(card, e)
			card.frame.Visible = true
		else
			card.entry = nil
			card.frame.Visible = false
		end
	end
	if Browse.pickSlot then
		Browse.pagerLabel.Text = "Pick a bundle for: " .. (SLOT_LABEL[Browse.pickSlot] or Browse.pickSlot)
		Browse.pagerLabel.TextColor3 = GOLD
	else
		local extra = ""
		if Data.loading then
			extra = "  |  loading..."
		elseif Browse.lookupBusy then
			extra = "  |  looking up id..."
		end
		Browse.pagerLabel.Text = string.format("Page %d / %d  |  %d result%s%s", Browse.page, pages, total, total == 1 and "" or "s", extra)
		Browse.pagerLabel.TextColor3 = WHITE
	end
	Browse.cancelPick.Visible = Browse.pickSlot ~= nil
	Browse.prev.BackgroundTransparency = Browse.page > 1 and 0.45 or 0.8
	Browse.next.BackgroundTransparency = Browse.page < pages and 0.45 or 0.8

	if total == 0 then
		Browse.empty.Visible = true
		if Data.loading or (#Data.bundles == 0 and Browse.show == "All") then
			Browse.empty.Text = "Loading animation bundles...\nYou can already paste an animation ID above."
		elseif Browse.show == "Favorites" then
			Browse.empty.Text = "No favorites yet.\nTap the star on any bundle to save it here."
		elseif Browse.show == "Custom" then
			Browse.empty.Text = "No custom animations saved.\nPaste an animation ID into the search box."
		elseif Browse.show == "Recent" then
			Browse.empty.Text = "Nothing used yet."
		else
			Browse.empty.Text = "Nothing found.\nPaste an animation ID to use a custom one."
		end
	else
		Browse.empty.Visible = false
	end
end

function Browse.refresh(resetPage)
	if not Browse.built then
		return
	end
	Browse.list = Browse.compute()
	if resetPage then
		Browse.page = 1
		Browse.grid.CanvasPosition = Vector2.new(0, 0)
	end
	Browse.render()
end

function A.browseRefresh(resetPage)
	Browse.refresh(resetPage)
end

-- debounced refresh used while the bundle list streams in
function A.browseSoft()
	if not Browse.built or Browse.softPending then
		return
	end
	Browse.softPending = true
	task.delay(0.8, function()
		Browse.softPending = false
		if Inst.alive and Browse.built then
			Browse.refresh(false)
		end
	end)
end

function A.browseShowIs(name)
	return Browse.show == name
end

function A.browseShow(show)
	if show then
		Browse.show = show
	end
	for name, chip in pairs(Browse.showChips) do
		chip.setOn(name == Browse.show)
	end
	if UI.tab == "Browse" or UI.tab == "Favorites" then
		UI.highlight(Browse.show == "Favorites" and "Favorites" or "Browse")
		UI.tab = Browse.show == "Favorites" and "Favorites" or "Browse"
	end
	Browse.refresh(true)
end

function Browse.setPick(slot)
	Browse.pickSlot = slot
	Browse.render()
end

-- used by the Builder tab: choose a bundle for one slot
function A.pickForSlot(slot)
	Browse.pickSlot = slot
	UI.showTab("Browse")
	Browse.render()
end

---------------------------------------------------------------------- build the page (first time the tab is opened)
A.buildPage.browse = function(page)
	-- search row
	local sRow = new("Frame", { Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1 }, page)
	local sBox = new("Frame", {
		Size = UDim2.new(1, -36, 1, 0),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.82,
	}, sRow)
	corner(sBox, CIRCLE)
	local sIcon = Icons.draw(sBox, "search", 14, WHITE)
	sIcon.AnchorPoint = Vector2.new(0, 0.5)
	sIcon.Position = UDim2.new(0, 10, 0.5, 0)
	local tb = new("TextBox", {
		Position = UDim2.fromOffset(30, 0),
		Size = UDim2.new(1, -58, 1, 0),
		BackgroundTransparency = 1,
		PlaceholderText = "Search bundles, or paste any animation ID",
		PlaceholderColor3 = Color3.fromRGB(190, 190, 200),
		Text = "",
		TextColor3 = WHITE,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
	}, sBox)
	local clearBtn = iconButton(sBox, "close", 18, { bgT = 0.6, noStroke = true })
	clearBtn.AnchorPoint = Vector2.new(1, 0.5)
	clearBtn.Position = UDim2.new(1, -6, 0.5, 0)
	clearBtn.Visible = false
	local fBtn = iconButton(sRow, "filter", 30, { bgT = 0.55 })
	fBtn.AnchorPoint = Vector2.new(1, 0)
	fBtn.Position = UDim2.new(1, 0, 0, 0)

	-- grid
	local grid = new("ScrollingFrame", {
		Position = UDim2.fromOffset(0, 36),
		Size = UDim2.new(1, 0, 1, -66),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}, page)
	new("UIGridLayout", {
		CellSize = UDim2.fromOffset(92, 118),
		CellPadding = UDim2.fromOffset(6, 6),
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, grid)
	pad(grid, 0, 0, 2, 2)
	Browse.grid = grid
	for i = 1, Browse.pageSize do
		Browse.cards[i] = buildCard(grid, i)
	end
	Browse.empty = label(page, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.new(0.9, 0, 0, 50),
		Text = "",
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})

	-- pager row
	local pager = new("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundTransparency = 1,
	}, page)
	Browse.prev = iconButton(pager, "chevL", 24, { bgT = 0.45 })
	Browse.prev.Position = UDim2.fromOffset(0, 1)
	Browse.next = iconButton(pager, "chevR", 24, { bgT = 0.45 })
	Browse.next.AnchorPoint = Vector2.new(1, 0)
	Browse.next.Position = UDim2.new(1, 0, 0, 1)
	Browse.pagerLabel = label(pager, {
		Position = UDim2.fromOffset(30, 0),
		Size = UDim2.new(1, -60, 1, 0),
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	Browse.cancelPick = textButton(pager, "Cancel", 54, 22, { textSize = 11, bg = RED, color = WHITE, radius = 11 })
	Browse.cancelPick.Position = UDim2.fromOffset(30, 2)
	Browse.cancelPick.Visible = false
	Browse.cancelPick.Activated:Connect(function()
		Browse.setPick(nil)
	end)
	Browse.prev.Activated:Connect(function()
		if Browse.page > 1 then
			Browse.page = Browse.page - 1
			Browse.grid.CanvasPosition = Vector2.new(0, 0)
			Browse.render()
		end
	end)
	Browse.next.Activated:Connect(function()
		local pages = math.max(1, math.ceil(#Browse.list / Browse.pageSize))
		if Browse.page < pages then
			Browse.page = Browse.page + 1
			Browse.grid.CanvasPosition = Vector2.new(0, 0)
			Browse.render()
		end
	end)

	-- filter drop-down (sits on top of the grid)
	local drop = new("Frame", {
		Position = UDim2.fromOffset(0, 34),
		Size = UDim2.new(1, 0, 0, 70),
		BackgroundColor3 = DARK,
		Visible = false,
		Active = true,
		ZIndex = 5,
	}, page)
	corner(drop, UDim.new(0, 10))
	stroke(drop, WHITE, 1, 0.8)
	glass(drop, -0.2)
	local function chipRow(y, title, names, store, onPick)
		label(drop, {
			Position = UDim2.fromOffset(10, y),
			Size = UDim2.fromOffset(42, 26),
			Text = title,
			TextSize = 12,
			Font = Enum.Font.GothamBold,
		})
		local row = new("ScrollingFrame", {
			Position = UDim2.fromOffset(52, y),
			Size = UDim2.new(1, -60, 0, 26),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 0,
			AutomaticCanvasSize = Enum.AutomaticSize.X,
			CanvasSize = UDim2.new(),
			ScrollingDirection = Enum.ScrollingDirection.X,
		}, drop)
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 6),
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, row)
		for i, n in ipairs(names) do
			store[n] = makeChip(row, n, function()
				onPick(n)
			end, i)
		end
	end
	chipRow(6, "Show", { "All", "Favorites", "Custom", "Recent" }, Browse.showChips, function(n)
		A.browseShow(n)
	end)
	chipRow(38, "Sort", { "Popular", "A-Z", "Z-A", "Most used" }, Browse.sortChips, function(n)
		Browse.sort = n
		for name, chip in pairs(Browse.sortChips) do
			chip.setOn(name == n)
		end
		Browse.refresh(true)
	end)
	for name, chip in pairs(Browse.showChips) do
		chip.setOn(name == Browse.show)
	end
	for name, chip in pairs(Browse.sortChips) do
		chip.setOn(name == Browse.sort)
	end

	fBtn.Activated:Connect(function()
		drop.Visible = not drop.Visible
		fBtn.BackgroundColor3 = drop.Visible and GOLD or WHITE
	end)

	-- typing in the search box
	local token = 0
	tb:GetPropertyChangedSignal("Text"):Connect(function()
		clearBtn.Visible = tb.Text ~= ""
		token = token + 1
		local my = token
		task.delay(0.25, function()
			if my ~= token or not Inst.alive then
				return
			end
			Browse.query = tb.Text
			local q = trim(tb.Text)
			Browse.lookupEntry = nil
			Browse.lookupBusy = false
			Browse.lookupToken = Browse.lookupToken + 1
			local myLookup = Browse.lookupToken
			if q:match("^%d+$") and #q >= 5 and #q <= 15 and not Data.known[tonumber(q)] then
				Browse.lookupBusy = true
				task.spawn(function()
					local id = tonumber(q)
					local info = Engine.lookupId(id)
					if myLookup ~= Browse.lookupToken or not Inst.alive then
						return
					end
					Browse.lookupBusy = false
					if info.kind == "invalid" then
						toast("That ID is a different kind of asset, not an animation.")
					else
						info.key = customKey(info.kind, id)
						info.lname = string.lower(info.name)
						info.custom = true
						info.saved = findCustom(info.key) ~= nil
						Browse.lookupEntry = info
						if info.unverified then
							toast("Couldn't verify that ID. It may still work.")
						end
					end
					Browse.refresh(true)
				end)
			end
			Browse.refresh(true)
		end)
	end)
	clearBtn.Activated:Connect(function()
		tb.Text = ""
	end)

	Browse.built = true
	Browse.list = Browse.compute()
	Browse.render()
	Engine.refreshList(false)
end


---------------------------------------------------------------------- builder (current mix) + saved combos
local Builder = { built = false, rows = {}, editingId = nil }
local Combos = { built = false }
local MUTED = Color3.fromRGB(190, 190, 200)

local function findCombo(id)
	for i, c in ipairs(Save.combos) do
		if c.id == id then
			return c, i
		end
	end
	return nil
end

local function mixSummary(mix)
	local parts = {}
	for _, s in ipairs(SLOTS) do
		if mix[s.key] then
			parts[#parts + 1] = s.label
		end
	end
	if #parts == 0 then
		return "Empty"
	end
	return table.concat(parts, ", ")
end

function A.builderRefresh()
	if not Builder.built then
		return
	end
	for _, s in ipairs(SLOTS) do
		local r = Builder.rows[s.key]
		local m = Save.mix[s.key]
		if m then
			r.src.Text = m.from or "Custom"
			r.src.TextColor3 = GOLD
			r.clear.Visible = true
		else
			r.src.Text = "Default"
			r.src.TextColor3 = MUTED
			r.clear.Visible = false
		end
	end
	local editing = Builder.editingId and findCombo(Builder.editingId)
	if not editing then
		Builder.editingId = nil
	end
	Builder.update.Visible = editing ~= nil
	if editing then
		Builder.status.Text = "Editing saved mix: " .. editing.name
		Builder.status.TextColor3 = GOLD
	else
		Builder.status.Text = "Changes apply instantly. Name it and save to reuse it."
		Builder.status.TextColor3 = MUTED
	end
end

local function typedName()
	return trim(Builder.nameBox.Text)
end

function Combos.useCombo(c, thenEdit)
	Save.mix = deepCopy(c.mix) or {}
	Save.mixName = c.name
	Store.queueSave()
	Engine.applyNow()
	if thenEdit then
		Builder.editingId = c.id
		if Builder.built then
			Builder.nameBox.Text = c.name
		end
		UI.showTab("Builder")
	else
		toast("Using mix: " .. c.name)
		if A.builderRefresh then
			A.builderRefresh()
		end
	end
end

A.buildPage.builder = function(page)
	local list = new("ScrollingFrame", {
		Size = UDim2.new(1, 0, 1, -78),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, page)
	new("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, list)

	for i, s in ipairs(SLOTS) do
		local row = new("Frame", {
			LayoutOrder = i,
			Size = UDim2.new(1, -6, 0, 30),
			BackgroundColor3 = DARK,
		}, list)
		corner(row, UDim.new(0, 8))
		glass(row, 0.15)
		label(row, {
			Position = UDim2.fromOffset(10, 0),
			Size = UDim2.fromOffset(74, 30),
			Text = s.label,
			Font = Enum.Font.GothamBold,
			TextSize = 12,
		})
		local src = label(row, {
			Position = UDim2.fromOffset(86, 0),
			Size = UDim2.new(1, -172, 1, 0),
			TextSize = 12,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		local pick = textButton(row, "Pick", 44, 22, { textSize = 11, radius = 6 })
		pick.AnchorPoint = Vector2.new(1, 0.5)
		pick.Position = UDim2.new(1, -36, 0.5, 0)
		local clear = iconButton(row, "close", 22, { bgT = 0.6 })
		clear.AnchorPoint = Vector2.new(1, 0.5)
		clear.Position = UDim2.new(1, -6, 0.5, 0)
		pick.Activated:Connect(function()
			if A.pickForSlot then
				A.pickForSlot(s.key)
			end
		end)
		clear.Activated:Connect(function()
			Save.mix[s.key] = nil
			Save.mixName = nil
			Store.queueSave()
			Engine.applyNow()
			A.builderRefresh()
		end)
		Builder.rows[s.key] = { src = src, clear = clear }
	end

	local foot = new("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(1, 0, 0, 74),
		BackgroundTransparency = 1,
	}, page)
	Builder.status = label(foot, { Size = UDim2.new(1, 0, 0, 14), TextSize = 11 })
	Builder.nameBox = new("TextBox", {
		Position = UDim2.fromOffset(0, 18),
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.82,
		PlaceholderText = "Name this mix (example: Ninja walk + Robot run)",
		PlaceholderColor3 = MUTED,
		Text = Save.mixName or "",
		TextColor3 = WHITE,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
	}, foot)
	corner(Builder.nameBox, CIRCLE)
	pad(Builder.nameBox, 12, 12, 0, 0)

	local btns = new("Frame", {
		Position = UDim2.fromOffset(0, 48),
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundTransparency = 1,
	}, foot)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, btns)
	local bSave = textButton(btns, "Save as new", 96, 24, { bg = GOLD, bgT = 0.2, order = 1 })
	Builder.update = textButton(btns, "Update saved", 96, 24, { order = 2 })
	local bReset = textButton(btns, "Reset all", 80, 24, { order = 3 })

	bSave.Activated:Connect(function()
		if next(Save.mix) == nil then
			toast("Add at least one animation first.")
			return
		end
		local name = typedName()
		if name == "" then
			name = "Mix " .. (#Save.combos + 1)
		end
		local c = { id = genId("m"), name = name, mix = deepCopy(Save.mix) or {} }
		Save.combos[#Save.combos + 1] = c
		Save.mixName = name
		Builder.editingId = c.id
		Builder.nameBox.Text = name
		Store.queueSave()
		A.builderRefresh()
		toast("Saved \"" .. name .. "\" to Combos")
	end)
	Builder.update.Activated:Connect(function()
		local c = Builder.editingId and findCombo(Builder.editingId)
		if not c then
			return
		end
		c.mix = deepCopy(Save.mix) or {}
		local name = typedName()
		if name ~= "" then
			c.name = name
		end
		Save.mixName = c.name
		Store.queueSave()
		A.builderRefresh()
		toast("Updated \"" .. c.name .. "\"")
	end)
	bReset.Activated:Connect(function()
		Builder.editingId = nil
		Builder.nameBox.Text = ""
		Engine.resetAll()
	end)

	Builder.built = true
	A.builderRefresh()
end

---------------------------------------------------------------------- combos tab
function A.combosRefresh()
	if not Combos.built then
		return
	end
	for _, ch in ipairs(Combos.list:GetChildren()) do
		if ch:IsA("Frame") then
			ch:Destroy()
		end
	end
	Combos.empty.Visible = #Save.combos == 0
	for i, c in ipairs(Save.combos) do
		local row = new("Frame", {
			LayoutOrder = i,
			Size = UDim2.new(1, -6, 0, 48),
			BackgroundColor3 = DARK,
		}, Combos.list)
		corner(row, UDim.new(0, 10))
		glass(row, 0.15)
		local nameBox = new("TextBox", {
			Position = UDim2.fromOffset(10, 4),
			Size = UDim2.new(1, -130, 0, 22),
			BackgroundTransparency = 1,
			Text = c.name,
			TextColor3 = WHITE,
			TextXAlignment = Enum.TextXAlignment.Left,
			ClearTextOnFocus = false,
			Font = Enum.Font.GothamBold,
			TextSize = 13,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, row)
		label(row, {
			Position = UDim2.fromOffset(10, 26),
			Size = UDim2.new(1, -130, 0, 16),
			Text = mixSummary(c.mix),
			TextSize = 11,
			TextColor3 = MUTED,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		nameBox.FocusLost:Connect(function()
			local t = trim(nameBox.Text)
			if t == "" then
				nameBox.Text = c.name
			else
				c.name = t
				if Save.mixName and Builder.editingId == c.id then
					Save.mixName = t
				end
				Store.queueSave()
			end
		end)
		local bDel = iconButton(row, "trash", 28, { bgT = 0.55 })
		bDel.AnchorPoint = Vector2.new(1, 0.5)
		bDel.Position = UDim2.new(1, -8, 0.5, 0)
		local bEdit = iconButton(row, "pencil", 28, { bgT = 0.55 })
		bEdit.AnchorPoint = Vector2.new(1, 0.5)
		bEdit.Position = UDim2.new(1, -42, 0.5, 0)
		local bUse = iconButton(row, "play", 28, { bgT = 0.2, bg = GOLD })
		bUse.AnchorPoint = Vector2.new(1, 0.5)
		bUse.Position = UDim2.new(1, -76, 0.5, 0)
		bUse.Activated:Connect(function()
			Combos.useCombo(c, false)
		end)
		bEdit.Activated:Connect(function()
			Combos.useCombo(c, true)
		end)
		local armed = false
		bDel.Activated:Connect(function()
			if not armed then
				armed = true
				bDel.BackgroundColor3 = RED
				toast("Tap the trash again to delete \"" .. c.name .. "\"")
				task.delay(2.5, function()
					if armed and bDel.Parent then
						armed = false
						bDel.BackgroundColor3 = WHITE
					end
				end)
				return
			end
			local _, idx = findCombo(c.id)
			if idx then
				table.remove(Save.combos, idx)
			end
			if Builder.editingId == c.id then
				Builder.editingId = nil
			end
			Store.queueSave()
			A.combosRefresh()
			if A.builderRefresh then
				A.builderRefresh()
			end
			toast("Deleted")
		end)
	end
end

A.buildPage.combos = function(page)
	Combos.list = new("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, page)
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, Combos.list)
	Combos.empty = label(page, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0.9, 0, 0, 60),
		Text = "No saved mixes yet.\nBuild one in the Builder tab, name it, and tap Save as new.",
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
	Combos.built = true
	A.combosRefresh()
end


---------------------------------------------------------------------- studio: make your own animation (R15, runs only on your screen)
local Studio = {
	supported = nil,
	built = false,
	cache = {},
	live = { on = false, paused = false, conn = nil, char = nil, motors = {}, animate = nil },
	previewTrack = nil,
	sliders = {},
	jointChips = {},
}
local S = { anim = nil, sel = 1, joint = "LowerTorso" }

local JOINTS = {
	{ part = "LowerTorso", label = "Hips (root)", pos = true },
	{ part = "UpperTorso", label = "Waist" },
	{ part = "Head", label = "Neck / head" },
	{ part = "LeftUpperArm", label = "L shoulder" },
	{ part = "LeftLowerArm", label = "L elbow" },
	{ part = "LeftHand", label = "L wrist" },
	{ part = "RightUpperArm", label = "R shoulder" },
	{ part = "RightLowerArm", label = "R elbow" },
	{ part = "RightHand", label = "R wrist" },
	{ part = "LeftUpperLeg", label = "L hip" },
	{ part = "LeftLowerLeg", label = "L knee" },
	{ part = "LeftFoot", label = "L ankle" },
	{ part = "RightUpperLeg", label = "R hip" },
	{ part = "RightLowerLeg", label = "R knee" },
	{ part = "RightFoot", label = "R ankle" },
}

-- pose names follow the R15 body hierarchy
local TREE = {
	name = "HumanoidRootPart",
	kids = {
		{
			name = "LowerTorso",
			kids = {
				{
					name = "UpperTorso",
					kids = {
						{ name = "Head" },
						{ name = "LeftUpperArm", kids = { { name = "LeftLowerArm", kids = { { name = "LeftHand" } } } } },
						{ name = "RightUpperArm", kids = { { name = "RightLowerArm", kids = { { name = "RightHand" } } } } },
					},
				},
				{ name = "LeftUpperLeg", kids = { { name = "LeftLowerLeg", kids = { { name = "LeftFoot" } } } } },
				{ name = "RightUpperLeg", kids = { { name = "RightLowerLeg", kids = { { name = "RightFoot" } } } } },
			},
		},
	},
}

local function poseCFrame(d)
	return CFrame.new(d[4] or 0, d[5] or 0, d[6] or 0)
		* CFrame.Angles(math.rad(d[1] or 0), math.rad(d[2] or 0), math.rad(d[3] or 0))
end

local function buildPose(node, poseData)
	local p = Instance.new("Pose")
	p.Name = node.name
	local d = poseData[node.name]
	if d then
		p.CFrame = poseCFrame(d)
		p.Weight = 1
	else
		p.CFrame = CFrame.new()
		p.Weight = 0
	end
	if node.kids then
		for _, kid in ipairs(node.kids) do
			buildPose(kid, poseData).Parent = p
		end
	end
	return p
end

function Studio.buildSequence(anim)
	local ks = Instance.new("KeyframeSequence")
	ks.Name = anim.name or "StudioAnimation"
	ks.Loop = anim.loop ~= false
	ks.Priority = Enum.AnimationPriority.Action
	local keys = {}
	for _, k in ipairs(anim.keys) do
		keys[#keys + 1] = k
	end
	table.sort(keys, function(a, b)
		return a.t < b.t
	end)
	if #keys == 1 then
		keys[2] = { t = keys[1].t + 1, pose = keys[1].pose }
	end
	for _, k in ipairs(keys) do
		local kf = Instance.new("Keyframe")
		kf.Time = k.t
		buildPose(TREE, k.pose or {}).Parent = kf
		kf.Parent = ks
	end
	return ks
end

-- gives a temporary animation id that only this client can play
function Studio.register(ks)
	local content
	pcall(function()
		content = game:GetService("KeyframeSequenceProvider"):RegisterKeyframeSequence(ks)
	end)
	if content then
		return content
	end
	pcall(function()
		content = game:GetService("AnimationClipProvider"):RegisterAnimationClip(ks)
	end)
	return content
end

function Studio.probe()
	if Studio.supported ~= nil then
		return Studio.supported
	end
	local ok = pcall(function()
		local ks = Studio.buildSequence({ name = "probe", loop = true, keys = { { t = 0, pose = {} }, { t = 1, pose = {} } } })
		local c = Studio.register(ks)
		pcall(function()
			ks:Destroy()
		end)
		assert(c, "no content id")
	end)
	Studio.supported = ok
	return ok
end

local function findStudioAnim(id)
	for i, a in ipairs(Save.studio) do
		if a.id == id then
			return a, i
		end
	end
	return nil
end

-- used by the mix: id of a saved studio animation -> content id
A.studioContent = function(id)
	local anim = findStudioAnim(id)
	if not anim or not Studio.probe() then
		return nil
	end
	local c = Studio.cache[id]
	if c and c.rev == (anim.rev or 0) then
		return c.content
	end
	local ok, content = pcall(function()
		local ks = Studio.buildSequence(anim)
		local r = Studio.register(ks)
		pcall(function()
			ks:Destroy()
		end)
		return r
	end)
	if ok and content then
		Studio.cache[id] = { rev = anim.rev or 0, content = content }
		return content
	end
	return nil
end

---------------------------------------------------------------------- editor data
local function newAnim()
	return { name = "My animation", loop = true, keys = { { t = 0, pose = {} } }, rev = 0 }
end

local function validAnim(a)
	if type(a) ~= "table" or type(a.keys) ~= "table" or #a.keys == 0 then
		return false
	end
	for _, k in ipairs(a.keys) do
		if type(k) ~= "table" or type(k.t) ~= "number" or type(k.pose) ~= "table" then
			return false
		end
	end
	return true
end

local function curKey()
	return S.anim.keys[S.sel]
end

function Studio.dirty()
	Save.draft = S.anim
	Store.queueSave()
end

function Studio.setVal(part, idx, v)
	local k = curKey()
	local p = k.pose[part]
	if not p then
		p = { 0, 0, 0, 0, 0, 0 }
		k.pose[part] = p
	end
	p[idx] = v
	local allZero = true
	for i = 1, 6 do
		if (p[i] or 0) ~= 0 then
			allZero = false
		end
	end
	if allZero then
		k.pose[part] = nil
	end
	Studio.dirty()
end

---------------------------------------------------------------------- live posing of your character
local function collectMotors(char)
	local motors = {}
	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("Motor6D") and d.Part1 then
			motors[d.Part1.Name] = d
		end
	end
	return motors
end

function Studio.liveBind()
	local char = player.Character
	Studio.live.char = char
	Studio.live.motors = char and collectMotors(char) or {}
	local animate = char and char:FindFirstChild("Animate")
	Studio.live.animate = animate
	if animate then
		animate.Disabled = true
	end
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local animator = hum and hum:FindFirstChildOfClass("Animator")
	if animator then
		for _, t in ipairs(animator:GetPlayingAnimationTracks()) do
			pcall(function()
				t:Stop(0)
			end)
		end
	end
end

local function writePose()
	local live = Studio.live
	if live.paused or not S.anim then
		return
	end
	if live.char ~= player.Character then
		Studio.liveBind()
	end
	local k = curKey()
	if not k then
		return
	end
	for _, j in ipairs(JOINTS) do
		local m = live.motors[j.part]
		if m and m.Parent then
			local d = k.pose[j.part]
			m.Transform = d and poseCFrame(d) or CFrame.new()
		end
	end
end

function Studio.setLiveChip()
	if Studio.liveChip then
		Studio.liveChip.setOn(Studio.live.on)
	end
end

function Studio.liveStart()
	if Studio.live.on then
		return
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then
		toast("No character found.")
		return
	end
	if hum.RigType ~= Enum.HumanoidRigType.R15 then
		toast("The studio needs an R15 avatar.")
		return
	end
	Studio.live.on = true
	Studio.live.paused = false
	Studio.liveBind()
	Studio.live.conn = RunService.RenderStepped:Connect(writePose)
	Studio.setLiveChip()
end

function Studio.liveStop()
	local live = Studio.live
	if not live.on then
		return
	end
	live.on = false
	if live.conn then
		live.conn:Disconnect()
		live.conn = nil
	end
	for _, j in ipairs(JOINTS) do
		local m = live.motors[j.part]
		if m and m.Parent then
			m.Transform = CFrame.new()
		end
	end
	if live.animate and live.animate.Parent then
		live.animate.Disabled = false
	end
	Studio.setLiveChip()
	if Inst.alive and live.animate then
		Engine.applyNow()
	end
end
onCleanup(Studio.liveStop)

A.liveBlocksRestart = function()
	return Studio.live.on
end

---------------------------------------------------------------------- preview
function Studio.previewStop()
	if Studio.previewTrack then
		local tr = Studio.previewTrack
		Studio.previewTrack = nil
		pcall(function()
			tr:Stop(0)
		end)
	end
	Studio.live.paused = false
	if Studio.previewBtn then
		Studio.previewBtn.Text = "Preview"
	end
end

function Studio.previewStart()
	if not Studio.probe() then
		toast("This executor can't create animations.")
		return
	end
	Studio.previewStop()
	local ok, content = pcall(function()
		local ks = Studio.buildSequence(S.anim)
		local r = Studio.register(ks)
		pcall(function()
			ks:Destroy()
		end)
		return r
	end)
	if not ok or not content then
		toast("Couldn't build that animation.")
		return
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then
		toast("No character found.")
		return
	end
	local animator = hum:FindFirstChildOfClass("Animator") or new("Animator", nil, hum)
	local anim = new("Animation", { AnimationId = content })
	local ok2, tr = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	if not ok2 or not tr then
		toast("Couldn't play that animation.")
		return
	end
	tr.Priority = Enum.AnimationPriority.Action
	tr.Looped = S.anim.loop ~= false
	Studio.live.paused = true
	tr:Play()
	Studio.previewTrack = tr
	if Studio.previewBtn then
		Studio.previewBtn.Text = "Stop"
	end
	tr.Stopped:Connect(function()
		if Studio.previewTrack == tr then
			Studio.previewStop()
		end
	end)
end

---------------------------------------------------------------------- refreshing the editor widgets
local function jointDef(part)
	for _, j in ipairs(JOINTS) do
		if j.part == part then
			return j
		end
	end
	return JOINTS[1]
end

function Studio.refreshSliders()
	if not Studio.built then
		return
	end
	local j = jointDef(S.joint)
	local k = curKey()
	local p = k and k.pose[S.joint]
	for i = 1, 6 do
		Studio.sliders[i].set(p and p[i] or 0, true)
	end
	Studio.posHeader.Visible = j.pos == true
	for i = 4, 6 do
		Studio.sliders[i].root.Visible = j.pos == true
	end
	for part, chip in pairs(Studio.jointChips) do
		chip.setOn(part == S.joint)
	end
	Studio.jointTitle.Text = j.label
end

function Studio.refreshKeys()
	if not Studio.built then
		return
	end
	for _, ch in ipairs(Studio.keyRow:GetChildren()) do
		if ch:IsA("TextButton") then
			ch:Destroy()
		end
	end
	for i, k in ipairs(S.anim.keys) do
		local chip = makeChip(Studio.keyRow, string.format("%d  %.2fs", i, k.t), function()
			S.sel = i
			Studio.refreshKeys()
			Studio.refreshSliders()
		end, i)
		chip.setOn(i == S.sel)
	end
	Studio.timeLabel.Text = string.format("Key %d at %.2fs", S.sel, curKey().t)
	Studio.loopChip.setOn(S.anim.loop ~= false)
end

function Studio.refreshAll()
	if not Studio.built then
		return
	end
	Studio.nameBox.Text = S.anim.name or ""
	Studio.refreshKeys()
	Studio.refreshSliders()
end

---------------------------------------------------------------------- key operations
local function roundTime(t)
	return math.floor(t * 100 + 0.5) / 100
end

function Studio.addKey()
	local keys = S.anim.keys
	local src = curKey()
	local t = roundTime(keys[#keys].t + 0.5)
	if t > 30 then
		toast("Animations can be up to 30 seconds.")
		return
	end
	keys[#keys + 1] = { t = t, pose = deepCopy(src.pose) or {} }
	S.sel = #keys
	Studio.dirty()
	Studio.refreshAll()
end

function Studio.deleteKey()
	if S.sel == 1 then
		toast("The first keyframe can't be deleted.")
		return
	end
	table.remove(S.anim.keys, S.sel)
	S.sel = math.clamp(S.sel - 1, 1, #S.anim.keys)
	Studio.dirty()
	Studio.refreshAll()
end

function Studio.nudgeTime(delta)
	if S.sel == 1 then
		toast("The first keyframe always starts at 0.")
		return
	end
	local keys = S.anim.keys
	local k = keys[S.sel]
	local lo = keys[S.sel - 1].t + 0.05
	local hi = keys[S.sel + 1] and (keys[S.sel + 1].t - 0.05) or 30
	if hi < lo then
		hi = lo
	end
	k.t = roundTime(math.clamp(k.t + delta, lo, hi))
	Studio.dirty()
	Studio.refreshKeys()
end

function Studio.fixLoop()
	local keys = S.anim.keys
	if #keys < 2 then
		toast("Add a second keyframe first.")
		return
	end
	keys[#keys + 1] = { t = roundTime(keys[#keys].t + 0.5), pose = deepCopy(keys[1].pose) or {} }
	S.sel = #keys
	Studio.dirty()
	Studio.refreshAll()
	toast("Added a copy of the first pose at the end for a smooth loop.")
end

---------------------------------------------------------------------- saving / loading animations
function Studio.saveCurrent()
	local name = trim(S.anim.name)
	if name == "" then
		name = "My animation"
	end
	S.anim.name = name
	local copy = deepCopy(S.anim)
	copy.name = name
	local existing, idx = nil, nil
	if S.anim.id then
		existing, idx = findStudioAnim(S.anim.id)
	end
	if existing then
		copy.id = existing.id
		copy.rev = (existing.rev or 0) + 1
		Save.studio[idx] = copy
	else
		copy.id = genId("s")
		copy.rev = 1
		Save.studio[#Save.studio + 1] = copy
	end
	S.anim.id = copy.id
	S.anim.rev = copy.rev
	Studio.cache[copy.id] = nil
	Store.queueSave()
	-- if this animation is in the current mix, refresh it
	for _, entry in pairs(Save.mix) do
		if entry.studio == copy.id then
			Engine.applyNow()
			break
		end
	end
	return copy.id
end

function Studio.openLibrary()
	local content = Pop.open("My animations", 320, 250)
	local list = new("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, content)
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	if #Save.studio == 0 then
		label(content, {
			Size = UDim2.fromScale(1, 1),
			Text = "Nothing saved yet.\nTap Save in the studio.",
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		return
	end
	for i, a in ipairs(Save.studio) do
		local row = new("Frame", {
			LayoutOrder = i,
			Size = UDim2.new(1, -6, 0, 36),
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 0.88,
		}, list)
		corner(row, UDim.new(0, 8))
		label(row, {
			Position = UDim2.fromOffset(10, 0),
			Size = UDim2.new(1, -90, 1, 0),
			Text = a.name,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		local bDel = iconButton(row, "trash", 26, { bgT = 0.55 })
		bDel.AnchorPoint = Vector2.new(1, 0.5)
		bDel.Position = UDim2.new(1, -6, 0.5, 0)
		local bLoad = textButton(row, "Load", 44, 24, { bg = GOLD, bgT = 0.2, textSize = 11 })
		bLoad.AnchorPoint = Vector2.new(1, 0.5)
		bLoad.Position = UDim2.new(1, -38, 0.5, 0)
		bLoad.Activated:Connect(function()
			local copy = deepCopy(a)
			if validAnim(copy) then
				S.anim = copy
				S.sel = 1
				Save.draft = S.anim
				Store.queueSave()
				Studio.refreshAll()
				Pop.close()
				toast("Loaded " .. a.name)
			end
		end)
		local armed = false
		bDel.Activated:Connect(function()
			if not armed then
				armed = true
				bDel.BackgroundColor3 = RED
				task.delay(2.5, function()
					if armed and bDel.Parent then
						armed = false
						bDel.BackgroundColor3 = WHITE
					end
				end)
				return
			end
			local _, idx = findStudioAnim(a.id)
			if idx then
				table.remove(Save.studio, idx)
			end
			local touched = false
			for slot, entry in pairs(Save.mix) do
				if entry.studio == a.id then
					Save.mix[slot] = nil
					touched = true
				end
			end
			if S.anim.id == a.id then
				S.anim.id = nil
			end
			Store.queueSave()
			if touched then
				Engine.applyNow()
				if A.builderRefresh then
					A.builderRefresh()
				end
			end
			Studio.openLibrary()
		end)
	end
end

function Studio.openUseAs()
	local content = Pop.open("Use this animation as...", 330, 190)
	local gridF = new("Frame", { Size = UDim2.new(1, 0, 0, 70), BackgroundTransparency = 1 }, content)
	new("UIGridLayout", {
		CellSize = UDim2.new(0.25, -6, 0, 30),
		CellPadding = UDim2.fromOffset(6, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, gridF)
	for i, s in ipairs(SLOTS) do
		local chip = makeChip(gridF, s.label, function()
			if not Studio.probe() then
				toast("This executor can't create animations.")
				return
			end
			if S.anim.loop == false then
				toast("Tip: turn Loop on for idle, walk and run.")
			end
			local id = Studio.saveCurrent()
			Save.mix[s.key] = { studio = id, from = "Studio: " .. (S.anim.name or "animation") }
			Save.mixName = nil
			Store.queueSave()
			Engine.applyNow()
			if A.builderRefresh then
				A.builderRefresh()
			end
			Pop.close()
			toast("Set as " .. s.label)
		end, i, true)
		chip.btn.TextSize = 11
	end
	label(content, {
		Position = UDim2.fromOffset(0, 80),
		Size = UDim2.new(1, 0, 0, 40),
		Text = "It is saved first, then added to your mix. Only you can see custom studio animations.",
		TextWrapped = true,
		TextSize = 11,
		TextColor3 = MUTED,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
end

---------------------------------------------------------------------- tab enter / leave
function A.studioEnter()
	if not Studio.built then
		return
	end
	if not Studio.probe() then
		Studio.root.Visible = false
		Studio.msg.Visible = true
		return
	end
	Studio.root.Visible = true
	Studio.msg.Visible = false
	Studio.liveStart()
end

function A.studioLeave()
	Studio.previewStop()
	Studio.liveStop()
end

---------------------------------------------------------------------- build the page
A.buildPage.studio = function(page)
	if not S.anim then
		S.anim = validAnim(Save.draft) and Save.draft or newAnim()
		Save.draft = S.anim
	end

	Studio.msg = label(page, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0.9, 0, 0, 80),
		Text = "The animation studio isn't supported by this executor,\nso it is turned off. Bundles and mixes still work.",
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
	local root = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, page)
	Studio.root = root

	-- row 1: name, library, new, save
	local r1 = new("Frame", { Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1 }, root)
	local btnsR1 = new("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(0, 28),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
	}, r1)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 5),
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, btnsR1)
	local bMine = textButton(btnsR1, "Mine", 44, 26, { order = 1, textSize = 11 })
	local bNew = textButton(btnsR1, "New", 40, 26, { order = 2, textSize = 11 })
	local bSave = textButton(btnsR1, "Save", 44, 26, { order = 3, bg = GOLD, bgT = 0.2, textSize = 11 })
	Studio.nameBox = new("TextBox", {
		Size = UDim2.new(1, -150, 0, 26),
		Position = UDim2.fromOffset(0, 1),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.82,
		PlaceholderText = "Animation name",
		PlaceholderColor3 = MUTED,
		Text = "",
		TextColor3 = WHITE,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
	}, r1)
	corner(Studio.nameBox, CIRCLE)
	pad(Studio.nameBox, 12, 12, 0, 0)
	Studio.nameBox.FocusLost:Connect(function()
		S.anim.name = Studio.nameBox.Text
		Studio.dirty()
	end)
	bMine.Activated:Connect(Studio.openLibrary)
	bNew.Activated:Connect(function()
		Studio.previewStop()
		S.anim = newAnim()
		S.sel = 1
		Save.draft = S.anim
		Store.queueSave()
		Studio.refreshAll()
		toast("New blank animation")
	end)
	bSave.Activated:Connect(function()
		S.anim.name = Studio.nameBox.Text
		Studio.saveCurrent()
		toast("Saved \"" .. S.anim.name .. "\"")
	end)

	-- row 2: keyframes
	local r2 = new("Frame", {
		Position = UDim2.fromOffset(0, 32),
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundTransparency = 1,
	}, root)
	local keyBtns = new("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(0, 28),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
	}, r2)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 4),
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, keyBtns)
	local bT1 = iconButton(keyBtns, "minus", 26, { order = 1, bgT = 0.55 })
	local bT2 = iconButton(keyBtns, "plus", 26, { order = 2, bgT = 0.55 })
	local bAdd = textButton(keyBtns, "+ Key", 46, 26, { order = 3, textSize = 11, bg = GOLD, bgT = 0.2 })
	local bDel = iconButton(keyBtns, "trash", 26, { order = 4, bgT = 0.55 })
	Studio.keyRow = new("ScrollingFrame", {
		Size = UDim2.new(1, -150, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.X,
	}, r2)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 5),
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, Studio.keyRow)
	bT1.Activated:Connect(function()
		Studio.nudgeTime(-0.1)
	end)
	bT2.Activated:Connect(function()
		Studio.nudgeTime(0.1)
	end)
	bAdd.Activated:Connect(Studio.addKey)
	bDel.Activated:Connect(Studio.deleteKey)

	-- main area: joints on the left, sliders on the right
	local main = new("Frame", {
		Position = UDim2.fromOffset(0, 64),
		Size = UDim2.new(1, 0, 1, -98),
		BackgroundTransparency = 1,
	}, root)
	local jointList = new("ScrollingFrame", {
		Size = UDim2.new(0, 106, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, main)
	new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, jointList)
	for i, j in ipairs(JOINTS) do
		local chip = makeChip(jointList, j.label, function()
			S.joint = j.part
			Studio.refreshSliders()
		end, i, true)
		chip.btn.Size = UDim2.new(1, -6, 0, 24)
		chip.btn.TextSize = 11
		Studio.jointChips[j.part] = chip
	end

	local right = new("ScrollingFrame", {
		Position = UDim2.fromOffset(112, 0),
		Size = UDim2.new(1, -112, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, main)
	new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, right)
	Studio.jointTitle = label(right, {
		LayoutOrder = 1,
		Size = UDim2.new(1, -6, 0, 18),
		Text = "",
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextColor3 = GOLD,
	})
	Studio.timeLabel = label(right, {
		LayoutOrder = 2,
		Size = UDim2.new(1, -6, 0, 14),
		Text = "",
		TextSize = 11,
		TextColor3 = MUTED,
	})
	label(right, { LayoutOrder = 3, Size = UDim2.new(1, -6, 0, 14), Text = "Rotation (degrees)", TextSize = 11, TextColor3 = MUTED })
	local axes = { "X", "Y", "Z" }
	for i = 1, 3 do
		Studio.sliders[i] = makeSlider(right, {
			label = axes[i],
			min = -180,
			max = 180,
			step = 1,
			value = 0,
			order = 3 + i,
			size = UDim2.new(1, -6, 0, 24),
			onChange = function(v)
				Studio.setVal(S.joint, i, v)
			end,
		})
	end
	Studio.posHeader = label(right, {
		LayoutOrder = 8,
		Size = UDim2.new(1, -6, 0, 14),
		Text = "Position (studs)",
		TextSize = 11,
		TextColor3 = MUTED,
	})
	for i = 4, 6 do
		Studio.sliders[i] = makeSlider(right, {
			label = axes[i - 3],
			min = -4,
			max = 4,
			step = 0.05,
			decimals = 2,
			value = 0,
			order = 6 + i,
			size = UDim2.new(1, -6, 0, 24),
			onChange = function(v)
				Studio.setVal(S.joint, i, v)
			end,
		})
	end
	local bResetJoint = textButton(right, "Reset this joint", 110, 24, { order = 20, textSize = 11 })
	bResetJoint.Activated:Connect(function()
		curKey().pose[S.joint] = nil
		Studio.dirty()
		Studio.refreshSliders()
	end)

	-- bottom row
	local bottom = new("ScrollingFrame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.X,
	}, root)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, bottom)
	Studio.liveChip = makeChip(bottom, "Live pose", function(chip)
		if Studio.live.on then
			Studio.previewStop()
			Studio.liveStop()
		else
			Studio.liveStart()
		end
	end, 1)
	Studio.previewBtn = textButton(bottom, "Preview", 64, 24, { order = 2, bg = GOLD, bgT = 0.2, textSize = 11 })
	Studio.previewBtn.Activated:Connect(function()
		if Studio.previewTrack then
			Studio.previewStop()
		else
			Studio.previewStart()
		end
	end)
	Studio.loopChip = makeChip(bottom, "Loop", function(chip)
		S.anim.loop = not (S.anim.loop ~= false)
		chip.setOn(S.anim.loop ~= false)
		Studio.dirty()
	end, 3)
	local bFix = textButton(bottom, "Smooth loop", 84, 24, { order = 4, textSize = 11 })
	bFix.Activated:Connect(Studio.fixLoop)
	local bUse = textButton(bottom, "Use as...", 70, 24, { order = 5, textSize = 11 })
	bUse.Activated:Connect(Studio.openUseAs)

	Studio.built = true
	Studio.refreshAll()
	Studio.setLiveChip()
end


---------------------------------------------------------------------- start up
-- Re-execute this script on teleports / server hops (needs queue_on_teleport + file access).
local function queueReload()
	if not Store.ok then
		return
	end
	local okFile, exists = pcall(function()
		return isfile(SELF_FILE)
	end)
	if not okFile or not exists then
		return
	end
	local q = queue_on_teleport or queueonteleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
	if type(q) ~= "function" then
		return
	end
	local code = 'local g = (type(getgenv) == "function" and getgenv()) or _G '
		.. "if g.__AnimMenuBootAt and os.clock() - g.__AnimMenuBootAt < 5 then return end "
		.. "g.__AnimMenuBootAt = os.clock() "
		.. "task.spawn(function() "
		.. "if not game:IsLoaded() then game.Loaded:Wait() end "
		.. "task.wait(2) "
		.. 'local ok, fn = pcall(function() return loadstring(readfile("' .. SELF_FILE .. '")) end) '
		.. "if ok and fn then pcall(fn) end "
		.. "end)"
	pcall(q, code)
end

Store.load()
UI.applyOpacity()

task.spawn(function()
	-- wait a moment so nothing heavy happens while the game is still loading
	task.wait(1.5)
	if not Inst.alive then
		return
	end
	placeBubble()
	if Save.settings.autoApply and next(Save.mix) ~= nil then
		Engine.applyNow()
		if player.Character then
			Engine.holdSpawn(player.Character)
		end
	end
	queueReload()
	if Store.ok then
		toast("Animation menu ready. Saving is on.")
	else
		toast("Animation menu ready. Saving is OFF (no file access here).")
	end
	-- refresh the bundle list in the background only when the saved copy is old
	task.wait(4)
	if Inst.alive then
		Engine.refreshList(false)
	end
end)

]==]

-- keep a copy of the script in the workspace, then run it
pcall(function()
	if type(writefile) ~= "function" then
		return
	end
	if type(makefolder) == "function" and type(isfolder) == "function" and not isfolder(KEY) then
		pcall(makefolder, KEY)
	end
	local inFolder = type(isfolder) == "function" and isfolder(KEY)
	writefile(inFolder and (KEY .. "/main.lua") or (KEY .. "_main.lua"), SRC)
end)

local fn, err = loadstring(SRC)
if fn then
	fn()
else
	warn("[" .. KEY .. "] could not start: " .. tostring(err))
end
