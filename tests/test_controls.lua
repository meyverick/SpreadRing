-- ui-controls-test-template.lua -- headless tests for FlareUI chrome.lua and controls.lua.
-- Run: luajit tests/test_controls.lua (from addon folder) or luajit references/ui-controls-test-template.lua references

local DIR = (arg and arg[1] and not arg[1]:match("%.lua$")) and arg[1] or "."
local SAVED_KEYS, saved = {}, {}
for k in
	("CreateFrame GetCursorPosition Minimap InCombatLockdown UnitAffectingCombat UIParent UISpecialFrames UIErrorsFrame GameTooltip GameTooltipStatusBar C_Sound SOUNDKIT C_Texture C_Item C_GamePad C_InputInterfaceStyle CreateColor Enum GameFontNormalSmall GetPhysicalScreenSize IsGamePadCursorControlEnabled SmartNavigation_MarkFrameIgnored GetBindingText GetTime canaccessallvalues hooksecurefunc strtrim"):gmatch(
		"%S+"
	)
do
	SAVED_KEYS[#SAVED_KEYS + 1], saved[k] = k, _G[k]
end

local combat, pad, played = false, false, {}
local secret, eventFrames = {}, {}
local function fireEvent(ev, ...)
	for frame in pairs(eventFrames) do
		if frame._events and frame._events[ev] and frame.OnEvent then
			frame.OnEvent(frame, ev, ...)
		end
	end
end
local function run(self, event, ...)
	if self[event] then
		self[event](self, ...)
	end
	for _, fn in ipairs((self._hooks or {})[event] or {}) do
		fn(self, ...)
	end
end
local frame_mt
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
		_textScale = 1,
		_scripts = {},
		_hooks = {},
	}, frame_mt)
	if template == "UIPanelButtonTemplate" then
		f.Text = newFrame("FontString", nil, f)
	elseif template == "MinimalSliderWithSteppersTemplate" then
		f.Slider = newFrame("Slider", nil, f)
		f.Back = newFrame("Button", nil, f)
		f.Forward = newFrame("Button", nil, f)
		f.UpdateStepperStates = function() end
	elseif template == "WowStyle2DropdownTemplate" then
		f.Arrow = newFrame("Texture", nil, f)
		f.Text = newFrame("FontString", nil, f)
		f.SetupMenu = function(s, gen)
			s.GenerateMenu = function()
				local rec = { boxes = {} }
				function rec:CreateRadio(l, g, p, k)
					local item = { label = l, get = g, pick = p, key = k }
					rec.boxes[#rec.boxes + 1] = item
					return item
				end
				function rec:CreateCheckbox(l, g, p, k)
					local item = { label = l, get = g, pick = p, key = k, SetSelectionIgnored = function() end }
					rec.boxes[#rec.boxes + 1] = item
					return item
				end
				function rec:CreateTitle() end
				s._menu = rec
				gen(s, rec)
			end
			s:GenerateMenu()
		end
		f.OverrideText = function(s, t)
			s.overridden = t
		end
	elseif template == "SearchBoxTemplate" then
		f.Instructions = newFrame("FontString", nil, f)
	elseif template == "NewFeatureLabelNoAnimateTemplate" then
		f.Label = newFrame("FontString", nil, f)
		f.BGLabel = newFrame("FontString", nil, f)
		f.Glow = newFrame("Texture", nil, f)
	elseif template == "MinimalScrollBar" then
		f.RegisterCallback = function(s, _, cb)
			s._onScroll = cb
		end
		f.SetVisibleExtentPercentage = function(s, v)
			s._vis = v
		end
		f.SetPanExtentPercentage = function(s, v)
			s._pan = v
		end
		f.SetScrollPercentage = function(s, v)
			s._pct = v
		end
	end
	if name then
		_G[name] = f
	end
	return f
end
frame_mt = {
	__index = function(self, name)
		if name:match("^%l") or name:sub(1, 1) == "_" then
			return nil
		end
		if name == "SetScript" then
			return function(s, ev, fn)
				s[ev] = fn
			end
		elseif name == "HookScript" then
			return function(s, ev, fn)
				s._hooks[ev] = s._hooks[ev] or {}
				table.insert(s._hooks[ev], fn)
			end
		elseif name == "SetPoint" then
			return function(s, ...)
				s.lastPoint = { ... }
			end
		elseif name == "SetAllPoints" then
			return function(s, rel)
				s.allPoints = rel or s.parent
			end
		elseif name == "ClearAllPoints" then
			return function() end
		elseif name == "SetSize" then
			return function(s, w, h)
				local pw, ph = s.w, s.h
				s.w, s.h = w, h
				if pw ~= w or ph ~= h then
					run(s, "OnSizeChanged", w, h)
				end
			end
		elseif name == "SetWidth" then
			return function(s, w)
				local pw = s.w
				s.w = w
				if pw ~= w then
					run(s, "OnSizeChanged", w, s.h or 22)
				end
			end
		elseif name == "SetHeight" then
			return function(s, h)
				local ph = s.h
				s.h = h
				if ph ~= h then
					run(s, "OnSizeChanged", s.w or 100, h)
				end
			end
		elseif name == "GetWidth" then
			return function(s)
				return s.w or 100
			end
		elseif name == "GetHeight" then
			return function(s)
				return s.h or 22
			end
		elseif name == "GetSize" then
			return function(s)
				return s.w or 100, s.h or 22
			end
		elseif name == "GetFrameLevel" then
			return function(s)
				return s._lvl
			end
		elseif name == "SetFrameLevel" then
			return function(s, l)
				s._lvl = l
			end
		elseif name == "SetScale" then
			return function(s, sc)
				s.scale = sc
			end
		elseif name == "GetEffectiveScale" then
			return function(s)
				return s.scale or 1
			end
		elseif name == "SetShown" then
			return function(s, v)
				local was = s.shown
				s.shown = v and true or false
				if was ~= s.shown then
					run(s, s.shown and "OnShow" or "OnHide")
				end
			end
		elseif name == "Show" then
			return function(s)
				s:SetShown(true)
			end
		elseif name == "Hide" then
			return function(s)
				s:SetShown(false)
			end
		elseif name == "IsShown" then
			return function(s)
				return s.shown ~= false
			end
		elseif name == "SetEnabled" then
			return function(s, v)
				s.en = v ~= false
				run(s, s.en and "OnEnable" or "OnDisable")
			end
		elseif name == "IsEnabled" then
			return function(s)
				return s.en ~= false
			end
		elseif name == "SetChecked" then
			return function(s, v)
				s._checked = v == true
			end
		elseif name == "GetChecked" then
			return function(s)
				return s._checked == true
			end
		elseif name == "SetText" then
			return function(s, t)
				s._text = t
				if type(s.Text) == "table" and s.Text.SetText then
					s.Text:SetText(t)
				end
				if s.kind == "EditBox" then
					run(s, "OnTextChanged")
				end
			end
		elseif name == "GetText" then
			return function(s)
				return s._text or ""
			end
		elseif name == "GetUnboundedStringWidth" then
			return function(s)
				return #(s._text or "") * 8
			end
		elseif name == "GetStringHeight" then
			return function()
				return 18
			end
		elseif name == "SetFocus" then
			return function(s)
				s._focus = true
				run(s, "OnEditFocusGained")
			end
		elseif name == "ClearFocus" then
			return function(s)
				if s._focus then
					s._focus = false
					run(s, "OnEditFocusLost")
				end
			end
		elseif name == "HasFocus" then
			return function(s)
				return s._focus == true
			end
		elseif name == "SetValue" then
			return function(s, v, interp)
				s._val, s._interp = v, interp
				run(s, "OnValueChanged", v)
			end
		elseif name == "GetValue" then
			return function(s)
				return s._val or 0
			end
		elseif name == "SetMinMaxValues" then
			return function(s, lo, hi)
				s._min, s._max = lo, hi
			end
		elseif name == "GetMinMaxValues" then
			return function(s)
				return s._min or 0, s._max or 100
			end
		elseif name == "SetStatusBarColor" then
			return function(s, ...)
				s._barColor = { ... }
			end
		elseif name == "SetAtlas" then
			return function(s, a)
				s.atlas = a
			end
		elseif name == "SetTexture" then
			return function(s, tex, h, v)
				s.tex, s.wrap = tex, { h, v }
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
		elseif name == "SetGradient" then
			return function(s, o, c1, c2)
				s.grad = { o, c1, c2 }
			end
		elseif name == "SetTextColor" then
			return function(s, r, g, b, a)
				s._tc = { r, g, b, a or 1 }
			end
		elseif name == "SetClampRectInsets" then
			return function(s, ...)
				s._clamp = { ... }
			end
		elseif name == "SetParent" then
			return function(s, p)
				s.parent = p
			end
		elseif name == "GetParent" then
			return function(s)
				return s.parent
			end
		elseif name == "SetFrameStrata" then
			return function(s, st)
				s._strata = st
			end
		elseif name == "GetFrameStrata" then
			return function(s)
				return s._strata or "MEDIUM"
			end
		elseif name == "SetAlpha" then
			return function(s, a)
				s._alpha = a
			end
		elseif name == "GetAlpha" then
			return function(s)
				return s._alpha == nil and 1 or s._alpha
			end
		elseif name == "SetVertexColor" then
			return function(s, r, g, b, a)
				s._vc = { r, g, b, a }
			end
		elseif name == "RegisterEvent" then
			return function(s, ev)
				s._events = s._events or {}
				s._events[ev] = true
				eventFrames[s] = true
			end
		elseif name == "GetFontString" then
			return function(s)
				return s.Text
			end
		elseif name == "CreateTexture" or name == "CreateMaskTexture" or name == "CreateFontString" then
			return function(s)
				return newFrame(name:sub(7), nil, s)
			end
		elseif name == "Click" then
			return function(s, btnName)
				if s:IsEnabled() then
					run(s, "OnClick", btnName)
				end
			end
		end
		return function() end
	end,
}

_G.CreateFrame = newFrame
_G.UIParent = newFrame("Frame", "UIParent")
_G.UIParent:SetSize(1920, 1080)
_G.Minimap = newFrame("Minimap", "Minimap", _G.UIParent)
_G.Minimap:SetSize(140, 140)
_G.Minimap.GetCenter = function()
	return 1830, 980
end
_G.UISpecialFrames = {}
_G.UIErrorsFrame = { AddMessage = function() end }
local tipBar = newFrame("StatusBar", "GameTooltipStatusBar")
_G.GameTooltipStatusBar = tipBar
local tipLines = {}
_G.GameTooltip = {
	owner = nil,
	anchor = nil,
	shown = false,
	hideCount = 0,
	IsOwned = function(s, o)
		return s.owner == o
	end,
	GetOwner = function(s)
		return s.owner
	end,
	SetOwner = function(s, o, a)
		s.owner, s.anchor = o, a
		tipLines = {}
	end,
	AddLine = function(_, line)
		tipLines[#tipLines + 1] = line
	end,
	Show = function(s)
		s.shown = true
	end,
	Hide = function(s)
		s.shown = false
		s.hideCount = s.hideCount + 1
	end,
}
_G.InCombatLockdown = function()
	return combat
end
_G.UnitAffectingCombat = _G.InCombatLockdown
local clock = 1
_G.GetTime = function()
	return clock
end
local cursorX, cursorY = 0, 0
_G.GetCursorPosition = function()
	return cursorX, cursorY
end
_G.C_Sound = {
	PlaySound = function(id)
		played[#played + 1] = id
	end,
}
_G.SOUNDKIT = {
	IG_CHARACTER_INFO_OPEN = 839,
	IG_CHARACTER_INFO_CLOSE = 840,
	IG_CHARACTER_INFO_TAB = 841,
	IG_MAINMENU_OPTION_CHECKBOX_ON = 856,
	IG_MAINMENU_OPTION_CHECKBOX_OFF = 857,
	U_CHAT_SCROLL_BUTTON = 1115,
}
_G.C_Texture = {
	GetAtlasInfo = function()
		return { width = 64, height = 64 }
	end,
}
_G.C_GamePad = {
	GetActiveDeviceID = function()
		return pad and 1 or -1
	end,
	IsEnabled = function()
		return pad
	end,
}
_G.C_InputInterfaceStyle = {
	GetCurrentStyle = function()
		return pad and 1 or 0
	end,
}
_G.CreateColor = function(r, g, b, a)
	return { r = r, g = g, b = b, a = a or 1 }
end
_G.Enum = {
	StatusBarInterpolation = { Immediate = 0, ExponentialEaseOut = 1 },
	UITextureSliceMode = { Stretched = 0 },
	InputDeviceInterfaceType = { Gamepad = 1 },
}
_G.canaccessallvalues = function(...)
	for i = 1, select("#", ...) do
		if secret[select(i, ...)] then
			return false
		end
	end
	return true
end
_G.hooksecurefunc = function(obj, method, fn)
	local orig = obj[method]
	if type(orig) ~= "function" then
		return
	end
	obj[method] = function(self, ...)
		orig(self, ...)
		fn(self, ...)
	end
end
_G.strtrim = function(s)
	return s:match("^%s*(.-)%s*$")
end
_G.GetBindingText = function(k)
	return k == "PAD1" and "A" or k
end

local ns = {}
for _, name in ipairs({ "style", "layout", "chrome", "controls" }) do
	local chunk = loadfile(DIR .. "/" .. name .. ".lua") or loadfile(DIR .. "/ui-" .. name .. "-template.lua")
	assert(chunk, "cannot load " .. name)
	chunk("Test", ns)
end
local U = ns.UIStyle

-- Heavy Bronze 3-column window shell + combat-safe Hide() close button.
local win = U.CreateWindow("TestWin", 1020, 660, "Gallery", {}, nil, { columns = true, resizable = true })
assert(
	win.bgArt and win.bronzeEdge and win.close.template == "UIPanelCloseButtonNoScripts",
	"window uses Heavy Bronze + tiled rock + combat-safe close"
)
assert(win.leftBox and win.middleBox and win.rightBox and win.content, "3-column window builds all boxes")
win:Show()
combat = true
win.close:Click()
assert(not win:IsShown(), "close button dismisses window cleanly during combat")
assert(not win.onResizeStartCallback(), "resize callback locks in combat")
combat = false

-- Unified dark bronze overlay & gamepad modal dialog (no StaticPopup).
local ov = U.CreateOverlay(UIParent, 260, 80)
assert(
	ov.isOverlay and ov.backdrop.edgeFile == U.THICK_BORDER and ov.bgc[4] == U.DRAWN.overlayAlpha,
	"CreateOverlay uses #0D0A08 + thick chamfered border"
)

local accepted, canceled = false, false
U.RegisterDialog("TEST_CONFIRM", {
	text = "Reset %s?",
	button1 = "Yes",
	button2 = "No",
	hideOnEscape = true,
	OnAccept = function(data)
		accepted = data
	end,
	OnCancel = function()
		canceled = true
	end,
})
pad = true
local dlg = U.ShowDialog("TEST_CONFIRM", "Controls", 42)
assert(dlg:IsShown() and dlg.button1._text:find("A", 1, true), "dialog prefixes gamepad glyphs in Gamepad UI")
dlg.pad.OnGamePadButtonDown(dlg.pad, "PAD1")
assert(accepted == 42 and not dlg:IsShown(), "PAD1 confirms dialog")
dlg = U.ShowDialog("TEST_CONFIRM", "Controls", 7)
dlg.OnKeyDown(dlg, "ESCAPE")
assert(canceled and not dlg:IsShown(), "ESCAPE cancels dialog")
pad = false

-- RingIcon & RimPicture & ScrollLine (hidden when content fits).
local rimTarget = newFrame("Texture")
rimTarget:SetSize(120, 120)
local ring = U.RingIcon(rimTarget, win.content)
assert(ring.ftRing and ring.ftRing.atlas == "talents-node-circle-gray", "RingIcon applies bronze circle ring")
local picRim, picShade = U.RimPicture(win.content, rimTarget, 4)
assert(picRim.tex == U.PICTURE_RIM and picShade.tex == U.PICTURE_SHADE, "RimPicture adds circle rim and radial shade")
local line = U.ScrollLine(win.content)
line:SetValues(1.0, 0)
assert(not line:IsShown(), "ScrollLine hides when content fits")
line:SetValues(0.5, 0.25)
assert(line:IsShown(), "ScrollLine shows when scrollable")

-- Plate tabs, bronze buttons, FitButton, Switch, Dropdown, CheckDropdown, Slider, SearchBox, TextField, StyleCard, Bar (SetSealed).
local plate = U.CreatePlate(win.content, "Showcase", { width = 110 })
plate:SetSelected(true)
assert(plate.fFace.atlas == "common-dropdown-c-button-open", "selected plate switches to open atlas")

local growBtn = U.CreateButton(win.content, "Start Queue (12)", 100, function() end, { minWidth = 100, maxWidth = 220 })
assert(growBtn:GetWidth() > 100 and growBtn:GetWidth() <= 220, "FitButton expands button to fit label within cap")
local dangerBtn = U.CreateButton(win.content, "Delete", 100, function() end, { danger = true })
assert(dangerBtn.isDanger == true, "CreateButton stores danger flag")
assert(
	dangerBtn.fFace._vc ~= nil
		and dangerBtn.fFace._vc[1] == 0.55
		and dangerBtn.fFace._vc[2] == 0.45
		and dangerBtn.fFace._vc[3] == 0.45,
	"danger button darkens its plate face so the red label keeps >= 4.5:1"
)
assert(growBtn.fFace._vc == nil, "normal button face stays un-tinted")

local sw = U.CreateSwitch(win.content, { checked = false })
assert(sw.w == 30 and sw.h == 29, "Switch keeps 30x29 compact FlareUI size")

local picked = "a"
local dd = U.CreateDropdown(win.content, 160, {
	choices = { { key = "a", label = "A" }, { key = "b", label = "B" } },
	getSelected = function()
		return picked
	end,
	onSelect = function(k)
		picked = k
	end,
})
dd.padCycle(1)
assert(picked == "b" and dd.fBoxArrow ~= nil, "Dropdown cycles cleanly via padCycle with gold chevron")

local checkedMap = { x = true }
local cdd = U.CreateCheckDropdown(win.content, 160, {
	defaultText = function()
		return "Filters"
	end,
	groups = function()
		return { { title = "G", items = { { key = "x", label = "X" } } } }
	end,
	isChecked = function(k)
		return checkedMap[k] == true
	end,
	onToggle = function(k)
		checkedMap[k] = not checkedMap[k]
	end,
})
assert(cdd.overridden == "Filters", "CheckDropdown preserves label via OverrideText")
local tyR, tyG, tyB = U.Color("titleYellow")
local disR, disG, disB = U.Color("disabled")
assert(
	cdd.Text._tc
		and math.abs(cdd.Text._tc[1] - tyR) < 1e-4
		and math.abs(cdd.Text._tc[2] - tyG) < 1e-4
		and math.abs(cdd.Text._tc[3] - tyB) < 1e-4,
	"CheckDropdown starts with #FFD100 titleYellow text"
)
cdd:SetEnabled(false)
assert(
	math.abs(cdd.Text._tc[1] - disR) < 1e-4
		and math.abs(cdd.Text._tc[2] - disG) < 1e-4
		and math.abs(cdd.Text._tc[3] - disB) < 1e-4,
	"CheckDropdown switches text to disabled token when disabled"
)
cdd:SetEnabled(true)
assert(
	math.abs(cdd.Text._tc[1] - tyR) < 1e-4 and math.abs(cdd.Text._tc[2] - tyG) < 1e-4,
	"CheckDropdown restores titleYellow on enable"
)

local sVal = 20
local sl = U.CreateSlider(win.content, {
	min = 10,
	max = 100,
	step = 10,
	big = 30,
	get = function()
		return sVal
	end,
	set = function(v)
		sVal = v
	end,
})
assert(sl.valueText._text == "20", "Slider formats value text")
sl.slider.padCycle(1)
assert(sVal == 30, "Slider padCycle steps and commits")
local oldShift = _G.IsShiftKeyDown
_G.IsShiftKeyDown = function()
	return true
end
sl.slider.padCycle(1)
assert(sVal == 60, "Slider honors opts.big when Shift is held")
_G.IsShiftKeyDown = oldShift
combat = true
sl.slider:SetValue(90)
assert(
	sVal == 60 and sl.slider:GetValue() == 60 and sl.valueText._text == "60",
	"Slider visually reverts thumb and readout during combat lockdown"
)
combat = false

-- OwnGameTooltip & BindTooltip unified mouse + PadNav focus tooltip ownership.
local priorOwner = newFrame("Frame")
_G.GameTooltip:SetOwner(priorOwner, "ANCHOR_LEFT")
_G.GameTooltip:Show()
tipBar:Show()
local claimed = U.OwnGameTooltip(growBtn, "ANCHOR_TOP")
assert(
	claimed == _G.GameTooltip
		and _G.GameTooltip.owner == growBtn
		and _G.GameTooltip.anchor == "ANCHOR_TOP"
		and _G.GameTooltip.hideCount == 1
		and not tipBar:IsShown(),
	"OwnGameTooltip hides prior owner and GameTooltipStatusBar before anchoring"
)
U.BindTooltip(growBtn, function(tip)
	tip:AddLine("Fit Help")
end, "ANCHOR_RIGHT")
run(growBtn, "OnEnter")
assert(
	_G.GameTooltip.shown and _G.GameTooltip.owner == growBtn and tipLines[1] == "Fit Help",
	"BindTooltip shows on mouse enter"
)
run(growBtn, "OnLeave")
assert(not _G.GameTooltip.shown, "BindTooltip hides on mouse leave")
growBtn:onHot(true)
assert(_G.GameTooltip.shown and tipLines[1] == "Fit Help", "BindTooltip shows on PadNav onHot(true)")
_G.GameTooltip.owner = priorOwner
growBtn:onHot(false)
assert(_G.GameTooltip.shown, "BindTooltip does not hide tooltip owned by unrelated frame")
_G.GameTooltip.owner = growBtn
growBtn:onHot(false)
assert(not _G.GameTooltip.shown, "BindTooltip hides owned tooltip on PadNav onHot(false)")

local searchCalled = ""
local sb = U.CreateSearchBox(win.content, 180, {
	onSearch = function(t)
		searchCalled = t
	end,
}) -- keyboard-task: test search
sb:SetFocus()
assert(U.keyboardTask == sb, "SearchBox acquires keyboardTask when focused")
local dimR, dimG, dimB = U.Color("dim")
assert(
	sb.Instructions ~= nil
		and sb.Instructions._tc ~= nil
		and math.abs(sb.Instructions._tc[1] - dimR) < 1e-4
		and math.abs(sb.Instructions._tc[2] - dimG) < 1e-4
		and math.abs(sb.Instructions._tc[3] - dimB) < 1e-4
		and sb.Instructions._tc[4] == 1,
	"search placeholder uses the dim token at full alpha for strict contrast"
)
sb:SetText("tooltips")
assert(searchCalled == "tooltips", "SearchBox debounces query")
sb:ClearFocus()

local tfChanged
local tf = U.CreateTextField(win.content, 160, {
	placeholder = "Type",
	maxBytes = 42,
	onChange = function(text)
		tfChanged = text
	end,
}) -- keyboard-task: test field
combat = true
tf:SetFocus()
assert(not tf:HasFocus(), "TextField refuses focus during combat")
combat = false
tf:SetFocus()
assert(U.keyboardTask == tf, "TextField sets keyboardTask")
tf:SetText("hello")
assert(tfChanged == "hello", "TextField invokes onChange")
tf.OnGamePadButtonDown(tf, "PAD2")
assert(not tf:HasFocus() and U.keyboardTask == nil, "PAD2 dismisses TextField focus")

local function textFieldBorderIs(field, key)
	local r, g, b, a = U.Color(key)
	local c = field.bdc
	return c ~= nil
		and math.abs(c[1] - r) < 1e-4
		and math.abs(c[2] - g) < 1e-4
		and math.abs(c[3] - b) < 1e-4
		and math.abs((c[4] or 1) - a) < 1e-4
end

local function text_field_default_blurs_and_locks_in_combat()
	combat = false
	local field = U.CreateTextField(win.content, 160) -- keyboard-task: default combat-lock test field
	field:SetFocus()
	assert(field:HasFocus() and U.keyboardTask == field, "default text field gains focus out of combat")
	assert(textFieldBorderIs(field, "goldHighlight"), "focused default text field shows the highlighted border")
	combat = true
	fireEvent("PLAYER_REGEN_DISABLED")
	assert(not field:HasFocus() and U.keyboardTask == nil, "default text field blurs when combat starts")
	assert(textFieldBorderIs(field, "bronze3"), "default text field restores the idle border after combat blur")
	field:SetFocus()
	assert(not field:HasFocus() and U.keyboardTask == nil, "default text field refuses focus during combat")
	combat = false
	field:ClearFocus()
end
text_field_default_blurs_and_locks_in_combat()

local function text_field_combat_opt_in_stays_focusable()
	combat = false
	local field = U.CreateTextField(win.content, 160, { combat = true }) -- keyboard-task: combat opt-in test field
	field:SetFocus()
	assert(field:HasFocus() and U.keyboardTask == field, "combat opt-in text field gains focus out of combat")
	assert(textFieldBorderIs(field, "goldHighlight"), "focused combat opt-in text field shows the highlighted border")
	combat = true
	fireEvent("PLAYER_REGEN_DISABLED")
	assert(field:HasFocus() and U.keyboardTask == field, "combat opt-in text field keeps focus across combat entry")
	assert(textFieldBorderIs(field, "goldHighlight"), "combat opt-in text field keeps the highlighted border in combat")
	field:ClearFocus()
	assert(not field:HasFocus() and U.keyboardTask == nil, "leaving combat opt-in field clears keyboard-task cleanly")
	assert(textFieldBorderIs(field, "bronze3"), "combat opt-in text field restores the idle border on blur")
	field:SetFocus()
	assert(field:HasFocus() and U.keyboardTask == field, "combat opt-in text field gains focus during combat")
	assert(textFieldBorderIs(field, "goldHighlight"), "combat-focused opt-in field shows the highlighted border")
	field:ClearFocus()
	assert(not field:HasFocus() and U.keyboardTask == nil, "leaving combat-focused opt-in field clears keyboard-task")
	combat = false
end
text_field_combat_opt_in_stays_focusable()

local priBtn = U.CreateButton(win.content, "Go", 80, function() end, { primary = true })
assert(priBtn.primaryEdge and priBtn.primaryEdge:IsShown(), "primary button shows gold edge while enabled")
priBtn:SetEnabled(false)
assert(not priBtn.primaryEdge:IsShown(), "primary button hides gold edge when disabled")

-- G-007: custom idle label colour survives resize, SetText, and hover exit; state colours stay their own.
local whiteBtn = U.CreateButton(win.content, "White", 100, function() end, { textColor = "text" })
local whiteFs = whiteBtn:GetFontString()
local function isRGB(color, key)
	local r, g, b = U.Color(key)
	return color and math.abs(color[1] - r) < 1e-4 and math.abs(color[2] - g) < 1e-4 and math.abs(color[3] - b) < 1e-4
end
assert(isRGB(whiteFs._tc, "text"), "custom idle colour applies at creation")
whiteBtn:SetSize(130, 22)
assert(isRGB(whiteFs._tc, "text"), "custom idle colour survives resize")
whiteBtn:SetText("White Again")
assert(isRGB(whiteFs._tc, "text"), "custom idle colour survives SetText")
run(whiteBtn, "OnEnter")
assert(isRGB(whiteFs._tc, "text"), "hover keeps the hover token")
run(whiteBtn, "OnLeave")
assert(isRGB(whiteFs._tc, "text"), "custom idle colour survives hover exit")
local accentBtn = U.CreateButton(win.content, "Accent", 100, function() end, { textColor = "good", danger = true })
local accentFs = accentBtn:GetFontString()
assert(isRGB(accentFs._tc, "bad"), "danger keeps its own colour over a custom idle colour")
run(accentBtn, "OnEnter")
assert(isRGB(accentFs._tc, "text"), "hover keeps its own colour over a custom idle colour")
run(accentBtn, "OnLeave")
assert(isRGB(accentFs._tc, "bad"), "danger colour returns after hover")
accentBtn:SetEnabled(false)
assert(isRGB(accentFs._tc, "disabled"), "disabled keeps its own colour over a custom idle colour")
accentBtn:SetEnabled(true)
assert(isRGB(accentFs._tc, "bad"), "danger colour returns after enable")

-- G-011: a button without a click handler carries no click script and stays silent.
local soundsBefore = #played
local inertBtn = U.CreateButton(win.content, "Inert", 90)
assert(rawget(inertBtn, "OnClick") == nil, "button without handler has no click script")
inertBtn:Click("LeftButton")
assert(#played == soundsBefore, "button without handler plays no click sound")
local liveClicks = 0
local liveBtn = U.CreateButton(win.content, "Live", 90, function()
	liveClicks = liveClicks + 1
end)
assert(type(rawget(liveBtn, "OnClick")) == "function", "button with handler attaches click script")
clock = clock + 1
liveBtn:Click("LeftButton")
assert(liveClicks == 1 and #played == soundsBefore + 1, "handler runs and plays click sound once")
combat = true
liveBtn:Click("LeftButton")
assert(liveClicks == 1, "click handler stays under the combat guard")
combat = false

-- Stub regression: a size change reaches OnSizeChanged hooks in registration order.
local order = {}
local sizeFrame = newFrame("Frame")
sizeFrame:HookScript("OnSizeChanged", function()
	order[#order + 1] = "first"
end)
sizeFrame:HookScript("OnSizeChanged", function()
	order[#order + 1] = "second"
end)
sizeFrame:SetSize(120, 40)
assert(
	#order == 2 and order[1] == "first" and order[2] == "second",
	"SetSize dispatches OnSizeChanged hooks in registration order"
)
order = {}
sizeFrame:SetWidth(140)
assert(#order == 2 and order[1] == "first", "SetWidth dispatches OnSizeChanged hooks")
order = {}
sizeFrame:SetHeight(50)
assert(#order == 2, "SetHeight dispatches OnSizeChanged hooks")

local bareWin = U.CreateWindow("TestBareWin", 940, 540, "Bare", { w = 780, h = 520 }, nil, {
	columns = true,
	leftWidth = 164,
	rightWidth = 0,
	bareMiddle = true,
	minWidth = 940,
	minHeight = 540,
})
assert(bareWin:GetWidth() == 940 and bareWin:GetHeight() == 540, "CreateWindow clamps saved size to minWidth/minHeight")
local verWin = U.CreateWindow("TestVerWin", 800, 500, "Ver", {}, nil, { columns = true, version = "v9.9" })
local verR, verG, verB = U.Color("dim")
assert(
	verWin.version ~= nil
		and verWin.version._tc ~= nil
		and math.abs(verWin.version._tc[1] - verR) < 1e-4
		and math.abs(verWin.version._tc[2] - verG) < 1e-4
		and math.abs(verWin.version._tc[3] - verB) < 1e-4,
	"window version label uses the dim token for strict contrast on bare rock"
)
assert(
	bareWin.rightBox == nil and bareWin.middleBox.template == nil,
	"2-column bareMiddle omits rightBox and middleBox backdrop"
)

local bar = U.CreateBar(win.content, 200, 14, { soft = true })
local secretVal = {}
secret[secretVal] = true
bar:SetSealed(secretVal, 0, 100)
assert(
	bar.bar._val == secretVal and bar.bar._interp == 1,
	"SetSealed passes sealed values straight to native ExponentialEaseOut interpolation"
)
U.reduceMotion = true
bar:SetSealed(secretVal, 0, 100)
assert(bar.bar._interp == 0, "SetSealed uses Immediate mode when reduced motion is enabled")
U.reduceMotion = false

local card = U.CreateStyleCard(win.content, 140, 92, "FlareUI")
card:SetSelected(true)
assert(card.selected and card.tick:IsShown(), "StyleCard paints selected border and checkmark")

-- CreateMinimapButton: Minimap-parented orbit, combat-locked drag, legacy save ignore, collector safety, hover & 0.25 combat mute.
local miniSave = { point = "TOPRIGHT", x = -212, y = -28 }
local miniClicks, miniAngle = 0, nil
local miniBtn = U.CreateMinimapButton("TestMiniBtn", {
	icon = "Interface\\Icons\\INV_Misc_Coin_01",
	save = miniSave,
	onClick = function()
		miniClicks = miniClicks + 1
	end,
	onAngle = function(deg)
		miniAngle = deg
	end,
	tooltip = function(tip)
		tip:AddLine("Mini Tip")
	end,
})
assert(
	miniBtn:GetParent() == _G.Minimap
		and miniBtn:GetWidth() == 32
		and miniBtn:GetHeight() == 32
		and miniBtn:GetFrameStrata() == "MEDIUM"
		and miniBtn:GetFrameLevel() == 8
		and miniBtn.ring ~= nil
		and miniBtn.veil == nil,
	"CreateMinimapButton builds Minimap-parented 32x32 button with RingIcon and zero veil"
)
assert(
	math.abs(miniBtn:GetAngle() - 225) < 1e-4
		and miniBtn.lastPoint[1] == "CENTER"
		and miniBtn.lastPoint[2] == _G.Minimap
		and math.abs(miniBtn.lastPoint[4] - math.cos(math.rad(225)) * 75) < 1e-3
		and math.abs(miniBtn.lastPoint[5] - math.sin(math.rad(225)) * 75) < 1e-3,
	"CreateMinimapButton ignores legacy screen coords and orbits Minimap at 225 deg"
)
run(miniBtn, "OnMouseDown")
assert(miniBtn.icon.lastPoint[4] == 1 and miniBtn.icon.lastPoint[5] == -1, "Minimap button nudges icon 1px on press")
run(miniBtn, "OnMouseUp")
assert(miniBtn.icon.lastPoint[4] == 0 and miniBtn.icon.lastPoint[5] == 0, "Minimap button restores icon on release")
run(miniBtn, "OnEnter")
local ghR = U.Color("goldHighlight")
assert(
	miniBtn.isHot
		and math.abs(miniBtn.ring._vc[1] - ghR) < 1e-4
		and _G.GameTooltip.shown
		and _G.GameTooltip.owner == miniBtn
		and _G.GameTooltip.anchor == "ANCHOR_BOTTOMLEFT"
		and tipLines[1] == "Mini Tip",
	"Minimap button hover tints ring goldHighlight and shows ANCHOR_BOTTOMLEFT tooltip"
)
run(miniBtn, "OnLeave")
assert(not miniBtn.isHot and not _G.GameTooltip.shown, "Minimap button leave restores state and hides tooltip")
miniBtn:Click("LeftButton")
assert(miniClicks == 1, "Minimap button forwards click handler")

cursorX, cursorY = 1900, 980
run(miniBtn, "OnDragStart")
run(miniBtn, "OnUpdate", 0.016)
run(miniBtn, "OnDragStop")
assert(
	math.abs(miniBtn:GetAngle()) < 1e-3
		and math.abs(miniSave.angle) < 1e-3
		and math.abs(miniAngle) < 1e-3
		and miniSave.point == nil
		and miniSave.x == nil
		and miniSave.y == nil,
	"Minimap rim drag updates angle, persists save.angle, and scrubs legacy screen keys"
)

combat = true
run(miniBtn, "OnDragStart")
cursorX, cursorY = 1830, 1050
run(miniBtn, "OnUpdate", 0.016)
assert(math.abs(miniBtn:GetAngle()) < 1e-3, "Combat lockdown refuses minimap rim drag")
combat = false
run(miniBtn, "OnDragStart")
cursorX, cursorY = 1830, 1050
run(miniBtn, "OnUpdate", 0.016)
assert(math.abs(miniBtn:GetAngle() - 90) < 1e-3, "Minimap rim drag tracks cursor angle out of combat")
combat = true
fireEvent("PLAYER_REGEN_DISABLED")
assert(
	math.abs(miniBtn:GetAngle()) < 1e-3
		and math.abs(miniSave.angle) < 1e-3
		and math.abs(miniBtn:GetAlpha() - 0.25) < 1e-4,
	"Combat start aborts active rim drag cleanly and mutes button to 0.25 alpha"
)
combat = false
fireEvent("PLAYER_REGEN_ENABLED")
assert(miniBtn:GetAlpha() == 1, "Leaving combat restores minimap button full alpha")

local bagSlot = newFrame("Frame")
miniBtn:SetParent(bagSlot)
miniBtn.lastPoint = { "CENTER", bagSlot, "CENTER", 0, 0 }
miniBtn:SetAngle(45, false)
miniBtn:Place()
assert(miniBtn.lastPoint[2] == bagSlot, "Collector reparent yields placement to collector")
miniBtn:SetParent(_G.Minimap)
miniBtn:ResetAngle()
assert(
	miniSave.angle == nil and math.abs(miniBtn:GetAngle() - 225) < 1e-4 and miniBtn.lastPoint[2] == _G.Minimap,
	"ResetAngle clears save.angle and restores default rim orbit"
)

for _, k in ipairs(SAVED_KEYS) do
	_G[k] = saved[k]
end
print("controls tests ok")
