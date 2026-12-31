-- Headless tests for ring.lua (D3 HUD overlay) with the full FlareUI engine
-- stack loaded in .toc order, exactly as the client loads it.
-- Scenario names match specs/spread-ring-projection/spec.md and
-- specs/spread-ring-interface/spec.md verifiers.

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
local Ring = ns.Ring

S.fire("ADDON_LOADED", "SpreadRing")
assert(type(ns.db) == "table" and type(Ring) == "table", "ring stack initialises")

-- Records Line writes by shadowing methods on the pooled line doubles
-- (instance fields win over the stub metatable), without touching ring.lua.
local function recordPool(lines)
	local store = { starts = {}, ends = {}, colors = {}, writes = 0 }
	for i, line in ipairs(lines) do
		line.SetStartPoint = function(_, _, _, x, y)
			store.starts[i] = { x, y }
			store.writes = store.writes + 1
		end
		line.SetEndPoint = function(_, _, _, x, y)
			store.ends[i] = { x, y }
		end
		line.SetVertexColor = function(_, r, g, b, a)
			store.colors[i] = { r, g, b, a }
		end
	end
	return store
end

local primary = recordPool(Ring.primaryLines)
local bufferPool = recordPool(Ring.bufferLines)
local ticks = recordPool(Ring.tickLines)

local function resetWorld()
	S.combat = false
	S.raid = false
	S.falling = false
	S.mounted = false
	S.form = 0
	S.zoom = 20
	S.cameraFov = "90.000000"
	ns.ResetSettings()
	primary.writes = 0
	bufferPool.writes = 0
	ticks.writes = 0
end

local function overlayShown()
	return Ring.overlay:IsShown() == true
end

local function raid_combat_updates_stay_secret_safe()
	resetWorld()
	-- Strict traps: any touch of a restricted combat API errors the suite.
	S.trapRestricted(true)
	S.combat = true
	local function mustNotError(label, fn)
		local ok, err = pcall(fn)
		assert(ok, label .. " errored in combat: " .. tostring(err))
	end
	mustNotError("first tick", function()
		Ring.Tick()
	end)
	assert(Ring.visible == true and Ring.recomputes >= 1)
	mustNotError("slash radius", function()
		SlashCmdList.SPREADRING("8")
	end)
	assert(ns.db.radius == 8)
	mustNotError("slash toggle", function()
		SlashCmdList.SPREADRING("toggle")
	end)
	assert(ns.db.enabled == false)
	mustNotError("slash toggle back", function()
		SlashCmdList.SPREADRING("toggle")
	end)
	mustNotError("preset cycling", function()
		ns.CycleRadius()
		ns.CyclePitch()
	end)
	mustNotError("zoom change tick", function()
		S.zoom = 30
		Ring.Tick()
	end)
	mustNotError("mount tick", function()
		S.mounted = true
		Ring.Tick()
	end)
	S.mounted = false
	-- Every projected endpoint applied in combat is finite.
	for i = 1, 64 do
		local seg = Ring.primaryBuffer[i]
		assert(
			seg.x1 == seg.x1 and seg.y1 == seg.y1 and seg.x2 == seg.x2 and seg.y2 == seg.y2,
			"finite endpoints in combat"
		)
	end
	-- Secret live values never error and never reach a comparison: a sealed
	-- zoom simply recomputes to an empty ring (projector zoom fallback 0).
	local writesBefore = primary.writes
	S.zoom = S.sealed(20)
	mustNotError("secret zoom tick", function()
		Ring.Tick()
	end)
	assert(primary.writes == writesBefore, "secret zoom writes no endpoints")
	S.zoom = S.sealed(20)
	S.falling = S.sealed(true)
	mustNotError("secret stance tick", function()
		Ring.Tick()
	end)
	S.falling = false
	S.zoom = 20
	resetWorld()
	S.trapRestricted(false)
end

local function stationary_camera_skips_recompute()
	resetWorld()
	Ring.Tick(true)
	local recomputes = Ring.recomputes
	local writes = primary.writes + bufferPool.writes + ticks.writes
	assert(writes == 64 + 32 + 4, "first tick writes all 100 pooled segments")
	local firstX, firstY = Ring.primaryBuffer[1].x1, Ring.primaryBuffer[1].y1
	local viewsBefore = #S.views
	Ring.Tick()
	Ring.Tick()
	Ring.Tick()
	assert(Ring.recomputes == recomputes, "unchanged ticks run no projection")
	assert(primary.writes + bufferPool.writes + ticks.writes == writes, "unchanged ticks rewrite no endpoints")
	assert(
		Ring.primaryBuffer[1].x1 == firstX and Ring.primaryBuffer[1].y1 == firstY,
		"buffer untouched while stationary"
	)
	assert(#S.views == viewsBefore, "snap is never called per frame")
	S.zoom = 25
	Ring.Tick()
	assert(Ring.recomputes == recomputes + 1, "zoom change recomputes exactly once")
	ns.SetRadius(12)
	Ring.Tick()
	assert(Ring.recomputes == recomputes + 2, "settings revision recomputes")
end

local function visibility_modes_filter_display()
	resetWorld()
	local function shown(mode, inCombat, inRaid, enabled)
		S.combat = inCombat
		S.raid = inRaid
		ns.db.visibilityMode = mode
		ns.SetEnabled(enabled)
		ns.Invalidate()
		Ring.Tick(true)
		return Ring.visible and overlayShown()
	end
	assert(shown("always", false, false, true) == true, "always shows solo out of combat")
	assert(shown("always", true, false, true) == true, "always shows in combat")
	assert(shown("combat", false, false, true) == false, "combat mode waits for combat")
	assert(shown("combat", true, false, true) == true, "combat mode shows in combat")
	assert(shown("combat", false, true, true) == false, "combat mode does not show for raid alone")
	assert(shown("raid", false, false, true) == false, "raid mode waits for a raid")
	assert(shown("raid", false, true, true) == true, "raid mode shows in raid")
	assert(shown("raid", true, false, true) == false, "raid mode does not show for combat alone")
	assert(shown("manual", false, false, true) == true, "manual follows the toggle alone")
	assert(shown("manual", true, true, true) == true, "manual ignores automatic gates")
	assert(shown("always", true, true, false) == false, "disabled hides in every mode")
	assert(shown("manual", false, false, false) == false, "disabled manual stays hidden")
	ns.SetEnabled(true)
	S.zoom = 1.9
	ns.Invalidate()
	Ring.Tick(true)
	assert(Ring.visible == false, "first-person zoom hides the ring")
	S.zoom = 20
	resetWorld()
end

local function overlay_configuration_and_pools()
	resetWorld()
	assert(Ring.overlay.name == "SpreadRingOverlay", "overlay is named for sim paths")
	assert(Ring.overlay:GetFrameStrata() == "BACKGROUND", "overlay strata is BACKGROUND")
	assert(Ring.overlay.mouseEn == false, "overlay never captures the mouse")
	assert(#Ring.primaryLines == 64 and #Ring.bufferLines == 32 and #Ring.tickLines == 4, "100 pooled Lines")
	assert(rawequal(Ring.primaryLines[1], Ring.primaryLines[1]), "pooled lines are stable objects")
	local firstLine = Ring.primaryLines[1]
	Ring.Tick(true)
	assert(rawequal(Ring.primaryLines[1], firstLine), "pools are not recreated per tick")
	assert(
		primary.starts[1] ~= nil and bufferPool.starts[1] ~= nil and ticks.starts[1] ~= nil,
		"primary, buffer and ticks all draw"
	)
	-- Buffer and ticks can be switched off without touching the primary ring.
	ns.db.bufferEnabled = false
	ns.db.ticksEnabled = false
	ns.Invalidate()
	primary.writes, bufferPool.writes, ticks.writes = 0, 0, 0
	Ring.Tick(true)
	assert(primary.writes == 64 and bufferPool.writes == 0 and ticks.writes == 0, "disabled pools write nothing")
	ns.ResetSettings()
end

local function airborne_alpha_and_mount_shift()
	resetWorld()
	Ring.Tick(true)
	local groundedAlpha = primary.colors[1][4]
	assert(math.abs(groundedAlpha - 0.85) < 1e-9, "grounded alpha is the configured alpha")
	local groundedY = primary.starts[1][2]
	S.falling = true
	Ring.Tick(true)
	assert(math.abs(primary.colors[1][4] - 0.85 * 0.35) < 1e-9, "falling dims to the airborne factor")
	assert(math.abs(Ring.alpha - 0.85 * 0.35) < 1e-9, "ring alpha tracks the dim")
	S.falling = false
	S.mounted = true
	Ring.Tick(true)
	assert(primary.starts[1][2] ~= groundedY, "mounting shifts projected endpoints")
	assert(math.abs(primary.colors[1][4] - 0.85) < 1e-9, "landing and dismounting restores alpha")
	resetWorld()
end

-- Steps OnUpdate exactly the way the client dispatches it: only frames that
-- are currently shown run their handlers. (The stub's S.advance ignores
-- shown state, so the regression filters here instead.)
local function stepShownFrames()
	for _, frame in ipairs(S.frames) do
		if frame.IsShown and frame:IsShown() then
			local handler = frame.GetScript and frame:GetScript("OnUpdate")
			if handler then
				handler(frame, 0.016)
			end
		end
	end
end

local function shown_onupdate_drives_recoverable_lifecycle()
	-- No Ring.Tick / RefreshRing anywhere below: recovery must come purely
	-- from the always-shown driver frame receiving OnUpdate while the
	-- overlay itself is hidden.
	resetWorld()
	assert(Ring.driver:IsShown() == true, "driver frame is shown from load")
	assert(Ring.driver.name == "SpreadRingDriver", "driver is named for sim paths")
	assert(Ring.overlay:IsShown() == false, "overlay starts hidden before the first tick")
	stepShownFrames()
	assert(Ring.visible == true and overlayShown(), "default ring auto-starts on the first shown-frame tick")
	assert(primary.writes > 0, "auto-start wrote endpoints")

	SlashCmdList.SPREADRING("hide")
	stepShownFrames()
	assert(overlayShown() == false and Ring.driver:IsShown() == true, "hide hides the overlay only")
	local writesAtHide = primary.writes
	stepShownFrames()
	assert(primary.writes == writesAtHide, "hidden overlay rewrites nothing while the driver ticks")
	SlashCmdList.SPREADRING("show")
	stepShownFrames()
	assert(overlayShown() == true and Ring.visible == true, "show recovers after hide")

	S.zoom = 1.9
	stepShownFrames()
	assert(overlayShown() == false, "first-person zoom hides via driver ticks")
	S.zoom = 20
	stepShownFrames()
	assert(overlayShown() == true, "zooming back out recovers")

	ns.db.visibilityMode = "combat"
	ns.Invalidate()
	stepShownFrames()
	assert(overlayShown() == false, "combat mode hides out of combat")
	S.combat = true
	stepShownFrames()
	assert(overlayShown() == true, "entering combat shows the combat-mode ring")
	S.combat = false
	stepShownFrames()
	assert(overlayShown() == false, "leaving combat hides it again")

	ns.db.visibilityMode = "raid"
	S.raid = true
	ns.Invalidate()
	stepShownFrames()
	assert(overlayShown() == true, "entering a raid shows the raid-mode ring")
	resetWorld()
end

-- Runs first: its auto-start assertions describe the pristine loaded state.
shown_onupdate_drives_recoverable_lifecycle()
raid_combat_updates_stay_secret_safe()
stationary_camera_skips_recompute()
visibility_modes_filter_display()
overlay_configuration_and_pools()
airborne_alpha_and_mount_shift()
