-- stub_spreadring.lua -- SpreadRing domain doubles layered on the canonical
-- tests/stub.lua, which stays byte-identical to the adopted template. The
-- core/projection suites predate the canonical stub and rely on three
-- behaviours it does not provide; this narrow helper installs exactly those
-- on the S table the canonical stub returned:
--   local S = assert(loadfile("tests/stub.lua"))()
--   assert(loadfile("tests/stub_spreadring.lua"))(S)
--   S.load("core.lua", "projection.lua")
--
-- 1. UnitRace("player"), driven by S.raceName / S.raceFile / S.raceID so a
--    test can re-seed the per-character feet height per race (and can mint
--    a secret race answer to prove the baseline fallback).
-- 2. A value-carrying S.sealed(value): still registered in the canonical
--    S.secret table, so issecretvalue / canaccessvalue agree with the
--    canonical stub, but the wrapped value rides along like the addon's
--    original stub. Engine code never reads it; the secret guards answer
--    first, exactly as in the client.
-- 3. Target-distance doubles for the calibration hint (window.lua):
--    UnitExists driven by S.hasTarget, CheckInteractDistance driven by
--    S.targetYards (9.9 yd duel at index 3, 11.11 yd trade at index 2,
--    28 yd otherwise), with S.unitExistsCalls / S.interactCalls counting
--    every query so suites can prove nothing is asked in combat or while
--    the window is closed. S.targetSecret mints a sealed false answer.
-- 4. Camera / viewport / stance doubles driven by S fields (S.zoom,
--    S.cameraFov, S.falling, S.mounted, S.form, S.raid; S.screenW/ScreenH
--    are the canonical stub's), saved-view recorders, and S.trapRestricted
--    which swaps the restricted combat APIs for erroring traps so a suite
--    can prove the engine never calls them.

local function install(S)
	assert(type(S) == "table", "stub_spreadring.lua needs the canonical stub table")
	S.raceName = "Human"
	S.raceFile = "Human"
	S.raceID = 1

	_G.UnitRace = function(unit)
		assert(unit == "player")
		return S.raceName, S.raceFile, S.raceID
	end

	S.sealed = function(value)
		local secret = { value = value }
		S.secret[secret] = true
		return secret
	end

	-- Camera, viewport and stance (ring.lua live gather). Combat itself is the
	-- canonical S.combat flag behind InCombatLockdown/UnitAffectingCombat.
	S.zoom = 20
	S.cameraFov = "90.000000"
	S.falling = false
	S.mounted = false
	S.form = 0
	S.raid = false
	S.views = {}
	S.savedViews = {}
	S.trapped = {}

	_G.GetCameraZoom = function()
		return S.zoom
	end
	_G.GetCameraFOVDefaults = function()
		return 90, 50, 90
	end
	if type(_G.C_CVar) ~= "table" then
		_G.C_CVar = {}
	end
	_G.C_CVar.GetCVar = function(name)
		if name == "cameraFov" then
			return S.cameraFov
		end
		if name == "cameraView" then
			return tostring(S.cameraView)
		end
	end
	_G.GetScreenWidth = function()
		return S.screenW
	end
	_G.GetScreenHeight = function()
		return S.screenH
	end
	_G.IsFalling = function()
		return S.falling == true
	end
	_G.IsMounted = function()
		return S.mounted == true
	end
	_G.GetShapeshiftForm = function()
		return S.form or 0
	end
	_G.IsInRaid = function()
		return S.raid == true
	end
	_G.SaveView = function(slot)
		S.savedViews[slot] = S.zoom
	end
	_G.SetView = function(slot)
		S.views[#S.views + 1] = slot
		S.cameraView = tonumber(slot)
		if S.savedViews[slot] ~= nil then
			S.zoom = S.savedViews[slot]
		end
	end
	_G.ResetView = function(slot)
		S.savedViews[slot] = nil
	end
	S.cameraView = 2
	_G.NextView = function()
		S.cameraView = math.min(S.cameraView + 1, 5)
	end
	_G.PrevView = function()
		S.cameraView = math.max(S.cameraView - 1, 1)
	end
	_G.hooksecurefunc = function(name, hook)
		local original = _G[name]
		_G[name] = function(...)
			original(...)
			hook(...)
		end
	end

	-- Target-distance doubles for the calibration hint (window.lua).
	S.hasTarget = false
	S.targetYards = nil
	S.targetSecret = false
	S.unitExistsCalls = 0
	S.interactCalls = 0
	_G.UnitExists = function(unit)
		S.unitExistsCalls = S.unitExistsCalls + 1
		if unit == "target" then
			return S.hasTarget
		end
		return false
	end
	_G.CheckInteractDistance = function(unit, distIndex)
		S.interactCalls = S.interactCalls + 1
		if S.targetSecret then
			return S.sealed(false)
		end
		if unit ~= "target" or type(S.targetYards) ~= "number" then
			return false
		end
		local limit = distIndex == 3 and 9.9 or distIndex == 2 and 11.11 or 28
		return S.targetYards <= limit
	end

	--- Replaces the restricted combat APIs with erroring traps (on=true) or
	--- restores whatever was there (on=false). The engine must never call
	--- them: ring projection may not read positions, ranges or speeds.
	function S.trapRestricted(on)
		local names = { "UnitPosition", "UnitInRange", "GetUnitSpeed", "GetPlayerFacing", "CheckInteractDistance" }
		for _, name in ipairs(names) do
			if on then
				if S.trapped[name] == nil then
					S.trapped[name] = _G[name]
				end
				_G[name] = function()
					error("restricted API touched: " .. name, 2)
				end
			else
				_G[name] = S.trapped[name]
			end
		end
		local item = _G.C_Item
		if type(item) == "table" then
			if on then
				if S.trapped.isItemInRange == nil then
					S.trapped.isItemInRange = item.IsItemInRange
				end
				item.IsItemInRange = function()
					error("restricted API touched: C_Item.IsItemInRange", 2)
				end
			else
				item.IsItemInRange = S.trapped.isItemInRange
			end
		end
	end

	return S
end

-- The chunk installs immediately (the suites call it with the stub table)
-- and returns S, so `assert(loadfile(...))(S)` both installs and yields S.
return install(...)
