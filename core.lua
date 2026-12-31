-- core.lua -- the SpreadRing namespace: D1 settings contract (account and
-- per-character SavedVariables), settings mutators with revision-based
-- invalidation, the event registry, and D4 slash routing. The settings
-- window (window.lua) assigns the onOpenSettings seam; the compartment click
-- and an unguarded empty /sr land there. Ring output itself lives in ring.lua,
-- which polls this state per frame through its dirty key.

---@class SpreadRing
---@field db table? account settings (SpreadRingDB) after ADDON_LOADED
---@field charDB table? per-character settings (SpreadRingCharDB) after load
---@field revision number bumped by ns.Invalidate() on every settings write;
--- ring.lua includes it in its dirty key, window.lua bumps it for preview
---@field onOpenSettings fun()? set by window.lua; compartment and empty /sr
local ns = {}
_G.SpreadRing = ns

ns.ADDON = "SpreadRing"
ns.VERSION = "0.2.0"

ns.RADIUS_MIN = 2
ns.RADIUS_MAX = 40
ns.PITCH_MIN = 10
ns.PITCH_MAX = 89
ns.FOV_MIN = 0.5
ns.FOV_MAX = 2.0

local VISIBILITY_MODES = { always = true, combat = true, raid = true, manual = true }

---@class SpreadRingDefaults
ns.DEFAULTS = {
	enabled = true,
	visibilityMode = "always",
	radius = 10,
	radiusPresets = { 5, 8, 10, 12, 15 },
	pitchPresets = { 50, 70, 88 },
	bufferEnabled = true,
	bufferYards = 1.5,
	ticksEnabled = true,
	thickness = 2.0,
	alpha = 0.85,
	airborneAlphaScale = 0.35,
	colorKey = "titleYellow",
	bufferColorKey = "bronze4",
	viewSlot = 4,
	windowPlacement = { point = "CENTER", x = 0, y = 0 },
}

--- Calibration per camera view slot: the pitch of the game's stock camera for
--- that view (what ResetView restores), in degrees looking down. View 1 is
--- first person, where the ring hides itself, so it takes the pitch floor.
ns.VIEW_DEFAULTS = {
	{ pitchDeg = 10, fovScale = 1.0 },
	{ pitchDeg = 10, fovScale = 1.0 },
	{ pitchDeg = 20, fovScale = 1.0 },
	{ pitchDeg = 30, fovScale = 1.0 },
	{ pitchDeg = 10, fovScale = 1.0 },
}

local CHAR_DEFAULTS = {
	mountOffset = 0.85,
	shapeshiftOffset = -0.25,
}

local function isSecret(value)
	local predicate = _G.issecretvalue
	return type(predicate) == "function" and predicate(value) == true
end

local function isNumber(value)
	return type(value) == "number"
		and not isSecret(value)
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
end

local function clampNumber(value, min, max, fallback)
	if not isNumber(value) then
		return fallback
	end
	if value < min then
		return min
	end
	if value > max then
		return max
	end
	return value
end

local function copyList(list)
	local out = {}
	for i = 1, #list do
		out[i] = list[i]
	end
	return out
end

local function copyTable(tbl)
	local out = {}
	for key, value in pairs(tbl) do
		out[key] = value
	end
	return out
end

local function presetList(value, fallback, min, max)
	if type(value) ~= "table" or isSecret(value) or #value == 0 then
		return copyList(fallback)
	end
	local out = {}
	for i = 1, #value do
		if not isNumber(value[i]) then
			return copyList(fallback)
		end
		out[i] = clampNumber(value[i], min, max, fallback[1])
	end
	return out
end

local function boolField(value, fallback)
	if type(value) == "boolean" and not isSecret(value) then
		return value
	end
	return fallback
end

local function stringField(value, fallback)
	if type(value) == "string" and not isSecret(value) and value ~= "" then
		return value
	end
	return fallback
end

--- One calibration record per view slot. 0.1.0 stored a single pitchDeg and
--- fovScale: they move to the selected slot, so an upgrade changes nothing on
--- screen.
local function sanitiseViews(db)
	local stored = db.views
	if type(stored) ~= "table" or isSecret(stored) then
		stored = { [db.viewSlot] = { pitchDeg = db.pitchDeg, fovScale = db.fovScale } }
	end
	for slot, defaults in ipairs(ns.VIEW_DEFAULTS) do
		local view = stored[slot]
		if type(view) ~= "table" or isSecret(view) then
			view = {}
		end
		view.pitchDeg = clampNumber(view.pitchDeg, ns.PITCH_MIN, ns.PITCH_MAX, defaults.pitchDeg)
		view.fovScale = clampNumber(view.fovScale, ns.FOV_MIN, ns.FOV_MAX, defaults.fovScale)
		stored[slot] = view
	end
	db.views = stored
	db.pitchDeg, db.fovScale = nil, nil
end

--- Fills missing keys from the D1 defaults and sanitises every known field:
--- wrong types fall back, numbers clamp to their D1 range. Unknown keys the
--- user (or a later version) stored are kept untouched.
---@param db table
---@return table db
function ns.SanitiseDB(db)
	local defaults = ns.DEFAULTS
	for key, value in pairs(defaults) do
		if db[key] == nil then
			db[key] = type(value) == "table" and copyTable(value) or value
		end
	end
	db.enabled = boolField(db.enabled, defaults.enabled)
	db.visibilityMode = VISIBILITY_MODES[stringField(db.visibilityMode, "")] and db.visibilityMode
		or defaults.visibilityMode
	db.radius = clampNumber(db.radius, ns.RADIUS_MIN, ns.RADIUS_MAX, defaults.radius)
	db.radiusPresets = presetList(db.radiusPresets, defaults.radiusPresets, ns.RADIUS_MIN, ns.RADIUS_MAX)
	db.pitchPresets = presetList(db.pitchPresets, defaults.pitchPresets, ns.PITCH_MIN, ns.PITCH_MAX)
	db.bufferEnabled = boolField(db.bufferEnabled, defaults.bufferEnabled)
	db.bufferYards = clampNumber(db.bufferYards, 0, 5, defaults.bufferYards)
	db.ticksEnabled = boolField(db.ticksEnabled, defaults.ticksEnabled)
	db.thickness = clampNumber(db.thickness, 1, 5, defaults.thickness)
	db.alpha = clampNumber(db.alpha, 0.15, 1.0, defaults.alpha)
	db.airborneAlphaScale = clampNumber(db.airborneAlphaScale, 0, 1, defaults.airborneAlphaScale)
	db.colorKey = stringField(db.colorKey, defaults.colorKey)
	db.bufferColorKey = stringField(db.bufferColorKey, defaults.bufferColorKey)
	db.viewSlot = math.floor(clampNumber(db.viewSlot, 1, 5, defaults.viewSlot))
	sanitiseViews(db)
	if type(db.windowPlacement) ~= "table" or isSecret(db.windowPlacement) then
		db.windowPlacement = copyTable(defaults.windowPlacement)
	end
	return db
end

--- Per-character counterpart: model-height calibration only, seeded from the
--- race baseline at first load and adjustable per character afterwards.
---@param charDB table
---@param defaultFeetHeight number
---@return table charDB
function ns.SanitiseCharDB(charDB, defaultFeetHeight)
	if charDB.feetHeight == nil then
		charDB.feetHeight = defaultFeetHeight
	end
	if charDB.mountOffset == nil then
		charDB.mountOffset = CHAR_DEFAULTS.mountOffset
	end
	if charDB.shapeshiftOffset == nil then
		charDB.shapeshiftOffset = CHAR_DEFAULTS.shapeshiftOffset
	end
	charDB.feetHeight = clampNumber(charDB.feetHeight, 0, 3, defaultFeetHeight)
	charDB.mountOffset = clampNumber(charDB.mountOffset, 0, 2, CHAR_DEFAULTS.mountOffset)
	charDB.shapeshiftOffset = clampNumber(charDB.shapeshiftOffset, -1, 1, CHAR_DEFAULTS.shapeshiftOffset)
	return charDB
end

local function raceFeetHeight()
	local base = 1.2
	local projection = ns.Projection
	if type(projection) ~= "table" or type(projection.RaceFeetHeight) ~= "function" then
		return base
	end
	local unitRace = _G.UnitRace
	if type(unitRace) ~= "function" then
		return base
	end
	-- UnitRace returns (localizedRaceName, englishRaceName, raceID) and is
	-- SecretWhenUnitIdentityRestricted, so a secret or malformed answer
	-- falls back to the generic baseline instead of being compared.
	local _, raceFile = unitRace("player")
	if type(raceFile) ~= "string" or isSecret(raceFile) then
		return base
	end
	return projection.RaceFeetHeight(raceFile)
end

--- Initialises both SavedVariables tables. Safe to call on every ADDON_LOADED:
--- existing user values survive, missing or corrupt ones are repaired.
function ns.Init()
	local db = _G.SpreadRingDB
	if type(db) ~= "table" or isSecret(db) then
		db = {}
		_G.SpreadRingDB = db
	end
	ns.db = ns.SanitiseDB(db)

	local charDB = _G.SpreadRingCharDB
	if type(charDB) ~= "table" or isSecret(charDB) then
		charDB = {}
		_G.SpreadRingCharDB = charDB
	end
	ns.charDB = ns.SanitiseCharDB(charDB, raceFeetHeight())
end

local handlers = {}
local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
	local list = handlers[event]
	if not list then
		return
	end
	for i = 1, #list do
		list[i](...)
	end
end)

--- Adds a handler. Handlers of one event run in the order they were added.
---@param event string
---@param handler fun(...)
function ns.On(event, handler)
	local list = handlers[event]
	if not list then
		list = {}
		handlers[event] = list
		frame:RegisterEvent(event)
	end
	list[#list + 1] = handler
end

ns.On("ADDON_LOADED", function(addonName)
	if addonName == "SpreadRing" then
		ns.Init()
	end
end)

local function dispatch(handler, ...)
	if type(handler) == "function" then
		handler(...)
	end
end

--- Marks every settings-derived ring output stale. Mutators below call this;
--- the settings window calls it after direct db/charDB writes so the ring
--- previews on its next tick (ns.RefreshRing forces that tick immediately).
ns.revision = 0

function ns.Invalidate()
	ns.revision = ns.revision + 1
end

--- One chat line, prefixed. Combat refusals and rejected input land here so
--- each refusal is exactly one English line.
---@param text string
function ns.Print(text)
	print("Spread Ring: " .. text)
end

--- Whether combat locks settings actions right now. Resolved at execution
--- time: core.lua loads before style.lua publishes ns.UIStyle, so the style
--- table cannot be captured at file scope. False when the style layer is
--- absent (headless engine-only suites that never load style.lua).
---@return boolean
local function combatLocked()
	local style = ns.UIStyle
	if type(style) == "table" and type(style.Locked) == "function" then
		return style.Locked() == true
	end
	return false
end

local function trimText(text)
	if type(text) ~= "string" or isSecret(text) then
		return ""
	end
	return (text:gsub("^%s*(.-)%s*$", "%1"))
end

local function firstWord(text)
	return (text:match("^(%S+)") or ""):lower()
end

--- Sets the master ring toggle (combat-safe; the ring reads it per tick).
---@param value boolean
---@return boolean ok
function ns.SetEnabled(value)
	if not ns.db then
		return false
	end
	local on = value == true
	if ns.db.enabled ~= on then
		ns.db.enabled = on
		ns.Invalidate()
	end
	return true
end

--- Flips the master ring toggle. Bound by SPREADRING_TOGGLE; combat-safe.
function ns.Toggle()
	if ns.db then
		ns.SetEnabled(ns.db.enabled ~= true)
	end
end

--- Sets the ring radius in yards when inside 2..40 (combat-safe).
---@param value number
---@return boolean ok
function ns.SetRadius(value)
	if not ns.db or not isNumber(value) or value < ns.RADIUS_MIN or value > ns.RADIUS_MAX then
		return false
	end
	ns.db.radius = value
	ns.Invalidate()
	return true
end

--- The selected view's calibration record ({ pitchDeg, fovScale }).
---@return table?
function ns.View()
	return ns.db and ns.db.views[ns.db.viewSlot]
end

--- Makes `slot` the view whose calibration drives the ring and takes edits.
--- Does not move the camera.
---@param slot number|string
---@return boolean ok
function ns.SelectView(slot)
	if not ns.db or isSecret(slot) then
		return false
	end
	local index = tonumber(slot)
	if not index or not ns.db.views[index] then
		return false
	end
	if ns.db.viewSlot ~= index then
		ns.db.viewSlot = index
		ns.Invalidate()
		if ns.onViewChanged then
			ns.onViewChanged()
		end
	end
	return true
end

--- Sets the selected view's FOV scale when inside 0.5..2 (combat-safe).
---@param value number
---@return boolean ok
function ns.SetFovScale(value)
	if not ns.db or not isNumber(value) or value < ns.FOV_MIN or value > ns.FOV_MAX then
		return false
	end
	ns.View().fovScale = value
	ns.Invalidate()
	return true
end

--- Sets the selected view's pitch in degrees when inside 10..89 (combat-safe).
---@param value number
---@return boolean ok
function ns.SetPitch(value)
	if not ns.db or not isNumber(value) or value < ns.PITCH_MIN or value > ns.PITCH_MAX then
		return false
	end
	ns.View().pitchDeg = value
	ns.Invalidate()
	return true
end

local function cyclePreset(list, current)
	for i = 1, #list do
		if list[i] == current then
			return list[i % #list + 1]
		end
	end
	return list[1]
end

--- Advances to the next radius preset (combat-safe).
function ns.CycleRadius()
	if ns.db then
		ns.db.radius = cyclePreset(ns.db.radiusPresets, ns.db.radius)
		ns.Invalidate()
	end
end

--- Advances to the next pitch preset (combat-safe).
function ns.CyclePitch()
	if ns.db then
		local view = ns.View()
		view.pitchDeg = cyclePreset(ns.db.pitchPresets, view.pitchDeg)
		ns.Invalidate()
	end
end

--- Snaps the camera to the saved view slot. Only ever called from user
--- actions (key binding, slash command, window button) -- never per frame.
---@return boolean ok
function ns.SnapView()
	if not ns.db then
		return false
	end
	local setView = _G.SetView
	if type(setView) ~= "function" then
		return false
	end
	setView(ns.db.viewSlot)
	return true
end

--- Puts the selected view back to stock: the game's camera for that slot (this
--- replaces a camera saved there) and the matching calibration. Moves the
--- camera to it, so ring and camera agree. Other slots are untouched.
---@return boolean ok
function ns.ResetCurrentView()
	if not ns.db then
		return false
	end
	local slot = ns.db.viewSlot
	ns.db.views[slot] = copyTable(ns.VIEW_DEFAULTS[slot])
	if type(_G.ResetView) == "function" then
		_G.ResetView(slot)
		ns.SnapView()
	end
	ns.Invalidate()
	return true
end

-- Follow the game's own view keys, so the ring uses the calibration of the
-- view on screen. Next/Previous take no argument; the cameraView CVar holds
-- the view they landed on.
if type(_G.hooksecurefunc) == "function" then
	if type(_G.SetView) == "function" then
		_G.hooksecurefunc("SetView", function(slot)
			ns.SelectView(slot)
		end)
	end
	local function followCVar()
		local cvars = _G.C_CVar
		if cvars and cvars.GetCVar then
			ns.SelectView(cvars.GetCVar("cameraView"))
		end
	end
	for _, name in ipairs({ "NextView", "PrevView" }) do
		if type(_G[name]) == "function" then
			_G.hooksecurefunc(name, followCVar)
		end
	end
end

--- Restores every setting to its D1 default, character calibration included,
--- in place: the SavedVariables table identities survive the reset. Caller
--- owns the combat guard (the slash routing layer refuses in combat).
---@return boolean ok
function ns.ResetSettings()
	if not ns.db or not ns.charDB then
		return false
	end
	for key in pairs(ns.db) do
		ns.db[key] = nil
	end
	ns.SanitiseDB(ns.db)
	for key in pairs(ns.charDB) do
		ns.charDB[key] = nil
	end
	ns.SanitiseCharDB(ns.charDB, raceFeetHeight())
	ns.Invalidate()
	return true
end

--- Opens or toggles the settings window via the window module's seam. The
--- window owns its own combat backstop; the slash routing layer refuses
--- earlier with one chat line (see SlashCmdList below).
function ns.OpenSettings()
	dispatch(ns.onOpenSettings)
end

--- Routes one slash command (already trimmed by the caller when coming from
--- SlashCmdList). Combat-safe verbs act immediately in raid combat. The two
--- guarded verbs -- empty (open settings) and reset -- are refused by the
--- SlashCmdList routing layer before this runs; direct callers must guard
--- them the same way (the compartment path is backstopped by the window).
---@param text string
function ns.HandleSlash(text)
	local trimmed = trimText(text)
	if trimmed == "" then
		ns.OpenSettings()
		return
	end
	local verb = firstWord(trimmed)
	local rest = trimText(trimmed:sub(#verb + 1))
	if verb == "toggle" then
		ns.Toggle()
	elseif verb == "show" then
		ns.SetEnabled(true)
	elseif verb == "hide" then
		ns.SetEnabled(false)
	elseif verb == "snap" then
		ns.SnapView()
	elseif verb == "reset" then
		ns.ResetSettings()
	elseif verb == "pitch" then
		local degrees = tonumber(rest)
		if not (degrees and ns.SetPitch(degrees)) then
			ns.Print("pitch must be a number between 10 and 89 degrees.")
		end
	else
		local yards = tonumber(trimmed)
		if yards and ns.SetRadius(yards) then
			return
		end
		if yards then
			ns.Print("radius must be between 2 and 40 yards.")
		else
			ns.Print("usage: /sr [toggle | show | hide | radius | pitch degrees | snap | reset]")
		end
	end
end

_G.SpreadRing_OnCompartmentClick = function()
	ns.OpenSettings()
end

_G.BINDING_HEADER_SPREADRING = "Spread Ring"
_G.BINDING_NAME_SPREADRING_TOGGLE = "Show or hide the spread ring"
_G.BINDING_NAME_SPREADRING_CYCLE_RADIUS = "Cycle spread radius preset"
_G.BINDING_NAME_SPREADRING_CYCLE_PITCH = "Cycle camera pitch preset"
_G.BINDING_NAME_SPREADRING_SNAP_VIEW = "Snap camera to saved view"

_G.SLASH_SPREADRING1 = "/sr"
_G.SLASH_SPREADRING2 = "/spreadring"
-- Routing layer: only the two restricted actions (open settings, reset) consult
-- the combat lock, and only here -- toggle/show/hide/radius/pitch/snap never
-- evaluate it, so they stay live in raid combat. A refusal is one chat line.
SlashCmdList.SPREADRING = function(message)
	local text = trimText(message)
	local verb = firstWord(text)
	if text == "" and combatLocked() then
		ns.Print("settings are unavailable in combat.")
		return
	end
	if verb == "reset" and combatLocked() then
		ns.Print("settings cannot be reset in combat.")
		return
	end
	ns.HandleSlash(text)
end
