-- Headless tests for core.lua: the D1 SavedVariables/settings contract,
-- per-character race seeding, and the dispatch seams for the ring, window,
-- slash command, key bindings and Addon Compartment.

local S = assert(loadfile("tests/stub.lua"))()
assert(loadfile("tests/stub_spreadring.lua"))(S)
S.load("core.lua", "projection.lua")
local ns = _G.SpreadRing

local function initWithRace(raceFile, raceName)
	S.raceFile = raceFile
	S.raceName = raceName or raceFile
	_G.SpreadRingDB = nil
	_G.SpreadRingCharDB = nil
	S.fire("ADDON_LOADED", "SpreadRing")
end

local function defaults_land_on_first_load()
	initWithRace("Human")
	local db, charDB = ns.db, ns.charDB
	assert(type(db) == "table" and type(charDB) == "table", "both SavedVariables initialise")
	assert(db.enabled == true and db.visibilityMode == "always")
	assert(db.radius == 10 and db.pitchDeg == 70 and db.fovScale == 1.0)
	assert(#db.radiusPresets == 5 and db.radiusPresets[3] == 10)
	assert(#db.pitchPresets == 3 and db.pitchPresets[2] == 70)
	assert(db.bufferEnabled == true and db.bufferYards == 1.5 and db.ticksEnabled == true)
	assert(db.thickness == 2.0 and db.alpha == 0.85 and db.airborneAlphaScale == 0.35)
	assert(db.colorKey == "titleYellow" and db.bufferColorKey == "bronze4" and db.viewSlot == 4)
	assert(db.windowPlacement.point == "CENTER")
	assert(charDB.feetHeight == 1.2 and charDB.mountOffset == 0.85 and charDB.shapeshiftOffset == -0.25)
	assert(
		rawequal(_G.SpreadRingDB, db) and rawequal(_G.SpreadRingCharDB, charDB),
		"namespace tables are the SavedVariables"
	)
	-- Defaults are copies: mutating live settings never rewrites the template.
	db.radiusPresets[1] = 99
	assert(ns.DEFAULTS.radiusPresets[1] == 5, "preset defaults are not aliased")
end

local function other_addons_do_not_init()
	_G.SpreadRingDB = nil
	_G.SpreadRingCharDB = nil
	ns.db, ns.charDB = nil, nil
	S.fire("ADDON_LOADED", "SomeOtherAddon")
	assert(ns.db == nil and ns.charDB == nil, "ADDON_LOADED for another addon is ignored")
	S.fire("ADDON_LOADED", "SpreadRing")
	assert(type(ns.db) == "table", "own ADDON_LOADED initialises")
end

local function user_values_survive_and_corruption_repairs()
	_G.SpreadRingDB = {
		radius = 18,
		visibilityMode = "raid",
		viewSlot = 9,
		pitchDeg = "steep",
		fovScale = 99,
		radiusPresets = "junk",
		pitchPresets = { 50, "x" },
		colorKey = "",
		enabled = "yes",
	}
	_G.SpreadRingCharDB = { feetHeight = 2.5, mountOffset = 99, shapeshiftOffset = S.sealed(0) }
	ns.Init()
	local db = ns.db
	assert(db.radius == 18, "saved radius survives")
	assert(db.visibilityMode == "raid", "saved visibility mode survives")
	assert(db.viewSlot == 5, "view slot clamps to 5")
	assert(db.pitchDeg == 70, "corrupt pitch falls back")
	assert(db.fovScale == 2.0, "fovScale clamps to its range")
	assert(#db.radiusPresets == 5 and db.radiusPresets[1] == 5, "corrupt presets fall back")
	assert(db.pitchPresets[2] == 70, "partially corrupt presets fall back as a set")
	assert(db.colorKey == "titleYellow", "empty colour key falls back")
	assert(db.enabled == true, "non-boolean toggle falls back")
	assert(ns.charDB.feetHeight == 2.5, "saved feet height survives")
	assert(ns.charDB.mountOffset == 2.0, "mount offset clamps to 2")
	assert(ns.charDB.shapeshiftOffset == -0.25, "secret offset falls back")
end

local function race_seeding_per_character()
	initWithRace("Tauren")
	assert(ns.charDB.feetHeight == 1.55, "Tauren seed 1.55")
	initWithRace("Gnome")
	assert(ns.charDB.feetHeight == 0.9, "Gnome seed 0.9")
	initWithRace("NightElf", "Night Elf")
	assert(ns.charDB.feetHeight == 1.2, "NightElf seed 1.2")
	-- A secret race answer (UnitRace is secret-when-identity-restricted)
	-- seeds the generic baseline instead of erroring.
	S.raceFile = S.sealed("Tauren")
	_G.SpreadRingCharDB = nil
	ns.Init()
	assert(ns.charDB.feetHeight == 1.2, "secret race falls back to 1.2")
	-- An existing per-character calibration is never reseeded.
	_G.SpreadRingCharDB = { feetHeight = 2.1 }
	ns.Init()
	assert(ns.charDB.feetHeight == 2.1, "saved calibration survives reload")
end

local function dispatch_seams_are_safe_noops_until_assigned()
	initWithRace("Human")
	_G.SpreadRing_OnCompartmentClick()
	ns.OpenSettings()
	-- (reaching here without error is the assertion for the no-op paths)

	-- Settings mutators are core-owned now: bindings and slash verbs write the
	-- sanitised db and bump the revision the ring polls.
	local revision = ns.revision
	SlashCmdList.SPREADRING("8")
	assert(ns.db.radius == 8 and ns.revision > revision, "bare number sets radius and invalidates")
	ns.Toggle()
	assert(ns.db.enabled == false, "Toggle flips the master switch")
	ns.CycleRadius()
	assert(ns.db.radius == 10, "CycleRadius advances 8 -> 10 preset")
	ns.CyclePitch()
	assert(ns.db.pitchDeg == 88, "CyclePitch advances 70 -> 88 preset")
	revision = ns.revision
	assert(ns.SnapView() == true and S.views[#S.views] == ns.db.viewSlot, "SnapView calls SetView with the saved slot")
	assert(ns.revision == revision, "snap does not invalidate ring geometry")
	SlashCmdList.SPREADRING("pitch 60")
	assert(ns.db.pitchDeg == 60, "slash pitch verb sets degrees")
	SlashCmdList.SPREADRING("show")
	assert(ns.db.enabled == true, "slash show re-enables")
	SlashCmdList.SPREADRING("hide")
	assert(ns.db.enabled == false, "slash hide disables")
	SlashCmdList.SPREADRING(nil)
	-- nil message reads as empty: the settings seam (unset here) is a no-op.

	local called = {}
	ns.onOpenSettings = function()
		called.settings = true
	end
	_G.SpreadRing_OnCompartmentClick()
	assert(called.settings, "compartment click reaches the settings seam")
	called.settings = false
	SlashCmdList.SPREADRING("")
	assert(called.settings, "empty slash reaches the settings seam out of combat")
end

local function bindings_and_slash_are_registered()
	assert(_G.SLASH_SPREADRING1 == "/sr" and _G.SLASH_SPREADRING2 == "/spreadring")
	assert(_G.BINDING_HEADER_SPREADRING == "Spread Ring")
	assert(_G.BINDING_NAME_SPREADRING_TOGGLE ~= nil)
	assert(_G.BINDING_NAME_SPREADRING_CYCLE_RADIUS ~= nil)
	assert(_G.BINDING_NAME_SPREADRING_CYCLE_PITCH ~= nil)
	assert(_G.BINDING_NAME_SPREADRING_SNAP_VIEW ~= nil)
	assert(type(_G.SpreadRing_OnCompartmentClick) == "function")
end

local function event_registry_dispatches_in_order()
	initWithRace("Human")
	local seen = {}
	ns.On("PLAYER_REGEN_DISABLED", function()
		seen[#seen + 1] = "first"
	end)
	ns.On("PLAYER_REGEN_DISABLED", function()
		seen[#seen + 1] = "second"
	end)
	S.fire("PLAYER_REGEN_DISABLED")
	assert(seen[1] == "first" and seen[2] == "second", "handlers run in registration order")
	S.fire("PLAYER_REGEN_ENABLED")
	assert(#seen == 2, "unregistered events dispatch to nobody")
end

defaults_land_on_first_load()
other_addons_do_not_init()
user_values_survive_and_corruption_repairs()
race_seeding_per_character()
dispatch_seams_are_safe_noops_until_assigned()
bindings_and_slash_are_registered()
event_registry_dispatches_in_order()
