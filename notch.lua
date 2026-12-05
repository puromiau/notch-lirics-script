local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")
local HttpService = game:GetService("HttpService")
local UIS = game:GetService("UserInputService")

local OFFSET = 0
local HELPER_URL = "http://127.0.0.1:8765/"
local SETTINGS_FILE = "notch_settings.json"

local FALLBACK = Color3.fromRGB(235, 235, 240)
local DIM = Color3.fromRGB(150, 150, 156)

local FONT_MED, FONT_SEMI, usingSF
do
	local SF_MEDIUM = {"SF-Pro-Text-Medium.otf", "SF-Pro-Text-Medium.ttf", "SF-Pro-Display-Medium.otf", "SF-Pro-Display-Medium.ttf", "SF-Pro-Medium.ttf", "SF-Pro-Medium.otf"}
	local SF_SEMI = {"SF-Pro-Text-Semibold.otf", "SF-Pro-Text-Semibold.ttf", "SF-Pro-Display-Semibold.otf", "SF-Pro-Display-Semibold.ttf", "SF-Pro-Semibold.ttf", "SF-Pro-Semibold.otf"}

	local function loadFont(names, weightNum, weightEnum, tag)
		if not (isfile and writefile and getcustomasset) then return nil end
		for _, file in ipairs(names) do
			local okExists, exists = pcall(isfile, file)
			if okExists and exists then
				local ok, f = pcall(function()
					local famFile = "notch_sf_" .. tag .. ".json"
					writefile(famFile, HttpService:JSONEncode({
						name = "SF Pro " .. tag,
						faces = {{name = tag, weight = weightNum, style = "normal", assetId = getcustomasset(file)}},
					}))
					return Font.new(getcustomasset(famFile), weightEnum, Enum.FontStyle.Normal)
				end)
				if ok and f then return f end
			end
		end
		return nil
	end

	local sfMed = loadFont(SF_MEDIUM, 500, Enum.FontWeight.Medium, "medium")
	local sfSemi = loadFont(SF_SEMI, 600, Enum.FontWeight.SemiBold, "semibold")
	usingSF = (sfMed and sfSemi) and true or false
	FONT_MED = sfMed or Font.fromEnum(Enum.Font.BuilderSansMedium)
	FONT_SEMI = sfSemi or Font.fromEnum(Enum.Font.BuilderSansBold)
end

local COL_H = 42
local EXP_W, EXP_H, FULL_H = 640, 176, 340
local LEFT_W = 300
local MAX_COL_W = 380
local MORPH_TIME = 0.5
local HIDE_Y = -(FULL_H * 1.7)
local POP_W, POP_H, POP_ART = 380, 84, 56
local POP_TIME = 3.4
local POP_DELAY = 0.5
local HOVER_DWELL = 0.16
local PEEK_W, PEEK_H = 18, 4
local LYRIC_SIZE = 22
local LINE_GRAY = Color3.fromRGB(175, 175, 180)

-- glow: many thin rounded layers whose opacity falls off smoothly, so it fades out evenly
local GLOW_LAYERS = 24
local GLOW_STRENGTH = 0.55 -- opacity right at the edge of the cover (0-1)
local GLOW_SPREAD = 0.25 -- how far it fades out, as a fraction of the cover size
-- radius of the smooth inverse corners that blend the notch into the top of the screen
local FLARE_R = 12

local SPRING = TweenInfo.new(0.55, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local SLIDE = TweenInfo.new(0.7, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local FADE_OUT = TweenInfo.new(0.09, Enum.EasingStyle.Quad)
local FADE_IN = TweenInfo.new(0.2, Enum.EasingStyle.Quad)
local LINE_TWEEN = TweenInfo.new(0.25, Enum.EasingStyle.Quad)
local PEEK = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local PUNCH_UP = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local PRESS_IN = TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local GRAD_COL = ColorSequence.new(Color3.new(0, 0, 0))
local function gradFor(c)
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(0, 0, 0)),
		ColorSequenceKeypoint.new(0.4, Color3.new(c.R * 0.12, c.G * 0.12, c.B * 0.12)),
		ColorSequenceKeypoint.new(1, c),
	})
end
local gradCur = Color3.fromRGB(62, 62, 67)
local gradTarget = gradCur

local settings = {offsets = {}, dx = 0, dy = 0}
local canFile = (readfile and writefile and isfile) and true or false
if canFile then
	pcall(function()
		if isfile(SETTINGS_FILE) then
			local d = HttpService:JSONDecode(readfile(SETTINGS_FILE))
			if type(d) == "table" then
				settings.offsets = type(d.offsets) == "table" and d.offsets or {}
				settings.dx = tonumber(d.dx) or 0
				settings.dy = tonumber(d.dy) or 0
			end
		end
	end)
end

local saveToken = 0
local function saveSettings()
	if not canFile then return end
	saveToken += 1
	local mine = saveToken
	task.delay(0.8, function()
		if mine ~= saveToken then return end
		pcall(function()
			writefile(SETTINGS_FILE, HttpService:JSONEncode(settings))
		end)
	end)
end

local mode, hover, full, shown = "col", false, false, false
local dx, dy = settings.dx, settings.dy
local curKey = ""
local data, stamp, track = nil, 0, nil
local trackRev = -1
local holdUntil = 0
local colW, targetText = 150, ""
local hiIdx, lineLabels = 0, {}
local pressing, dragging = false, false
local dragStart, startDX, startDY = Vector2.new(), 0, 0
local posTween
local scale = 1
local accent = FALLBACK
local accentCur = FALLBACK
local colorLockUntil = 0
local peek, enterAt = false, nil
local popActive, popUntil, popAt = false, 0, nil
local lineRows, lineScales = {}, {}
local glowOn = false

local req = (syn and syn.request) or (fluxus and fluxus.request) or http_request or request
local canImage = (writefile and getcustomasset) and true or false

local function fetch(url)
	if req then
		local ok, res = pcall(req, {Url = url, Method = "GET"})
		if ok and res and type(res.Body) == "string" and #res.Body > 0 then
			return res.Body
		end
	end
	local ok, body = pcall(function()
		return game:HttpGet(url)
	end)
	if ok and type(body) == "string" and #body > 0 then
		return body
	end
	return nil
end

local player = Players.LocalPlayer

local parent
do
	local function getParent()
		if gethui then
			local ok, h = pcall(gethui)
			if ok and h then return h end
		end
		local ok, core = pcall(function()
			return game:GetService("CoreGui")
		end)
		if ok and core then return core end
		return player:WaitForChild("PlayerGui")
	end
	parent = getParent()
end
do
	local old = parent:FindFirstChild("DynamicNotch")
	if old then old:Destroy() end
end

local gui = Instance.new("ScreenGui")
gui.Name = "DynamicNotch"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 100
gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
gui.Parent = parent

local notch = Instance.new("Frame")
notch.AnchorPoint = Vector2.new(0.5, 0)
notch.Position = UDim2.new(0.5, dx, 0, HIDE_Y)
notch.Size = UDim2.fromOffset(160, COL_H)
notch.BackgroundColor3 = Color3.new(1, 1, 1)
notch.BorderSizePixel = 0
notch.ZIndex = 1
notch.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 20)
corner.Parent = notch

do
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Transparency = 0.9
	stroke.Thickness = 1
	stroke.Parent = notch
end

local gradient = Instance.new("UIGradient")
gradient.Rotation = 90
gradient.Color = GRAD_COL
gradient.Parent = notch

local uiScale = Instance.new("UIScale")
uiScale.Parent = notch

local flares = {}

-- squares off the top corners while docked to the screen edge.
-- its height is kept equal to the corner radius so it never cuts into the bottom curve.
local topCover = Instance.new("Frame")
topCover.Size = UDim2.new(1, 0, 0, 20)
topCover.BackgroundColor3 = Color3.new(0, 0, 0)
topCover.BorderSizePixel = 0
topCover.ZIndex = 1
topCover.Parent = notch
table.insert(flares, topCover)

-- smooth inverse corner: an invisible circle with a thick black outline, clipped to a small square.
-- the outline is anti-aliased by UICorner/UIStroke, so no more stair-stepped pixels.
do
	local FLARE_OVERLAP = 1
	local function makeFlare(isRight)
		local holder = Instance.new("Frame")
		holder.AnchorPoint = Vector2.new(isRight and 0 or 1, 0)
		holder.Position = UDim2.new(isRight and 1 or 0, isRight and -FLARE_OVERLAP or FLARE_OVERLAP, 0, 0)
		holder.Size = UDim2.fromOffset(FLARE_R + FLARE_OVERLAP, FLARE_R)
		holder.BackgroundTransparency = 1
		holder.BorderSizePixel = 0
		holder.ClipsDescendants = true
		holder.ZIndex = 1
		holder.Parent = notch

		local circle = Instance.new("Frame")
		circle.AnchorPoint = Vector2.new(0.5, 0.5)
		circle.Position = UDim2.fromOffset(isRight and (FLARE_R + FLARE_OVERLAP) or 0, FLARE_R)
		circle.Size = UDim2.fromOffset(FLARE_R * 2, FLARE_R * 2)
		circle.BackgroundTransparency = 1
		circle.BorderSizePixel = 0
		circle.ZIndex = 1
		circle.Parent = holder

		local cc = Instance.new("UICorner")
		cc.CornerRadius = UDim.new(0.5, 0)
		cc.Parent = circle

		local cs = Instance.new("UIStroke")
		cs.Color = Color3.new(0, 0, 0)
		cs.Thickness = FLARE_R
		cs.Parent = circle

		table.insert(flares, holder)
	end
	makeFlare(false)
	makeFlare(true)
end

local function setFlares(v)
	for _, f in ipairs(flares) do
		f.Visible = v
	end
end
setFlares(dy < 2)

local content = Instance.new("CanvasGroup")
content.Size = UDim2.fromScale(1, 1)
content.BackgroundTransparency = 1
content.ZIndex = 10
content.Parent = notch

local contentCorner = Instance.new("UICorner")
contentCorner.CornerRadius = UDim.new(0, 20)
contentCorner.Parent = content

local function makeLabel(font, size, color, parentObj)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = font
	l.TextSize = size
	l.TextColor3 = color
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextTruncate = Enum.TextTruncate.AtEnd
	l.Text = ""
	l.ZIndex = 11
	l.Parent = parentObj
	return l
end

local leftPanel = Instance.new("Frame")
leftPanel.AnchorPoint = Vector2.new(0, 0.5)
leftPanel.Position = UDim2.new(0, 0, 0.5, 0)
leftPanel.Size = UDim2.fromOffset(LEFT_W, EXP_H)
leftPanel.BackgroundTransparency = 1
leftPanel.ZIndex = 11
leftPanel.Visible = false
leftPanel.Parent = content

-- soft glow behind the album art (single blurred image instead of stacked boxes)
local glow = Instance.new("Frame")
glow.AnchorPoint = Vector2.new(0.5, 0.5)
glow.Position = UDim2.fromOffset(68, 70)
glow.Size = UDim2.fromOffset(88, 88)
glow.BackgroundTransparency = 1
glow.ZIndex = 10
glow.Visible = false
glow.Parent = leftPanel
local glowScale = Instance.new("UIScale")
glowScale.Parent = glow

-- layer k sits k steps out from the cover edge. each layer only adds the small slice of
-- opacity needed so the total fades smoothly from GLOW_STRENGTH at the edge down to 0.
local glowLayers = {}
for k = GLOW_LAYERS, 1, -1 do
	local f0 = (1 - (k - 1) / GLOW_LAYERS) ^ 2
	local f1 = (1 - k / GLOW_LAYERS) ^ 2
	local a = GLOW_STRENGTH * (f0 - f1)
	local e = 88 * GLOW_SPREAD * k / GLOW_LAYERS
	local g = Instance.new("Frame")
	g.AnchorPoint = Vector2.new(0.5, 0.5)
	g.Position = UDim2.fromScale(0.5, 0.5)
	g.Size = UDim2.new(1, e * 2, 1, e * 2)
	g.BackgroundColor3 = FALLBACK
	g.BackgroundTransparency = 1 - a
	g.BorderSizePixel = 0
	g.ZIndex = 10
	g.Parent = glow
	local gc = Instance.new("UICorner")
	gc.CornerRadius = UDim.new(0, 14 + e)
	gc.Parent = g
	table.insert(glowLayers, {frame = g, corner = gc, k = k})
end

-- CanvasGroup so the rounded corners actually clip the cover image / pixel grid with anti-aliasing
local art = Instance.new("CanvasGroup")
art.AnchorPoint = Vector2.new(0.5, 0.5)
art.Position = UDim2.fromOffset(68, 70)
art.Size = UDim2.fromOffset(88, 88)
art.BackgroundColor3 = Color3.fromRGB(28, 28, 30)
art.BorderSizePixel = 0
art.ZIndex = 11
art.Parent = leftPanel
local artCorner = Instance.new("UICorner")
artCorner.CornerRadius = UDim.new(0, 14)
artCorner.Parent = art
local artScale = Instance.new("UIScale")
artScale.Parent = art

local artImg = Instance.new("ImageLabel")
artImg.Size = UDim2.fromScale(1, 1)
artImg.BackgroundTransparency = 1
artImg.ScaleType = Enum.ScaleType.Crop
artImg.Visible = false
artImg.ZIndex = 13
artImg.Parent = art

local artGrid = Instance.new("Frame")
artGrid.Size = UDim2.fromScale(1, 1)
artGrid.BackgroundTransparency = 1
artGrid.ZIndex = 12
artGrid.Parent = art

do
	local artLayout = Instance.new("UIGridLayout")
	artLayout.CellSize = UDim2.fromScale(1 / 32, 1 / 32)
	artLayout.CellPadding = UDim2.fromOffset(0, 0)
	artLayout.SortOrder = Enum.SortOrder.LayoutOrder
	artLayout.Parent = artGrid
end

local artCells = {}
for i = 1, 1024 do
	local c = Instance.new("Frame")
	c.LayoutOrder = i
	c.BorderSizePixel = 0
	c.BackgroundColor3 = Color3.fromRGB(28, 28, 30)
	c.ZIndex = 12
	c.Parent = artGrid
	artCells[i] = c
end

local function paintPixels(hex)
	if type(hex) ~= "string" or #hex < 6144 then
		for i = 1, 1024 do
			artCells[i].BackgroundColor3 = Color3.fromRGB(28, 28, 30)
		end
		return
	end
	for i = 1, 1024 do
		local o = (i - 1) * 6
		local r = tonumber(hex:sub(o + 1, o + 2), 16) or 0
		local g = tonumber(hex:sub(o + 3, o + 4), 16) or 0
		local b = tonumber(hex:sub(o + 5, o + 6), 16) or 0
		artCells[i].BackgroundColor3 = Color3.fromRGB(r, g, b)
	end
end

local titleL = makeLabel(FONT_SEMI, 19, Color3.new(1, 1, 1), leftPanel)
titleL.Position = UDim2.fromOffset(128, 38)
titleL.Size = UDim2.new(1, -150, 0, 24)

local artistL = makeLabel(FONT_MED, 14, DIM, leftPanel)
artistL.Position = UDim2.fromOffset(128, 66)
artistL.Size = UDim2.new(1, -150, 0, 18)

local btn3D, btn3DLabel
do
	btn3D = Instance.new("Frame")
	btn3D.Position = UDim2.fromOffset(128, 96)
	btn3D.Size = UDim2.fromOffset(116, 26)
	btn3D.BackgroundColor3 = Color3.fromRGB(60, 60, 66)
	btn3D.BackgroundTransparency = 0.25
	btn3D.BorderSizePixel = 0
	btn3D.ZIndex = 12
	btn3D.Visible = false
	btn3D.Parent = leftPanel
	local bcorner = Instance.new("UICorner")
	bcorner.CornerRadius = UDim.new(1, 0)
	bcorner.Parent = btn3D
	btn3DLabel = makeLabel(FONT_SEMI, 13, Color3.new(1, 1, 1), btn3D)
	btn3DLabel.Size = UDim2.fromScale(1, 1)
	btn3DLabel.TextXAlignment = Enum.TextXAlignment.Center
	btn3DLabel.Text = "3D lyrics: OFF"
	btn3DLabel.ZIndex = 13
end

local progWrap = Instance.new("Frame")
progWrap.Position = UDim2.fromOffset(0, 134)
progWrap.Size = UDim2.new(1, 0, 0, 16)
progWrap.BackgroundTransparency = 1
progWrap.ZIndex = 11
progWrap.Parent = leftPanel

local elapsedL = makeLabel(FONT_MED, 13, Color3.fromRGB(200, 200, 205), progWrap)
elapsedL.Position = UDim2.fromOffset(24, 0)
elapsedL.Size = UDim2.fromOffset(46, 16)

local totalL = makeLabel(FONT_MED, 13, Color3.fromRGB(200, 200, 205), progWrap)
totalL.Position = UDim2.new(1, -70, 0, 0)
totalL.Size = UDim2.fromOffset(46, 16)
totalL.TextXAlignment = Enum.TextXAlignment.Right

local progBar = Instance.new("Frame")
progBar.Position = UDim2.new(0, 78, 0.5, -3)
progBar.Size = UDim2.new(1, -156, 0, 6)
progBar.BackgroundColor3 = Color3.fromRGB(85, 85, 90)
progBar.BorderSizePixel = 0
progBar.ZIndex = 11
progBar.Parent = progWrap
do
	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(1, 0)
	barCorner.Parent = progBar
end

local progFill = Instance.new("Frame")
progFill.Size = UDim2.new(0, 0, 1, 0)
progFill.BackgroundColor3 = FALLBACK
progFill.BorderSizePixel = 0
progFill.ZIndex = 12
progFill.Parent = progBar
do
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = progFill
end

local pixel = Instance.new("Frame")
pixel.Size = UDim2.fromOffset(14, 14)
pixel.BackgroundTransparency = 1
pixel.ZIndex = 11
pixel.Parent = content

local grid = Instance.new("UIGridLayout")
grid.CellSize = UDim2.fromOffset(4, 4)
grid.CellPadding = UDim2.fromOffset(1, 1)
grid.SortOrder = Enum.SortOrder.LayoutOrder
grid.Parent = pixel

local cells = {}
do
	local delays = {0.1, 0.8, 0.3, 0.9, 0, 0.4, 0.7, 0.2, 0.6}
	for i = 1, 9 do
		local cell = Instance.new("Frame")
		cell.LayoutOrder = i
		cell.BackgroundColor3 = FALLBACK
		cell.BorderSizePixel = 0
		cell.ZIndex = 11
		cell.Parent = pixel
		if i == 5 then
			cell.BackgroundTransparency = 1
		else
			cell.BackgroundTransparency = 0.9
			TweenService:Create(
				cell,
				TweenInfo.new(1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true, delays[i]),
				{BackgroundTransparency = 0}
			):Play()
			table.insert(cells, cell)
		end
	end
end

local divider = Instance.new("Frame")
divider.AnchorPoint = Vector2.new(0, 0.5)
divider.Position = UDim2.new(0, LEFT_W + 12, 0.5, 0)
divider.Size = UDim2.new(0, 1, 1, -40)
divider.BackgroundColor3 = Color3.fromRGB(80, 80, 85)
divider.BackgroundTransparency = 0.4
divider.BorderSizePixel = 0
divider.ZIndex = 11
divider.Visible = false
divider.Parent = content

local lyricScroll = Instance.new("ScrollingFrame")
lyricScroll.BackgroundTransparency = 1
lyricScroll.BorderSizePixel = 0
lyricScroll.Position = UDim2.fromOffset(LEFT_W + 30, 16)
lyricScroll.Size = UDim2.new(1, -(LEFT_W + 30 + 24), 1, -32)
lyricScroll.ScrollBarThickness = 0
lyricScroll.CanvasSize = UDim2.new()
lyricScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
lyricScroll.ScrollingDirection = Enum.ScrollingDirection.Y
lyricScroll.ZIndex = 11
lyricScroll.Visible = false
lyricScroll.Parent = content

do
	local scrollList = Instance.new("UIListLayout")
	scrollList.Padding = UDim.new(0, 14)
	scrollList.SortOrder = Enum.SortOrder.LayoutOrder
	scrollList.Parent = lyricScroll
end

do
	local scrollPad = Instance.new("UIPadding")
	scrollPad.PaddingBottom = UDim.new(0, 40)
	scrollPad.Parent = lyricScroll
end

local msgL = makeLabel(FONT_MED, 15, DIM, content)
msgL.AnchorPoint = Vector2.new(0, 0.5)
msgL.Position = UDim2.new(0, LEFT_W + 30, 0.5, 0)
msgL.Size = UDim2.new(1, -(LEFT_W + 30 + 24), 0, 22)
msgL.Text = "Loading lyrics..."
msgL.Visible = false

local function refreshMsg()
	local status = track and track.status or "loading"
	msgL.Text = status == "loading" and "Loading lyrics..." or "No synced lyrics found"
	msgL.Visible = (mode == "exp" or mode == "full") and #lineLabels == 0
end

local function styleLine(i, idx, animate)
	local l = lineLabels[i]
	if not l then return end
	local d = math.abs(i - idx)
	local current = idx > 0 and d == 0
	local col = current and accentCur or LINE_GRAY
	local tr = current and 0 or math.min(0.25 + d * 0.1, 0.8)
	local sc = current and 1 or math.max(0.74, 0.88 - (d - 1) * 0.035)
	if animate then
		TweenService:Create(l, LINE_TWEEN, {TextColor3 = col, TextTransparency = tr}):Play()
		TweenService:Create(lineScales[i], LINE_TWEEN, {Scale = sc}):Play()
	else
		l.TextColor3 = col
		l.TextTransparency = tr
		lineScales[i].Scale = sc
	end
end

local function buildLines(lines)
	for _, r in ipairs(lineRows) do
		r:Destroy()
	end
	lineRows, lineLabels, lineScales = {}, {}, {}
	hiIdx = 0
	for i, ln in ipairs(lines or {}) do
		local row = Instance.new("Frame")
		row.BackgroundTransparency = 1
		row.AutomaticSize = Enum.AutomaticSize.Y
		row.Size = UDim2.new(1, -4, 0, 0)
		row.LayoutOrder = i
		row.ZIndex = 12
		row.Parent = lyricScroll
		local l = makeLabel(FONT_SEMI, LYRIC_SIZE, DIM, row)
		l.TextWrapped = true
		l.TextTruncate = Enum.TextTruncate.None
		l.TextYAlignment = Enum.TextYAlignment.Top
		l.AutomaticSize = Enum.AutomaticSize.Y
		l.Size = UDim2.new(1, 0, 0, 0)
		l.ZIndex = 12
		local txt = tostring(ln[2] or "")
		l.Text = txt == "" and "..." or txt
		local sc = Instance.new("UIScale")
		sc.Parent = l
		lineRows[i] = row
		lineLabels[i] = l
		lineScales[i] = sc
	end
	for i = 1, #lineLabels do
		styleLine(i, 0, false)
	end
	lyricScroll.CanvasPosition = Vector2.new(0, 0)
end

local function scrollTo(idx, instant)
	local row = lineRows[idx]
	if not row then
		if instant then lyricScroll.CanvasPosition = Vector2.new(0, 0) end
		return
	end
	local view = lyricScroll.AbsoluteWindowSize.Y / scale
	local canvas = lyricScroll.AbsoluteCanvasSize.Y / scale
	local top = (row.AbsolutePosition.Y - lyricScroll.AbsolutePosition.Y) / scale + lyricScroll.CanvasPosition.Y
	local y = math.clamp(top + (row.AbsoluteSize.Y / scale) / 2 - view / 2, 0, math.max(0, canvas - view))
	if instant then
		lyricScroll.CanvasPosition = Vector2.new(0, y)
	else
		TweenService:Create(lyricScroll, TweenInfo.new(0.4, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
			CanvasPosition = Vector2.new(0, y),
		}):Play()
	end
end

local function highlight(idx)
	if idx == hiIdx then return end
	local oldIdx = hiIdx
	hiIdx = idx
	colorLockUntil = os.clock() + 0.3
	for i = 1, #lineLabels do
		local near = math.abs(i - idx) <= 5 or math.abs(i - oldIdx) <= 5
		styleLine(i, idx, near)
	end
	if mode == "exp" or mode == "full" then scrollTo(idx, false) end
end

local lyricHolder = Instance.new("Frame")
lyricHolder.BackgroundTransparency = 1
lyricHolder.ClipsDescendants = true
lyricHolder.Position = UDim2.fromOffset(38, 0)
lyricHolder.Size = UDim2.new(1, -54, 1, 0)
lyricHolder.ZIndex = 11
lyricHolder.Parent = content

local function makeSlot()
	local f = Instance.new("Frame")
	f.BackgroundTransparency = 1
	f.Size = UDim2.fromScale(1, 1)
	f.ZIndex = 11
	f.Parent = lyricHolder
	local labels = {}
	for i = 1, 3 do
		local l = makeLabel(FONT_SEMI, 15, Color3.new(1, 1, 1), f)
		l.Size = UDim2.fromScale(1, 1)
		l.TextXAlignment = Enum.TextXAlignment.Center
		l.TextTransparency = 1
		table.insert(labels, l)
	end
	local slot = {labels = labels, text = ""}
	function slot.setText(t)
		slot.text = t
		for _, l in ipairs(labels) do
			l.Text = t
		end
	end
	function slot.apply(f2)
		f2 = math.clamp(f2, 0, 1)
		local blur = f2 <= 0 and 10 or math.min(8 / f2 - 8, 10)
		local op = f2 ^ 0.4
		local spread = blur * 0.6
		labels[1].Position = UDim2.fromOffset(0, 0)
		labels[2].Position = UDim2.fromOffset(-spread, 0)
		labels[3].Position = UDim2.fromOffset(spread, 0)
		labels[1].TextTransparency = 1 - op / (1 + blur * 0.35)
		-- the two "ghost" copies only show while morphing; at rest they are fully hidden
		-- so the text isn't drawn 3x on top of itself (that was making it look fuzzy)
		local ghost = math.clamp(blur / 2, 0, 1)
		local g = 1 - (op * 0.4 / (1 + blur * 0.15)) * ghost
		labels[2].TextTransparency = g
		labels[3].TextTransparency = g
	end
	return slot
end

local cur = makeSlot()
local nxt = makeSlot()
cur.apply(1)
nxt.apply(0)

local morphT = 1
local morphing = false

local function startMorph(text)
	if morphing then
		cur, nxt = nxt, cur
		cur.apply(1)
		nxt.apply(0)
	end
	nxt.setText(text)
	morphT = 0
	morphing = true
end

local function stepMorph(dt)
	if not morphing then return end
	morphT = math.min(1, morphT + dt / MORPH_TIME)
	nxt.apply(morphT)
	cur.apply(1 - morphT)
	if morphT >= 1 then
		morphing = false
		cur, nxt = nxt, cur
		nxt.apply(0)
	end
end

local toast = Instance.new("Frame")
toast.AnchorPoint = Vector2.new(0.5, 0)
toast.Size = UDim2.fromOffset(120, 24)
toast.BackgroundColor3 = Color3.fromRGB(20, 20, 22)
toast.BackgroundTransparency = 1
toast.BorderSizePixel = 0
toast.ZIndex = 30
toast.Parent = gui
do
	local toastCorner = Instance.new("UICorner")
	toastCorner.CornerRadius = UDim.new(1, 0)
	toastCorner.Parent = toast
end
local toastScale = Instance.new("UIScale")
toastScale.Parent = toast

local toastL = makeLabel(FONT_SEMI, 12, Color3.new(1, 1, 1), toast)
toastL.Size = UDim2.fromScale(1, 1)
toastL.TextXAlignment = Enum.TextXAlignment.Center
toastL.TextTransparency = 1
toastL.ZIndex = 31

local function measure(text, size, font)
	local ok, bounds = pcall(function()
		local p = Instance.new("GetTextBoundsParams")
		p.Text = text
		p.Font = font
		p.Size = size
		p.Width = 10000
		return TextService:GetTextBoundsAsync(p)
	end)
	if ok and bounds then return bounds.X end
	return #text * size * 0.6
end

local function collapsedWidth(text)
	local cap = math.min(MAX_COL_W, gui.AbsoluteSize.X * 0.8 / scale)
	if cap < 150 then cap = 150 end
	return math.clamp(measure(text, 15, FONT_SEMI) + 68, 120, cap)
end

local function targetSize()
	if mode == "full" then return EXP_W, FULL_H end
	if mode == "exp" then return EXP_W, EXP_H end
	if mode == "pop" then return POP_W, POP_H end
	if peek then return colW + PEEK_W, COL_H + PEEK_H end
	return colW, COL_H
end

local function updateScale()
	local v = gui.AbsoluteSize
	if v.X <= 0 or v.Y <= 0 then return end
	scale = math.clamp(math.min(v.X / 1920, v.Y / 1080) * 1.25, 0.95, 2)
	uiScale.Scale = scale
	toastScale.Scale = scale
	local limit = v.X / 2 - 60
	dx = math.clamp(dx, -limit, limit)
	if shown then notch.Position = UDim2.new(0.5, dx, 0, dy) end
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateScale)

local function setArt(x, y, sz, r)
	art.Size = UDim2.fromOffset(sz, sz)
	art.Position = UDim2.fromOffset(x + sz / 2, y + sz / 2)
	artCorner.CornerRadius = UDim.new(0, r)
	glow.Size = UDim2.fromOffset(sz, sz)
	glow.Position = UDim2.fromOffset(x + sz / 2, y + sz / 2)
	local spread = sz * GLOW_SPREAD
	for _, g in ipairs(glowLayers) do
		local e = spread * g.k / GLOW_LAYERS
		g.frame.Size = UDim2.new(1, e * 2, 1, e * 2)
		g.corner.CornerRadius = UDim.new(0, r + e)
	end
end

local function layoutLeft(m)
	if m == "pop" then
		local tx = 14 + POP_ART + 14
		leftPanel.AnchorPoint = Vector2.new(0, 0)
		leftPanel.Position = UDim2.fromOffset(0, 0)
		leftPanel.Size = UDim2.fromScale(1, 1)
		setArt(14, 14, POP_ART, 10)
		titleL.TextSize = 16
		titleL.Position = UDim2.fromOffset(tx, 20)
		titleL.Size = UDim2.new(1, -(tx + 44), 0, 22)
		artistL.TextSize = 13
		artistL.Position = UDim2.fromOffset(tx, 44)
		artistL.Size = UDim2.new(1, -(tx + 44), 0, 18)
		pixel.Position = UDim2.new(1, -30, 0, 35)
	elseif m == "col" then
		pixel.Position = UDim2.fromOffset(16, 14)
	else
		leftPanel.AnchorPoint = Vector2.new(0, 0.5)
		leftPanel.Position = UDim2.new(0, 0, 0.5, 0)
		leftPanel.Size = UDim2.fromOffset(LEFT_W, EXP_H)
		setArt(24, 26, 88, 14)
		titleL.TextSize = 19
		titleL.Position = UDim2.fromOffset(128, 38)
		titleL.Size = UDim2.new(1, -150, 0, 24)
		artistL.TextSize = 14
		artistL.Position = UDim2.fromOffset(128, 66)
		artistL.Size = UDim2.new(1, -150, 0, 18)
		pixel.Position = UDim2.fromOffset(LEFT_W - 30, 30)
	end
end

local function setElements(m)
	local big = m == "exp" or m == "full"
	local expanded = m ~= "col"
	leftPanel.Visible = expanded
	divider.Visible = big
	lyricScroll.Visible = big
	progWrap.Visible = big
	btn3D.Visible = big
	lyricHolder.Visible = not expanded
	gradient.Color = expanded and gradFor(gradCur) or GRAD_COL
	pixel.Parent = expanded and leftPanel or content
	layoutLeft(m)
	local r = m == "col" and 20 or (m == "pop" and 26 or 28)
	corner.CornerRadius = UDim.new(0, r)
	contentCorner.CornerRadius = corner.CornerRadius
	-- keep the top cover exactly as tall as the corner radius so the bottom curve stays clean
	topCover.Size = UDim2.new(1, 0, 0, r)
	refreshMsg()
end

local layoutToken = 0
local function relayout()
	layoutToken += 1
	local mine = layoutToken
	local w, h = targetSize()
	TweenService:Create(notch, SPRING, {Size = UDim2.fromOffset(w, h)}):Play()
	TweenService:Create(content, FADE_OUT, {GroupTransparency = 1}):Play()
	task.delay(0.09, function()
		if mine ~= layoutToken then return end
		setElements(mode)
		TweenService:Create(content, FADE_IN, {GroupTransparency = 0}):Play()
		task.delay(0.45, function()
			if mine == layoutToken and (mode == "exp" or mode == "full") then scrollTo(hiIdx, true) end
		end)
	end)
end

local function applyMode()
	local m = full and "full" or (hover and "exp" or (popActive and "pop" or "col"))
	if m == mode then return end
	mode = m
	if m ~= "col" then peek = false end
	relayout()
end

local function applyPeek()
	if mode ~= "col" then return end
	local w, h = targetSize()
	TweenService:Create(notch, PEEK, {Size = UDim2.fromOffset(w, h)}):Play()
end

local punchToken = 0
local function punchArt()
	punchToken += 1
	local mine = punchToken
	TweenService:Create(artScale, PUNCH_UP, {Scale = 1.12}):Play()
	TweenService:Create(glowScale, PUNCH_UP, {Scale = 1.12}):Play()
	task.delay(0.16, function()
		if mine ~= punchToken then return end
		TweenService:Create(artScale, SPRING, {Scale = 1}):Play()
		TweenService:Create(glowScale, SPRING, {Scale = 1}):Play()
	end)
end

local function startPop()
	if not shown then return end
	punchArt()
	if hover or full then return end
	popActive = true
	popUntil = os.clock() + POP_TIME
	applyMode()
end

local function slideTo(on)
	if posTween then posTween:Cancel() end
	posTween = TweenService:Create(notch, SLIDE, {
		Position = on and UDim2.new(0.5, dx, 0, dy) or UDim2.new(0.5, 0, 0, HIDE_Y),
	})
	posTween:Play()
end

local function setActive(on)
	if shown == on then return end
	shown = on
	slideTo(on)
	if not on then
		full = false
		hover = false
		popActive = false
		popAt = nil
		peek = false
		applyMode()
	end
end

local function setAccent(color)
	accent = color
	gradTarget = Color3.new(color.R * 0.42, color.G * 0.42, color.B * 0.42)
end

local function applyAccent(c)
	for _, cell in ipairs(cells) do
		cell.BackgroundColor3 = c
	end
	progFill.BackgroundColor3 = c
	for _, g in ipairs(glowLayers) do
		g.frame.BackgroundColor3 = c
	end
	if hiIdx > 0 and os.clock() > colorLockUntil then
		local l = lineLabels[hiIdx]
		if l then l.TextColor3 = c end
	end
end

local function setText(text)
	if text == targetText then return end
	targetText = text
	colW = collapsedWidth(text)
	startMorph(text)
	if mode == "col" then
		local w, h = targetSize()
		TweenService:Create(notch, SPRING, {Size = UDim2.fromOffset(w, h)}):Play()
	end
end

local toastToken = 0
local function showToast(text)
	toastToken += 1
	local mine = toastToken
	toastL.Text = text
	local _, h = targetSize()
	toast.Position = UDim2.new(0.5, dx, 0, shown and (dy + h * scale + 8) or 8)
	TweenService:Create(toast, FADE_IN, {BackgroundTransparency = 0}):Play()
	TweenService:Create(toastL, FADE_IN, {TextTransparency = 0}):Play()
	task.delay(1.3, function()
		if mine ~= toastToken then return end
		TweenService:Create(toast, TweenInfo.new(0.3), {BackgroundTransparency = 1}):Play()
		TweenService:Create(toastL, TweenInfo.new(0.3), {TextTransparency = 1}):Play()
	end)
end

local function getOffset()
	return settings.offsets[curKey] or OFFSET
end

local function nudge(d)
	if curKey == "" then return end
	local v = math.floor((getOffset() + d) * 10 + 0.5) / 10
	settings.offsets[curKey] = v
	saveSettings()
	showToast(string.format("Sync %+.1fs", v))
end

local lineSig, coverRevSeen, lastCoverFile = "", -1, nil

local function loadTrack(t)
	local sig = tostring(t.cover) .. ":" .. tostring(t.status) .. ":" .. tostring(#(t.lines or {}))
	if sig ~= lineSig then
		lineSig = sig
		buildLines(t.lines)
		refreshMsg()
	end

	if t.coverRev ~= coverRevSeen then
		local myRev = t.coverRev
		coverRevSeen = myRev
		artImg.Visible = false
		artGrid.Visible = true
		paintPixels(t.pixels)
		local c = FALLBACK
		if type(t.accent) == "string" and #t.accent == 6 then
			local ok, col = pcall(Color3.fromHex, t.accent)
			if ok and col then c = col end
		end
		setAccent(c)
		glowOn = type(t.accent) == "string" and #t.accent == 6
		glow.Visible = glowOn
		punchArt()
		if canImage and t.hasCover then
			task.spawn(function()
				local body = fetch(HELPER_URL .. "cover?v=" .. tostring(myRev))
				if not body or coverRevSeen ~= myRev then return end
				local name = "notch_cover_" .. tostring(myRev) .. ".jpg"
				local ok = pcall(function()
					writefile(name, body)
					artImg.Image = getcustomasset(name)
				end)
				if not ok then return end
				local t0 = os.clock()
				while not artImg.IsLoaded and os.clock() - t0 < 2 do
					task.wait()
				end
				if coverRevSeen == myRev then
					artImg.ImageTransparency = 1
					artImg.Visible = true
					TweenService:Create(artImg, FADE_IN, {ImageTransparency = 0}):Play()
					task.delay(0.22, function()
						if coverRevSeen == myRev then artGrid.Visible = false end
					end)
				end
				if lastCoverFile and delfile then pcall(delfile, lastCoverFile) end
				lastCoverFile = name
			end)
		end
	end
end

task.spawn(function()
	while gui.Parent do
		local body = fetch(HELPER_URL)
		if body then
			local ok, decoded = pcall(HttpService.JSONDecode, HttpService, body)
			if ok and type(decoded) == "table" then
				if os.clock() >= holdUntil then
					data = decoded
					stamp = os.clock()
				end
				if decoded.rev ~= trackRev then
					local tb = fetch(HELPER_URL .. "track")
					if tb then
						local ok2, t = pcall(HttpService.JSONDecode, HttpService, tb)
						if ok2 and type(t) == "table" then
							track = t
							trackRev = decoded.rev
							loadTrack(t)
						end
					end
				end
			else
				data = nil
			end
		else
			data = nil
		end
		task.wait(0.15)
	end
end)

local function currentPos()
	return data.position + (data.playing and (os.clock() - stamp) or 0)
end

local function compute()
	if not data then
		return {visible = true, text = "Not connected", title = "Lyrics helper", artist = "Not connected", key = "offline"}
	end
	if not data.active or data.title == "" then
		return {visible = false, key = "idle"}
	end
	local title, artist = tostring(data.title), tostring(data.artist)
	local name = title .. " - " .. artist
	curKey = title .. "|" .. artist
	if not data.playing then
		return {visible = true, text = "Paused", title = title, artist = artist, key = "paused" .. name}
	end
	local lines = (track and track.cover == data.cover) and track.lines or nil
	if not lines or #lines == 0 then
		return {visible = true, text = name, title = title, artist = artist, key = "nl" .. name, idx = 0}
	end
	local t = currentPos() + getOffset()
	local idx = 0
	for i, line in ipairs(lines) do
		if line[1] <= t then idx = i else break end
	end
	local text = idx > 0 and tostring(lines[idx][2] or "") or ""
	return {
		visible = true,
		text = text == "" and name or text,
		title = title,
		artist = artist,
		idx = idx,
		key = name .. "#" .. idx,
	}
end

local function inside(obj, m)
	local p, s = obj.AbsolutePosition, obj.AbsoluteSize
	return m.X >= p.X and m.X <= p.X + s.X and m.Y >= p.Y and m.Y <= p.Y + s.Y
end

local leaveAt = nil
local function updateHover()
	if not shown or dragging or full then return end
	local m = UIS:GetMouseLocation()
	local w, h = targetSize()
	w, h = w * scale, h * scale
	local cx = gui.AbsoluteSize.X / 2 + dx
	local pad = 8
	local inRect = m.X >= cx - w / 2 - pad and m.X <= cx + w / 2 + pad and m.Y >= dy - pad and m.Y <= dy + h + pad
	if inRect then
		leaveAt = nil
		if not hover then
			enterAt = enterAt or os.clock()
			if not peek and mode == "col" then
				peek = true
				applyPeek()
			end
			if os.clock() - enterAt >= HOVER_DWELL then
				enterAt = nil
				peek = false
				hover = true
				applyMode()
			end
		end
	else
		enterAt = nil
		if peek then
			peek = false
			applyPeek()
		end
		if hover then
			leaveAt = leaveAt or os.clock()
			if os.clock() - leaveAt > 0.18 then
				leaveAt = nil
				hover = false
				applyMode()
			end
		end
	end
end

local function fmt(s)
	return string.format("%02d:%02d", math.floor(s / 60), math.floor(s % 60))
end

local lastSec = -1
local function updateProgress()
	if not data then return end
	if mode ~= "exp" and mode ~= "full" then return end
	local dur = tonumber(data.duration) or 0
	local hasDur = dur > 1
	progWrap.Visible = hasDur
	if not hasDur then return end
	local pos = math.clamp(currentPos(), 0, dur)
	progFill.Size = UDim2.new(pos / dur, 0, 1, 0)
	local s = math.floor(pos)
	if s ~= lastSec then
		lastSec = s
		elapsedL.Text = fmt(pos)
		totalL.Text = "-" .. fmt(dur - pos)
	end
end

-- (wrapped in a function so its variables don't count toward Luau's 200-locals limit)
local L3 = (function()
-- =====================================================================
-- 3D LYRICS: a floating sign in the world (SurfaceGui on a thin invisible part).
-- Only you can see it. It is OFF until you press L.
--   L = toggle on/off (when it turns on it appears in front of you)
--   P = move the sign in front of you again
-- =====================================================================
local L3_KEY = Enum.KeyCode.L
local L3_PLACE_KEY = Enum.KeyCode.P
local L3_SIZE = Vector2.new(22, 13) -- sign size in studs (width, height)
local L3_PPS = 50 -- pixels per stud (higher = sharper text)
local L3_DIST = 16 -- how far in front of you it appears
local L3_HEIGHT = 0 -- move the sign up/down (studs)
local L3_MAX_DIST = 250 -- fades out when you are further away than this
local L3_FACE_ME = false -- true = the sign slowly turns to face you as you walk around
local L3_SEE_THROUGH = false -- true = visible through walls
local L3_SHOW_PANEL = true -- the glass panel, glow and shine behind the text (false = text only)
local L3_FLOAT = true -- gentle floating / swaying

local L3_MOVE = TweenInfo.new(0.5, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local L3_POP = TweenInfo.new(0.55, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local L3_Y = {[0] = 0, 100, 165, 215, 250}
local L3_SC = {[0] = 1.3, 0.85, 0.72, 0.62, 0.55}
local L3_TR = {[0] = 0, 0.45, 0.72, 0.93, 1}
local L3_INSET_X, L3_INSET_Y = 80, 60 -- space around the panel for the soft outer glow
local L3_POOL = 9

local l3On, l3Part, l3Gui, l3Root, l3RootScale = false, nil, nil, nil, nil
local l3Base = CFrame.new()
local l3Pool, l3Lines, l3Idx, l3Lock = {}, false, -1, 0
local l3Msg, l3Title, l3Artist, l3Fill, l3Prog, l3Bars = nil, nil, nil, nil, nil, {}
local l3Cover, l3Elapsed, l3Remain, l3Stroke, l3Tint, l3LineScale = nil, nil, nil, nil, nil, nil
local l3Glow, l3LineGlow = {}, {}
local l3TitleText, l3ArtistText, l3CoverImg, l3LastSec, l3LastAccent = "", "", "", -1, nil

do
	local oldPart = workspace:FindFirstChild("DynamicNotch3DPart")
	if oldPart then oldPart:Destroy() end
	local oldGui = parent:FindFirstChild("DynamicNotch3D")
	if oldGui then oldGui:Destroy() end
end

-- soft fading glow: many thin rounded layers whose opacity falls off smoothly
local function makeGlow(parentFrame, n, spread, strength, radius, z, store)
	for k = n, 1, -1 do
		local f0 = (1 - (k - 1) / n) ^ 2
		local f1 = (1 - k / n) ^ 2
		local e = spread * k / n
		local g = Instance.new("Frame")
		g.AnchorPoint = Vector2.new(0.5, 0.5)
		g.Position = UDim2.fromScale(0.5, 0.5)
		g.Size = UDim2.new(1, e * 2, 1, e * 2)
		g.BackgroundColor3 = FALLBACK
		g.BackgroundTransparency = 1 - strength * (f0 - f1)
		g.BorderSizePixel = 0
		g.ZIndex = z
		g.Parent = parentFrame
		local gc = Instance.new("UICorner")
		gc.CornerRadius = UDim.new(0, radius + e)
		gc.Parent = g
		table.insert(store, g)
	end
end

local function l3ApplyAccent(c)
	for _, g in ipairs(l3Glow) do g.BackgroundColor3 = c end
	for _, g in ipairs(l3LineGlow) do g.BackgroundColor3 = c end
	if l3Tint then l3Tint.BackgroundColor3 = Color3.new(c.R * 0.55, c.G * 0.55, c.B * 0.55) end
	if l3Stroke then l3Stroke.Color = c end
	if l3Fill then l3Fill.BackgroundColor3 = c end
	for _, b in ipairs(l3Bars) do b.BackgroundColor3 = c end
end

local function build3D()
	local part = Instance.new("Part")
	part.Name = "DynamicNotch3DPart"
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(L3_SIZE.X, L3_SIZE.Y, 0.05)
	part.Parent = workspace
	l3Part = part

	local sg = Instance.new("SurfaceGui")
	sg.Name = "DynamicNotch3D"
	sg.Adornee = part
	sg.Face = Enum.NormalId.Front
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = L3_PPS
	sg.AlwaysOnTop = L3_SEE_THROUGH
	sg.LightInfluence = 0
	sg.MaxDistance = L3_MAX_DIST
	sg.ResetOnSpawn = false
	sg.Enabled = false
	sg.Parent = parent
	l3Gui = sg

	local root = Instance.new("CanvasGroup")
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundTransparency = 1
	root.GroupTransparency = 1
	root.Parent = sg
	l3Root = root
	l3RootScale = Instance.new("UIScale")
	l3RootScale.Parent = root

	local panelPos = UDim2.fromOffset(L3_INSET_X, L3_INSET_Y)
	local panelSize = UDim2.new(1, -L3_INSET_X * 2, 1, -L3_INSET_Y * 2)

	-- outer glow (behind the panel, fades out smoothly)
	if L3_SHOW_PANEL then
		local gh = Instance.new("Frame")
		gh.Position = panelPos
		gh.Size = panelSize
		gh.BackgroundTransparency = 1
		gh.ZIndex = 1
		gh.Parent = root
		makeGlow(gh, 22, math.min(L3_INSET_X, L3_INSET_Y) - 4, 0.5, 44, 1, l3Glow)
	end

	-- the glass panel (CanvasGroup so the rounded corners clip everything inside)
	local panel = Instance.new("CanvasGroup")
	panel.Position = panelPos
	panel.Size = panelSize
	panel.BackgroundColor3 = Color3.fromRGB(10, 10, 14)
	panel.BackgroundTransparency = L3_SHOW_PANEL and 0.2 or 1
	panel.BorderSizePixel = 0
	panel.ZIndex = 2
	panel.Parent = root
	local pcorner = Instance.new("UICorner")
	pcorner.CornerRadius = UDim.new(0, 44)
	pcorner.Parent = panel

	if L3_SHOW_PANEL then
		-- colour wash: clear at the top, album colour towards the bottom
		l3Tint = Instance.new("Frame")
		l3Tint.Size = UDim2.fromScale(1, 1)
		l3Tint.BackgroundColor3 = FALLBACK
		l3Tint.BorderSizePixel = 0
		l3Tint.ZIndex = 1
		l3Tint.Parent = panel
		local tg = Instance.new("UIGradient")
		tg.Rotation = 90
		tg.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.45, 0.88),
			NumberSequenceKeypoint.new(1, 0.5),
		})
		tg.Parent = l3Tint

		-- thin glowing edge
		l3Stroke = Instance.new("UIStroke")
		l3Stroke.Thickness = 2
		l3Stroke.Transparency = 0.55
		l3Stroke.Color = FALLBACK
		l3Stroke.Parent = panel

		-- soft bloom behind the current line (breathes slowly)
		local lg = Instance.new("Frame")
		lg.AnchorPoint = Vector2.new(0.5, 0.5)
		lg.Position = UDim2.new(0.5, 0, 0.56, 0)
		lg.Size = UDim2.new(0.55, 0, 0, 64)
		lg.BackgroundTransparency = 1
		lg.ZIndex = 2
		lg.Parent = panel
		l3LineScale = Instance.new("UIScale")
		l3LineScale.Parent = lg
		makeGlow(lg, 12, 34, 0.2, 32, 2, l3LineGlow)
	end

	-- header: cover, title, artist, animated bars
	l3Cover = Instance.new("ImageLabel")
	l3Cover.Position = UDim2.fromOffset(40, 34)
	l3Cover.Size = UDim2.fromOffset(96, 96)
	l3Cover.BackgroundColor3 = Color3.fromRGB(28, 28, 30)
	l3Cover.BorderSizePixel = 0
	l3Cover.ScaleType = Enum.ScaleType.Crop
	l3Cover.Visible = false
	l3Cover.ZIndex = 5
	l3Cover.Parent = panel
	local cc = Instance.new("UICorner")
	cc.CornerRadius = UDim.new(0, 20)
	cc.Parent = l3Cover
	local cst = Instance.new("UIStroke")
	cst.Color = Color3.new(1, 1, 1)
	cst.Transparency = 0.85
	cst.Thickness = 1.5
	cst.Parent = l3Cover

	l3Title = makeLabel(FONT_SEMI, 32, Color3.new(1, 1, 1), panel)
	l3Title.Position = UDim2.fromOffset(160, 40)
	l3Title.Size = UDim2.new(1, -330, 0, 40)
	l3Title.ZIndex = 5
	l3Artist = makeLabel(FONT_MED, 24, DIM, panel)
	l3Artist.Position = UDim2.fromOffset(160, 86)
	l3Artist.Size = UDim2.new(1, -330, 0, 30)
	l3Artist.ZIndex = 5

	local eq = Instance.new("Frame")
	eq.AnchorPoint = Vector2.new(1, 0)
	eq.Position = UDim2.new(1, -44, 0, 52)
	eq.Size = UDim2.fromOffset(46, 36)
	eq.BackgroundTransparency = 1
	eq.ZIndex = 5
	eq.Parent = panel
	for i = 1, 4 do
		local b = Instance.new("Frame")
		b.AnchorPoint = Vector2.new(0, 1)
		b.Position = UDim2.new(0, (i - 1) * 13, 1, 0)
		b.Size = UDim2.fromOffset(7, 6)
		b.BackgroundColor3 = FALLBACK
		b.BorderSizePixel = 0
		b.ZIndex = 5
		b.Parent = eq
		local bc = Instance.new("UICorner")
		bc.CornerRadius = UDim.new(1, 0)
		bc.Parent = b
		table.insert(l3Bars, b)
	end

	-- progress bar + times
	l3Prog = Instance.new("Frame")
	l3Prog.Position = UDim2.new(0, 48, 1, -76)
	l3Prog.Size = UDim2.new(1, -96, 0, 8)
	l3Prog.BackgroundColor3 = Color3.fromRGB(85, 85, 90)
	l3Prog.BackgroundTransparency = 0.3
	l3Prog.BorderSizePixel = 0
	l3Prog.ZIndex = 5
	l3Prog.Parent = panel
	local pbc = Instance.new("UICorner")
	pbc.CornerRadius = UDim.new(1, 0)
	pbc.Parent = l3Prog
	l3Fill = Instance.new("Frame")
	l3Fill.Size = UDim2.fromScale(0, 1)
	l3Fill.BackgroundColor3 = FALLBACK
	l3Fill.BorderSizePixel = 0
	l3Fill.ZIndex = 6
	l3Fill.Parent = l3Prog
	local pfc = Instance.new("UICorner")
	pfc.CornerRadius = UDim.new(1, 0)
	pfc.Parent = l3Fill

	l3Elapsed = makeLabel(FONT_MED, 20, Color3.fromRGB(200, 200, 205), panel)
	l3Elapsed.Position = UDim2.new(0, 48, 1, -56)
	l3Elapsed.Size = UDim2.fromOffset(120, 24)
	l3Elapsed.ZIndex = 5
	l3Remain = makeLabel(FONT_MED, 20, Color3.fromRGB(200, 200, 205), panel)
	l3Remain.AnchorPoint = Vector2.new(1, 0)
	l3Remain.Position = UDim2.new(1, -48, 1, -56)
	l3Remain.Size = UDim2.fromOffset(120, 24)
	l3Remain.TextXAlignment = Enum.TextXAlignment.Right
	l3Remain.ZIndex = 5

	-- lyric lines (a small pool of labels that slide up as the song moves)
	local stage = Instance.new("Frame")
	stage.Size = UDim2.fromScale(1, 1)
	stage.BackgroundTransparency = 1
	stage.ZIndex = 3
	stage.Parent = panel

	for i = 1, L3_POOL do
		local l = makeLabel(FONT_SEMI, 40, LINE_GRAY, stage)
		l.AnchorPoint = Vector2.new(0.5, 0.5)
		l.Position = UDim2.new(0.5, 0, 0.56, 0)
		l.Size = UDim2.new(0.86, 0, 0, 120)
		l.TextWrapped = true
		l.TextTruncate = Enum.TextTruncate.None
		l.TextXAlignment = Enum.TextXAlignment.Center
		l.TextYAlignment = Enum.TextYAlignment.Center
		l.TextTransparency = 1
		local sc = Instance.new("UIScale")
		sc.Parent = l
		local st = Instance.new("UIStroke")
		st.Color = Color3.new(0, 0, 0)
		st.Thickness = 2.5
		st.Transparency = 1
		st.Parent = l
		l3Pool[i] = {lbl = l, sc = sc, st = st, line = nil}
	end

	l3Msg = makeLabel(FONT_SEMI, 40, DIM, stage)
	l3Msg.AnchorPoint = Vector2.new(0.5, 0.5)
	l3Msg.Position = UDim2.new(0.5, 0, 0.56, 0)
	l3Msg.Size = UDim2.new(0.86, 0, 0, 120)
	l3Msg.TextWrapped = true
	l3Msg.TextTruncate = Enum.TextTruncate.None
	l3Msg.TextXAlignment = Enum.TextXAlignment.Center

	l3LastAccent = accentCur
	l3ApplyAccent(accentCur)
end

local function placeSign()
	local cam = workspace.CurrentCamera
	if not cam then return end
	local look = cam.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	flat = flat.Magnitude > 0.05 and flat.Unit or Vector3.new(0, 0, -1)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local origin = hrp and hrp.Position or cam.CFrame.Position
	local pos = Vector3.new(
		origin.X + flat.X * L3_DIST,
		origin.Y + L3_SIZE.Y / 2 - 2 + L3_HEIGHT,
		origin.Z + flat.Z * L3_DIST
	)
	-- the front face of a part points along its LookVector, so look away from you
	l3Base = CFrame.lookAt(pos, pos - flat)
end

local function popRoot()
	l3RootScale.Scale = 0.88
	l3Root.GroupTransparency = 1
	TweenService:Create(l3RootScale, L3_POP, {Scale = 1}):Play()
	TweenService:Create(l3Root, FADE_IN, {GroupTransparency = 0}):Play()
end

local function l3Layout(idx)
	l3Lock = os.clock() + 0.6
	local n = #l3Lines
	for d = -4, 4 do
		local i = idx + d
		if i >= 1 and i <= n then
			local s = l3Pool[(i - 1) % L3_POOL + 1]
			local a = math.abs(d)
			local pos = UDim2.new(0.5, 0, 0.56, (d < 0 and -1 or 1) * L3_Y[a])
			local tr = L3_TR[a]
			local col = d == 0 and accentCur or LINE_GRAY
			if s.line ~= i then
				s.line = i
				local txt = tostring(l3Lines[i][2] or "")
				s.lbl.Text = txt == "" and "..." or txt
				s.lbl.Position = pos
				s.sc.Scale = L3_SC[a]
				s.lbl.TextColor3 = col
				s.lbl.TextTransparency = 1
				s.st.Transparency = 1
			end
			TweenService:Create(s.lbl, L3_MOVE, {Position = pos, TextColor3 = col, TextTransparency = tr}):Play()
			TweenService:Create(s.sc, d == 0 and L3_POP or L3_MOVE, {Scale = L3_SC[a]}):Play()
			TweenService:Create(s.st, L3_MOVE, {Transparency = 0.5 + 0.5 * tr}):Play()
		end
	end
	for _, s in ipairs(l3Pool) do
		if s.line and math.abs(s.line - idx) > 4 then
			s.line = nil
			TweenService:Create(s.lbl, L3_MOVE, {TextTransparency = 1}):Play()
			TweenService:Create(s.st, L3_MOVE, {Transparency = 1}):Play()
		end
	end
end

local function l3Update(r, dt)
	if not l3On or not l3Part then return end

	-- floating motion (and optional turn-to-face-you)
	local cam = workspace.CurrentCamera
	if L3_FACE_ME and cam then
		local p = l3Base.Position
		local cp = cam.CFrame.Position
		if (Vector3.new(cp.X, 0, cp.Z) - Vector3.new(p.X, 0, p.Z)).Magnitude > 0.5 then
			local tgt = CFrame.lookAt(p, Vector3.new(cp.X, p.Y, cp.Z))
			l3Base = l3Base:Lerp(tgt, 1 - math.exp(-dt * 4))
		end
	end
	local t = os.clock()
	local bob = L3_FLOAT and math.sin(t * 1.1) * 0.2 or 0
	local sway = L3_FLOAT and math.sin(t * 0.7) * math.rad(2.5) or 0
	l3Part.CFrame = l3Base * CFrame.new(0, bob, 0) * CFrame.Angles(0, sway, 0)

	-- lyric lines
	local d = data
	local lines = (track and d and track.cover == d.cover) and track.lines or nil
	if lines and #lines == 0 then lines = nil end
	if lines ~= l3Lines then
		l3Lines = lines
		l3Idx = -1
		for _, s in ipairs(l3Pool) do
			s.line = nil
			s.lbl.TextTransparency = 1
			s.st.Transparency = 1
		end
	end
	l3Msg.Visible = lines == nil
	if lines == nil then
		l3Msg.Text = r.visible and tostring(r.text or "") or "Nothing playing"
	else
		local want = r.idx or (l3Idx >= 0 and l3Idx or 0)
		if want ~= l3Idx then
			l3Idx = want
			l3Layout(want)
		end
		if os.clock() > l3Lock and l3Idx >= 1 then
			local s = l3Pool[(l3Idx - 1) % L3_POOL + 1]
			if s.line == l3Idx then s.lbl.TextColor3 = accentCur end
		end
	end

	-- colours follow the album colour
	if accentCur ~= l3LastAccent then
		l3LastAccent = accentCur
		l3ApplyAccent(accentCur)
	end

	-- little motion: the bloom behind the current line breathes
	if l3LineScale then l3LineScale.Scale = 1 + 0.06 * math.sin(t * 2) end

	-- header
	local ttl = (r.visible and r.title) and tostring(r.title) or ""
	if ttl ~= l3TitleText then
		l3TitleText = ttl
		l3Title.Text = ttl
	end
	local art = (r.visible and r.artist) and tostring(r.artist) or ""
	if art ~= l3ArtistText then
		l3ArtistText = art
		l3Artist.Text = art
	end
	if artImg.Visible and artImg.Image ~= "" and artImg.Image ~= l3CoverImg then
		l3CoverImg = artImg.Image
		l3Cover.Image = l3CoverImg
		l3Cover.Visible = true
	end

	-- progress + times
	local dur = d and tonumber(d.duration) or 0
	l3Prog.Visible = dur > 1
	l3Elapsed.Visible = dur > 1
	l3Remain.Visible = dur > 1
	if dur > 1 then
		local pos = math.clamp(currentPos(), 0, dur)
		l3Fill.Size = UDim2.new(pos / dur, 0, 1, 0)
		local sec = math.floor(pos)
		if sec ~= l3LastSec then
			l3LastSec = sec
			l3Elapsed.Text = fmt(pos)
			l3Remain.Text = "-" .. fmt(dur - pos)
		end
	end

	-- animated bars
	local playing = d and d.playing
	for i, b in ipairs(l3Bars) do
		local h = playing and (6 + 30 * (0.5 + 0.5 * math.sin(t * (3 + i * 1.4) + i * 1.9))) or 6
		b.Size = UDim2.fromOffset(7, h)
	end
end

local function toggle3D()
	l3On = not l3On
	if l3On then
		if not l3Part then build3D() end
		placeSign()
		l3Part.CFrame = l3Base
		l3Lines = false
		l3Idx = -1
		l3Gui.Enabled = true
		popRoot()
		showToast("3D lyrics on")
	else
		TweenService:Create(l3Root, TweenInfo.new(0.25, Enum.EasingStyle.Quad), {GroupTransparency = 1}):Play()
		task.delay(0.3, function()
			if not l3On and l3Gui then l3Gui.Enabled = false end
		end)
		showToast("3D lyrics off")
	end
	return l3On
end

local function place3D()
	if not l3On then return end
	placeSign()
	popRoot()
end

return {
	toggle = toggle3D,
	isOn = function() return l3On end,
	place = place3D,
	update = l3Update,
	toggleKey = L3_KEY,
	placeKey = L3_PLACE_KEY,
}
end)()

UIS.InputBegan:Connect(function(input, gp)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		if not shown then return end
		local m = UIS:GetMouseLocation()
		if btn3D.Visible and inside(btn3D, m) then
			L3.toggle()
			return
		end
		if not inside(notch, m) then return end
		pressing = true
		dragging = false
		dragStart = m
		startDX, startDY = dx, dy
		TweenService:Create(uiScale, PRESS_IN, {Scale = scale * 0.97}):Play()
	elseif input.UserInputType == Enum.UserInputType.Keyboard and not gp then
		local k = input.KeyCode
		if k == Enum.KeyCode.LeftBracket then
			nudge(-0.1)
		elseif k == Enum.KeyCode.RightBracket then
			nudge(0.1)
		elseif k == Enum.KeyCode.BackSlash then
			gui.Enabled = not gui.Enabled
		elseif k == L3.toggleKey then
			L3.toggle()
		elseif k == L3.placeKey then
			L3.place()
		end
	end
end)

UIS.InputChanged:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.MouseMovement or not pressing then return end
	local m = UIS:GetMouseLocation()
	if not dragging and (m - dragStart).Magnitude > 6 then
		dragging = true
		if posTween then posTween:Cancel() end
	end
	if dragging then
		local limit = gui.AbsoluteSize.X / 2 - 60
		dx = math.clamp(startDX + (m.X - dragStart.X), -limit, limit)
		dy = math.max(0, startDY + (m.Y - dragStart.Y))
		notch.Position = UDim2.new(0.5, dx, 0, dy)
		setFlares(dy < 2)
	end
end)

UIS.InputEnded:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 or not pressing then return end
	pressing = false
	TweenService:Create(uiScale, SPRING, {Scale = scale}):Play()
	if dragging then
		dragging = false
		if dy < 24 then dy = 0 end
		setFlares(dy < 2)
		settings.dx = dx
		settings.dy = dy
		saveSettings()
		slideTo(true)
	else
		full = not full
		if not full then hover = true end
		applyMode()
	end
end)

local lastKey = nil
local lastSong = ""

RunService.Heartbeat:Connect(function(dt)
	stepMorph(dt)
	if gradCur ~= gradTarget then
		gradCur = gradCur:Lerp(gradTarget, 1 - math.exp(-dt * 5))
		local d = math.abs(gradCur.R - gradTarget.R) + math.abs(gradCur.G - gradTarget.G) + math.abs(gradCur.B - gradTarget.B)
		if d < 0.004 then gradCur = gradTarget end
		if mode ~= "col" then gradient.Color = gradFor(gradCur) end
	end
	if accentCur ~= accent then
		accentCur = accentCur:Lerp(accent, 1 - math.exp(-dt * 6))
		local d = math.abs(accentCur.R - accent.R) + math.abs(accentCur.G - accent.G) + math.abs(accentCur.B - accent.B)
		if d < 0.004 then accentCur = accent end
		applyAccent(accentCur)
	end
	updateHover()
	local r = compute()
	L3.update(r, dt)
	if btn3D.Visible then
		local on = L3.isOn()
		local hov = inside(btn3D, UIS:GetMouseLocation())
		btn3D.BackgroundColor3 = on and Color3.new(accentCur.R * 0.75, accentCur.G * 0.75, accentCur.B * 0.75) or Color3.fromRGB(60, 60, 66)
		btn3D.BackgroundTransparency = hov and 0 or 0.25
		btn3DLabel.Text = on and "3D lyrics: ON" or "3D lyrics: OFF"
	end
	local songNow = (data and data.active and data.title ~= "") and curKey or ""
	if songNow ~= lastSong then
		lastSong = songNow
		if songNow ~= "" then popAt = os.clock() + POP_DELAY end
	end
	if r.key ~= lastKey then
		lastKey = r.key
		if not r.visible then
			setActive(false)
		else
			setActive(true)
			titleL.Text = r.title
			artistL.Text = r.artist
			setText(r.text)
			if r.idx then highlight(r.idx) end
		end
	end
	if popAt and os.clock() >= popAt then
		popAt = nil
		startPop()
	end
	if popActive and os.clock() >= popUntil then
		popActive = false
		applyMode()
	end
	updateProgress()
end)

updateScale()
setElements("col")

-- intro: "made by puro!" pops in letter by letter every time the script runs.
-- (runs in its own function so it doesn't use up any of the main script's local slots)
task.spawn(function()
	local TEXT = "made by puro!"
	local SIZE = 26
	local ig
	do
		local oldIntro = parent:FindFirstChild("DynamicNotchIntro")
		if oldIntro then oldIntro:Destroy() end
	end
	ig = Instance.new("ScreenGui")
	ig.Name = "DynamicNotchIntro"
	ig.IgnoreGuiInset = true
	ig.ResetOnSpawn = false
	ig.DisplayOrder = 101
	ig.Parent = parent

	local widths, total = {}, 0
	for i = 1, #TEXT do
		local ch = TEXT:sub(i, i)
		local w = ch == " " and SIZE * 0.32 or measure(ch, SIZE, FONT_SEMI)
		widths[i] = w
		total += w
	end
	local pillW, pillH = total + 70, 56

	local pill = Instance.new("Frame")
	pill.AnchorPoint = Vector2.new(0.5, 0)
	pill.Position = UDim2.new(0.5, 0, 0, -80)
	pill.Size = UDim2.fromOffset(40, 40)
	pill.BackgroundColor3 = Color3.fromRGB(10, 10, 12)
	pill.BorderSizePixel = 0
	pill.Parent = ig
	local pc = Instance.new("UICorner")
	pc.CornerRadius = UDim.new(1, 0)
	pc.Parent = pill
	local ps = Instance.new("UIStroke")
	ps.Color = Color3.new(1, 1, 1)
	ps.Transparency = 0.88
	ps.Thickness = 1
	ps.Parent = pill
	local pu = Instance.new("UIScale")
	pu.Scale = scale
	pu.Parent = pill

	local BACK = TweenInfo.new(0.55, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	local BACK_IN = TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	local HOP_UP = TweenInfo.new(0.13, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local HOP_DOWN = TweenInfo.new(0.4, Enum.EasingStyle.Bounce, Enum.EasingDirection.Out)
	local OUT = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

	-- the pill drops in from the top and stretches open
	TweenService:Create(pill, BACK, {
		Position = UDim2.new(0.5, 0, 0, 70),
		Size = UDim2.fromOffset(pillW, pillH),
	}):Play()

	-- one label per letter
	local letters = {}
	local x = (pillW - total) / 2
	for i = 1, #TEXT do
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.FontFace = FONT_SEMI
		l.TextSize = SIZE
		l.TextColor3 = Color3.new(1, 1, 1)
		l.Text = TEXT:sub(i, i)
		l.Position = UDim2.fromOffset(x, 16)
		l.Size = UDim2.fromOffset(widths[i] + 2, pillH)
		l.TextTransparency = 1
		l.Rotation = (i % 2 == 0 and 1 or -1) * 16
		l.ZIndex = 3
		l.Parent = pill
		local sc = Instance.new("UIScale")
		sc.Scale = 0.3
		sc.Parent = l
		letters[i] = {lbl = l, sc = sc, x = x}
		x += widths[i]
	end

	task.wait(0.3)
	-- letters pop in one after another
	for i, L in ipairs(letters) do
		task.delay((i - 1) * 0.05, function()
			TweenService:Create(L.lbl, BACK, {
				Position = UDim2.fromOffset(L.x, 0),
				TextTransparency = 0,
				Rotation = 0,
			}):Play()
			TweenService:Create(L.sc, BACK, {Scale = 1}):Play()
		end)
	end
	task.wait(#letters * 0.05 + 0.5)

	-- a little hop that runs across the letters
	for i, L in ipairs(letters) do
		task.delay((i - 1) * 0.04, function()
			local up = TweenService:Create(L.lbl, HOP_UP, {Position = UDim2.fromOffset(L.x, -8)})
			up:Play()
			up.Completed:Wait()
			TweenService:Create(L.lbl, HOP_DOWN, {Position = UDim2.fromOffset(L.x, 0)}):Play()
		end)
	end
	task.wait(#letters * 0.04 + 0.9)

	-- letters fade away, then the pill shrinks back up out of sight
	for i, L in ipairs(letters) do
		task.delay((i - 1) * 0.025, function()
			TweenService:Create(L.lbl, OUT, {TextTransparency = 1, Position = UDim2.fromOffset(L.x, -10)}):Play()
			TweenService:Create(L.sc, OUT, {Scale = 0.6}):Play()
		end)
	end
	task.wait(#letters * 0.025 + 0.3)
	TweenService:Create(pill, BACK_IN, {
		Position = UDim2.new(0.5, 0, 0, -80),
		Size = UDim2.fromOffset(40, 40),
	}):Play()
	task.wait(0.5)
	ig:Destroy()
end)
print("[notch] loaded | request:", req and "yes" or "no", "| files:", canFile and "yes" or "no", "| real covers and icons:", canImage and "yes" or "no", "| scale:", scale, "| SF Pro:", usingSF and "yes" or "no (put the font files in your workspace folder)")
print("[notch] 3D lyrics: press " .. L3.toggleKey.Name .. " to toggle, " .. L3.placeKey.Name .. " to move the sign in front of you")
