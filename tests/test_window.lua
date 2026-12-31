-- Headless tests for window.lua (design D5 settings/calibration window)
-- with the full FlareUI engine stack loaded in .toc order. S.chat captures
-- print(); the target hint is driven by the stub_spreadring doubles
-- (S.hasTarget / S.targetYards / S.targetSecret). Scenario names match
-- specs/spread-ring-interface/spec.md verifiers.

local S = assert(loadfile("tests/stub.lua"))()
assert(loadfile("tests/stub_spreadring.lua"))(S)

local FILES = {
	"core.lua",
	"style.lua",
	"layout.lua",
	"chrome.lua",
	"controls.lua",
	"rows.lua",
	"padnav.lua",
	"projection.lua",
	"ring.lua",
	"window.lua",
}
S.load(unpack(FILES))
S.fire("ADDON_LOADED", "SpreadRing")
assert(type(_G.SpreadRing.db) == "table", "window stack initialises")

local GUIDANCE = "Target a player out of combat to calibrate"

local function approx(a, b)
	return math.abs(a - b) < 1e-6
end

local function resetWorld(ns)
	S.combat = false
	S.hasTarget = false
	S.targetYards = nil
	S.targetSecret = false
	S.zoom = 20
	S.chat = {}
	if ns.Window then
		ns.Window:Hide()
	end
	ns.ResetSettings()
end

local function openWindow(ns)
	SlashCmdList.SPREADRING("")
	assert(ns.Window and ns.Window:IsShown(), "settings window opens out of combat")
	return ns.Window
end

local function hintText(win)
	return win.sections.camera.calibrationHint.text:GetText()
end

-- Shadows pooled Line methods (instance fields win over the stub
-- metatable) so a test can observe the ring-facing effect of a settings
-- write on the same frame: endpoints, vertex colour/alpha, thickness.
local function recordPool(lines)
	local store = { starts = {}, ends = {}, colors = {}, thickness = {}, writes = 0 }
	for i, line in ipairs(lines) do
		line.SetStartPoint = function(_, _, _, x, y)
			store.starts[i] = { x = x, y = y }
			store.writes = store.writes + 1
		end
		line.SetEndPoint = function(_, _, _, x, y)
			store.ends[i] = { x = x, y = y }
		end
		line.SetVertexColor = function(_, r, g, b, a)
			store.colors[i] = { r, g, b, a }
		end
		line.SetThickness = function(_, v)
			store.thickness[i] = v
		end
	end
	return store
end

local function startMoved(store, index, before)
	local now = store.starts[index]
	return now ~= nil and before ~= nil and (now.x ~= before.x or now.y ~= before.y)
end

local function settings_persist_across_reload()
	local ns = _G.SpreadRing
	resetWorld(ns)
	-- Visibility stays Always (ring visible out of combat) while the
	-- geometry/colour/width writes below are checked against the live
	-- ring on the same frame each control commits.
	local primary = recordPool(ns.Ring.primaryLines)
	local bufferPool = recordPool(ns.Ring.bufferLines)
	local win = openWindow(ns)
	local sec = win.sections
	ns.RefreshRing()
	assert(ns.Ring.overlay:IsShown(), "ring visible behind the window at defaults")
	local startBefore = primary.starts[1]
	local bufferStartBefore = bufferPool.starts[1]
	assert(startBefore ~= nil and bufferStartBefore ~= nil, "baseline ring endpoints recorded")

	sec.ring.radius.slider.padCycle(16)
	assert(ns.db.radius == 18, "radius slider commits 10 -> 18 yards")
	assert(startMoved(primary, 1, startBefore), "radius write moves the primary ring same-frame")
	sec.camera.pitch.slider.padCycle(-12)
	assert(ns.View().pitchDeg == 18, "pitch slider commits 30 -> 18 degrees")
	local pitchStart = primary.starts[1]
	assert(startMoved(primary, 1, startBefore), "pitch write keeps endpoints finite and moved")
	assert(pitchStart.x == pitchStart.x and pitchStart.y == pitchStart.y, "pitched endpoints stay finite")
	sec.ring.bufferWidth.slider.padCycle(2)
	assert(approx(ns.db.bufferYards, 2.5), "buffer width slider commits 1.5 -> 2.5 yards")
	assert(startMoved(bufferPool, 1, bufferStartBefore), "buffer width write moves the buffer ring same-frame")
	sec.appearance.thickness.slider.padCycle(2)
	assert(approx(ns.db.thickness, 3), "thickness slider commits 2.0 -> 3.0")
	assert(primary.thickness[1] == 3 and bufferPool.thickness[1] == 3, "thickness write reaches the pooled lines")
	sec.appearance.opacity.slider.padCycle(-7)
	assert(approx(ns.db.alpha, 0.5), "opacity slider commits 0.85 -> 0.50")
	assert(approx(primary.colors[1][4], 0.5) and approx(ns.Ring.alpha, 0.5), "opacity write previews in ring alpha")
	sec.appearance.primaryColor.padCycle(1)
	assert(ns.db.colorKey == "goldOn", "primary colour dropdown steps to goldOn")
	local er, eg, eb = ns.UIStyle.Color("goldOn", ns.db.alpha)
	assert(
		approx(primary.colors[1][1], er) and approx(primary.colors[1][2], eg) and approx(primary.colors[1][3], eb),
		"colour write previews as the goldOn vertex colour"
	)
	sec.camera.feetHeight.slider.padCycle(8)
	assert(approx(ns.charDB.feetHeight, 1.6), "standing height slider commits per-character")
	sec.camera.viewSlot.padCycle(-1)
	assert(ns.db.viewSlot == 3, "view slot dropdown steps 4 -> 3")
	sec.ring.visibility.padCycle(1)
	assert(ns.db.visibilityMode == "combat", "visibility dropdown steps always -> combat")
	-- Save/Snap act only from the buttons.
	S.zoom = 24
	sec.camera.saveView:Click("LeftButton")
	assert(S.savedViews[3] == 24, "Save Camera View records the slot on click")
	S.zoom = 10
	sec.camera.snapView:Click("LeftButton")
	assert(S.zoom == 24, "Snap View restores the saved zoom")

	-- Simulate /reload: the SavedVariables tables survive, every module
	-- reloads in .toc order, and ADDON_LOADED re-sanitises in place.
	local dbTable, charTable = _G.SpreadRingDB, _G.SpreadRingCharDB
	S.load(unpack(FILES))
	_G.SpreadRingDB, _G.SpreadRingCharDB = dbTable, charTable
	local ns2 = _G.SpreadRing
	S.fire("ADDON_LOADED", "SpreadRing")
	assert(rawequal(ns2.db, dbTable) and rawequal(ns2.charDB, charTable), "reload keeps the same SavedVariables tables")
	assert(ns2.db.radius == 18 and ns2.db.visibilityMode == "combat", "account settings persist across reload")
	assert(ns2.db.views[4].pitchDeg == 18, "pitch persists on its own view across reload")
	assert(approx(ns2.db.bufferYards, 2.5), "buffer width persists across reload")
	assert(approx(ns2.db.thickness, 3) and approx(ns2.db.alpha, 0.5), "thickness and opacity persist across reload")
	assert(approx(ns2.charDB.feetHeight, 1.6), "per-character height persists across reload")
	assert(ns2.db.colorKey == "goldOn" and ns2.db.viewSlot == 3, "colour and slot persist across reload")

	local win2 = openWindow(ns2)
	local sec2 = win2.sections
	assert(sec2.ring.radius.slider:GetValue() == 18, "reloaded window shows the saved radius")
	assert(sec2.camera.pitch.slider:GetValue() == 20, "reloaded window shows the selected view's pitch")
	assert(approx(sec2.ring.bufferWidth.slider:GetValue(), 2.5), "reloaded window shows the saved buffer width")
	assert(approx(sec2.appearance.thickness.slider:GetValue(), 3), "reloaded window shows the saved thickness")
	assert(approx(sec2.appearance.opacity.slider:GetValue(), 0.5), "reloaded window shows the saved opacity")
	assert(approx(sec2.camera.feetHeight.slider:GetValue(), 1.6), "reloaded window shows the saved height")
	assert(sec2.ring.enabled:GetChecked() == true, "reloaded window shows the saved toggle")
	-- Attach recorders before stepping visibility back to Always: that
	-- step's same-frame tick applies the persisted thickness to the lines.
	local primary2 = recordPool(ns2.Ring.primaryLines)
	local buffer2 = recordPool(ns2.Ring.bufferLines)
	-- Dropdown selections read back through their stepping index.
	sec2.appearance.primaryColor.padCycle(1)
	assert(ns2.db.colorKey == "infoBlue", "reloaded colour selection steps goldOn -> infoBlue")
	sec2.ring.visibility.padCycle(1)
	assert(ns2.db.visibilityMode == "raid", "reloaded visibility steps combat -> raid")
	sec2.ring.visibility.padCycle(-2)
	assert(ns2.db.visibilityMode == "always", "visibility steps back to always")
	-- The reloaded ring itself carries the persisted geometry/width/alpha.
	ns2.RefreshRing()
	assert(ns2.Ring.overlay:IsShown(), "reloaded ring visible in always mode")
	assert(primary2.thickness[1] == 3 and buffer2.thickness[1] == 3, "reloaded lines carry the saved thickness")
	assert(approx(primary2.colors[1][4], 0.5), "reloaded lines carry the saved opacity")
	assert(buffer2.starts[1] ~= nil, "reloaded buffer ring drawn at the saved width")

	-- Reset Defaults resyncs controls to the D1 defaults.
	win2.sections.appearance.resetDefaults:Click("LeftButton")
	assert(ns2.db.radius == 10 and ns2.View().pitchDeg == 30 and ns2.db.viewSlot == 4, "reset restores defaults")
	assert(approx(ns2.charDB.feetHeight, 1.2), "reset restores the race-seeded height")
	assert(win2.sections.ring.radius.slider:GetValue() == 10, "reset resyncs the radius control")
	assert(win2.sections.camera.pitch.slider:GetValue() == 30, "reset resyncs the pitch control")
	assert(approx(win2.sections.appearance.thickness.slider:GetValue(), 2), "reset resyncs the thickness control")
	win2:Hide()
end

local function window_shows_and_resets_the_selected_view()
	local ns = _G.SpreadRing
	resetWorld(ns)
	local win = openWindow(ns)
	local camera = win.sections.camera
	camera.pitch.slider.padCycle(20)
	camera.fovScale.slider.padCycle(5)
	assert(ns.View().pitchDeg == 50 and approx(ns.View().fovScale, 1.1))

	camera.viewSlot.padCycle(-1)
	assert(camera.pitch.slider:GetValue() == 20, "dropdown shows view 3's pitch")
	assert(approx(camera.fovScale.slider:GetValue(), 1), "dropdown shows view 3's FOV scale")
	assert(ns.db.views[4].pitchDeg == 50, "switching views writes nothing to the old one")

	_G.SetView(4)
	assert(camera.pitch.slider:GetValue() == 50, "the game's view key refreshes the open window")

	camera.resetView:Click("LeftButton")
	assert(camera.pitch.slider:GetValue() == 30 and approx(camera.fovScale.slider:GetValue(), 1), "Reset View")
	assert(ns.db.views[3].pitchDeg == 20 and ns.db.viewSlot == 4, "only the selected view resets")

	S.combat = true
	ns.View().pitchDeg = 60
	camera.resetView:Click("LeftButton")
	assert(ns.View().pitchDeg == 60, "Reset View refuses in combat")
	S.combat = false
	win:Hide()
end

local function calibration_hint_tracks_target_distance()
	local ns = _G.SpreadRing
	resetWorld(ns)
	local win = openWindow(ns)
	assert(hintText(win) == GUIDANCE, "no target shows the calibration guidance")

	-- While closed, nothing is queried at all.
	win:Hide()
	local interactBefore, existsBefore = S.interactCalls, S.unitExistsCalls
	S.hasTarget = true
	S.targetYards = 5
	S.advance(0.5)
	assert(
		S.interactCalls == interactBefore and S.unitExistsCalls == existsBefore,
		"closed window never polls the target"
	)
	win:Show()

	S.hasTarget = false
	S.targetYards = nil
	S.advance(0.3)
	assert(hintText(win) == GUIDANCE, "clearing the target restores guidance")

	-- Target-selection changes answer immediately...
	S.hasTarget = true
	S.targetYards = 25
	S.fire("PLAYER_TARGET_CHANGED")
	assert(hintText(win) == "Target > 11.1 yd", "far target shows the beyond-trade bracket")
	-- ...and range changes answer on the bounded poll, no event needed.
	S.targetYards = 10.5
	S.advance(0.3)
	assert(hintText(win) == "Target 9.9 - 11.1 yd", "poll catches the trade bracket")
	S.targetYards = 5
	S.advance(0.3)
	assert(hintText(win) == "Target <= 9.9 yd", "poll catches the duel bracket")
	S.targetYards = 11.11
	S.advance(0.3)
	assert(hintText(win) == "Target 9.9 - 11.1 yd", "11.11 yd is the inclusive trade edge")

	-- Secret answers never error and read as unknown guidance.
	S.hasTarget = S.sealed(true)
	S.targetYards = 5
	local interactBeforeSecret = S.interactCalls
	S.advance(0.3)
	assert(hintText(win) == GUIDANCE, "secret UnitExists reads as guidance")
	assert(S.interactCalls == interactBeforeSecret, "secret existence never reaches the distance query")
	S.hasTarget = true
	S.targetSecret = true
	S.advance(0.3)
	assert(hintText(win) == GUIDANCE, "secret distance reads as guidance")
	S.targetSecret = false
	S.hasTarget = false

	-- Combat: hint clears, window hides, and polling stops querying.
	S.hasTarget = true
	S.targetYards = 5
	S.advance(0.3)
	assert(hintText(win) == "Target <= 9.9 yd", "bracket live before combat")
	S.combat = true
	S.fire("PLAYER_REGEN_DISABLED")
	assert(not win:IsShown(), "combat hides the settings window")
	assert(hintText(win) == GUIDANCE, "combat clears the hint")
	local interactAtCombat = S.interactCalls
	S.advance(0.5)
	assert(S.interactCalls == interactAtCombat, "no target queries in combat")
	S.combat = false
	S.fire("PLAYER_REGEN_ENABLED")
end

local function combat_closes_settings_keeps_ring()
	local ns = _G.SpreadRing
	resetWorld(ns)
	local win = openWindow(ns)
	ns.RefreshRing()
	assert(ns.Ring.overlay:IsShown(), "ring visible behind the open window")
	local recomputes = ns.Ring.recomputes
	S.zoom = 30
	S.advance(0.05)
	assert(ns.Ring.recomputes > recomputes, "zoom change recomputes the ring")

	-- Strict traps: any restricted API touch errors; the hint must not
	-- query CheckInteractDistance once combat starts.
	S.combat = true
	S.trapRestricted(true)
	local ok, err = pcall(function()
		S.fire("PLAYER_REGEN_DISABLED")
	end)
	assert(ok, "combat entry errored: " .. tostring(err))
	assert(not win:IsShown(), "window hides on combat entry")
	assert(hintText(win) == GUIDANCE, "hint cleared on combat entry")
	local recomputesAtCombat = ns.Ring.recomputes
	S.zoom = 14
	local okTick, errTick = pcall(function()
		S.advance(0.05)
	end)
	assert(okTick, "combat ticks errored: " .. tostring(errTick))
	assert(ns.Ring.recomputes > recomputesAtCombat, "ring keeps resizing in combat")
	assert(ns.Ring.overlay:IsShown(), "ring stays visible in combat")
	SlashCmdList.SPREADRING("8")
	assert(ns.Ring.overlay:IsShown() and ns.db.radius == 8, "combat slash still drives the live ring")
	S.trapRestricted(false)
	S.combat = false
	S.fire("PLAYER_REGEN_ENABLED")
end

local function combat_refuses_settings_open()
	local ns = _G.SpreadRing
	resetWorld(ns)
	local win = openWindow(ns)
	win:Hide()

	S.combat = true
	-- Compartment path: the window seam itself refuses, exactly one line.
	S.chat = {}
	_G.SpreadRing_OnCompartmentClick()
	assert(not win:IsShown(), "compartment cannot open settings in combat")
	assert(#S.chat == 1 and S.chat[1]:find("unavailable in combat"), "exactly one refusal line")
	-- Empty slash path: core routing refuses first; no duplicate line.
	S.chat = {}
	SlashCmdList.SPREADRING("")
	assert(not win:IsShown(), "empty slash cannot open settings in combat")
	assert(#S.chat == 1, "slash refusal is a single line, never doubled")
	-- Direct seam call agrees.
	S.chat = {}
	ns.OpenSettings()
	assert(not win:IsShown() and #S.chat == 1, "direct seam refuses with one line")

	S.combat = false
	S.chat = {}
	_G.SpreadRing_OnCompartmentClick()
	assert(win:IsShown() and #S.chat == 0, "compartment opens settings out of combat")
	_G.SpreadRing_OnCompartmentClick()
	assert(not win:IsShown(), "compartment toggles settings closed")
end

window_shows_and_resets_the_selected_view()
settings_persist_across_reload()
calibration_hint_tracks_target_distance()
combat_closes_settings_keeps_ring()
combat_refuses_settings_open()
