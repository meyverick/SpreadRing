-- window.lua -- the FlareUI settings and calibration window (design D5):
-- one Heavy Bronze shell (440x560, resizable) holding a single scrollable
-- column of three collapsible sections. Every write goes through the core
-- mutators (or a direct db/charDB write plus ns.Invalidate()) and ends with
-- ns.RefreshRing(), so the HUD ring previews on the same frame.
--
-- The window builds lazily on its first open: SavedVariables initialise on
-- ADDON_LOADED, after this file loads, and the placement table handed to
-- CreateWindow must be the live ns.db.windowPlacement. Every open re-syncs
-- controls and placement from the settings, so a `/sr reset` issued while
-- the window was closed is reflected the next time it opens.
--
-- Combat contract (D5): PLAYER_REGEN_DISABLED hides the window and clears
-- the calibration hint immediately, without touching the ring overlay.
-- Opening while locked is refused with exactly one chat line here at the
-- seam; the core slash routing layer refuses empty `/sr` earlier, so the
-- two paths never double-print. The target-distance hint polls only while
-- the window is shown and out of combat, and every answer is
-- secret-guarded before it is tested as a boolean.

---@class SpreadRingWindowSections
local ns = _G.SpreadRing
local UIStyle = ns.UIStyle
local PadNav = ns.PadNav

local WINDOW_NAME = "SpreadRingWindow"
local WINDOW_W, WINDOW_H = 440, 560
local DEFAULT_PLACEMENT = { point = "CENTER", x = 0, y = 0, w = WINDOW_W, h = WINDOW_H }

local GUIDANCE_TEXT = "Target a player out of combat to calibrate"
local HINT_POLL_SECONDS = 0.25

-- Minimum size derived from the widest row (label 140 + gap 8 + half
-- slider 208 = 356) plus section insets, window chrome (EDGE 28) and the
-- reserved scrollbar gutter (26): 430 wide, well under the 440 default.
local MIN_W, MIN_H = UIStyle.DeriveMinSize({ { minW = 376, minH = 240 } }, 54, 74)

local VISIBILITY_CHOICES = {
	{ key = "always", label = "Always" },
	{ key = "combat", label = "In Combat" },
	{ key = "raid", label = "In Raid" },
	{ key = "manual", label = "Manual" },
}

-- Colour presets come exclusively from the FlareUI palette (design D3).
local COLOR_CHOICES = {
	{ key = "titleYellow", label = "Title Yellow" },
	{ key = "goldOn", label = "Gold" },
	{ key = "infoBlue", label = "Info Blue" },
	{ key = "healthGreen", label = "Health Green" },
	{ key = "bad", label = "Bad Red" },
	{ key = "focusGrab", label = "Focus Orange" },
	{ key = "text", label = "White" },
	{ key = "bronze4", label = "Bronze" },
}

local SLOT_CHOICES = {
	{ key = 1, label = "Slot 1" },
	{ key = 2, label = "Slot 2" },
	{ key = 3, label = "Slot 3" },
	{ key = 4, label = "Slot 4" },
	{ key = 5, label = "Slot 5" },
}

local window = nil
local pollAcc = 0
local lastHintText = nil

local function isSecret(value)
	local predicate = _G.issecretvalue
	return type(predicate) == "function" and predicate(value) == true
end

local function boolAnswer(value)
	if type(value) ~= "boolean" or isSecret(value) then
		return nil
	end
	return value
end

--- Same-frame ring preview after a settings write.
local function commitSettings()
	ns.Invalidate()
	if type(ns.RefreshRing) == "function" then
		ns.RefreshRing()
	end
end

local function setDbField(key, value)
	ns.db[key] = value
	commitSettings()
end

local function setCharField(key, value)
	ns.charDB[key] = value
	commitSettings()
end

--- One labelled slider row attached to its control; the wrap is stored on
--- the section under `key` for simulator dot-paths.
local function addSliderRow(section, body, anchor, key, label, opts)
	local row = UIStyle.CreateRow(body, { label = label })
	if anchor == nil then
		row:SetPoint("TOPLEFT", 0, 0)
		row:SetPoint("TOPRIGHT", 0, 0)
	else
		row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
		row:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -6)
	end
	local control = UIStyle.CreateSlider(row, opts)
	row:AttachControl(control)
	section[key] = control
	return row
end

local function addSwitchRow(section, body, anchor, key, label, get, set)
	local row = UIStyle.CreateRow(body, { label = label })
	if anchor == nil then
		row:SetPoint("TOPLEFT", 0, 0)
		row:SetPoint("TOPRIGHT", 0, 0)
	else
		row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
		row:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -6)
	end
	local control = UIStyle.CreateSwitch(row, {
		checked = get() == true,
		onChange = function(on)
			set(on)
		end,
	})
	row:AttachControl(control)
	section[key] = control
	return row
end

local function addDropdownRow(section, body, anchor, key, label, width, opts)
	local row = UIStyle.CreateRow(body, { label = label })
	if anchor == nil then
		row:SetPoint("TOPLEFT", 0, 0)
		row:SetPoint("TOPRIGHT", 0, 0)
	else
		row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
		row:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -6)
	end
	local control = UIStyle.CreateDropdown(row, width, opts)
	row:AttachControl(control)
	section[key] = control
	return row
end

--- Re-displays the selected entry after an external change (reset): the
--- template regenerates its label from the checked radio when it can.
local function refreshDropdown(control, key)
	if type(control) ~= "table" then
		return
	end
	if type(control.GenerateMenu) == "function" then
		control:GenerateMenu()
	elseif type(control.SelectKey) == "function" then
		control:SelectKey(key)
	end
end

local function setHintText(text)
	if lastHintText ~= text then
		lastHintText = text
		if window and window.sections and window.sections.camera then
			window.sections.camera.calibrationHint:SetText(text)
		end
	end
end

--- Reads the out-of-combat target distance bracket. Only ever called while
--- the window is shown and out of combat; answers are secret-guarded, and
--- anything unknown or restricted falls back to the guidance text.
local function refreshHint()
	if not window or not window:IsShown() or UIStyle.InCombat() then
		setHintText(GUIDANCE_TEXT)
		return
	end
	local text = GUIDANCE_TEXT
	local existsApi = _G.UnitExists
	local exists = type(existsApi) == "function" and boolAnswer(existsApi("target")) or nil
	if exists == true then
		local interact = _G.CheckInteractDistance
		if type(interact) == "function" then
			local duel = boolAnswer(interact("target", 3))
			if duel == true then
				text = "Target <= 9.9 yd"
			elseif duel == false then
				local trade = boolAnswer(interact("target", 2))
				if trade == true then
					text = "Target 9.9 - 11.1 yd"
				elseif trade == false then
					text = "Target > 11.1 yd"
				end
			end
		end
	end
	setHintText(text)
end

--- Rebinds the placement store after a reset replaced ns.db.windowPlacement
--- (core resets in place but mints a fresh placement table): the table the
--- engine captured at CreateWindow stays canonical and is re-centred.
local function resyncPlacement()
	if not window or not ns.db then
		return
	end
	if window.save ~= ns.db.windowPlacement then
		ns.db.windowPlacement = window.save
		UIStyle.ResetPlacement(window, window.save, DEFAULT_PLACEMENT)
	end
end

--- Pushes current settings into every control. Called on each open and
--- after a reset, so external writes (`/sr reset`, slash radius) show true.
local function syncControls()
	if not window or not ns.db or not ns.charDB then
		return
	end
	local ring = window.sections.ring
	local camera = window.sections.camera
	local appearance = window.sections.appearance
	ring.enabled:SetChecked(ns.db.enabled == true)
	refreshDropdown(ring.visibility, ns.db.visibilityMode)
	ring.radius:Refresh()
	ring.buffer:SetChecked(ns.db.bufferEnabled == true)
	ring.bufferWidth:Refresh()
	ring.ticks:SetChecked(ns.db.ticksEnabled == true)
	camera.pitch:Refresh()
	camera.fovScale:Refresh()
	camera.feetHeight:Refresh()
	camera.mountOffset:Refresh()
	camera.shapeshiftOffset:Refresh()
	refreshDropdown(camera.viewSlot, ns.db.viewSlot)
	refreshDropdown(appearance.primaryColor, ns.db.colorKey)
	refreshDropdown(appearance.bufferColor, ns.db.bufferColorKey)
	appearance.thickness:Refresh()
	appearance.opacity:Refresh()
end

local function buildWindow()
	local save = ns.db.windowPlacement
	local win = UIStyle.CreateWindow(WINDOW_NAME, WINDOW_W, WINDOW_H, "Spread Ring", save, DEFAULT_PLACEMENT, {
		resizable = true,
		minWidth = MIN_W,
		minHeight = MIN_H,
	})
	ns.Window = win

	-- One scroll region for the whole column; the title chrome stays fixed
	-- outside it and PadNav reveals scrolled-to controls automatically.
	local scroll = CreateFrame("ScrollFrame", nil, win.body)
	scroll:SetPoint("TOPLEFT", win.body, "TOPLEFT", 0, 0)
	scroll:SetPoint("BOTTOMRIGHT", win.body, "BOTTOMRIGHT", -26, 0)
	local content = CreateFrame("Frame", nil, scroll)
	scroll:SetScrollChild(content)
	win.scroll = scroll
	win.content = content

	win.sections = {}
	local relayoutSettings
	local function onSectionToggle()
		if relayoutSettings then
			relayoutSettings()
		end
	end

	-- Section 1: Ring & Visibility -------------------------------------
	local ring = UIStyle.CreateSectionBox(content, "Ring & Visibility", { onToggle = onSectionToggle })
	ring:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
	ring:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, 0)
	win.sections.ring = ring
	local anchor = addSwitchRow(ring, ring.body, nil, "enabled", "Ring enabled", function()
		return ns.db.enabled
	end, function(on)
		ns.SetEnabled(on)
		commitSettings()
	end)
	anchor = addDropdownRow(ring, ring.body, anchor, "visibility", "Visibility", 180, {
		choices = VISIBILITY_CHOICES,
		getSelected = function()
			return ns.db.visibilityMode
		end,
		onSelect = function(key)
			setDbField("visibilityMode", key)
		end,
	})
	anchor = addSliderRow(ring, ring.body, anchor, "radius", "Radius", {
		min = 2,
		max = 40,
		step = 0.5,
		half = true,
		format = function(v)
			return string.format("%.1f yd", v)
		end,
		get = function()
			return ns.db.radius
		end,
		set = function(v)
			ns.SetRadius(v)
			commitSettings()
		end,
		onPreview = function(v)
			ns.SetRadius(v)
			commitSettings()
		end,
	})
	anchor = addSwitchRow(ring, ring.body, anchor, "buffer", "Safety buffer", function()
		return ns.db.bufferEnabled
	end, function(on)
		setDbField("bufferEnabled", on)
	end)
	anchor = addSliderRow(ring, ring.body, anchor, "bufferWidth", "Buffer width", {
		min = 0.5,
		max = 5,
		step = 0.5,
		half = true,
		format = function(v)
			return string.format("%.1f yd", v)
		end,
		get = function()
			return ns.db.bufferYards
		end,
		set = function(v)
			setDbField("bufferYards", v)
		end,
		onPreview = function(v)
			setDbField("bufferYards", v)
		end,
	})
	anchor = addSwitchRow(ring, ring.body, anchor, "ticks", "Cardinal ticks", function()
		return ns.db.ticksEnabled
	end, function(on)
		setDbField("ticksEnabled", on)
	end)
	ring:SetBodyHeight(36 * 6 + 6 * 5)

	-- Section 2: Camera Calibration ------------------------------------
	local camera = UIStyle.CreateSectionBox(content, "Camera Calibration", { onToggle = onSectionToggle })
	camera:SetPoint("TOPLEFT", ring, "BOTTOMLEFT", 0, -8)
	camera:SetPoint("TOPRIGHT", ring, "BOTTOMRIGHT", 0, -8)
	win.sections.camera = camera
	anchor = addSliderRow(camera, camera.body, nil, "pitch", "Pitch", {
		min = 10,
		max = 89,
		step = 1,
		half = true,
		format = function(v)
			return string.format("%d deg", math.floor(v + 0.5))
		end,
		get = function()
			return ns.View().pitchDeg
		end,
		set = function(v)
			ns.SetPitch(v)
			commitSettings()
		end,
		onPreview = function(v)
			ns.SetPitch(v)
			commitSettings()
		end,
	})
	anchor = addSliderRow(camera, camera.body, anchor, "fovScale", "FOV scale", {
		min = 0.5,
		max = 2,
		step = 0.02,
		half = true,
		format = function(v)
			return string.format("%.2f", v)
		end,
		get = function()
			return ns.View().fovScale
		end,
		set = function(v)
			ns.SetFovScale(v)
			commitSettings()
		end,
		onPreview = function(v)
			ns.SetFovScale(v)
			commitSettings()
		end,
	})
	anchor = addSliderRow(camera, camera.body, anchor, "feetHeight", "Standing height", {
		min = 0,
		max = 3,
		step = 0.05,
		half = true,
		format = function(v)
			return string.format("%.2f", v)
		end,
		get = function()
			return ns.charDB.feetHeight
		end,
		set = function(v)
			setCharField("feetHeight", v)
		end,
		onPreview = function(v)
			setCharField("feetHeight", v)
		end,
	})
	anchor = addSliderRow(camera, camera.body, anchor, "mountOffset", "Mount offset", {
		min = 0,
		max = 2,
		step = 0.05,
		half = true,
		format = function(v)
			return string.format("%.2f", v)
		end,
		get = function()
			return ns.charDB.mountOffset
		end,
		set = function(v)
			setCharField("mountOffset", v)
		end,
		onPreview = function(v)
			setCharField("mountOffset", v)
		end,
	})
	anchor = addSliderRow(camera, camera.body, anchor, "shapeshiftOffset", "Shapeshift offset", {
		min = -1,
		max = 1,
		step = 0.05,
		half = true,
		format = function(v)
			return string.format("%.2f", v)
		end,
		get = function()
			return ns.charDB.shapeshiftOffset
		end,
		set = function(v)
			setCharField("shapeshiftOffset", v)
		end,
		onPreview = function(v)
			setCharField("shapeshiftOffset", v)
		end,
	})
	anchor = addDropdownRow(camera, camera.body, anchor, "viewSlot", "Camera view slot", 180, {
		choices = SLOT_CHOICES,
		getSelected = function()
			return ns.db.viewSlot
		end,
		onSelect = function(key)
			ns.SelectView(key)
			commitSettings()
		end,
	})
	-- Read-only calibration hint: a flat cell, never a button (D5).
	local hint = UIStyle.CreateCell(camera.body, 360, 36, { text = GUIDANCE_TEXT, role = "small" })
	hint:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
	hint:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -6)
	if hint.text and hint.text.SetTextColor then
		hint.text:SetTextColor(UIStyle.Color("dim"))
	end
	camera.calibrationHint = hint
	anchor = hint

	local viewActions = CreateFrame("Frame", nil, camera.body)
	viewActions:SetHeight(22)
	viewActions:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
	viewActions:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -6)
	camera.saveView = UIStyle.CreateButton(viewActions, "Save Camera View", 150, function()
		local saveView = _G.SaveView
		local slot = ns.db.viewSlot
		if type(saveView) == "function" and type(slot) == "number" and not isSecret(slot) then
			saveView(slot)
		end
	end)
	camera.snapView = UIStyle.CreateButton(viewActions, "Snap View", 100, function()
		ns.SnapView()
	end)
	local resetViewActions = CreateFrame("Frame", nil, camera.body)
	resetViewActions:SetHeight(22)
	resetViewActions:SetPoint("TOPLEFT", viewActions, "BOTTOMLEFT", 0, -6)
	resetViewActions:SetPoint("TOPRIGHT", viewActions, "BOTTOMRIGHT", 0, -6)
	camera.resetView = UIStyle.CreateButton(resetViewActions, "Reset View", 100, function()
		if UIStyle.InCombat() then
			ns.Print("settings cannot be reset in combat.")
			return
		end
		if ns.ResetCurrentView() then
			syncControls()
			commitSettings()
		end
	end)
	UIStyle.BindTooltip(camera.resetView, function(tip)
		tip:AddLine("Reset View")
		tip:AddLine("Restores the game's camera for this slot, with its matching pitch and FOV scale.", 1, 1, 1, true)
		tip:AddLine("Replaces a camera you saved here.", 1, 1, 1, true)
	end)
	UIStyle.ActionRow(viewActions, camera.snapView, { camera.saveView })
	UIStyle.ActionRow(resetViewActions, camera.resetView, {})
	camera:SetBodyHeight(36 * 7 + 6 * 6 + 2 * (22 + 6))

	-- Section 3: Appearance --------------------------------------------
	local appearance = UIStyle.CreateSectionBox(content, "Appearance", { onToggle = onSectionToggle })
	appearance:SetPoint("TOPLEFT", camera, "BOTTOMLEFT", 0, -8)
	appearance:SetPoint("TOPRIGHT", camera, "BOTTOMRIGHT", 0, -8)
	win.sections.appearance = appearance
	anchor = addDropdownRow(appearance, appearance.body, nil, "primaryColor", "Ring colour", 180, {
		choices = COLOR_CHOICES,
		getSelected = function()
			return ns.db.colorKey
		end,
		onSelect = function(key)
			setDbField("colorKey", key)
		end,
	})
	anchor = addDropdownRow(appearance, appearance.body, anchor, "bufferColor", "Buffer colour", 180, {
		choices = COLOR_CHOICES,
		getSelected = function()
			return ns.db.bufferColorKey
		end,
		onSelect = function(key)
			setDbField("bufferColorKey", key)
		end,
	})
	anchor = addSliderRow(appearance, appearance.body, anchor, "thickness", "Stroke thickness", {
		min = 1,
		max = 5,
		step = 0.5,
		half = true,
		format = function(v)
			return string.format("%.1f", v)
		end,
		get = function()
			return ns.db.thickness
		end,
		set = function(v)
			setDbField("thickness", v)
		end,
		onPreview = function(v)
			setDbField("thickness", v)
		end,
	})
	anchor = addSliderRow(appearance, appearance.body, anchor, "opacity", "Opacity", {
		min = 0.15,
		max = 1,
		step = 0.05,
		half = true,
		format = function(v)
			return string.format("%.2f", v)
		end,
		get = function()
			return ns.db.alpha
		end,
		set = function(v)
			setDbField("alpha", v)
		end,
		onPreview = function(v)
			setDbField("alpha", v)
		end,
	})
	local resetActions = CreateFrame("Frame", nil, appearance.body)
	resetActions:SetHeight(22)
	resetActions:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
	resetActions:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -6)
	appearance.resetDefaults = UIStyle.CreateButton(resetActions, "Reset Defaults", 130, function()
		if UIStyle.InCombat() then
			ns.Print("settings cannot be reset in combat.")
			return
		end
		if ns.ResetSettings() then
			resyncPlacement()
			syncControls()
			refreshHint()
			commitSettings()
		end
	end)
	UIStyle.ActionRow(resetActions, appearance.resetDefaults, {})
	appearance:SetBodyHeight(36 * 4 + 6 * 3 + 22 + 6)

	-- Scroll layout: section heights drive the content height; collapsing
	-- a section re-runs this through its onToggle above.
	local function layoutSettings()
		local ringH = (ring.GetHeight and ring:GetHeight()) or 0
		local cameraH = (camera.GetHeight and camera:GetHeight()) or 0
		local appearanceH = (appearance.GetHeight and appearance:GetHeight()) or 0
		return 8 + ringH + 8 + cameraH + 8 + appearanceH + 8
	end
	relayoutSettings = function()
		local fullW = (scroll.GetWidth and scroll:GetWidth()) or 0
		if type(fullW) ~= "number" or fullW <= 0 then
			fullW = MIN_W - 54
		end
		UIStyle.LayoutScrollContent(scroll, fullW, layoutSettings, 14)
	end
	win.settingsScrollRelayout = relayoutSettings
	UIStyle.AttachScrollLine(scroll, win.body, 40)
	if win.body.HookScript then
		win.body:HookScript("OnSizeChanged", relayoutSettings)
	end
	relayoutSettings()

	win.firstControl = ring.enabled
	if PadNav and PadNav.Attach then
		win.padNav = PadNav.Attach(win, {
			start = function()
				return win.firstControl
			end,
		})
	end

	-- Bounded hint poll: a quarter-second accumulator on the shown window
	-- (hidden frames receive no OnUpdate, and refreshHint re-guards).
	win:SetScript("OnUpdate", function(_, elapsed)
		if type(elapsed) ~= "number" or isSecret(elapsed) then
			return
		end
		pollAcc = pollAcc + elapsed
		if pollAcc >= HINT_POLL_SECONDS then
			pollAcc = 0
			refreshHint()
		end
	end)

	window = win
	syncControls()
	refreshHint()
	return win
end

local function toggleWindow()
	if UIStyle.InCombat() then
		ns.Print("settings are unavailable in combat.")
		return
	end
	if not ns.db or not ns.charDB then
		return
	end
	if window and window:IsShown() then
		window:Hide()
		return
	end
	if not window then
		buildWindow()
	end
	resyncPlacement()
	syncControls()
	pollAcc = 0
	refreshHint()
	window:Show()
	if window.settingsScrollRelayout then
		window.settingsScrollRelayout()
	end
	refreshHint()
end

ns.onOpenSettings = toggleWindow

--- The view changed (dropdown or the game's view keys): show its values.
ns.onViewChanged = function()
	if window and window:IsShown() then
		syncControls()
		ns.RefreshRing()
	end
end

ns.On("PLAYER_REGEN_DISABLED", function()
	if window then
		window:Hide()
	end
	setHintText(GUIDANCE_TEXT)
end)

ns.On("PLAYER_TARGET_CHANGED", function()
	refreshHint()
end)
