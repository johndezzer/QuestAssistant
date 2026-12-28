-- One look for this addon's windows and tables (user, 2026-12-28), the same as
-- in John Dezzer's other addons: a deep blue ground in a double frame of
-- bronze and gold, gold names, every line inside of one quiet colour. The colours and the
-- frame are the options' (Look in Options.lua); here what the windows need over
-- that. Only the game's own pictures, no backdrops.
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()
local Look = ns.Look

-- The tables: thin lines, all of one colour (user, 2026-12-28), the head's band, every
-- other row's shade, the row under the mouse.
ns.LINE = { 0.12, 0.22, 0.25, 0.8 }     -- as Damage Assistant's
ns.COL_LINE = ns.LINE                   -- between a quest list's columns
ns.GRID = ns.LINE                       -- the tracker and the map's side panel
ns.HEAD_LINE = ns.LINE                  -- under a head
ns.HEAD_BG = { 0.060, 0.125, 0.160, 1 }
ns.STRIPE = { 0.5, 0.8, 0.9, 0.045 }
ns.SEE_THROUGH = { 0.020, 0.071, 0.098, 0.65 }   -- the tracker's ground: it lies on the world
local MID = Look.MID   -- a quieter frame: tabs, fields
ns.MID = MID

-- The dark ground and the double frame, a little see-through as all our windows
-- (user, 2026-12-28: as Damage's); solid: not at all, the lists beside the map.
function ns.Box(f, solid)
	local base = f:CreateTexture(nil, "BACKGROUND", nil, -8)
	base:SetAllPoints(f)
	Look.Paint(base, Look.GROUND, solid and 1 or Look.GLASS)
	f.ground = base
	return Look.Edge(f, 0, Look.BRONZE), Look.Edge(f, 3, Look.RIM)
end

-- The game's own picture behind its quest log, in our blue (user, 2026-12-28: a plain
-- ground was dull; then on every tab beside the map). It is very dark, a blue
-- laid over it would hide it: so its light alone, tinted, twice, on a ground darker
-- than our windows', which it brings back to about theirs. Without a picture
-- the ground is the windows'. On f, over its ground (base), as large as at;
-- gives what looks again whether the game has put another one.
local UNDER, TINT = { 0.004, 0.016, 0.024 }, { 0.20, 0.50, 0.65 }
function ns.MapPicture(f, base, at)
	local two, last = {}, nil
	for i = 1, 2 do
		two[i] = f:CreateTexture(nil, "BACKGROUND", nil, i - 8)
		two[i]:SetPoint("TOPLEFT", at or f, "TOPLEFT")
		two[i]:SetPoint("BOTTOMRIGHT", at or f, "BOTTOMRIGHT")
		two[i]:Hide()
	end
	return function()
		local from = QuestScrollFrame and QuestScrollFrame.Background
		local atlas = from and from.GetAtlas and from:GetAtlas()
		local file = from and not atlas and from:GetTexture() or nil
		local now = atlas or file
		if now == last then return end
		last = now
		Look.Paint(base, now and UNDER or Look.GROUND)
		for _, t in ipairs(two) do
			if atlas then
				t:SetAtlas(atlas)
			elseif file then
				t:SetTexture(file)
				t:SetTexCoord(from:GetTexCoord())
			end
			t:SetDesaturated(true)
			t:SetVertexColor(unpack(TINT))
			t:SetBlendMode("ADD")
			t:SetShown(now ~= nil)
		end
	end
end

-- A window with its name in a bar on top, a thin line under it; gives the
-- name's text. The content starts under ns.BAR.
ns.BAR = 27
function ns.Titled(f, text)
	ns.Box(f)
	local line = f:CreateTexture(nil, "BORDER")
	line:SetColorTexture(unpack(ns.HEAD_LINE))
	line:SetHeight(1)
	line:SetPoint("TOPLEFT", 4, 1 - ns.BAR)
	line:SetPoint("TOPRIGHT", -4, 1 - ns.BAR)
	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("LEFT", f, "TOPLEFT", 12, -15)
	title:SetJustifyH("LEFT")
	title:SetWordWrap(false)
	title:SetTextColor(unpack(Look.GOLD))
	Look.Font(title)
	title:SetText(text or "")
	return title
end

-- The same with a round icon and a large name, as Damage Assistant's window
-- (user, 2026-12-28: the map's lists were heavier than it): no bar, no line.
-- The content starts under ns.HEAD_ROOM.
ns.HEAD_ROOM = 46
function ns.Headed(f, icon)
	ns.Box(f, true)
	Look.Icon(f, icon):SetPoint("CENTER", f, "TOPLEFT", 28, -23)
	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("LEFT", f, "TOPLEFT", 53, -23)
	title:SetJustifyH("LEFT")
	title:SetWordWrap(false)
	title:SetTextColor(unpack(Look.GOLD))
	Look.Font(title)
	return title
end

-- The close button. Not HideUIPanel (blocked in combat): hides directly.
function ns.Close(f, size, x, y)
	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetSize(size or 20, size or 20)
	close:SetPoint("TOPRIGHT", x or -5, y or -5)
	Look.Close(close, (size or 20) > 20 and 3 or 2)
	close:SetScript("OnClick", function() f:Hide() end)
	return close
end

-- A row or a head under the mouse.
function ns.Hover(b) Look.Hover(b) end

-- A dark field in a thin frame in place of the game's; quiet: a line under it.
function ns.Field(edit, quiet)
	for _, side in ipairs({ "Left", "Middle", "Right" }) do
		if type(edit[side]) == "table" then edit[side]:SetAlpha(0) end
	end
	if quiet then
		local line = edit:CreateTexture(nil, "BACKGROUND")
		line:SetHeight(1)
		line:SetPoint("BOTTOMLEFT", -5, 0)
		line:SetPoint("BOTTOMRIGHT")
		line:SetColorTexture(unpack(ns.LINE))
		return
	end
	for i, c in ipairs({ MID, Look.WELL }) do   -- the frame's colour, the dark over it
		local t = edit:CreateTexture(nil, "BACKGROUND", nil, i - 9)
		t:SetPoint("TOPLEFT", i - 6, 1 - i)
		t:SetPoint("BOTTOMRIGHT", 1 - i, i - 1)
		t:SetColorTexture(c[1], c[2], c[3], 1)
	end
end

-- A tab: a button, the chosen one lighter, with a gold edge and gold words (b:SetOn).
function ns.Tab(parent, w, h, text)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(b)
	bg:SetColorTexture(unpack(Look.BUTTON))
	local Edge = Look.Edge(b, 0, MID)
	Look.Hover(b, 0.15)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	b.text:SetPoint("CENTER")
	Look.Big(b.text)
	Look.Font(b.text)
	b.text:SetText(text)
	function b.SetOn(_, on)
		b.text:SetTextColor(unpack(on and Look.GOLD or Look.WHITE))
		bg:SetColorTexture(unpack(on and Look.PICKED or Look.BUTTON))
		Edge(on and Look.GOLD or MID)
	end
	return b
end

end)
