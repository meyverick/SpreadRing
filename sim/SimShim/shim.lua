-- shim.lua -- simulator only, never shipped. `/srprobe` drives the
-- simulator-only WowUiSim camera/stance/distance controls (fixture data
-- and action commands, like a focused human at the controls) and prints
-- measured facts for the checks a picture cannot settle. It only reads
-- production frames through their published fields: it stands in for no
-- client API and defines none.

local function window()
	return _G.SpreadRingWindow
end

local function overlay()
	return _G.SpreadRingOverlay
end

--- Identity map from focusable object to its dot-path label, built from
--- the window's published section fields (and the engine surfaces a
--- slider wrap exposes: slider, holder, steppers).
local function focusNames(win)
	local names = {}
	local function register(obj, label)
		if type(obj) == "table" then
			names[obj] = label
		end
	end
	local function registerControl(obj, label)
		register(obj, label)
		if type(obj) == "table" then
			register(obj.slider, label)
			register(obj.holder, label)
			if type(obj.holder) == "table" then
				register(obj.holder.Slider, label)
				register(obj.holder.Forward, label)
				register(obj.holder.Back, label)
			end
			register(obj.Dropdown, label)
		end
	end
	for sectionName, section in pairs(win.sections or {}) do
		register(section.toggleBtn, sectionName .. " section toggle")
		for key, ctrl in pairs(section) do
			if key ~= "toggleBtn" then
				registerControl(ctrl, sectionName .. "." .. tostring(key))
			end
		end
	end
	register(win.firstControl, "firstControl")
	register(win.close, "close button")
	register(win.grip, "window grip")
	return names
end

local function describe(obj)
	if type(obj) ~= "table" and type(obj) ~= "userdata" then
		return tostring(obj)
	end
	local kinds = {}
	for _, kind in ipairs({ "Button", "CheckButton", "Slider", "DropdownButton", "Frame", "ScrollFrame", "EditBox" }) do
		if obj.IsObjectType and obj:IsObjectType(kind) then
			kinds[#kinds + 1] = kind
		end
	end
	local w, h = obj.GetWidth and obj:GetWidth(), obj.GetHeight and obj:GetHeight()
	return string.format("%s %sx%s", table.concat(kinds, "/"), tostring(w), tostring(h))
end

local function ancestorLabel(win, obj)
	local names = focusNames(win)
	local parent = obj and obj.GetParent and obj:GetParent()
	for _ = 1, 8 do
		if not parent then
			return "no ancestor"
		end
		if names[parent] then
			return "under " .. names[parent]
		end
		parent = parent.GetParent and parent:GetParent()
	end
	return "deep ancestor"
end

-- Every focus identity the probe has ever printed, so the visited verb
-- can diff collected controls against actually-visited ones. Read-only:
-- recording a label never touches PadNav state or product frames.
local visited = {}

local function focus()
	local win = window()
	if not win then
		return "no window"
	end
	local nav = win.padNav
	local current = nav and nav.Current and nav:Current()
	if not current then
		return "nothing"
	end
	local label = focusNames(win)[current]
	local grabbed = nav.IsGrabbed and nav:IsGrabbed() and " grabbed" or ""
	if not label then
		label = "unknown " .. ancestorLabel(win, current) .. " " .. describe(current)
	end
	visited[label] = true
	return label .. grabbed
end

local function controlLabels()
	local win = window()
	if not win then
		return nil
	end
	local nav = win.padNav
	local list = nav and nav.Controls and nav:Controls()
	if type(list) ~= "table" then
		return nil
	end
	local names = focusNames(win)
	local parts = {}
	for i, ctrl in ipairs(list) do
		parts[i] = names[ctrl] or ("unknown " .. ancestorLabel(win, ctrl) .. " " .. describe(ctrl))
	end
	return parts
end

local function controls()
	local parts = controlLabels()
	if not parts then
		return "no controls list"
	end
	return string.format("count=%d [%s]", #parts, table.concat(parts, ", "))
end

--- Collected-vs-visited diff: every control PadNav collects, minus the
--- identities the focus probe actually observed during traversal.
local function visitedReport()
	local parts = controlLabels()
	if not parts then
		return "no controls list"
	end
	local missing = {}
	for _, label in ipairs(parts) do
		if not visited[label] then
			missing[#missing + 1] = label
		end
	end
	return string.format("visited %d/%d missing=[%s]", #parts - #missing, #parts, table.concat(missing, ", "))
end

--- Pooled ring lines: shown counts per pool, Line widget type of the
--- first primary segment, and the overlay mouse/strata contract.
local function ringReport()
	local ns = _G.SpreadRing
	local ring = ns and ns.Ring
	local ov = overlay()
	if not ring or not ov then
		return "no ring"
	end
	local function shownCount(pool)
		local n = 0
		for _, line in ipairs(pool or {}) do
			if line:IsShown() then
				n = n + 1
			end
		end
		return n
	end
	local first = ring.primaryLines and ring.primaryLines[1]
	local isLine = first and first.IsObjectType and first:IsObjectType("Line")
	return string.format(
		"primary=%d/64 buffer=%d/32 ticks=%d/4 lineType=%s mouse=%s strata=%s shown=%s",
		shownCount(ring.primaryLines),
		shownCount(ring.bufferLines),
		shownCount(ring.tickLines),
		tostring(isLine),
		tostring(ov.IsMouseEnabled and ov:IsMouseEnabled()),
		tostring(ov.GetFrameStrata and ov:GetFrameStrata()),
		tostring(ov:IsShown())
	)
end

local function state()
	local ns = _G.SpreadRing
	local win = window()
	local ov = overlay()
	local hint = win and win.sections and win.sections.camera and win.sections.camera.calibrationHint
	return string.format(
		"zoom=%s window=%s hint=%s radius=%s pitch=%s fov=%s vis=%s slot=%s color=%s overlay=%s mouse=%s strata=%s",
		tostring(GetCameraZoom()),
		tostring(win and win:IsShown()),
		hint and hint.text:GetText() or "-",
		tostring(ns and ns.db and ns.db.radius),
		tostring(ns and ns.View and ns.View() and ns.View().pitchDeg),
		tostring(ns and ns.View and ns.View() and ns.View().fovScale),
		tostring(ns and ns.db and ns.db.visibilityMode),
		tostring(ns and ns.db and ns.db.viewSlot),
		tostring(ns and ns.db and ns.db.colorKey),
		tostring(ov and ov:IsShown()),
		tostring(ov and ov.IsMouseEnabled and ov:IsMouseEnabled()),
		tostring(ov and ov.GetFrameStrata and ov:GetFrameStrata())
	)
end

local function zoom(arg)
	local yards = tonumber(arg)
	if WowUiSim and WowUiSim.SetCameraZoom and yards then
		return tostring(WowUiSim.SetCameraZoom(yards))
	end
	return "unavailable"
end

local function stance(words)
	if not (WowUiSim and WowUiSim.SetPlayerStance) then
		return "unavailable"
	end
	local opts = {}
	for word in words:gmatch("%S+") do
		if word == "falling" then
			opts.falling = true
		elseif word == "grounded" then
			opts.falling = false
		elseif word == "mounted" then
			opts.mounted = true
		elseif word == "unmounted" then
			opts.mounted = false
		else
			local form = tonumber(word)
			if form then
				opts.form = form
			end
		end
	end
	return tostring(WowUiSim.SetPlayerStance(opts))
end

local function distance(arg)
	if not (WowUiSim and WowUiSim.SetInteractDistance) then
		return "unavailable"
	end
	if arg == "none" then
		return tostring(WowUiSim.SetInteractDistance(nil))
	end
	local yards = tonumber(arg)
	if yards then
		return tostring(WowUiSim.SetInteractDistance(yards))
	end
	return "unavailable"
end

_G.SLASH_SRPROBE1 = "/srprobe"
SlashCmdList.SRPROBE = function(message)
	local verb, arg = tostring(message or ""):match("^(%S+)%s*(.-)%s*$")
	if verb == "zoom" then
		print("probe: zoom " .. zoom(arg))
	elseif verb == "stance" then
		print("probe: stance " .. stance(arg))
	elseif verb == "distance" then
		print("probe: distance " .. distance(arg))
	elseif verb == "state" then
		print("probe: state " .. state())
	elseif verb == "controls" then
		print("probe: controls " .. controls())
	elseif verb == "visited" then
		print("probe: visited " .. visitedReport())
	elseif verb == "ring" then
		print("probe: ring " .. ringReport())
	else
		print("probe: focus " .. focus())
	end
end
