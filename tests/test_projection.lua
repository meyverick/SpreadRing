-- Headless tests for projection.lua (pure pinhole projector, design D2).
-- Scenario names match specs/spread-ring-projection/spec.md verifiers.

local S = assert(loadfile("tests/stub.lua"))()
assert(loadfile("tests/stub_spreadring.lua"))(S)
S.load("core.lua", "projection.lua")
local P = _G.SpreadRing.Projection

local function approx(a, b, tolerance)
	return math.abs(a - b) <= (tolerance or 1e-9)
end

local function params(overrides)
	local base = {
		radius = 10,
		zoom = 20,
		pitchDeg = 70,
		fovDeg = 90,
		fovScale = 1,
		screenHeight = 1080,
		pivotHeight = 1.2,
	}
	for key, value in pairs(overrides or {}) do
		base[key] = value
	end
	return base
end

local function ring(overrides, capacity)
	local buffer = P.NewSegmentBuffer(capacity or 64)
	local count = P.ProjectRingInto(params(overrides), buffer)
	return buffer, count
end

local function widthOf(buffer, count)
	local minX, _, maxX = P.Bounds(buffer, count)
	return maxX - minX
end

local function zoom_out_shrinks_ring()
	local previous
	for _, zoom in ipairs({ 15, 20, 25, 30 }) do
		local buffer, count = ring({ zoom = zoom })
		assert(count == 64, "unclipped ring emits every segment")
		local minX, minY, maxX, maxY = P.Bounds(buffer, count)
		if previous then
			assert(maxX - minX < previous.width, "zoom out shrinks width monotonically")
			assert(maxY - minY < previous.height, "zoom out shrinks height monotonically")
		end
		-- The ring is symmetric about the vertical centre line at any pitch.
		assert(approx(minX + maxX, 0, 1e-6), "ring stays centred horizontally")
		previous = { width = maxX - minX, height = maxY - minY }
	end
end

local function radius_scales_width_linearly()
	-- Actual emitted cardinal chord: segment 1 starts at the phi=0 vertex and
	-- segment 33 (of 64) starts at phi=pi. Both sit at depth D + h_p*sin(theta),
	-- so this chord (not the full bounding box) is exactly linear in R.
	local function emittedChord(radius)
		local p = params({ radius = radius, zoom = 25, pitchDeg = 45, pivotHeight = 1.2 })
		local buffer = P.NewSegmentBuffer(64)
		local count = P.ProjectRingInto(p, buffer)
		assert(count == 64, "cardinal chord ring is unclipped")
		local phi0X, phiPiX = buffer[1].x1, buffer[33].x1
		local pointRight = P.ProjectPoint(p, radius, 0)
		local pointLeft = P.ProjectPoint(p, -radius, 0)
		assert(approx(phi0X, pointRight, 1e-9), "segment 1 starts at the phi=0 vertex")
		assert(approx(phiPiX, pointLeft, 1e-9), "segment 33 starts at the phi=pi vertex")
		return phi0X - phiPiX
	end
	local ratio = emittedChord(15) / emittedChord(5)
	assert(approx(ratio, 3, 1e-9), "emitted cardinal chord triples from 5 to 15 yd, got " .. ratio)
	assert(approx(emittedChord(5), 2 * P.FocalY(90, 1, 1080) * 5 / (25 + 1.2 * math.sin(math.rad(45))), 1e-6))
end

local function source_guards_secret_ordering_and_allocation()
	-- LuaJIT cannot emulate the client rejecting == on a secret boolean
	-- (cross-type equality is just false here), so the ordering contract is
	-- pinned at the source: secrecy checks must precede every compare.
	local handle = assert(io.open("projection.lua", "r"))
	local source = handle:read("*a")
	handle:close()
	local function chunk(first, last)
		local from = assert(source:find(first, 1, true), "marker missing: " .. first)
		local to = assert(source:find(last, from, true), "marker missing: " .. last)
		return source:sub(from, to)
	end
	local truthyChunk = chunk("local function truthy", "local function clamp")
	assert(
		truthyChunk:find("not isSecret(value)", 1, true) < truthyChunk:find("value == true", 1, true),
		"truthy checks secrecy before =="
	)
	assert(not truthyChunk:find("== true and not isSecret", 1, true), "no compare-then-check order remains")
	local visibilityChunk = chunk("function P.Visibility", "function P.EffectiveAlpha")
	assert(
		visibilityChunk:find("not isSecret(opts.enabled)", 1, true)
			< visibilityChunk:find("opts.enabled == false", 1, true),
		"Visibility checks secrecy before =="
	)
	assert(
		not visibilityChunk:find("== false and not isSecret", 1, true),
		"no compare-then-check order remains in Visibility"
	)
	-- Per-call allocation guard: derive must hand back scalars, not a fresh
	-- table (slot reuse is asserted separately in the reuse test below).
	local deriveChunk = chunk("local function derive", "local function toCamera")
	assert(not deriveChunk:find("return {", 1, true), "derive returns scalars, never a table")
	assert(deriveChunk:find("return radius, zoom, focal", 1, true), "derive returns the scalar tuple")
end

local function tilted_bounding_width_matches_pinhole()
	-- Full bounding-box width vs the continuous D2 formula
	-- 2*f_y*R / sqrt((D + h_p*sin(theta))^2 - (R*cos(theta))^2).
	local zoom, pitchDeg, pivot = 25, 45, 0
	local theta = math.rad(pitchDeg)
	local focal = (1080 * 0.5) / (math.tan(math.rad(90) * 0.5) / (16 / 9))
	local widths = {}
	for _, radius in ipairs({ 5, 15 }) do
		local buffer, count = ring({ radius = radius, zoom = zoom, pitchDeg = pitchDeg, pivotHeight = pivot })
		assert(count == 64, "tilted test ring is unclipped")
		local sampled = widthOf(buffer, count)
		local analytic = 2
			* focal
			* radius
			/ math.sqrt((zoom + pivot * math.sin(theta)) ^ 2 - (radius * math.cos(theta)) ^ 2)
		local relativeErr = math.abs(sampled - analytic) / analytic
		assert(
			relativeErr <= 0.0025,
			"R=" .. radius .. " sampled width within 0.25% of analytic (err " .. relativeErr .. ")"
		)
		widths[radius] = sampled
	end
	assert(widths[15] > 3 * widths[5], "full extent grows more than 3x from 5 to 15 yd")
end

local function tilted_perspective_is_asymmetric()
	local buffer, count = ring({ pitchDeg = 45, zoom = 20, pivotHeight = 0 })
	local _, minY, _, maxY = P.Bounds(buffer, count)
	local feetX, feetY = P.ProjectPoint(params({ pitchDeg = 45, zoom = 20, pivotHeight = 0 }), 0, 0)
	assert(approx(feetX, 0, 1e-9) and approx(feetY, 0, 1e-9), "zero pivot puts feet at centre")
	assert(feetY - minY > maxY - feetY, "near arc spans more screen height than far arc")
end

local function top_down_pitch_is_nearly_circular()
	local buffer, count = ring({ pitchDeg = 89, zoom = 25 })
	local minX, minY, maxX, maxY = P.Bounds(buffer, count)
	local width, height = maxX - minX, maxY - minY
	assert(math.abs(width - height) / width <= 0.02, "89 deg pitch diameters agree within 2%")
end

local function near_plane_clips_large_radius()
	local buffer, count = ring({ radius = 25, pitchDeg = 45, zoom = 10, pivotHeight = 0 })
	assert(count > 0 and count < 64, "oversized ring clips to a partial arc")
	local _, _, _, maxY = P.Bounds(buffer, count)
	local _, farY = P.ProjectPoint(params({ radius = 25, pitchDeg = 45, zoom = 10, pivotHeight = 0 }), 0, 25)
	for i = 1, count do
		local seg = buffer[i]
		for _, v in ipairs({ seg.x1, seg.y1, seg.x2, seg.y2, seg.z1, seg.z2 }) do
			assert(v == v and v ~= math.huge and v ~= -math.huge, "every emitted coordinate is finite")
		end
		assert(seg.z1 >= P.NEAR - 1e-9 and seg.z2 >= P.NEAR - 1e-9, "endpoints sit on or beyond the near plane")
	end
	assert(maxY <= farY + 1e-6, "no clipped segment crosses above the far arc into the far half")
	-- A ring wholly behind the camera emits nothing: at 85 deg pitch, zoom
	-- 0.4 and radius 1 the deepest point is 0.49 yd, inside the near plane.
	local tiny, tinyCount = ring({ radius = 1, pitchDeg = 85, zoom = 0.4, pivotHeight = 0 })
	assert(tinyCount == 0, "ring behind the near plane emits zero segments")
	assert(P.Bounds(tiny, tinyCount) == nil, "empty emission has no bounds")
end

local function mount_offset_shifts_ring_down()
	local standing = P.PivotHeight(1.2, false, 0.85, 0, -0.25)
	local mounted = P.PivotHeight(1.2, true, 0.85, 0, -0.25)
	assert(approx(mounted - standing, 0.85, 1e-12), "mounting adds the mount offset")
	local function centreY(pivot)
		local buffer, count = ring({ pitchDeg = 60, pivotHeight = pivot })
		local _, minY, _, maxY = P.Bounds(buffer, count)
		return (minY + maxY) / 2
	end
	assert(centreY(mounted) < centreY(standing), "higher pivot shifts the ring down on screen")
	local _, feetDown = P.ProjectPoint(params({ pitchDeg = 60, pivotHeight = mounted }), 0, 0)
	local _, feetUp = P.ProjectPoint(params({ pitchDeg = 60, pivotHeight = standing }), 0, 0)
	assert(feetDown < feetUp, "feet screen point moves down with mount height")
end

local function first_person_hides_and_falling_dims()
	local visible, scale = P.Visibility({ enabled = true, zoom = 1.9, falling = false })
	assert(visible == false, "zoom under 2 hides the ring")
	visible = P.Visibility({ enabled = true, zoom = 2.0, falling = false })
	assert(visible == true, "zoom at 2.0 shows the ring")
	visible, scale = P.Visibility({ enabled = true, zoom = 20, falling = true, airborneAlphaScale = 0.35 })
	assert(visible == true and approx(scale, 0.35), "falling dims to the airborne factor")
	_, scale = P.Visibility({ enabled = true, zoom = 20, falling = false, airborneAlphaScale = 0.35 })
	assert(approx(scale, 1), "landing restores full alpha")
	assert(approx(P.EffectiveAlpha(0.85, true, 0.35), 0.85 * 0.35, 1e-12), "effective alpha multiplies the dim")
	assert(approx(P.EffectiveAlpha(0.85, false, 0.35), 0.85, 1e-12), "grounded alpha is untouched")
end

local function visibility_modes_filter_deterministically()
	local function shown(mode, inCombat, inRaid)
		local visible =
			P.Visibility({ enabled = true, visibilityMode = mode, zoom = 20, inCombat = inCombat, inRaid = inRaid })
		return visible
	end
	assert(shown("always", false, false) == true)
	assert(shown("always", true, true) == true)
	assert(shown("combat", false, false) == false, "combat mode waits for combat")
	assert(shown("combat", true, false) == true)
	assert(shown("raid", true, false) == false, "raid mode waits for a raid")
	assert(shown("raid", false, true) == true)
	assert(shown("manual", false, false) == true, "manual follows the enabled toggle alone")
	assert(shown("bogus", false, false) == true, "unknown mode reads as always")
	assert(P.Visibility({ enabled = false, zoom = 20 }) == false, "disabled hides in every mode")
	assert(P.Visibility(nil) == true, "no state reads as shown at default zoom")
	assert(
		P.Visibility({ enabled = S.sealed(false), zoom = S.sealed(1) }) == true,
		"secret state never errors or hides"
	)
end

local function pivot_height_and_race_baselines()
	assert(P.PivotHeight(1.2, false, 0.85, 0, -0.25) == 1.2)
	assert(approx(P.PivotHeight(1.2, true, 0.85, 2, -0.25), 1.8, 1e-12), "form offset applies in form")
	assert(P.PivotHeight(4.9, true, 0.85, 0, 0) == 5, "pivot clamps at 5")
	assert(P.PivotHeight(-3, false, 0, 0, 0) == 0, "pivot clamps at 0")
	assert(P.PivotHeight(S.sealed(2), S.sealed(true), S.sealed(1), S.sealed(1), 0) == 0, "secret inputs count as zero")
	assert(P.PivotHeight("x", nil, nil, nil, nil) == 0, "hostile inputs count as zero")
	assert(P.RaceFeetHeight("Gnome") == 0.9 and P.RaceFeetHeight("Dwarf") == 0.9)
	assert(P.RaceFeetHeight("Tauren") == 1.55)
	for _, race in ipairs({ "Human", "NightElf", "Night Elf", "Undead", "Troll", "Orc", "Draenei" }) do
		assert(P.RaceFeetHeight(race) == 1.2, race .. " reads the 1.2 baseline")
	end
	assert(P.RaceFeetHeight(nil) == 1.2 and P.RaceFeetHeight(S.sealed("Tauren")) == 1.2)
end

local function focal_length_hor_scaling()
	-- Hor+ baseline: tanHalfV = tan(45deg)/(16/9), so f_y at 1080 is 960.
	assert(approx(P.FocalY(90, 1, 1080), 960, 1e-9), "90 deg FOV at 1080p gives f_y 960")
	assert(approx(P.FocalY(90, 2, 1080), 480, 1e-9), "fovScale 2 halves the focal length")
	assert(approx(P.FocalY(nil, nil, 720), 640, 1e-9), "defaults: 90 deg, scale 1")
	assert(P.FocalY(0, 1, 1080) == 0 and P.FocalY(180, 1, 1080) == 0, "degenerate FOV reads 0")
	assert(P.FocalY(90, 0, 1080) == 0 and P.FocalY(90, 1, 0) == 0, "degenerate scale/height reads 0")
	assert(P.FocalY(S.sealed(90), 1, 1080) > 0, "secret FOV falls back instead of erroring")
end

local function ticks_and_dashed_buffer()
	local p = params({ zoom = 30 })
	local ticks = P.NewSegmentBuffer(4)
	assert(P.ProjectTicksInto(p, ticks) == 4, "four cardinal ticks emit unclipped")
	-- Tick at phi=0 runs from R to R+min(0.8, 0.12R) along +x at depth D+h*sin.
	local reach = 10 + math.min(0.8, 10 * 0.12)
	local tickDepth = 30 + 1.2 * math.sin(math.rad(70))
	assert(approx(ticks[1].x1, P.FocalY(90, 1, 1080) * 10 / tickDepth, 1e-6), "tick starts on the ring")
	assert(approx(ticks[1].x2, P.FocalY(90, 1, 1080) * reach / tickDepth, 1e-6), "tick ends at the reach")
	-- Dashed buffer halo: same radius+buffer maths, odd segments only.
	local solid, solidCount = ring({ radius = 11.5, zoom = 30 })
	local dashed, dashedCount = ring({ radius = 11.5, zoom = 30, dash = true })
	assert(solidCount == 64 and dashedCount == 32, "dash keeps 32 of 64 segments")
	assert(
		approx(dashed[1].x1, solid[1].x1, 1e-9) and approx(dashed[1].y1, solid[1].y1, 1e-9),
		"first dashed segment is the first solid one"
	)
	assert(widthOf(solid, solidCount) > widthOf(ring({ zoom = 30 }), 64), "buffer ring sits outside the primary")
end

local function monotonicity_and_finiteness_sweep()
	-- Property: projected width decreases strictly as zoom grows.
	local previous
	for _, zoom in ipairs({ 10, 14, 18, 22, 26, 30, 35, 40 }) do
		local buffer, count = ring({ radius = 12, zoom = zoom, pitchDeg = 60 })
		assert(count == 64, "sweep ring unclipped at zoom " .. zoom)
		local w = widthOf(buffer, count)
		if previous then
			assert(w < previous, "width monotonic decreasing in zoom")
		end
		previous = w
	end
	-- Property: a broad grid emits only finite coordinates, never NaN.
	for _, radius in ipairs({ 2, 5, 10, 20, 40 }) do
		for _, zoom in ipairs({ 3, 10, 25, 40 }) do
			for _, pitch in ipairs({ 10, 45, 70, 89 }) do
				local buffer, count = ring({ radius = radius, zoom = zoom, pitchDeg = pitch })
				assert(count <= 64)
				for i = 1, count do
					local seg = buffer[i]
					assert(
						seg.x1 == seg.x1 and seg.y1 == seg.y1 and seg.x2 == seg.x2 and seg.y2 == seg.y2,
						"no NaN coordinates in grid"
					)
				end
			end
		end
	end
end

local function allocation_free_reuse_and_idempotence()
	-- Two distinct claims: (a) segment SLOTS are caller-owned and rewritten in
	-- place (rawequal below), and (b) each CALL allocates nothing -- that
	-- half is pinned by the source guard above (derive returns scalars),
	-- since slot identity alone would also pass with a per-call scratch table.
	local buffer = P.NewSegmentBuffer(64)
	local slots = {}
	for i = 1, 64 do
		slots[i] = buffer[i]
	end
	local first = P.ProjectRingInto(params(), buffer)
	local snapshot = {}
	for i = 1, first do
		snapshot[i] = { buffer[i].x1, buffer[i].y1, buffer[i].x2, buffer[i].y2 }
	end
	local second = P.ProjectRingInto(params(), buffer)
	assert(second == first, "same inputs emit the same count")
	for i = 1, 64 do
		assert(rawequal(buffer[i], slots[i]), "segment slots are reused, never reallocated")
	end
	for i = 1, first do
		assert(buffer[i].x1 == snapshot[i][1] and buffer[i].y1 == snapshot[i][2], "recompute is deterministic")
		assert(buffer[i].x2 == snapshot[i][3] and buffer[i].y2 == snapshot[i][4], "recompute is deterministic")
	end
	-- Idempotence through the radius the window sliders will drive.
	local p = params({ radius = 8 })
	assert(P.ProjectRingInto(p, buffer) == 64)
	local once = widthOf(buffer, 64)
	P.ProjectRingInto(p, buffer)
	assert(widthOf(buffer, 64) == once, "projecting twice changes nothing")
end

local function hostile_inputs_emit_nothing()
	local buffer = P.NewSegmentBuffer(64)
	assert(P.ProjectRingInto(params({ radius = 0 }), buffer) == 0)
	assert(P.ProjectRingInto(params({ radius = -5 }), buffer) == 0)
	assert(P.ProjectRingInto(params({ radius = S.sealed(10) }), buffer) == 0, "secret radius emits nothing")
	assert(P.ProjectRingInto(params({ zoom = 0 }), buffer) == 0)
	assert(P.ProjectRingInto(params({ screenHeight = 0 }), buffer) == 0)
	assert(P.ProjectRingInto(params({ radius = 0 / 0 }), buffer) == 0, "NaN radius emits nothing")
	assert(P.ProjectRingInto(nil, buffer) == 0)
	assert(P.ProjectRingInto(params(), nil) == 0)
	assert(P.ProjectRingInto(params({ segments = 2 }), buffer) == 0, "fewer than 3 vertices emits nothing")
	assert(P.ProjectTicksInto(params({ radius = S.sealed(10) }), buffer) == 0)
	local sx, sy, sz = P.ProjectPoint(params({ radius = 0 }), 3, 4)
	assert(sx == 0 and sy == 0 and sz == 0, "invalid params project to origin")
	local out = {}
	local px, py = P.ProjectPoint(params(), 0, 10, out)
	assert(out.x == px and out.y == py, "out sink receives the point")
	assert(P.Bounds(buffer, 0) == nil and P.Bounds(nil, 4) == nil)
end

zoom_out_shrinks_ring()
radius_scales_width_linearly()
source_guards_secret_ordering_and_allocation()
tilted_bounding_width_matches_pinhole()
tilted_perspective_is_asymmetric()
top_down_pitch_is_nearly_circular()
near_plane_clips_large_radius()
mount_offset_shifts_ring_down()
first_person_hides_and_falling_dims()
visibility_modes_filter_deterministically()
pivot_height_and_race_baselines()
focal_length_hor_scaling()
ticks_and_dashed_buffer()
monotonicity_and_finiteness_sweep()
allocation_free_reuse_and_idempotence()
hostile_inputs_emit_nothing()
