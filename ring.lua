-- ring.lua -- the HUD ground ring (design D3): one click-through BACKGROUND
-- overlay holding 100 pooled Line regions (64 primary + 32 dashed buffer +
-- 4 cardinal ticks), styled only through UIStyle.FLAT + UIStyle.Color.
--
-- Per frame the tick gathers live camera/viewport/stance inputs into a
-- reused sample table and compares them against the last-applied dirty key.
-- Unchanged inputs return before any projection or widget write: in steady
-- state a frame costs a handful of getter calls and scalar compares, with
-- zero trig, zero allocation and zero endpoint rewrites. A changed key
-- recomputes into preallocated projection buffers and rewrites only the
-- pooled Line endpoints.
--
-- Live inputs are read through _G lookups at tick time (tests drive them via
-- stub fields) and every comparison is secret-guarded first: a secret value
-- reads as "changed", never gets compared, and the projector's own guards
-- then fall back safely instead of erroring mid-combat.

---@class SpreadRingRing
---@field overlay table the SpreadRingOverlay frame (hideable; holds the Lines)
---@field driver table always-shown frame hosting OnUpdate (the overlay hides,
--- and hidden frames receive no OnUpdate, so ticks cannot live on it)
---@field recomputes number diagnostics: dirty recomputes applied so far
---@field writes number diagnostics: Line endpoint writes applied so far
---@field visible boolean visibility result of the last recompute
local ns = _G.SpreadRing
local P = ns.Projection
-- style.lua loads before ring.lua in the .toc and publishes ns.UIStyle, so
-- capturing it here is safe (core.lua cannot do this -- it loads first and
-- resolves ns.UIStyle at execution).
local UIStyle = ns.UIStyle

local PRIMARY_COUNT = 64
local BUFFER_COUNT = 32
local TICK_COUNT = 4

local overlay = CreateFrame("Frame", "SpreadRingOverlay", UIParent)
overlay:SetFrameStrata("BACKGROUND")
overlay:EnableMouse(false)
overlay:SetAllPoints(UIParent)
overlay:Hide()

-- The tick driver: a 1x1, pixel-free, click-through frame that stays shown
-- for the whole session. WoW dispatches OnUpdate only to shown frames, and
-- the overlay above hides itself (disabled, first-person, visibility mode),
-- so OnUpdate must not live on it or the ring could never recover.
local driver = CreateFrame("Frame", "SpreadRingDriver", UIParent)
driver:SetFrameStrata("BACKGROUND")
driver:EnableMouse(false)
driver:SetSize(1, 1)
driver:SetPoint("CENTER", UIParent, "CENTER", 0, 0)

local function makeLines(prefix, count)
	local lines = {}
	local shown = {}
	for i = 1, count do
		local line = overlay:CreateLine(prefix .. i)
		line:SetTexture(UIStyle.FLAT)
		line:SetThickness(2)
		line:Hide()
		lines[i] = line
		shown[i] = false
	end
	return lines, shown
end

local primaryLines, primaryShown = makeLines("SpreadRingLine", PRIMARY_COUNT)
local bufferLines, bufferShown = makeLines("SpreadRingBufferLine", BUFFER_COUNT)
local tickLines, tickShown = makeLines("SpreadRingTick", TICK_COUNT)

-- Preallocated once: thickness application walks this list on change.
local POOLS = { primaryLines, bufferLines, tickLines }

local Ring = {
	overlay = overlay,
	driver = driver,
	primaryLines = primaryLines,
	bufferLines = bufferLines,
	tickLines = tickLines,
	params = { segments = P.SEGMENTS },
	primaryBuffer = P.NewSegmentBuffer(PRIMARY_COUNT),
	bufferBuffer = P.NewSegmentBuffer(BUFFER_COUNT),
	tickBuffer = P.NewSegmentBuffer(TICK_COUNT),
	key = {},
	visible = false,
	alpha = 0,
	recomputes = 0,
	writes = 0,
	lastThickness = nil,
}
ns.Ring = Ring

local sample = {}
local visOpts = {}

local KEY_FIELDS = {
	"revision",
	"zoom",
	"fovDeg",
	"screenW",
	"screenH",
	"uiScale",
	"falling",
	"mounted",
	"form",
	"inCombat",
	"inRaid",
	"enabled",
	"visibilityMode",
	"radius",
	"pitchDeg",
	"fovScale",
	"feetHeight",
	"mountOffset",
	"shapeshiftOffset",
	"bufferEnabled",
	"bufferYards",
	"ticksEnabled",
	"alpha",
	"thickness",
	"colorKey",
	"bufferColorKey",
	"airborneAlphaScale",
}

local function isSecret(value)
	local predicate = _G.issecretvalue
	return type(predicate) == "function" and predicate(value) == true
end

local function sameValue(a, b)
	if isSecret(a) or isSecret(b) then
		return false
	end
	return a == b
end

local function on(value)
	return not isSecret(value) and value == true
end

local function numOr(value, fallback)
	if
		type(value) == "number"
		and not isSecret(value)
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
	then
		return value
	end
	return fallback
end

local function callGlobal(name)
	if type(_G[name]) == "function" then
		return _G[name]()
	end
	return nil
end

local function gatherFovDeg()
	local cvar = _G.C_CVar
	if type(cvar) == "table" and type(cvar.GetCVar) == "function" then
		local raw = cvar.GetCVar("cameraFov")
		if type(raw) == "string" and not isSecret(raw) then
			local parsed = tonumber(raw)
			if parsed then
				return parsed
			end
		end
	end
	local defaults = callGlobal("GetCameraFOVDefaults")
	if type(defaults) == "number" and not isSecret(defaults) then
		return defaults
	end
	return nil
end

local function gatherUiScale()
	local parent = UIParent
	if parent ~= nil and type(parent.GetEffectiveScale) == "function" then
		return parent:GetEffectiveScale()
	end
	return nil
end

-- Fills the reused sample table from live getters + current settings.
-- Runs every tick (cheap getters + compares); projection runs only when the
-- sample differs from the applied key.
local function fillSample()
	local db, charDB = ns.db, ns.charDB
	local zoom = callGlobal("GetCameraZoom")
	local mounted = callGlobal("IsMounted")
	local form = callGlobal("GetShapeshiftForm")
	sample.revision = ns.revision
	sample.zoom = zoom
	sample.fovDeg = gatherFovDeg()
	sample.screenW = callGlobal("GetScreenWidth")
	sample.screenH = callGlobal("GetScreenHeight")
	sample.uiScale = gatherUiScale()
	sample.falling = callGlobal("IsFalling")
	sample.mounted = mounted
	sample.form = form
	sample.inCombat = callGlobal("InCombatLockdown")
	sample.inRaid = callGlobal("IsInRaid")
	sample.enabled = db.enabled
	sample.visibilityMode = db.visibilityMode
	sample.radius = db.radius
	local view = db.views[db.viewSlot]
	sample.pitchDeg = view.pitchDeg
	sample.fovScale = view.fovScale
	-- Pivot height itself is derived in recompute(), not here: sampling stays
	-- getters + raw stance/char inputs, so a stationary tick is compares only.
	sample.feetHeight = charDB.feetHeight
	sample.mountOffset = charDB.mountOffset
	sample.shapeshiftOffset = charDB.shapeshiftOffset
	sample.bufferEnabled = db.bufferEnabled
	sample.bufferYards = db.bufferYards
	sample.ticksEnabled = db.ticksEnabled
	sample.alpha = db.alpha
	sample.thickness = db.thickness
	sample.colorKey = db.colorKey
	sample.bufferColorKey = db.bufferColorKey
	sample.airborneAlphaScale = db.airborneAlphaScale
end

local function applyPool(lines, shown, buffer, count, colorKey, alpha)
	local r, g, b = UIStyle.Color(colorKey, alpha)
	for i = 1, #lines do
		local line = lines[i]
		if i <= count then
			local seg = buffer[i]
			line:SetStartPoint("CENTER", overlay, seg.x1, seg.y1)
			line:SetEndPoint("CENTER", overlay, seg.x2, seg.y2)
			line:SetVertexColor(r, g, b, alpha)
			if shown[i] ~= true then
				line:Show()
				shown[i] = true
			end
			Ring.writes = Ring.writes + 1
		elseif shown[i] == true then
			line:Hide()
			shown[i] = false
		end
	end
end

local function hidePool(lines, shown)
	for i = 1, #lines do
		if shown[i] == true then
			lines[i]:Hide()
			shown[i] = false
		end
	end
end

local function applyThickness(thickness)
	if Ring.lastThickness == thickness then
		return
	end
	Ring.lastThickness = thickness
	for _, pool in ipairs(POOLS) do
		for i = 1, #pool do
			pool[i]:SetThickness(thickness)
		end
	end
end

local function recompute()
	Ring.recomputes = Ring.recomputes + 1
	visOpts.enabled = sample.enabled
	visOpts.visibilityMode = sample.visibilityMode
	visOpts.inCombat = sample.inCombat
	visOpts.inRaid = sample.inRaid
	visOpts.zoom = sample.zoom
	visOpts.falling = sample.falling
	visOpts.airborneAlphaScale = sample.airborneAlphaScale
	local visible = P.Visibility(visOpts)
	Ring.visible = visible
	Ring.alpha = P.EffectiveAlpha(sample.alpha, sample.falling, sample.airborneAlphaScale)
	if not visible then
		overlay:Hide()
		hidePool(primaryLines, primaryShown)
		hidePool(bufferLines, bufferShown)
		hidePool(tickLines, tickShown)
		return
	end
	overlay:Show()
	applyThickness(numOr(sample.thickness, 2))

	local params = Ring.params
	params.radius = sample.radius
	params.zoom = sample.zoom
	params.pitchDeg = sample.pitchDeg
	params.fovDeg = sample.fovDeg
	params.fovScale = sample.fovScale
	params.screenHeight = sample.screenH
	params.pivotHeight = P.PivotHeight(
		ns.charDB.feetHeight,
		sample.mounted,
		ns.charDB.mountOffset,
		sample.form,
		ns.charDB.shapeshiftOffset
	)
	params.dash = false

	local count = P.ProjectRingInto(params, Ring.primaryBuffer)
	applyPool(primaryLines, primaryShown, Ring.primaryBuffer, count, sample.colorKey, Ring.alpha)

	if on(sample.bufferEnabled) then
		params.radius = numOr(sample.radius, 0) + numOr(sample.bufferYards, 0)
		params.dash = true
		local bufferCount = P.ProjectRingInto(params, Ring.bufferBuffer)
		applyPool(bufferLines, bufferShown, Ring.bufferBuffer, bufferCount, sample.bufferColorKey, Ring.alpha * 0.55)
		params.dash = false
		params.radius = sample.radius
	else
		hidePool(bufferLines, bufferShown)
	end

	if on(sample.ticksEnabled) then
		local tickCount = P.ProjectTicksInto(params, Ring.tickBuffer)
		applyPool(tickLines, tickShown, Ring.tickBuffer, tickCount, sample.colorKey, Ring.alpha)
	else
		hidePool(tickLines, tickShown)
	end
end

--- One frame tick. Gathers inputs, compares the dirty key, and recomputes
--- only on change (or when forced). Safe no-op before settings init.
---@param force boolean? recompute even when the key is unchanged
function Ring.Tick(force)
	if not ns.db or not ns.charDB then
		return
	end
	fillSample()
	if force ~= true then
		local unchanged = true
		for i = 1, #KEY_FIELDS do
			local field = KEY_FIELDS[i]
			if not sameValue(sample[field], Ring.key[field]) then
				unchanged = false
				break
			end
		end
		if unchanged then
			return
		end
	end
	for i = 1, #KEY_FIELDS do
		local field = KEY_FIELDS[i]
		Ring.key[field] = sample[field]
	end
	recompute()
end

-- On the driver, never the overlay: hidden frames get no OnUpdate dispatch.
driver:SetScript("OnUpdate", function()
	Ring.Tick()
end)

--- Forces one tick now (next-wave window preview calls this after writing
--- settings + ns.Invalidate(), instead of waiting for the next frame).
function ns.RefreshRing()
	Ring.Tick(true)
end
