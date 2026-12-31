-- projection.lua -- pure 3D pinhole projector for the ground ring (design D2).
-- Zero WoW frame calls and zero widget calls: every function is a pure
-- function of explicit inputs, so the whole module runs headless under
-- luajit. The ring module gathers live camera/viewport/stance values, keeps
-- one reusable params table and one preallocated segment buffer, and calls
-- ProjectRingInto/ProjectTicksInto only when its dirty key changes -- the
-- per-frame path allocates nothing.
--
-- World frame: player feet at the origin, ground plane z = 0 in world terms
-- (here ground points are (gx, gy) = lateral / forward yards on that plane),
-- camera pivot at height h_p above the feet. Screen output is UI units
-- relative to UIParent "CENTER", +x right, +y up (WoW anchor convention).

---@class SpreadRingProjection
---@field NEAR number near-plane depth in yards (0.5)
---@field SEGMENTS number vertices per full ring (64)
---@field FIRST_PERSON_ZOOM number zoom below which the ring hides (2.0)
local P = {}
_G.SpreadRing.Projection = P

P.NEAR = 0.5
P.SEGMENTS = 64
P.FIRST_PERSON_ZOOM = 2.0
P.DEFAULT_FOV_DEG = 90
P.MAX_PIVOT_HEIGHT = 5

--- Standing camera-pivot baselines per race file token (second UnitRace
--- return), from design D1. Unknown or malformed races use the 1.2 default.
P.RACE_FEET_HEIGHT = {
	Gnome = 0.9,
	Dwarf = 0.9,
	Human = 1.2,
	NightElf = 1.2,
	["Night Elf"] = 1.2,
	Undead = 1.2,
	Troll = 1.2,
	Orc = 1.2,
	Tauren = 1.55,
}
P.DEFAULT_FEET_HEIGHT = 1.2

local function isSecret(value)
	local predicate = _G.issecretvalue
	return type(predicate) == "function" and predicate(value) == true
end

local function num(value, fallback)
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

local function truthy(value)
	-- Secrecy first: comparing a secret boolean errors in the client, so the
	-- predicate must run before == is ever evaluated on the value.
	return not isSecret(value) and value == true
end

local function clamp(value, min, max)
	if value < min then
		return min
	end
	if value > max then
		return max
	end
	return value
end

--- Baseline standing pivot height for a race file token (accepts the
--- "Night Elf" spelling too). Anything else -- nil, secret, wrong type,
--- unknown race -- reads as the generic 1.2 baseline.
---@param race string?
---@return number
function P.RaceFeetHeight(race)
	if type(race) ~= "string" or isSecret(race) then
		return P.DEFAULT_FEET_HEIGHT
	end
	return P.RACE_FEET_HEIGHT[race] or P.DEFAULT_FEET_HEIGHT
end

--- Active pivot height: base feet height plus the mount offset while mounted
--- and the shapeshift offset while a form is active, clamped to [0, 5] yards.
--- Non-numeric or secret inputs count as zero offsets, never as an error.
---@param feetHeight number
---@param mounted boolean
---@param mountOffset number
---@param shapeshiftForm number form index, 0 = none
---@param shapeshiftOffset number
---@return number
function P.PivotHeight(feetHeight, mounted, mountOffset, shapeshiftForm, shapeshiftOffset)
	local height = num(feetHeight, 0)
	if truthy(mounted) then
		height = height + num(mountOffset, 0)
	end
	if num(shapeshiftForm, 0) > 0 then
		height = height + num(shapeshiftOffset, 0)
	end
	return clamp(height, 0, P.MAX_PIVOT_HEIGHT)
end

--- Vertical focal length in UI units. WoW locks vertical FOV to the 16:9
--- baseline (Hor+ scaling), so the horizontal half-angle implied by the
--- configured vertical FOV is divided back down by 16/9; fovScale is the
--- user's calibration multiplier on top.
---@param fovDeg number cameraFov in degrees (default 90)
---@param fovScale number calibration multiplier (default 1)
---@param screenHeight number viewport height in UI units
---@return number f_y, or 0 for unusable inputs
function P.FocalY(fovDeg, fovScale, screenHeight)
	local fov = num(fovDeg, P.DEFAULT_FOV_DEG)
	local scale = num(fovScale, 1)
	local height = num(screenHeight, 0)
	if fov <= 0 or fov >= 180 or scale <= 0 or height <= 0 then
		return 0
	end
	local tanHalfV = math.tan(math.rad(fov) * 0.5) / (16 / 9)
	if tanHalfV <= 0 or tanHalfV == math.huge then
		return 0
	end
	return (height * 0.5) / (tanHalfV * scale)
end

--- Whether the ring shows this frame, and the alpha multiplier to apply.
--- Master switch: enabled == false hides in every mode. Modes: "always" and
--- "manual" show whenever enabled (manual = the toggle is the only gate),
--- "combat" also requires combat, "raid" also requires a raid; an unknown
--- mode reads as "always". First-person zoom (< 2 yd) always hides. Falling
--- scales alpha by airborneAlphaScale (default 0.35, clamped [0, 1]).
---@param opts table? {enabled, visibilityMode, inCombat, inRaid, zoom, falling, airborneAlphaScale}
---@return boolean visible
---@return number alphaScale
function P.Visibility(opts)
	if type(opts) ~= "table" or isSecret(opts) then
		opts = {}
	end
	local scale = 1
	if truthy(opts.falling) then
		scale = clamp(num(opts.airborneAlphaScale, 0.35), 0, 1)
	end
	if not isSecret(opts.enabled) and opts.enabled == false then
		return false, scale
	end
	if num(opts.zoom, 15) < P.FIRST_PERSON_ZOOM then
		return false, scale
	end
	local mode = opts.visibilityMode
	if isSecret(mode) or type(mode) ~= "string" then
		mode = "always"
	end
	if mode == "combat" and not truthy(opts.inCombat) then
		return false, scale
	end
	if mode == "raid" and not truthy(opts.inRaid) then
		return false, scale
	end
	return true, scale
end

--- Base alpha with the airborne dim applied, clamped to [0, 1].
---@param alpha number
---@param falling boolean
---@param airborneAlphaScale number
---@return number
function P.EffectiveAlpha(alpha, falling, airborneAlphaScale)
	local base = clamp(num(alpha, 1), 0, 1)
	if truthy(falling) then
		return base * clamp(num(airborneAlphaScale, 0.35), 0, 1)
	end
	return base
end

--- One preallocated segment slot. Buffers of these are built once at setup
--- (NewSegmentBuffer) and rewritten in place by every projection call.
---@return table
local function newSegment()
	return { x1 = 0, y1 = 0, x2 = 0, y2 = 0, z1 = 0, z2 = 0 }
end

---@param count number
---@return table segments array of segment slots
function P.NewSegmentBuffer(count)
	local buffer = {}
	local n = math.floor(num(count, 0))
	for i = 1, n do
		buffer[i] = newSegment()
	end
	return buffer
end

-- Reads and validates the shared params table once per projection call and
-- returns the derived inputs as scalars (no table, so a dirty recompute
-- allocates nothing). First return nil = inputs cannot form a picture.
local function derive(params)
	if type(params) ~= "table" or isSecret(params) then
		return nil
	end
	local radius = num(params.radius, 0)
	local zoom = num(params.zoom, 0)
	local focal = P.FocalY(params.fovDeg, params.fovScale, params.screenHeight)
	if radius <= 0 or zoom <= 0 or focal <= 0 then
		return nil
	end
	local theta = math.rad(num(params.pitchDeg, 70))
	local pivot = clamp(num(params.pivotHeight, 0), 0, P.MAX_PIVOT_HEIGHT)
	local segments = math.floor(num(params.segments, P.SEGMENTS))
	return radius, zoom, focal, math.sin(theta), math.cos(theta), pivot, segments
end

-- Ground point (gx lateral, gy forward) -> camera-space (x, y, z).
local function toCamera(sinTheta, cosTheta, pivot, zoom, gx, gy)
	return gx, gy * sinTheta - pivot * cosTheta, zoom + gy * cosTheta + pivot * sinTheta
end

-- Clips one camera-space segment onto the near plane and projects it into
-- slot `out`. Fully-behind segments write nothing and return false.
local function emitSegment(out, ax, ay, az, bx, by, bz, focal)
	local near = P.NEAR
	if az <= near and bz <= near then
		return false
	end
	if az <= near then
		local t = (near - az) / (bz - az)
		ax = ax + (bx - ax) * t
		ay = ay + (by - ay) * t
		az = near
	end
	if bz <= near then
		local t = (near - az) / (bz - az)
		bx = ax + (bx - ax) * t
		by = ay + (by - ay) * t
		bz = near
	end
	out.x1, out.y1, out.z1 = focal * (ax / az), focal * (ay / az), az
	out.x2, out.y2, out.z2 = focal * (bx / bz), focal * (by / bz), bz
	return true
end

--- Projects one ground point without clipping (feet/bounds probes, tests).
--- Returns screen offsets relative to UIParent "CENTER" plus camera depth.
--- A point exactly on the camera plane returns 0, 0, z.
---@param params table same fields as ProjectRingInto
---@param gx number lateral yards
---@param gy number forward yards
---@param out table? optional {x=, y=} sink, reused by the caller
---@return number sx, number sy, number z
function P.ProjectPoint(params, gx, gy, out)
	local radius, zoom, focal, sinTheta, cosTheta, pivot = derive(params)
	if not radius then
		return 0, 0, 0
	end
	local x, y, z = toCamera(sinTheta, cosTheta, pivot, zoom, num(gx, 0), num(gy, 0))
	local sx, sy
	if z == 0 then
		sx, sy = 0, 0
	else
		sx, sy = focal * (x / z), focal * (y / z)
	end
	if type(out) == "table" then
		out.x, out.y = sx, sy
	end
	return sx, sy, z
end

--- Writes the visible ring segments into a preallocated buffer, compacted
--- into slots 1..count in ring order. Slots are the caller's own tables from
--- NewSegmentBuffer and derived inputs travel as scalars: this call
--- allocates nothing. params.dash keeps only odd-indexed segments (the dashed
--- safety-buffer halo). Returns the emitted count (0 = draw nothing).
---@param params table {radius, zoom, pitchDeg, fovDeg, fovScale, screenHeight, pivotHeight, segments?, dash?}
---@param buffer table preallocated segment slots
---@return number count
function P.ProjectRingInto(params, buffer)
	local radius, zoom, focal, sinTheta, cosTheta, pivot, vertexCount = derive(params)
	if not radius or type(buffer) ~= "table" or isSecret(buffer) then
		return 0
	end
	if vertexCount < 3 then
		return 0
	end
	local capacity = #buffer
	if capacity == 0 then
		return 0
	end
	local dash = truthy(params.dash)
	local count = 0
	local firstX, firstY, firstZ
	local prevX, prevY, prevZ
	for i = 1, vertexCount do
		local phi = 2 * math.pi * (i - 1) / vertexCount
		local x, y, z = toCamera(sinTheta, cosTheta, pivot, zoom, radius * math.cos(phi), radius * math.sin(phi))
		if i == 1 then
			firstX, firstY, firstZ = x, y, z
			prevX, prevY, prevZ = x, y, z
		else
			if count < capacity and (not dash or i % 2 == 0) then
				-- Segment (i-1) -> i keeps the parity of its start vertex:
				-- dash mode emits segments starting at odd vertices, which
				-- are the transitions into even i.
				if emitSegment(buffer[count + 1], prevX, prevY, prevZ, x, y, z, focal) then
					count = count + 1
				end
			end
			prevX, prevY, prevZ = x, y, z
		end
	end
	-- Closing segment: last vertex back to the first (start index N).
	if count < capacity and (not dash or vertexCount % 2 == 1) then
		if emitSegment(buffer[count + 1], prevX, prevY, prevZ, firstX, firstY, firstZ, focal) then
			count = count + 1
		end
	end
	return count
end

--- Projects the four cardinal ticks (radial stubs at phi = 0, pi/2, pi,
--- 3pi/2, from R outward by min(0.8, 0.12R) yards) through the same clipper.
---@param params table same fields as ProjectRingInto
---@param buffer table preallocated segment slots (4 suffice)
---@return number count
function P.ProjectTicksInto(params, buffer)
	local radius, zoom, focal, sinTheta, cosTheta, pivot = derive(params)
	if not radius or type(buffer) ~= "table" or isSecret(buffer) then
		return 0
	end
	local capacity = #buffer
	if capacity == 0 then
		return 0
	end
	local reach = radius + math.min(0.8, radius * 0.12)
	local count = 0
	for k = 0, 3 do
		if count >= capacity then
			break
		end
		local phi = k * math.pi / 2
		local cosPhi, sinPhi = math.cos(phi), math.sin(phi)
		local ax, ay, az = toCamera(sinTheta, cosTheta, pivot, zoom, radius * cosPhi, radius * sinPhi)
		local bx, by, bz = toCamera(sinTheta, cosTheta, pivot, zoom, reach * cosPhi, reach * sinPhi)
		if emitSegment(buffer[count + 1], ax, ay, az, bx, by, bz, focal) then
			count = count + 1
		end
	end
	return count
end

--- Screen bounds of the first `count` emitted segments (nil when empty).
---@param buffer table segment slots
---@param count number
---@return number? minX, number? minY, number? maxX, number? maxY
function P.Bounds(buffer, count)
	if type(buffer) ~= "table" or isSecret(buffer) then
		return nil
	end
	local n = math.floor(num(count, 0))
	if n < 1 or n > #buffer then
		n = math.min(n, #buffer)
	end
	if n < 1 then
		return nil
	end
	local minX, minY = math.huge, math.huge
	local maxX, maxY = -math.huge, -math.huge
	for i = 1, n do
		local seg = buffer[i]
		if seg ~= nil then
			if seg.x1 < minX then
				minX = seg.x1
			end
			if seg.x2 < minX then
				minX = seg.x2
			end
			if seg.y1 < minY then
				minY = seg.y1
			end
			if seg.y2 < minY then
				minY = seg.y2
			end
			if seg.x1 > maxX then
				maxX = seg.x1
			end
			if seg.x2 > maxX then
				maxX = seg.x2
			end
			if seg.y1 > maxY then
				maxY = seg.y1
			end
			if seg.y2 > maxY then
				maxY = seg.y2
			end
		end
	end
	return minX, minY, maxX, maxY
end
