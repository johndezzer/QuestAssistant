-- Quest Kill XP: /way marks and the arrow. Moved out of QuestKillXP.lua
-- (its main chunk had hit Lua's 200-locals limit). Shared helpers come
-- from QuestKillXP.lua through the addon table; DB on login (ns.db).
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()
local Plain, Num, Try, QModule = ns.Plain, ns.Num, ns.Try, ns.QModule
local DB

-- ------------------------------------------------------------ /way marks
-- "/way 57 55 [note]": a temporary mark at those coordinates of the zone
-- you are in, on the world map and the minimap (HereBeDragons-Pins, which
-- Questie loads). Right-click a mark to remove it; "/way clear" removes
-- all. Marks are not saved: gone after /reload or logout.
local wayRef, wayMarks = {}, {}

-- Questie keeps its HereBeDragons-Pins as a Questie module ("HBDPins"), not
-- in LibStub; a LibStub copy (e.g. GatherMate2's) only when that addon is on.
local function WayPins()
	local p = QModule("HBDPins")
	if p and p.AddWorldMapIconMap then return p end
	local LS = _G.LibStub
	return LS and LS("HereBeDragons-Pins-2.0", true)
end

-- The game's own map pin and its tracking arrow (one at a time) on a mark.
local function NativeWay(mark)
	for _, m in ipairs(wayMarks) do m.native = nil end
	if not (mark and C_Map and C_Map.SetUserWaypoint and UiMapPoint) then return end
	if C_Map.CanSetUserWaypointOnMap and not Try(C_Map.CanSetUserWaypointOnMap, mark.mapID) then return end
	local ok = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(mark.mapID, mark.x / 100, mark.y / 100))
	if ok then
		mark.native = true
		if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
			pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
		end
	end
end

local function RemoveWay(mark)
	local pins = WayPins()
	if pins then
		pins:RemoveWorldMapIcon(wayRef, mark.map)
		pins:RemoveMinimapIcon(wayRef, mark.mini)
	end
	mark.map:Hide()
	mark.mini:Hide()
	for i, m in ipairs(wayMarks) do
		if m == mark then table.remove(wayMarks, i) break end
	end
	-- The game's pin was on this mark: move it to the newest one left, or clear it.
	if mark.native then
		if wayMarks[#wayMarks] then
			NativeWay(wayMarks[#wayMarks])
		elseif C_Map and C_Map.ClearUserWaypoint then
			pcall(C_Map.ClearUserWaypoint)
		end
	end
	GameTooltip:Hide()
end

local function WayPin(mark, size)
	local b = CreateFrame("Button", nil, UIParent)
	b:SetSize(size, size)
	local t = b:CreateTexture(nil, "OVERLAY")
	t:SetAllPoints()
	t:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1") -- yellow star
	-- The star sits among Questie's own pins: hovering a Questie icon walks all of them
	-- and reports "iconData is nil" for a pin without .data / .texture. An empty data
	-- table (no Type, Id or objective) makes Questie skip the star quietly.
	b.data = {}
	b.texture = t
	-- Questie resizes every pin on its maps and asked ours for GetIconScale
	-- ("A frame is lacking the GetIconScale function", user 2026-12-12): a
	-- scale of 0 makes it leave the star's size alone (it only resizes above 1).
	b.data.GetIconScale = function() return 0 end
	b.GlowUpdate = function() end
	b:EnableMouse(true)
	b:RegisterForClicks("RightButtonUp")
	b:SetScript("OnClick", function(_, button)
		if button == "RightButton" then RemoveWay(mark) end
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(mark.note ~= "" and mark.note or "Waypoint")
		GameTooltip:AddLine(("%s  %.1f, %.1f"):format(mark.zone or "", mark.x, mark.y), 1, 1, 1)
		GameTooltip:AddLine("Right-click: remove", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local PlaceWay
local function AddWay(msg)
	msg = strtrim(msg or "")
	if msg:lower() == "clear" then
		for i = #wayMarks, 1, -1 do RemoveWay(wayMarks[i]) end
		return
	end
	local x, rest = msg:match("^([%d%.]+)[%s,]+(.*)$")
	local y, note
	if rest then y, note = rest:match("^([%d%.]+)%s*(.*)$") end
	x, y = tonumber(x), tonumber(y)
	if not x or not y or x < 0 or x > 100 or y < 0 or y > 100 then
		print("|cffffd100/way|r 57 55 [note]  —  /way clear")
		return
	end
	local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	PlaceWay(mapID, x, y, note)
end

-- A mark at x, y (0-100) of map mapID. For the quest page's "Where" lines
-- (ZoneQuests / QuestWowhead): the NPC's zone, not the one you stand in.
function PlaceWay(mapID, x, y, note)
	local pins = WayPins()
	if not pins or not mapID then
		print("|cffffd100/way|r: no map here.")
		return
	end
	local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	local mark = { x = x, y = y, note = note or "", zone = info and info.name, mapID = mapID }
	mark.map = WayPin(mark, 20)
	mark.mini = WayPin(mark, 14)
	-- On the zone map and up to the continent map.
	pins:AddWorldMapIconMap(wayRef, mark.map, mapID, x / 100, y / 100, HBD_PINS_WORLDMAP_SHOW_CONTINENT or 2)
	pins:AddMinimapIconMap(wayRef, mark.mini, mapID, x / 100, y / 100, true, true)
	wayMarks[#wayMarks + 1] = mark
	-- The intro's example mark: no chat line, and the game's own map pin is
	-- left alone (removing the mark would clear a pin the player set).
	if ns.wayQuiet then return end
	NativeWay(mark)
	print(("|cffffd100/way|r %s %.1f, %.1f%s — right-click the star to remove."):format(
		mark.zone or "", x, y, mark.note ~= "" and (" (" .. mark.note .. ")") or ""))
end

-- Our own arrow (the game's pin shows on the map, but Forever draws no
-- arrow for it): turns toward the newest mark as you turn, metres under it.
-- Drag to move; right-click removes the mark; within 10 yards the mark is
-- reached and removed. Open world only (no position inside instances).
local arrow

-- What the arrow points at: the newest /way mark, else the game's own map
-- pin (Ctrl-click on the world map puts one there).
local function ArrowTarget()
	if wayMarks[#wayMarks] then return wayMarks[#wayMarks] end
	if C_Map and C_Map.HasUserWaypoint and Try(C_Map.HasUserWaypoint) and C_Map.GetUserWaypoint then
		local p = Try(C_Map.GetUserWaypoint)
		local pos = type(p) == "table" and p.position
		if p and p.uiMapID and pos then
			local x, y = pos.x, pos.y
			if type(pos.GetXY) == "function" then x, y = pos:GetXY() end
			if x and y then return { x = x * 100, y = y * 100, mapID = p.uiMapID, note = "", game = true } end
		end
	end
end

local function DropTarget(mark)
	if mark.game then
		if C_Map and C_Map.ClearUserWaypoint then pcall(C_Map.ClearUserWaypoint) end
	else
		RemoveWay(mark)
	end
end

local function MakeArrow()
	arrow = CreateFrame("Button", "QuestKillXPArrow", UIParent)
	arrow:SetSize(56, 70)
	arrow:SetFrameStrata("MEDIUM")
	arrow:SetMovable(true)
	arrow:SetClampedToScreen(true)
	arrow:EnableMouse(true)
	arrow:RegisterForDrag("LeftButton")
	arrow:RegisterForClicks("RightButtonUp")
	arrow:SetScript("OnDragStart", arrow.StartMoving)
	arrow:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local p, _, rp, x, y = self:GetPoint()
		DB.arrowPos = { p, rp, x, y }
	end)
	local pos = type(DB.arrowPos) == "table" and DB.arrowPos
	if pos then arrow:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
	else arrow:SetPoint("TOP", UIParent, "TOP", 0, -120) end
	local tex = arrow:CreateTexture(nil, "ARTWORK")
	tex:SetSize(48, 48)
	tex:SetPoint("TOP")
	tex:SetTexture("Interface\\Minimap\\MinimapArrow")
	arrow.tex = tex
	local dist = arrow:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	dist:SetPoint("TOP", tex, "BOTTOM", 0, 2)
	arrow.dist = dist
	local note = arrow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	note:SetPoint("TOP", dist, "BOTTOM", 0, -1)
	arrow.note = note
	arrow:SetScript("OnClick", function(_, button)
		local mark = ArrowTarget()
		if button == "RightButton" and mark then DropTarget(mark) end
	end)
	-- The game's pin set / moved / cleared on the map.
	pcall(arrow.RegisterEvent, arrow, "USER_WAYPOINT_UPDATED")
	arrow:SetScript("OnEvent", function()
		C_Timer.After(0, function() if ArrowTarget() then arrow:Show() else arrow:Hide() end end)
	end)
	local wait = 0
	-- The player, the way he faced and the mark at the last drawing: none of
	-- them changed, nothing to draw again (user, 2026-12-13).
	local lastX, lastY, lastFacing, lastMark
	arrow:SetScript("OnUpdate", function(self, elapsed)
		wait = wait - elapsed
		if wait > 0 then return end
		wait = 0.05
		local mark = ArrowTarget()
		local hbd = QModule("HBD")
		if not mark or not hbd then self:Hide() return end
		local px, py, pInst = hbd:GetPlayerWorldPosition()
		local facing = Plain(GetPlayerFacing and GetPlayerFacing())
		if px == lastX and py == lastY and facing == lastFacing and mark == lastMark then return end
		lastX, lastY, lastFacing, lastMark = px, py, facing, mark
		local tx, ty, tInst = hbd:GetWorldCoordinatesFromZone(mark.x / 100, mark.y / 100, mark.mapID)
		if not (px and tx and pInst == tInst and type(facing) == "number") then
			self.tex:SetAlpha(0.3)
			self.dist:SetText("?")
			return
		end
		local angle, yards = hbd:GetWorldVector(tInst, px, py, tx, ty)
		if not angle then return end
		if yards < 10 then DropTarget(mark) return end
		self.tex:SetAlpha(1)
		self.tex:SetRotation(angle - facing)
		-- Green when straight ahead, gold otherwise.
		local off = math.abs(((angle - facing + math.pi) % (2 * math.pi)) - math.pi)
		if off < 0.3 then self.tex:SetVertexColor(0.3, 1, 0.3) else self.tex:SetVertexColor(1, 0.82, 0) end
		-- Far off in km, so the number stays short (user, 2026-12-12).
		local m = yards * 0.9144
		self.dist:SetText(m >= 1000 and ("%.1f km"):format(m / 1000) or (Num(m) .. " m"))
		self.note:SetText(mark.note ~= "" and mark.note or "")
	end)
	arrow:Hide()
end

local function ShowArrow()
	if not arrow then MakeArrow() end
	if ArrowTarget() then arrow:Show() else arrow:Hide() end
end

-- After adding or removing a mark: the arrow follows the newest one.
local AddWayCore = AddWay
AddWay = function(msg)
	AddWayCore(msg)
	ShowArrow()
end
local RemoveWayCore = RemoveWay
RemoveWay = function(mark)
	RemoveWayCore(mark)
	ShowArrow()
end

SLASH_QUESTKILLXPWAY1 = "/way"
SlashCmdList.QUESTKILLXPWAY = AddWay


-- ------------------------------------------------------------ for QuestKillXP.lua
-- The quest page's "Where" lines: a mark on the NPC's own map. One at a
-- time (user, 2026-12-12: every click added another star): a new one takes
-- the last one's place; the same place clicked again takes it away.
-- Marks set with /way itself are left alone.
local pageMark
ns.AddWayAt = function(mapID, x, y, note)
	DB = ns.db
	local last = pageMark
	pageMark = nil
	local same = last and last.mapID == mapID and math.abs(last.x - x) < 0.05 and math.abs(last.y - y) < 0.05
	if last then
		for _, m in ipairs(wayMarks) do
			if m == last then RemoveWay(last) break end
		end
	end
	if same then
		print("|cffffd100/way|r removed.")
		return false
	end
	local before = #wayMarks
	PlaceWay(mapID, x, y, note)
	if #wayMarks > before then pageMark = wayMarks[#wayMarks] end
	ShowArrow()
	return pageMark ~= nil
end
ns.ShowArrow = function() DB = ns.db ShowArrow() end
-- For the intro: a mark a little east of the player (on) and gone again (off).
local demoMark
ns.WayDemo = function(on)
	if not on then
		if demoMark then RemoveWay(demoMark) end
		demoMark = nil
		return
	end
	if demoMark then return end
	local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	local pos = mapID and C_Map.GetPlayerMapPosition and Try(C_Map.GetPlayerMapPosition, mapID, "player")
	if not pos then return end
	local x, y = pos:GetXY()
	if not (x and y) then return end
	DB = DB or ns.db
	ns.wayQuiet = true
	local before = #wayMarks
	pcall(AddWay, ("%.1f %.1f Tour example"):format(math.min(99, x * 100 + 3), y * 100))
	ns.wayQuiet = nil
	if #wayMarks > before then demoMark = wayMarks[#wayMarks] end
end

end)
