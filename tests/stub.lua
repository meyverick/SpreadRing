-- ui-stub-template.lua -- headless client double for SpreadRing unit tests and gate load smoke.
-- Every test loads this first and then the modules it exercises, in .toc order:
--   local S = assert(loadfile("tests/stub.lua"))()
--   local ns = S.load("core.lua", "style.lua", "layout.lua", ...)

local ADDON_NAME = "SpreadRing"

local S = {
	chat = {},
	frames = {},
	sounds = {},
	errors = {},
	secret = {},
	ignoredPadNav = {},
	clock = 0,
	combat = false,
	padDevice = -1,
	padEnabled = false,
	padCursor = false,
	screenW = 1920,
	screenH = 1080,
	cursorX = 0,
	cursorY = 0,
}

_G.__LR_PRINT = _G.__LR_PRINT or _G.print
S.realPrint = _G.__LR_PRINT

print = function(text)
	S.chat[#S.chat + 1] = tostring(text)
end

function S.sealed()
	local value = {}
	S.secret[value] = true
	return value
end

_G.issecretvalue = function(value)
	return S.secret[value] == true
end

_G.canaccessvalue = function(value)
	return S.secret[value] ~= true
end

_G.canaccessallvalues = function(...)
	for i = 1, select("#", ...) do
		if S.secret[select(i, ...)] == true then
			return false
		end
	end
	return true
end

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

local function normalizePoint(self, point, a, b, c, d)
	local rel = self.parent or _G.UIParent
	local relPoint, ox, oy = point, 0, 0
	if type(a) == "number" then
		ox, oy = a, b or 0
	elseif type(a) == "table" then
		rel = a
		if type(b) == "number" then
			ox, oy = b, c or 0
		elseif type(b) == "string" then
			relPoint = b
			ox, oy = c or 0, d or 0
		end
	elseif type(a) == "string" then
		rel = _G[a] or rel
		if type(b) == "string" then
			relPoint = b
			ox, oy = c or 0, d or 0
		elseif type(b) == "number" then
			ox, oy = b, c or 0
		end
	end
	return { point = point, rel = rel, relPoint = relPoint, x = ox, y = oy }
end

local function frameRect(self, seen)
	if self == _G.UIParent then
		local s = self._size or { 1920, 1080 }
		return 0, 0, s[1], s[2]
	end
	seen = seen or {}
	if seen[self] or not self._points or #self._points == 0 then
		return nil
	end
	seen[self] = true
	local xs, ys = {}, {}
	for _, anchor in ipairs(self._points) do
		local pf = FACTORS[anchor.point]
		local rf = FACTORS[anchor.relPoint]
		if pf and rf and anchor.rel then
			local rl, rb, rw, rh = frameRect(anchor.rel, seen)
			if rl then
				xs[#xs + 1] = { pf[1], rl + rf[1] * rw + anchor.x }
				ys[#ys + 1] = { pf[2], rb + rf[2] * rh + anchor.y }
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
	local sz = self._size or { 100, 22 }
	local left, width = solveAxis(xs, sz[1])
	local bottom, height = solveAxis(ys, sz[2])
	return left, bottom, width, height
end

local function run(self, event, ...)
	local primary = self._scripts and self._scripts[event]
	if type(primary) == "function" then
		primary(self, ...)
	end
	local hooks = self._hooks and self._hooks[event]
	if hooks then
		for _, fn in ipairs(hooks) do
			fn(self, ...)
		end
	end
end

function S.fireWidget(self, event, ...)
	run(self, event, ...)
end

local frame_mt = {}
local function newFrame(kind, name, parent, template)
	local f = setmetatable({
		kind = kind,
		name = name,
		parent = parent,
		template = template,
		shown = true,
		en = true,
		mouseEn = true,
		alpha = 1,
		scale = 1,
		_textScale = 1,
		_lvl = (parent and parent._lvl or 0) + 1,
		_scripts = {},
		_hooks = {},
		_events = {},
		_points = {},
		_children = {},
	}, frame_mt)
	if kind == "EditBox" then
		f.Click = nil
	end
	if parent and parent._children then
		parent._children[#parent._children + 1] = f
	end
	return f
end

local METHODS = {
	IsObjectType = function(self, t)
		if self.kind == t then
			return true
		end
		if t == "Button" and (self.kind == "CheckButton" or self.kind == "DropdownButton") then
			return true
		end
		return false
	end,
	SetScript = function(self, event, fn)
		self._scripts[event] = fn
	end,
	GetScript = function(self, event)
		return self._scripts[event]
	end,
	HookScript = function(self, event, fn)
		self._hooks[event] = self._hooks[event] or {}
		table.insert(self._hooks[event], fn)
	end,
	RegisterEvent = function(self, event)
		self._events[event] = true
	end,
	UnregisterEvent = function(self, event)
		self._events[event] = nil
	end,
	SetParent = function(self, p)
		self.parent = p
		if p and p._children then
			p._children[#p._children + 1] = self
		end
	end,
	GetParent = function(self)
		return self.parent
	end,
	GetChildren = function(self)
		return unpack(self._children or {})
	end,
	GetRegions = function(self)
		return unpack(self._regions or {})
	end,
	SetPoint = function(self, point, a, b, c, d)
		local parsed = normalizePoint(self, point, a, b, c, d)
		for i = #self._points, 1, -1 do
			if self._points[i].point == point then
				table.remove(self._points, i)
			end
		end
		self._points[#self._points + 1] = parsed
	end,
	SetAllPoints = function(self, target)
		local rel = target or self.parent or _G.UIParent
		self._points = {
			{ point = "TOPLEFT", rel = rel, relPoint = "TOPLEFT", x = 0, y = 0 },
			{ point = "BOTTOMRIGHT", rel = rel, relPoint = "BOTTOMRIGHT", x = 0, y = 0 },
		}
	end,
	ClearAllPoints = function(self)
		self._points = {}
	end,
	GetPoint = function(self, index)
		local p = self._points[index or 1]
		if p then
			return p.point, p.rel, p.relPoint, p.x, p.y
		end
	end,
	GetNumPoints = function(self)
		return #(self._points or {})
	end,
	SetSize = function(self, width, height)
		local prev = self._size or { 100, 22 }
		self._size = { width, height }
		if prev[1] ~= width or prev[2] ~= height then
			run(self, "OnSizeChanged", width, height)
		end
	end,
	SetWidth = function(self, width)
		local prev = self._size or { 100, 22 }
		self._size = { width, prev[2] }
		if prev[1] ~= width then
			run(self, "OnSizeChanged", width, prev[2])
		end
	end,
	SetHeight = function(self, height)
		local prev = self._size or { 100, 22 }
		self._size = { prev[1], height }
		if prev[2] ~= height then
			run(self, "OnSizeChanged", prev[1], height)
		end
	end,
	GetSize = function(self)
		local s = self._size or { 100, 22 }
		return s[1], s[2]
	end,
	GetWidth = function(self)
		local _, _, w = frameRect(self)
		if w then
			return w
		end
		return (self._size or { 100, 22 })[1]
	end,
	GetHeight = function(self)
		local _, _, _, h = frameRect(self)
		if h then
			return h
		end
		return (self._size or { 100, 22 })[2]
	end,
	GetLeft = function(self)
		local l = frameRect(self)
		return l
	end,
	GetRight = function(self)
		local l, _, w = frameRect(self)
		return l and (l + w) or nil
	end,
	GetBottom = function(self)
		local _, b = frameRect(self)
		return b
	end,
	GetTop = function(self)
		local _, b, _, h = frameRect(self)
		return b and (b + h) or nil
	end,
	GetCenter = function(self)
		local l, b, w, h = frameRect(self)
		if l then
			return l + w / 2, b + h / 2
		end
		return 0, 0
	end,
	GetName = function(self)
		return self.name
	end,
	GetFrameLevel = function(self)
		return self._lvl or 1
	end,
	SetFrameLevel = function(self, lvl)
		self._lvl = lvl
	end,
	GetFrameStrata = function(self)
		return self._strata or "MEDIUM"
	end,
	SetFrameStrata = function(self, strata)
		self._strata = strata
	end,
	SetClampRectInsets = function(self, l, r, t, b)
		self._clampInsets = { l, r, t, b }
	end,
	GetClampRectInsets = function(self)
		local c = self._clampInsets or { 0, 0, 0, 0 }
		return c[1], c[2], c[3], c[4]
	end,
	SetScale = function(self, scale)
		self.scale = scale
	end,
	GetScale = function(self)
		return self.scale or 1
	end,
	GetEffectiveScale = function(self)
		local ps = (self.parent and self.parent.GetEffectiveScale and self.parent:GetEffectiveScale()) or 1
		return ps * (self.scale or 1)
	end,
	SetAlpha = function(self, alpha)
		self.alpha = alpha
	end,
	GetAlpha = function(self)
		return self.alpha == nil and 1 or self.alpha
	end,
	SetText = function(self, text)
		self._text = text
		if
			(self.kind == "Button" or self.kind == "CheckButton")
			and type(self.Text) == "table"
			and self.Text.SetText
		then
			self.Text:SetText(text)
		elseif self.kind == "EditBox" then
			run(self, "OnTextChanged", false)
		end
	end,
	GetText = function(self)
		return self._text or ""
	end,
	GetStringWidth = function(self)
		return #(self._text or "") * 6 * (self._textScale or 1)
	end,
	GetUnboundedStringWidth = function(self)
		return #(self._text or "") * 6
	end,
	GetStringHeight = function(self)
		return 14 * (self._textScale or 1)
	end,
	GetNumLines = function(self)
		local w = self._size and self._size[1] or 200
		if w <= 0 then
			return 1
		end
		return math.max(1, math.ceil((#(self._text or "") * 6 * (self._textScale or 1)) / w))
	end,
	SetTextScale = function(self, s)
		self._textScale = s
	end,
	GetTextScale = function(self)
		return self._textScale or 1
	end,
	SetShown = function(self, value)
		local was = self.shown ~= false
		local now = value and true or false
		self.shown = now
		if was ~= now then
			run(self, now and "OnShow" or "OnHide")
		end
	end,
	Show = function(self)
		self:SetShown(true)
	end,
	Hide = function(self)
		self:SetShown(false)
	end,
	IsShown = function(self)
		return self.shown ~= false
	end,
	IsVisible = function(self)
		local cur = self
		while cur do
			if cur.shown == false then
				return false
			end
			cur = cur.parent
		end
		return true
	end,
	SetEnabled = function(self, value)
		local was = self.en ~= false
		local now = value ~= false
		self.en = now
		if was ~= now then
			run(self, now and "OnEnable" or "OnDisable")
		end
	end,
	IsEnabled = function(self)
		return self.en ~= false
	end,
	EnableMouse = function(self, on)
		self.mouseEn = on ~= false
	end,
	IsMouseEnabled = function(self)
		return self.mouseEn ~= false
	end,
	SetFocus = function(self)
		if not self.foc then
			self.foc = true
			run(self, "OnEditFocusGained")
		end
	end,
	ClearFocus = function(self)
		if self.foc then
			self.foc = false
			run(self, "OnEditFocusLost")
		end
	end,
	HasFocus = function(self)
		return self.foc == true
	end,
	SetValue = function(self, v, interp)
		local prev = self._value
		self._value = v
		self._interp = interp
		if prev ~= v then
			run(self, "OnValueChanged", v)
		end
	end,
	GetValue = function(self)
		return self._value or 0
	end,
	SetMinMaxValues = function(self, lo, hi)
		self._range = { lo, hi }
	end,
	GetMinMaxValues = function(self)
		local r = self._range or { 0, 1 }
		return r[1], r[2]
	end,
	SetStatusBarColor = function(self, r, g, b, a)
		self._barColor = { r, g, b, a or 1 }
	end,
	SetFont = function(self, font)
		self._font = font
	end,
	SetFontObject = function(self, font)
		self._font = font
	end,
	GetFontObject = function(self)
		return self._font
	end,
	SetNormalFontObject = function(self, font)
		self._normalFont = font
	end,
	SetHighlightFontObject = function(self, font)
		self._highlightFont = font
	end,
	SetDisabledFontObject = function(self, font)
		self._disabledFont = font
	end,
	SetFontString = function(self, fs)
		self._fs = fs
	end,
	GetFontString = function(self)
		return self._fs or self.Text
	end,
	SetBlendMode = function(self, mode)
		self._blend = mode
	end,
	GetBlendMode = function(self)
		return self._blend
	end,
	SetAtlas = function(self, atlas)
		self._atlas = atlas
		self.atlas = atlas
	end,
	SetTexture = function(self, tex, hWrap, vWrap)
		self._texture = tex
		self.texture = tex
		self._wrap = { hWrap, vWrap }
	end,
	["Set" .. "ColorTexture"] = function(self, r, g, b, a)
		self._colorTex = { r, g, b, a or 1 }
	end,
	SetGradient = function(self, orientation, minC, maxC)
		self._gradient = { orientation, minC, maxC }
	end,
	SetTextureSliceMargins = function(self, l, t, r, b)
		self._sliceMargins = { l, t, r, b }
	end,
	SetTextureSliceMode = function(self, mode)
		self._sliceMode = mode
	end,
	SetTexCoord = function(self, ...)
		self.texCoords = { ... }
	end,
	SetDesaturated = function(self, flag)
		self.desaturated = flag == true
	end,
	AddMaskTexture = function(self, mask)
		self.masks = self.masks or {}
		self.masks[#self.masks + 1] = mask
	end,
	SetVertexColor = function(self, r, g, b, a)
		self._vc = { r, g, b, a }
		self.vr, self.vg, self.vb, self.va = r, g, b, a
	end,
	SetTextColor = function(self, r, g, b, a)
		self._tc = { r, g, b, a or 1 }
	end,
	SetStatusBarTexture = function(self, tex)
		self._barTex = tex
	end,
	GetStatusBarTexture = function(self)
		self._barTexFrame = self._barTexFrame or newFrame("Texture", nil, self)
		return self._barTexFrame
	end,
	EnableGamePadButton = function(self, v)
		self._pad = v
	end,
	EnableKeyboard = function(self, v)
		self._key = v
	end,
	SetPropagateKeyboardInput = function(self, v)
		self._prop = v
	end,
	GetPropagateKeyboardInput = function(self)
		return self._prop ~= false
	end,
	SetChecked = function(self, v)
		self._checked = v and true or false
	end,
	GetChecked = function(self)
		return self._checked == true
	end,
	SetBackdrop = function(self, backdrop)
		if not self.template or not self.template:find("BackdropTemplate", 1, true) then
			error("SetBackdrop requires BackdropTemplate", 2)
		end
		self._backdrop = backdrop
	end,
	SetBackdropColor = function(self, r, g, b, a)
		self._bgColor = { r, g, b, a or 1 }
	end,
	SetBackdropBorderColor = function(self, r, g, b, a)
		self._borderColor = { r, g, b, a or 1 }
	end,
	SetScrollChild = function(self, child)
		self._scrollChild = child
		child:SetParent(self)
	end,
	GetScrollChild = function(self)
		return self._scrollChild
	end,
	SetVerticalScroll = function(self, v)
		self._vscroll = v
		run(self, "OnVerticalScroll", v)
	end,
	GetVerticalScroll = function(self)
		return self._vscroll or 0
	end,
	GetVerticalScrollRange = function(self)
		local childH = (self._scrollChild and self._scrollChild:GetHeight()) or 0
		local viewH = self:GetHeight() or 0
		return math.max(0, childH - viewH)
	end,
}

frame_mt.__index = function(self, name)
	if type(name) ~= "string" then
		return nil
	end
	if name:match("^%l") or name:sub(1, 1) == "_" then
		return nil
	end
	if METHODS[name] then
		return METHODS[name]
	end
	if name == "CreateTexture" or name == "CreateMaskTexture" or name == "CreateFontString" then
		return function(s)
			local obj = newFrame(name:sub(7), nil, s)
			s._regions = s._regions or {}
			s._regions[#s._regions + 1] = obj
			return obj
		end
	end
	if name:sub(1, 6) == "Create" then
		return function(s)
			return newFrame(name, nil, s)
		end
	end
	if name == "Click" then
		return (self.kind == "Button" or self.kind == "CheckButton")
				and function(s, mouseBtn)
					if s:IsEnabled() then
						if s.kind == "CheckButton" then
							s._checked = not (s._checked == true)
						end
						run(s, "OnClick", mouseBtn)
					end
				end
			or nil
	end
	return function() end
end

local function setupScrollBox(frame)
	local function materialize(box)
		local view, dp = box._view, box._provider
		if not view or not dp or not view.initializer then
			return
		end
		box._frames, box._byElem = box._frames or {}, {}
		for i, elem in ipairs(dp.items) do
			local row = box._frames[i]
			if not row then
				row = _G.CreateFrame(view.kind or "Button", nil, box)
				box._frames[i] = row
			end
			row:SetSize(math.max(100, box:GetWidth()), view.extent)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -((i - 1) * (view.extent + view.spacing)))
			box._byElem[elem] = row
			row:Show()
			view.initializer(row, elem)
		end
		for i = #dp.items + 1, #box._frames do
			box._frames[i]:Hide()
		end
	end
	function frame:Init(view)
		self._view = view
	end
	function frame:SetDataProvider(dp)
		self._provider = dp
		if dp and dp._boxes then
			dp._boxes[#dp._boxes + 1] = self
		end
		materialize(self)
	end
	function frame:FindFrame(elem)
		return self._byElem and self._byElem[elem] or nil
	end
	function frame:ScrollToElementDataIndex(index, align, offset, noInterp)
		self.lastScrollTo = { index = index, align = align, offset = offset, noInterp = noInterp }
		materialize(self)
	end
	frame._materialize = materialize
end

local function setupDropdown(frame)
	frame.SetMenuOpen = function(s, open)
		s._menuOpen = open == true
	end
	frame.IsMenuOpen = function(s)
		return s._menuOpen == true
	end
	frame.OverrideText = function(s, text)
		s.defaultText, s.overridden = text, true
		if s.Text then
			s.Text:SetText(text)
		end
	end
	frame.SetDefaultText = function(s, text)
		s.defaultText = text
	end
	frame.RegisterCallback = function() end
	frame.SetupMenu = function(s, generator)
		s._menuGenerator = generator
		s.GenerateMenu = function(self)
			local rec = { titles = {}, boxes = {} }
			function rec:SetTag(tag)
				self.tag = tag
			end
			function rec:CreateTitle(title)
				self.titles[#self.titles + 1] = title
				return { title = title }
			end
			function rec:CreateDivider()
				self.boxes[#self.boxes + 1] = { divider = true }
				return { divider = true }
			end
			function rec:CreateCheckbox(label, isChecked, onToggle, key)
				local box = { label = label, key = key, isChecked = isChecked, onToggle = onToggle }
				function box:SetSelectionIgnored()
					self.ignored = true
				end
				function box:SetOnEnter() end
				function box:SetOnLeave() end
				function box:AddInitializer() end
				self.boxes[#self.boxes + 1] = box
				return box
			end
			function rec:CreateRadio(label, isChecked, onSelect, key)
				local box = { label = label, key = key, isChecked = isChecked, onToggle = onSelect }
				function box:SetOnEnter() end
				function box:SetOnLeave() end
				function box:AddInitializer() end
				self.boxes[#self.boxes + 1] = box
				return box
			end
			self._menu = rec
			generator(self, rec)
		end
		s.GenerateMenu(s)
	end
end

local function applyTemplate(frame, template)
	if template == "UIPanelButtonTemplate" or template == "UIPanelGoldButtonTemplate" then
		frame.Text = newFrame("FontString", nil, frame)
		frame._fs = frame.Text
		frame.Left = newFrame("Texture", nil, frame)
		frame.Middle = newFrame("Texture", nil, frame)
		frame.Right = newFrame("Texture", nil, frame)
		frame._highlight = newFrame("Texture", nil, frame)
		frame.GetHighlightTexture = function(s)
			return s._highlight
		end
	elseif template == "MinimalSliderWithSteppersTemplate" then
		frame.Slider = newFrame("Slider", nil, frame)
		frame.Back = newFrame("Button", nil, frame)
		frame.Forward = newFrame("Button", nil, frame)
		frame.UpdateStepperStates = function() end
		frame.Init = function(s, val, lo, hi, steps)
			s.Slider:SetMinMaxValues(lo or 1, hi or 10)
			s.Slider:SetValue(val or lo or 1)
			s._steps = steps
		end
	elseif template == "SearchBoxTemplate" then
		frame.Instructions = newFrame("FontString", nil, frame)
		frame.clearButton = newFrame("Button", nil, frame)
	elseif template == "NewFeatureLabelNoAnimateTemplate" then
		frame.Label = newFrame("FontString", nil, frame)
		frame.BGLabel = newFrame("FontString", nil, frame)
		frame.Glow = newFrame("Texture", nil, frame)
	elseif template == "MinimalScrollBar" then
		frame.RegisterCallback = function() end
		frame.SetVisibleExtentPercentage = function(s, v)
			s._extent = v
		end
		frame.SetPanExtentPercentage = function(s, v)
			s._pan = v
		end
		frame.SetScrollPercentage = function(s, v)
			s._pct = v
		end
	elseif template == "PanelResizeButtonTemplate" then
		frame.Init = function(s, target, minW, minH, maxW, maxH)
			s._target, s._bounds = target, { minW, minH, maxW, maxH }
		end
		frame.SetOnResizeStoppedCallback = function(s, cb)
			s._resizeStopped = cb
		end
	elseif template == "WowScrollBoxList" then
		setupScrollBox(frame)
	elseif template == "WowStyle1DropdownTemplate" or template == "WowStyle2DropdownTemplate" then
		frame.Arrow = newFrame("Texture", nil, frame)
		frame.Text = newFrame("FontString", nil, frame)
		setupDropdown(frame)
	end
end

_G.CreateFrame = function(kind, name, parent, template)
	local f = newFrame(kind, name, parent, template)
	if template then
		applyTemplate(f, template)
	end
	if name then
		_G[name] = f
	end
	S.frames[#S.frames + 1] = f
	return f
end

_G.UIParent = newFrame("Frame", "UIParent", nil, nil)
_G.UIParent:SetSize(1920, 1080)
_G.Minimap = newFrame("Minimap", "Minimap", _G.UIParent, nil)
_G.Minimap:SetSize(140, 140)
_G.Minimap:SetPoint("TOPRIGHT", _G.UIParent, "TOPRIGHT", -20, -30)
_G.UISpecialFrames = _G.UISpecialFrames or {}
_G.UIErrorsFrame = {
	AddMessage = function(_, message)
		S.errors[#S.errors + 1] = message
	end,
}
_G.C_Sound = {
	PlaySound = function(id)
		S.sounds[#S.sounds + 1] = id
	end,
}
_G.SlashCmdList = {}
_G.SOUNDKIT = {
	IG_CHARACTER_INFO_OPEN = 839,
	IG_CHARACTER_INFO_CLOSE = 840,
	IG_CHARACTER_INFO_TAB = 841,
	IG_MAINMENU_OPEN = 850,
	IG_MAINMENU_CLOSE = 851,
	IG_MAINMENU_OPTION = 852,
	IG_MAINMENU_OPTION_CHECKBOX_ON = 856,
	IG_MAINMENU_OPTION_CHECKBOX_OFF = 857,
	IG_QUEST_LIST_SELECT = 877,
	IG_QUEST_LIST_COMPLETE = 878,
	U_CHAT_SCROLL_BUTTON = 1115,
}
_G.C_Texture = {
	GetAtlasInfo = function(name)
		if S.atlases then
			return S.atlases[name]
		end
		return type(name) == "string" and not name:find("[/\\]") and { width = 64, height = 64 } or nil
	end,
}
_G.C_Item = _G.C_Item
	or {
		GetItemQualityColor = function(quality)
			if quality == 5 then
				return 1, 0.5, 0
			end
			return 1, 1, 1
		end,
	}
_G.C_AddOns = _G.C_AddOns
	or {
		GetAddOnMetadata = function(_, field)
			if field == "Version" then
				return "0.1.0"
			end
			return ""
		end,
	}
_G.C_GamePad = {
	GetActiveDeviceID = function()
		return S.padDevice or -1
	end,
	IsEnabled = function()
		return (S.padDevice or -1) >= 0 or S.padEnabled == true
	end,
}
_G.C_InputInterfaceStyle = {
	GetCurrentStyle = function()
		if S.inputStyle ~= nil then
			return S.inputStyle
		end
		return ((S.padDevice or -1) >= 0 or S.padEnabled == true) and 1 or 0
	end,
}
_G.IsGamePadCursorControlEnabled = function()
	return S.padCursor == true
end
_G.SmartNavigation_MarkFrameIgnored = function(frame)
	S.ignoredPadNav[frame] = true
end
_G.ExecuteFrameScript = function(frame, script)
	run(frame, script)
end
_G.GetBindingText = function(key)
	local map = {
		PAD1 = "A",
		PAD2 = "B",
		PAD3 = "X",
		PAD4 = "Y",
		PADLSHOULDER = "LB",
		PADRSHOULDER = "RB",
		PADLTRIGGER = "LT",
		PADRTRIGGER = "RT",
	}
	return map[key] or key
end
_G.CreateColor = function(r, g, b, a)
	return {
		r = r,
		g = g,
		b = b,
		a = a or 1,
		GetRGB = function(s)
			return s.r, s.g, s.b
		end,
		GetRGBA = function(s)
			return s.r, s.g, s.b, s.a
		end,
	}
end
_G.GameFontNormalSmall = {
	GetFont = function()
		return "Fonts\\FRIZQT__.TTF", 10, ""
	end,
}
_G.C_Timer = _G.C_Timer or {
	After = function(_, fn)
		if fn then
			fn()
		end
	end,
}

local function colour(r, g, b)
	return _G.CreateColor(r, g, b, 1)
end
_G.NORMAL_FONT_COLOR = colour(1, 0.82, 0)
_G.HIGHLIGHT_FONT_COLOR = colour(1, 1, 1)
_G.GRAY_FONT_COLOR = colour(0.5, 0.5, 0.5)
_G.GREEN_FONT_COLOR = colour(0.1, 1, 0.1)
_G.RED_FONT_COLOR = colour(1, 0.1, 0.1)
_G.CLASS_SORT_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
_G.RAID_CLASS_COLORS = setmetatable({}, {
	__index = function()
		return colour(1, 1, 1)
	end,
})
_G.Enum = _G.Enum or {}
_G.Enum.StatusBarInterpolation = _G.Enum.StatusBarInterpolation or { Immediate = 0, ExponentialEaseOut = 1 }
_G.Enum.UITextureSliceMode = _G.Enum.UITextureSliceMode or { Stretched = 0, Tiled = 1 }
_G.Enum.InputDeviceInterfaceType = _G.Enum.InputDeviceInterfaceType or { Mkb = 0, Gamepad = 1 }

function GetTime()
	return S.clock
end
function InCombatLockdown()
	return S.combat == true
end
_G.UnitAffectingCombat = InCombatLockdown
function GetCursorPosition()
	return S.cursorX or 0, S.cursorY or 0
end
function GetPhysicalScreenSize()
	return S.screenW or 1920, S.screenH or 1080
end
function strtrim(s)
	return tostring(s or ""):match("^%s*(.-)%s*$")
end

_G.ScrollBoxConstants = { AlignNearest = 1, AlignCenter = 2, RetainScrollPosition = true }
function CreateScrollBoxListLinearView(_, _, _, _, spacing)
	local view = { extent = 28, spacing = spacing or 0 }
	function view:SetElementExtent(extent)
		self.extent = extent
	end
	function view:SetElementInitializer(kind, init)
		self.kind, self.initializer = kind, init
	end
	return view
end
_G.ScrollUtil = {
	InitScrollBoxListWithScrollBar = function(box, bar, view)
		box._view, box._bar = view, bar
	end,
}
function CreateDataProvider(initial)
	local dp = { items = {}, _boxes = {} }
	function dp:InsertTable(tbl)
		for _, v in ipairs(tbl or {}) do
			self.items[#self.items + 1] = v
		end
		for _, box in ipairs(self._boxes) do
			if box._materialize then
				box:_materialize()
			end
		end
	end
	function dp:Flush()
		self.items = {}
		for _, box in ipairs(self._boxes) do
			if box._materialize then
				box:_materialize()
			end
		end
	end
	function dp:Enumerate()
		return ipairs(self.items)
	end
	function dp:GetSize()
		return #self.items
	end
	function dp:Find(index)
		return self.items[index]
	end
	dp:InsertTable(initial)
	return dp
end

local function displayName(frame)
	local name = frame.GetName and frame:GetName()
	return name or tostring(frame)
end

-- Assert every visible leaf descendant of `leaves` lies inside `container` with `minMargin` per side.
---@param leaves table[]
---@param container table
---@param minMargin? number
function S.assertInside(leaves, container, minMargin)
	minMargin = minMargin or 0
	local cl, cb, cw, ch = frameRect(container)
	assert(cl, "assertInside: container has no resolved bounds")
	local cr, ct = cl + cw, cb + ch
	local function checkLeaf(leaf)
		if leaf.IsVisible and not leaf:IsVisible() then
			return
		end
		local l, b, w, h = frameRect(leaf)
		if not l then
			return
		end
		local r, t = l + w, b + h
		local name = displayName(leaf)
		if l < cl + minMargin - 0.5 then
			error(string.format("assertInside: %s crosses %s on the left side", name, displayName(container)), 0)
		end
		if r > cr - minMargin + 0.5 then
			error(string.format("assertInside: %s crosses %s on the right side", name, displayName(container)), 0)
		end
		if b < cb + minMargin - 0.5 then
			error(string.format("assertInside: %s crosses %s on the bottom side", name, displayName(container)), 0)
		end
		if t > ct - minMargin + 0.5 then
			error(string.format("assertInside: %s crosses %s on the top side", name, displayName(container)), 0)
		end
	end
	local function walk(obj)
		local children = obj.GetChildren and { obj:GetChildren() } or {}
		if #children == 0 then
			checkLeaf(obj)
			return
		end
		for _, child in ipairs(children) do
			walk(child)
		end
	end
	for _, leaf in ipairs(leaves) do
		walk(leaf)
	end
end

function S.fire(event, ...)
	for _, frame in ipairs(S.frames) do
		if frame._events and frame._events[event] then
			run(frame, "OnEvent", event, ...)
		end
	end
end

function S.advance(seconds)
	S.clock = S.clock + (seconds or 0)
	for _, frame in ipairs(S.frames) do
		if frame._scripts and frame._scripts.OnUpdate then
			run(frame, "OnUpdate", seconds or 0)
		end
	end
end

function S.load(...)
	local ns = {}
	_G[ADDON_NAME .. "DB"] = nil
	_G[ADDON_NAME] = ns
	S.frames, S.chat, S.sounds, S.errors, S.ignoredPadNav = {}, {}, {}, {}, {}
	for _, file in ipairs({ ... }) do
		assert(loadfile(file))()
	end
	return ns
end

function S.tocFiles()
	local files = {}
	for line in io.lines(ADDON_NAME .. ".toc") do
		if line:match("%.lua%s*$") then
			files[#files + 1] = line:match("^%s*(.-)%s*$")
		end
	end
	return files
end

return S
