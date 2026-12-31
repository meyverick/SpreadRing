-- Headless tests for combat-safe slash/keybind controls (design D4) with the
-- full FlareUI engine stack loaded in .toc order. S.chat captures print().
-- Scenario names match specs/spread-ring-interface/spec.md verifiers.

local S = assert(loadfile("tests/stub.lua"))()
assert(loadfile("tests/stub_spreadring.lua"))(S)
S.load(
	"core.lua",
	"style.lua",
	"layout.lua",
	"chrome.lua",
	"controls.lua",
	"rows.lua",
	"padnav.lua",
	"projection.lua",
	"ring.lua"
)
local ns = _G.SpreadRing

S.fire("ADDON_LOADED", "SpreadRing")
assert(type(ns.db) == "table", "controls stack initialises")

local function clearChat()
	S.chat = {}
end

local function combat_slash_and_preset_cycling()
	S.combat = true
	S.zoom = 20
	clearChat()
	SlashCmdList.SPREADRING("8")
	assert(ns.db.radius == 8 and #S.chat == 0, "/sr 8 works in combat with no refusal")
	SlashCmdList.SPREADRING("toggle")
	assert(ns.db.enabled == false, "toggle works in combat")
	ns.Toggle()
	assert(ns.db.enabled == true, "key binding toggle works in combat")
	ns.CycleRadius()
	assert(ns.db.radius == 10, "radius preset cycles 8 -> 10 in combat")
	ns.CyclePitch()
	assert(ns.View().pitchDeg == 50, "pitch preset moves stock 30 -> 50 in combat")
	SlashCmdList.SPREADRING("pitch 60")
	assert(ns.View().pitchDeg == 60, "pitch verb works in combat")
	SlashCmdList.SPREADRING("hide")
	assert(ns.db.enabled == false, "hide works in combat")
	SlashCmdList.SPREADRING("show")
	assert(ns.db.enabled == true, "show works in combat")
	-- Snap is a user action only: recorded once, from the saved slot.
	S.savedViews[ns.db.viewSlot] = 22
	S.zoom = 10
	local viewsBefore = #S.views
	SlashCmdList.SPREADRING("snap")
	assert(#S.views == viewsBefore + 1 and S.views[#S.views] == ns.db.viewSlot, "snap calls SetView once")
	assert(S.zoom == 22, "snap restored the saved zoom")
	ns.Ring.Tick()
	assert(ns.Ring.visible == true, "ring still updates after combat controls")
	S.combat = false
end

local function invalid_radius_rejected()
	ns.ResetSettings()
	ns.SetRadius(12)
	S.combat = true
	clearChat()
	SlashCmdList.SPREADRING("0")
	assert(ns.db.radius == 12, "radius 0 rejected unchanged")
	assert(#S.chat == 1 and S.chat[1]:find("2") and S.chat[1]:find("40"), "one line states the 2..40 bounds")
	clearChat()
	SlashCmdList.SPREADRING("99")
	assert(ns.db.radius == 12, "radius 99 rejected unchanged")
	assert(#S.chat == 1 and S.chat[1]:find("2") and S.chat[1]:find("40"), "one line states the bounds again")
	clearChat()
	SlashCmdList.SPREADRING("pitch 5")
	assert(ns.View().pitchDeg == 30, "pitch 5 rejected unchanged")
	assert(#S.chat == 1 and S.chat[1]:find("10") and S.chat[1]:find("89"), "one line states the pitch bounds")
	S.combat = false
end

local function combat_refuses_settings_and_reset()
	ns.ResetSettings()
	local opened = false
	ns.onOpenSettings = function()
		opened = true
	end
	S.combat = true
	clearChat()
	SlashCmdList.SPREADRING("")
	assert(opened == false, "settings stay closed in combat")
	assert(#S.chat == 1 and S.chat[1]:find("unavailable in combat"), "exactly one refusal line for settings")
	ns.SetRadius(15)
	clearChat()
	SlashCmdList.SPREADRING("reset")
	assert(ns.db.radius == 15, "reset refused in combat")
	assert(#S.chat == 1 and S.chat[1]:find("reset"), "exactly one refusal line for reset")
	-- Out of combat both actions run, and reset preserves table identity.
	local dbBefore, charBefore = _G.SpreadRingDB, _G.SpreadRingCharDB
	S.combat = false
	clearChat()
	SlashCmdList.SPREADRING("")
	assert(opened == true, "settings open out of combat")
	SlashCmdList.SPREADRING("reset")
	assert(ns.db.radius == 10 and ns.View().pitchDeg == 30, "reset restores defaults out of combat")
	assert(
		rawequal(_G.SpreadRingDB, dbBefore) and rawequal(_G.SpreadRingCharDB, charBefore),
		"reset preserves SavedVariables identity"
	)
	assert(
		rawequal(ns.db, dbBefore) and rawequal(ns.charDB, charBefore),
		"namespace tables still are the SavedVariables"
	)
	ns.onOpenSettings = nil
end

combat_slash_and_preset_cycling()
invalid_radius_rejected()
combat_refuses_settings_and_reset()
