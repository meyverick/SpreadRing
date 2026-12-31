-- ui-layout-test-template.lua -- headless tests for FlareUI layout.lua primitives.
-- Run: luajit tests/test_layout.lua (from addon folder) or luajit references/ui-layout-test-template.lua references

local DIR = (arg and arg[1] and not arg[1]:match("%.lua$")) and arg[1] or "."
local SAVED_KEYS, saved = {}, {}
for k in
	("CreateFrame InCombatLockdown UnitAffectingCombat UIParent UIErrorsFrame GameTooltip GameFontNormalSmall GetPhysicalScreenSize canaccessallvalues"):gmatch(
		"%S+"
	)
do
	SAVED_KEYS[#SAVED_KEYS + 1], saved[k] = k, _G[k]
end

local scripts, combat = {}, false
local frame_mt
local FACTORS = {
	TOPLEFT = { 0, 1 },
	TOP = { 0.5, 1 },
	TOPRIGHT = { 1, 1 },
	LEFT = { 0, 0.5 },
	CENTER = { 0.5, 0.5 },
	RIGHT = { 1, 0.5 },
	BOTTOMLEFT = { 0, 0 },
	BOTTOM = { 0.5, 0 },
	BOTTOMRIGHT = { 1, 0 },
}

-- Resolve a frame rectangle from its anchors (enough geometry for centring assertions).
local function frameRect(self, seen)
	if self == _G.UIParent then
		return 0, 0, self:GetWidth(), self:GetHeight()
	end
	seen = seen or {}
	if seen[self] or not self.points or #self.points == 0 then
		return nil
	end
	seen[self] = true
	local xs, ys = {}, {}
	for _, anchor in ipairs(self.points) do
		local point = anchor[1]
		local rel = self.parent or _G.UIParent
		local relPoint, ox, oy = point, 0, 0
		local a, b, c = anchor[2], anchor[3], anchor[4]
		if type(a) == "number" then
			ox, oy = a, b or 0
		elseif type(a) == "table" then
			rel = a
			if type(b) == "number" then
				ox, oy = b, c or 0
			elseif type(b) == "string" then
				relPoint, ox, oy = b, c or 0, anchor[5] or 0
			end
		elseif type(a) == "string" then
			rel = _G[a] or rel
			if type(b) == "string" then
				relPoint, ox, oy = b, c or 0, anchor[5] or 0
			elseif type(b) == "number" then
				ox, oy = b, c or 0
			end
		end
		local pf, rf = FACTORS[point], FACTORS[relPoint]
		if pf and rf and rel then
			local rl, rb, rw, rh = frameRect(rel, seen)
			if rl then
				xs[#xs + 1] = { pf[1], rl + rf[1] * rw + ox }
				ys[#ys + 1] = { pf[2], rb + rf[2] * rh + oy }
			end
		end
	end
	seen[self] = nil
	if #xs == 0 or #ys == 0 then
		return nil
	end
	local function solveAxis(constraints, fallbackLen)
		local lo, hi = constraints[1], constraints[1]
		for i = 2, #constraints do
			if constraints[i][1] < lo[1] then
				lo = constraints[i]
			end
			if constraints[i][1] > hi[1] then
				hi = constraints[i]
			end
		end
		if hi[1] - lo[1] > 1e-6 then
			local len = math.max(0, (hi[2] - lo[2]) / (hi[1] - lo[1]))
			return lo[2] - lo[1] * len, len
		end
		local len = math.max(0, fallbackLen or 0)
		return lo[2] - lo[1] * len, len
	end
	local sw, sh = self.w or 100, self.h or 22
	local left, width = solveAxis(xs, sw)
	local bottom, height = solveAxis(ys, sh)
	return left, bottom, width, height
end

local function newFrame(kind, name, parent, template)
	local f = setmetatable({
		kind = kind,
		name = name,
		parent = parent,
		template = template,
		shown = true,
		en = true,
		mouseEn = true,
		_lvl = 1,
		scale = 1,
		_children = {},
	}, frame_mt)
	if parent and parent._children then
		parent._children[#parent._children + 1] = f
	end
	return f
end
frame_mt = {
	__index = function(_, name)
		if name:match("^%l") or name:sub(1, 1) == "_" then
			return nil
		end
		if name == "SetScript" then
			return function(s, ev, fn)
				scripts[#scripts + 1] = { self = s, event = ev, fn = fn }
				s[ev] = fn
			end
		elseif name == "HookScript" then
			return function(s, ev, fn)
				s._hooks = s._hooks or {}
				s._hooks[ev] = s._hooks[ev] or {}
				table.insert(s._hooks[ev], fn)
			end
		elseif name == "SetPoint" then
			return function(s, ...)
				s.lastPoint = { ... }
				s.points = s.points or {}
				s.points[#s.points + 1] = { ... }
			end
		elseif name == "ClearAllPoints" then
			return function(s)
				s.points = {}
			end
		elseif name == "SetSize" then
			return function(s, w, h)
				s.w, s.h = w, h
			end
		elseif name == "SetWidth" then
			return function(s, w)
				s.w = w
			end
		elseif name == "SetHeight" then
			return function(s, h)
				s.h = h
			end
		elseif name == "GetWidth" then
			return function(s)
				return s.w or 0
			end
		elseif name == "GetHeight" then
			return function(s)
				return s.h or 0
			end
		elseif name == "SetScale" then
			return function(s, sc)
				s.scale = sc
			end
		elseif name == "GetEffectiveScale" then
			return function(s)
				return s.scale or 1
			end
		elseif name == "GetFrameLevel" then
			return function(s)
				return s._lvl
			end
		elseif name == "SetFrameLevel" then
			return function(s, l)
				s._lvl = l
			end
		elseif name == "SetClampRectInsets" then
			return function(s, l, r, t, b)
				s._clamp = { l, r, t, b }
			end
		elseif name == "SetClampedToScreen" then
			return function(s, v)
				s._clamped = v
			end
		elseif name == "SetBackdrop" then
			return function(s, bd)
				s.backdrop = bd
			end
		elseif name == "SetBackdropColor" then
			return function(s, ...)
				s.bgc = { ... }
			end
		elseif name == "SetBackdropBorderColor" then
			return function(s, ...)
				s.bdc = { ... }
			end
		elseif name == "GetChildren" then
			return function(s)
				return unpack(s._children or {})
			end
		elseif name == "IsVisible" then
			return function(s)
				local cur = s
				while cur do
					if cur.shown == false then
						return false
					end
					cur = cur.parent
				end
				return true
			end
		elseif name == "IsObjectType" then
			return function(s, t)
				if s.kind == t then
					return true
				end
				return t == "Button" and (s.kind == "CheckButton" or s.kind == "DropdownButton") or false
			end
		elseif name == "IsEnabled" then
			return function(s)
				return s.en ~= false
			end
		elseif name == "IsMouseEnabled" then
			return function(s)
				return s.mouseEn ~= false
			end
		elseif name == "SetShown" then
			return function(s, v)
				s.shown = v and true or false
			end
		elseif name == "Show" then
			return function(s)
				s.shown = true
			end
		elseif name == "Hide" then
			return function(s)
				s.shown = false
			end
		elseif name == "IsShown" then
			return function(s)
				return s.shown ~= false
			end
		elseif name == "GetSize" then
			return function(s)
				local _, _, w, h = frameRect(s)
				return w or s.w or 100, h or s.h or 22
			end
		elseif name == "SetAllPoints" then
			return function(s, target)
				s.points = {
					{ "TOPLEFT", target or s.parent or _G.UIParent, "TOPLEFT", 0, 0 },
					{ "BOTTOMRIGHT", target or s.parent or _G.UIParent, "BOTTOMRIGHT", 0, 0 },
				}
			end
		elseif name == "GetCenter" then
			return function(s)
				local l, b, w, h = frameRect(s)
				if l then
					return l + w / 2, b + h / 2
				end
				return 0, 0
			end
		elseif name == "SetJustifyV" then
			return function(s, v)
				s._justifyV = v
			end
		elseif name == "SetMaxLines" then
			return function(s, n)
				s._maxLines = n
			end
		elseif name == "CreateTexture" or name == "CreateMaskTexture" or name == "CreateFontString" then
			return function(s)
				return newFrame(name:sub(7), nil, s)
			end
		end
		return function() end
	end,
}

_G.CreateFrame = newFrame
_G.InCombatLockdown = function()
	return combat
end
_G.UnitAffectingCombat = _G.InCombatLockdown
_G.UIErrorsFrame = { AddMessage = function() end }
_G.GameTooltip = {
	owner = nil,
	lines = {},
	shown = false,
	IsOwned = function(s, o)
		return s.owner == o
	end,
	GetOwner = function(s)
		return s.owner
	end,
	SetOwner = function(s, o, a)
		s.owner, s.anchor = o, a
	end,
	AddLine = function(s, text)
		s.lines[#s.lines + 1] = text
	end,
	Show = function(s)
		s.shown = true
	end,
	Hide = function(s)
		s.shown = false
	end,
}
_G.UIParent = setmetatable({
	GetWidth = function()
		return 1000
	end,
	GetHeight = function()
		return 600
	end,
	GetEffectiveScale = function()
		return 1
	end,
}, frame_mt)

local ns = {}
for _, name in ipairs({ "style", "layout", "chrome", "rows", "padnav" }) do
	local chunk = loadfile(DIR .. "/" .. name .. ".lua") or loadfile(DIR .. "/ui-" .. name .. "-template.lua")
	assert(chunk, "cannot load " .. name)
	chunk("Test", ns)
end
local U, PadNav = ns.UIStyle, ns.PadNav

local function near(a, b)
	return math.abs(a - b) < 1e-6
end

-- Adaptive scaling, clamps, and TextFloor.
assert(near(U.ScaleFor(1, 1), 768 / 1080), "scale at UI scale 1")
assert(U.ScaleFor(0.2, 1) == U.SCALE_MAX and U.ScaleFor(5, 1) == U.SCALE_MIN, "scale clamps")
assert(near(U.TextFloorScale(10, 1080), 0.9), "1080p 9px floor")
assert(near(U.SuggestedScale(true, 10, 1080), 1.5), "pad starter scale 1.5")

-- FitToScreen scales large windows to fit viewport without violating TextFloor.
U.userScale = 1.5
local wide = newFrame("Frame")
U.FitToScreen(wide, 1020, 660, {})
assert(wide.scale < U.ScaleFor(1, 1.5), "FitToScreen shrinks oversized window")
U.userScale = 1

-- 9-point placement & MakeMovable combat rollback.
assert(U.NearestAnchor(0.9, 0.1)[1] == "BOTTOMRIGHT")
assert(U.NearestAnchor(0.1, 0.95)[1] == "TOPLEFT")
local win, grip, place = newFrame("Frame"), newFrame("Frame"), { point = "TOP", x = 1, y = 2 }
U.MakeMovable(win, grip, place, { point = "CENTER", x = 0, y = 0 })
grip.OnDragStart(grip)
combat = true
grip.OnDragStop(grip)
assert(place.point == "TOP" and place.x == 1, "combat release preserves original placement")
combat = false
grip.OnDragStart(grip)
place.x = 99
for _, s in ipairs(scripts) do
	if s.event == "OnEvent" then
		s.fn(s.self, "PLAYER_REGEN_DISABLED")
	end
end
assert(place.x == 1 and win.lastPoint[1] == "TOP", "combat start mid-drag restores saved position")

-- ResetPlacement clears persisted point/x/y/w/h and restores default size.
local resetWin = newFrame("Frame")
resetWin.defaultW, resetWin.defaultH = 1020, 660
resetWin:SetSize(780, 500)
local resetSave = { point = "TOPLEFT", x = 12, y = -24, w = 780, h = 500 }
U.ResetPlacement(resetWin, resetSave, { point = "CENTER", x = 0, y = 0 })
assert(
	resetSave.point == nil and resetSave.x == nil and resetSave.y == nil and resetSave.w == nil and resetSave.h == nil,
	"ResetPlacement clears persisted position and size fields"
)
assert(resetWin:GetWidth() == 1020 and resetWin:GetHeight() == 660, "ResetPlacement restores window defaultW/defaultH")
local explicitWin = newFrame("Frame")
explicitWin:SetSize(400, 300)
local explicitSave = { point = "RIGHT", x = -10, y = 5, w = 400, h = 300 }
U.ResetPlacement(explicitWin, explicitSave, { point = "CENTER", x = 0, y = 0, w = 640, h = 480 })
assert(explicitWin:GetWidth() == 640 and explicitWin:GetHeight() == 480, "ResetPlacement honors explicit default w/h")

local miniReset = false
local miniSave = { point = "TOPRIGHT", x = -212, y = -28, angle = 45 }
local miniBtn = {
	isMinimapButton = true,
	ResetAngle = function()
		miniReset = true
	end,
}
assert(
	U.ResetPlacement(miniBtn, miniSave)
		and miniReset
		and miniSave.angle == nil
		and miniSave.point == nil
		and miniSave.x == nil
		and miniSave.y == nil,
	"ResetPlacement clears minimap angle and delegates to ResetAngle"
)
combat = true
miniReset = false
assert(not U.ResetPlacement(miniBtn, miniSave) and not miniReset, "ResetPlacement locks in combat")
combat = false

-- ClampInsets & PinTopLeft.
local clampWin = newFrame("Frame")
U.ClampInsets(clampWin, -9, 9, 15, -15)
assert(clampWin._clamped and clampWin._clamp[1] == -9 and clampWin._clamp[3] == 15, "ClampInsets stores insets")

-- SplitPanes uses FlareUI dark chamfered bronze boxes by default, or bare frames on request.
local host = newFrame("Frame")
host:SetSize(400, 300)
local lPane, rPane = U.SplitPanes(host, nil, { ratio = 0.5, gap = 8, inset = 10 })
assert(
	lPane.template == "BackdropTemplate" and rPane.template == "BackdropTemplate",
	"SplitPanes uses BackdropTemplate"
)
assert(
	lPane.backdrop.edgeFile == U.THIN_BORDER and rPane.backdrop.edgeFile == U.THIN_BORDER,
	"SplitPanes uses dark bronze Box border"
)
assert(lPane:GetWidth() == math.floor((400 - 20 - 8) * 0.5), "SplitPanes divides width")
host:SetWidth(600)
for _, fn in ipairs((host._hooks and host._hooks.OnSizeChanged) or {}) do
	fn(host, 600, 300)
end
assert(lPane:GetWidth() == math.floor((600 - 20 - 8) * 0.5), "SplitPanes reflows on resize")
local bareL, bareR = U.SplitPanes(host, nil, { bare = true, defaultWidth = 500 })
assert(bareL.template == nil and bareR.template == nil, "bare SplitPanes uses plain Frames")

-- Grid, Stack, ActionRow, FitButtonGroup, DeriveMinSize.
local gridHost = newFrame("Frame")
gridHost:SetSize(300, 100)
local chips = { newFrame("Frame"), newFrame("Frame"), newFrame("Frame"), newFrame("Frame") }
local _, gh = U.Grid(gridHost, chips, { cols = 3, gap = 6, gutter = 9, rowHeight = 22 })
assert(gh == 18 + 2 * 22 + 6 and gridHost:GetHeight() == gh, "Grid computes total height")

local stackHost = newFrame("Frame")
local s1, s2 = newFrame("Frame"), newFrame("Frame")
s1:SetHeight(22)
s2:SetHeight(36)
s2.stretch = true
assert(U.Stack(stackHost, { s1, s2 }, { gap = 6, gutter = 9 }) == 9 + 22 + 6 + 36 + 9, "Stack computes height")
assert(#s2.points == 2 and s2.points[2][1] == "TOPRIGHT", "Stack stretches flagged rows")

local pBtn, sBtn = newFrame("Button"), newFrame("Button")
pBtn.Text, sBtn.Text = newFrame("FontString"), newFrame("FontString")
U.ActionRow(host, pBtn, sBtn, { gap = 6, right = -10, bottom = 8, height = 22 })
assert(pBtn:GetHeight() == 22 and sBtn.lastPoint[2] == pBtn, "ActionRow aligns secondary beside primary")

U.ButtonWidthForText = function()
	return 140
end
local grpBtns = { newFrame("Button"), newFrame("Button"), newFrame("Button") }
local ghGroup = U.FitButtonGroup(host, grpBtns, 200, { gap = 6, height = 22 })
assert(ghGroup == 50, "FitButtonGroup splits overflowing buttons cleanly into two rows")

local minW, minH = U.DeriveMinSize({ a = { minW = 300, minH = 220 }, b = { minW = 420, minH = 180 } }, 30, 50)
assert(minW == 450 and minH == 270, "DeriveMinSize takes max across pages")

-- CreateCell: one middle-justified FontString inside the padded cell, no plate or click script,
-- and only the tooltip-enabled cell exposes a PadNav-focusable catcher.
local cellHost = newFrame("Frame")
cellHost:SetPoint("TOPLEFT", _G.UIParent, "TOPLEFT", 0, 0)
cellHost:SetSize(320, 200)
local plainCell = U.CreateCell(cellHost, 200, U.SIZE.row, { text = "One line" })
plainCell:SetPoint("TOPLEFT", cellHost, "TOPLEFT", 10, -10)
local cx, cy = plainCell:GetCenter()
local tx, ty = plainCell.text:GetCenter()
assert(
	plainCell.text._justifyV == "MIDDLE" and plainCell.text._maxLines == 2,
	"cell text is middle-justified and capped at two lines"
)
assert(math.abs(ty - cy) <= 1, "one-line text block is vertically centred in the cell")
assert(math.abs(tx - cx) <= 1, "one-line text spans the padded cell symmetrically")
assert(
	rawget(plainCell, "OnClick") == nil and plainCell.padCatcher == nil,
	"plain cell has no click script and no pad catcher"
)
local twoCell = U.CreateCell(cellHost, 200, U.SIZE.row, { text = "Two lines of wrapped text inside the cell" })
twoCell:SetPoint("TOPLEFT", plainCell, "BOTTOMLEFT", 0, -6)
local twoCx, twoCy = twoCell:GetCenter()
local twoTx, twoTy = twoCell.text:GetCenter()
assert(math.abs(twoTy - twoCy) <= 1 and math.abs(twoTx - twoCx) <= 1, "two-line text block stays centred in the cell")
local tipCell = U.CreateCell(cellHost, 200, U.SIZE.row, {
	text = "Tooltip cell",
	tooltip = function(tip)
		tip:AddLine("Cell Tooltip")
	end,
})
tipCell:SetPoint("TOPLEFT", twoCell, "BOTTOMLEFT", 0, -6)
assert(tipCell.padCatcher ~= nil, "tooltip-enabled cell creates a catcher")
assert(
	_G.GameTooltip.shown == false and #_G.GameTooltip.lines == 0,
	"tooltip starts hidden and empty before PadNav focuses the catcher"
)
local cellNav = PadNav.Attach(cellHost, { forceGamepad = true })
cellHost:Show()
local focusable = cellNav:Controls()
local hasPlain, hasTip = false, false
for _, obj in ipairs(focusable) do
	if obj == plainCell or obj == twoCell or obj == plainCell.text or obj == twoCell.text then
		hasPlain = true
	end
	if obj == tipCell.padCatcher then
		hasTip = true
	end
end
assert(hasTip and not hasPlain, "only the tooltip-enabled cell is focusable by PadNav")
assert(cellNav:Current() == tipCell.padCatcher, "PadNav starts on the tooltip catcher, not a flat cell")
assert(
	_G.GameTooltip.shown
		and _G.GameTooltip.owner == tipCell.padCatcher
		and _G.GameTooltip.lines[#_G.GameTooltip.lines] == "Cell Tooltip",
	"PadNav focus on the catcher shows the cell tooltip"
)

for _, k in ipairs(SAVED_KEYS) do
	_G[k] = saved[k]
end
print("layout tests ok")
