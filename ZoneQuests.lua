-- Quest Kill XP: the minimap button and its "Quests for you" window
-- (zones and dungeons with quests for you, a row's quest list).
-- Moved out of QuestKillXP.lua (200-locals limit of its main chunk).
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
local Plain, Try, QModule = ns.Plain, ns.Try, ns.QModule
local StartHandDrag, StopHandDrag = ns.StartHandDrag, ns.StopHandDrag
local log = ns.log
-- The saved table (QuestAssistantDB), read through: it is set on login.
local DB = setmetatable({}, {
	__index = function(_, k) return ns.db and ns.db[k] end,
	__newindex = function(_, k, v) if ns.db then ns.db[k] = v end end,
})

-- ------------------------------------------------------------ quest zones
-- A round button by the minimap opens a window with two tabs. Zones: every
-- zone with quests for the player whose level is within 5 of theirs, lowest
-- first. Dungeons: every dungeon with quests the player can do, any level.
-- Data from Questie: a quest's zone is its zoneOrSort (sub-zones folded into
-- their zone, as Questie's own Journey does), "for me" is QuestieDB.IsDoable
-- (race, class, not done, pre-quests, reputation, profession...). Quests in
-- the log count too; how many of them is shown in grey.
local LEVEL_SPAN = 5
-- Levels below / above the player's to list (set with the cogwheel).
local function Span(which)
	local v = tonumber(DB[which == "below" and "zoneBelow" or "zoneAbove"]) or LEVEL_SPAN
	v = math.max(0, math.min(60, math.floor(v)))
	-- Below: no further than level 1.
	if which == "below" then v = math.min(v, math.max(0, (UnitLevel("player") or 1) - 1)) end
	return v
end
-- The minimap button: a quest scroll (the map icon was the same as Spoken_Order's and read as a broken one).
local ZONE_ICON = "Interface\\Icons\\INV_Scroll_03"
local zoneWin, zoneRows = nil, {}

-- Colour by difficulty the way the quest log / Questie do it: Forever's
-- plain GetQuestDifficultyColor(level) uses other thresholds (a level 24
-- quest at 31 came out grey, green in the log). Questie asks the game per
-- quest ID when it can, else uses the classic level rules.
local function LevelHex(level, questId)
	local r, g, b = 1, 1, 1
	local lib = QModule("QuestieLib")
	if lib and lib.GetDifficultyColorPercent then
		local ok, rr, gg, bb = pcall(lib.GetDifficultyColorPercent, lib, level, questId)
		if ok and type(rr) == "number" then
			return ("|cff%02x%02x%02x"):format(math.floor(rr * 255), math.floor(gg * 255), math.floor(bb * 255))
		end
	end
	if GetQuestDifficultyColor then
		local c = Try(GetQuestDifficultyColor, level)
		if type(c) == "table" and c.r then r, g, b = c.r, c.g, c.b end
	end
	return ("|cff%02x%02x%02x"):format(math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
end
ns.LevelHex = LevelHex   -- QuestChain.lua: the chain tooltip

local function OnQuest(q)
	if C_QuestLog and C_QuestLog.IsOnQuest then return Try(C_QuestLog.IsOnQuest, q) and true or false end
	return log[q] ~= nil
end

-- Capitals are not listed (user's wish): a quest given in one goes to the
-- zone it sends you to instead.
local CAPITALS = {
	[1497] = true, [1519] = true, [1537] = true, [1637] = true, [1638] = true, [1657] = true, -- UC, SW, IF, Org, TB, Darn
	[3487] = true, [3557] = true, [3703] = true, [4395] = true, -- Silvermoon, Exodar, Shattrath, Dalaran
}

-- Where a quest sends you: the zone holding most spawns of what its
-- objectives need (mobs, objects, item droppers); with no objectives, where
-- the one who takes it in stands. Capitals don't count; nil if nothing else.
local function QuestDestination(q, qdb, zdb)
	local Q = qdb.QueryQuestSingle
	local tally = {}
	local function AddSpawns(spawns)
		if type(spawns) ~= "table" then return end
		for zone, points in pairs(spawns) do
			if type(zone) == "number" then
				local area = Try(zdb.GetParentZoneId, zdb, zone) or zone
				if not CAPITALS[area] then
					tally[area] = (tally[area] or 0) + (type(points) == "table" and math.max(1, #points) or 1)
				end
			end
		end
	end
	local function NPC(id) if type(id) == "number" then AddSpawns(Try(qdb.QueryNPCSingle, id, "spawns")) end end
	local function Obj(id) if type(id) == "number" then AddSpawns(Try(qdb.QueryObjectSingle, id, "spawns")) end end
	local obj = Try(Q, q, "objectives")
	if type(obj) == "table" then
		for _, o in pairs(obj[1] or {}) do if type(o) == "table" then NPC(o[1]) end end
		for _, o in pairs(obj[2] or {}) do if type(o) == "table" then Obj(o[1]) end end
		for _, o in pairs(obj[3] or {}) do
			if type(o) == "table" and type(o[1]) == "number" and qdb.QueryItemSingle then
				local n = 0
				for _, npc in pairs(Try(qdb.QueryItemSingle, o[1], "npcDrops") or {}) do
					n = n + 1
					if n > 20 then break end
					NPC(npc)
				end
				for _, ob in pairs(Try(qdb.QueryItemSingle, o[1], "objectDrops") or {}) do Obj(ob) end
			end
		end
		if type(obj[5]) == "table" then
			for _, c in pairs(obj[5]) do
				if type(c) == "table" then
					NPC(c[2])
					for _, id in pairs(type(c[1]) == "table" and c[1] or {}) do NPC(id) end
				end
			end
		end
	end
	if not next(tally) then
		local fin = Try(Q, q, "finishedBy")
		if type(fin) == "table" then
			for _, id in pairs(fin[1] or {}) do NPC(id) end
			for _, id in pairs(fin[2] or {}) do Obj(id) end
		end
	end
	local best, most = nil, 0
	for area, n in pairs(tally) do
		if n > most then best, most = area, n end
	end
	return best
end
ns.QuestDestination = QuestDestination   -- QuestChain.lua: is it a dungeon quest

-- Two lists (zones, dungeons) of { name, min, max, taken, quests = {...} },
-- lowest level first; nil when Questie's data is not there.
-- Alterac Valley, Warsong Gulch, Arathi Basin, Eye of the Storm,
-- Strand of the Ancients, Isle of Conquest.
local BATTLEGROUNDS = { [2597] = true, [3277] = true, [3358] = true, [3820] = true, [4384] = true, [4710] = true }

-- Is the quest for this character? Only real conditions count, nothing
-- Questie filters by its own settings (user: Questie must not filter this
-- window, it has its own level range). So: in the log = yes; else Questie's
-- IsDoableVerbose state AVAILABLE (race, class, done, pre-quests, reputation,
-- profession, events). Unlike IsDoable it ignores quests hidden by hand in
-- Questie, and a quest in the log is never "not doable" (IsDoable once said
-- so for Hillsbrad's four, and the zone vanished).
local function ForMe(q, qdb)
	if OnQuest(q) then return true end
	if qdb.IsDoableVerbose then
		local ok, _, _, state = pcall(qdb.IsDoableVerbose, q, false, true, true)
		if ok and state ~= nil then
			local states = qdb.DoableStates or {}
			if state == (states.AVAILABLE or 0) or state == (states.QUEST_LOG or 2) then return true end
			-- "Level too low" is a level rule, and levels are ours: the range above
			-- the player lists quests not takeable yet. Verbose stops at that check,
			-- so the rest (pre-quests, reputation...) comes from IsDoable, which has
			-- no level rule.
			if states.LEVEL_TOO_LOW and state == states.LEVEL_TOO_LOW then
				return Try(qdb.IsDoable, q) and true or false
			end
			return false
		end
	end
	return Try(qdb.IsDoable, q) and true or false
end

local function CollectQuestZones()
	DB.zoneDiag = nil   -- the one-off record of Questie's refusals (2026-11-28), no longer kept
	local qdb, zdb = QModule("QuestieDB"), QModule("ZoneDB")
	if not (qdb and zdb and type(qdb.QuestPointers) == "table" and qdb.QueryQuestSingle and qdb.IsDoable
		and zdb.GetParentZoneId and zdb.IsDungeonZone) then return nil end
	local Q = qdb.QueryQuestSingle
	local my = UnitLevel("player") or 1
	local below, above = Span("below"), Span("above")
	local byArea = {}
	for q in pairs(qdb.QuestPointers) do
		local zos = Try(Q, q, "zoneOrSort")
		if type(zos) == "number" and zos > 0 then
			local area = Try(zdb.GetParentZoneId, zdb, zos) or zos
			local level = Try(Q, q, "questLevel")
			if type(level) ~= "number" or level <= 0 then level = Try(Q, q, "requiredLevel") end
			if type(level) ~= "number" or level <= 0 then level = my end
			-- Within OUR level range (the cogwheel), in zones and dungeons alike.
			local doable = level >= my - below and level <= my + above and ForMe(q, qdb)
			if doable and CAPITALS[area] then area = QuestDestination(q, qdb, zdb) end
			-- Battlegrounds are not dungeons (Questie counts them as such): out.
			if area and BATTLEGROUNDS[area] then area = nil end
			local dungeon = area and Try(zdb.IsDungeonZone, area) and true or false
			if area and doable then
				local z = byArea[area]
				if not z then
					local name = dungeon and zdb.GetLocalizedDungeonName and Try(zdb.GetLocalizedDungeonName, zdb, area)
					if not name and C_Map and C_Map.GetAreaInfo then name = Try(C_Map.GetAreaInfo, area) end
					z = { area = area, name = name or ("Zone " .. area), dungeon = dungeon, min = level, max = level, taken = 0, quests = {} }
					byArea[area] = z
				end
				local taken = OnQuest(q)
				z.quests[#z.quests + 1] = { id = q, name = Try(Q, q, "name") or ("Quest " .. q), level = level, taken = taken }
				if level <= z.min or not z.minId then z.min, z.minId = level, q end
				if level >= z.max or not z.maxId then z.max, z.maxId = level, q end
				if taken then z.taken = z.taken + 1 end
			end
		end
	end
	-- Rows the player unticked (DB.zoneOff): dimmed and put last.
	local off = type(DB.zoneOff) == "table" and DB.zoneOff or {}
	for area, z in pairs(byArea) do z.hidden = off[area] and true or nil end
	local zones, dungeons = {}, {}
	-- Also by name, should this client number a battleground differently.
	local bgNames = { ["Warsong Gulch"] = true, ["Arathi Basin"] = true, ["Alterac Valley"] = true,
		["Eye of the Storm"] = true, ["Strand of the Ancients"] = true, ["Isle of Conquest"] = true }
	for area, z in pairs(byArea) do
		if bgNames[z.name] then byArea[area] = nil end
	end
	for _, z in pairs(byArea) do
		table.sort(z.quests, function(a, b)
			if a.level ~= b.level then return a.level < b.level end
			return a.name < b.name
		end)
		local list = z.dungeon and dungeons or zones
		list[#list + 1] = z
	end
	local function ByLevel(a, b)
		if (a.hidden or false) ~= (b.hidden or false) then return not a.hidden end
		if a.min ~= b.min then return a.min < b.min end
		if a.max ~= b.max then return a.max < b.max end
		return a.name < b.name
	end
	table.sort(zones, ByLevel)
	table.sort(dungeons, ByLevel)
	return zones, dungeons
end

-- The hover preview of a zone's quests: a small table beside the list (defined below RowGrid).
local ZoneRowTip, ZoneTipHide

-- The table's columns, in x from the list's left edge (ZT_W wide): zone | levels | quests | elite | dungeon | in log.
-- Elite and dungeon: how many of the zone's quests for you are elite or in a dungeon (user, 2026-12-05).
-- Sizes and grid as the Experience window (user, 2026-11-28; drawn 1.5x before).
-- Columns wider than the text by a margin each side; rows 20 so the text
-- has room above and below to the lines (at 15 it touched them: user).
-- The game's standard fonts, never smaller (user, 2026-12-08): rows and
-- widths grown with them.
-- Each column as wide as its widest text (user, 2026-12-08: "widths by
-- content"): ZoneColumns sets these on every fill; the numbers here only
-- start it off.
local ZT_W, ZT_ROW, ZT_HEAD = 440, 20, 22
local ZT_SPLIT = { 184, 272, 328, 356, 384 }      -- the column borders
local ZT_LVL_MID = (ZT_SPLIT[1] + ZT_SPLIT[2]) / 2
local ZT_PAD = 16 -- a column's room beside its widest text, both sides
local ZT_ICON = ZT_HEAD - 4 -- the elite and dungeon heads' signs
local function TextW(fs)
	return (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0
end
ns.TextW = TextW
-- A column border by number: 0 the left edge, 1-5 ZT_SPLIT, 6 the right.
local function ColX(i)
	if i == 0 then return 0 elseif i == 6 then return ZT_W end
	return ZT_SPLIT[i]
end
-- The tables' cell lines (rows, columns, edges); a try without them (user,
-- 2026-12-08: "without borders"), only the stripes keep the rows apart.
-- Were { 0.6, 0.45, 0.15, 0.45 }: put that back to have them again.
local ZT_LINE = { 0.6, 0.45, 0.15, 0 }

-- Thin vertical lines on the column borders and both edges of a row (or the header).
local function ColumnLines(f)
	f.colLines = {}
	for _ = 0, 6 do
		local l = f:CreateTexture(nil, "BORDER")
		l:SetColorTexture(unpack(ZT_LINE))
		l:SetWidth(1)
		f.colLines[#f.colLines + 1] = l
	end
end

-- The Dungeons tab has no elite and eye columns (user: quests in dungeons are
-- dungeon quests, no signs needed): their two inner lines go, "In log" takes
-- their room.
local function TableCompact(f, inLog, compact)
	if f.colLines then
		f.colLines[5]:SetShown(not compact)
		f.colLines[6]:SetShown(not compact)
	end
	if inLog then
		local x1 = compact and ZT_SPLIT[3] or ZT_SPLIT[5]
		inLog:ClearAllPoints()
		inLog:SetPoint("LEFT", f, "LEFT", x1, 0)
		inLog:SetWidth(ZT_W - x1)
	end
end

-- A text centred in the column between borders i1 and i2 (ColX); placed
-- by PlaceCells.
local function Cell(f, font, i1, i2)
	local s = f:CreateFontString(nil, "OVERLAY", font)
	s:SetJustifyH("CENTER")
	s:SetWordWrap(false)
	f.cells = f.cells or {}
	f.cells[#f.cells + 1] = { s, i1, i2 }
	return s
end

-- A row's (or the header's) cells and lines on the current borders.
local function PlaceCells(f)
	for _, c in ipairs(f.cells or {}) do
		local x1, x2 = ColX(c[2]), ColX(c[3])
		c[1]:ClearAllPoints()
		c[1]:SetPoint("LEFT", f, "LEFT", x1, 0)
		c[1]:SetWidth(math.max(1, x2 - x1))
	end
	for i, l in ipairs(f.colLines or {}) do
		local x = math.min(ColX(i - 1), ZT_W - 1)
		l:ClearAllPoints()
		l:SetPoint("TOPLEFT", f, "TOPLEFT", x, 0)
		l:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", x, 0)
	end
end

-- A row's checkbox: unticked, the zone (or dungeon) is only dimmed and put at the bottom of THIS
-- table (DB.zoneOff[area]); Questie is not touched (user: hide it in our table, not in Questie).
local function SetZoneShown(z, show)
	if not (z and z.area) then return end
	DB.zoneOff = type(DB.zoneOff) == "table" and DB.zoneOff or {}
	DB.zoneOff[z.area] = (not show) or nil
	if zoneWin and zoneWin.Refresh then zoneWin.Refresh() end
end

-- The first version of the checkbox hid the row's quests in Questie (DB.zoneHidden): those are shown
-- in Questie again, once, and the rows stay unticked in our table.
local function UndoQuestieZoneHide()
	if type(DB.zoneHidden) ~= "table" then return end
	local QQ = QModule("QuestieQuest")
	local Q = _G.Questie
	local hidden = type(Q) == "table" and Q.db and Q.db.char and Q.db.char.hidden
	DB.zoneOff = type(DB.zoneOff) == "table" and DB.zoneOff or {}
	for area, rec in pairs(DB.zoneHidden) do
		DB.zoneOff[area] = true
		for _, id in ipairs(type(rec) == "table" and rec.ids or {}) do
			if type(hidden) == "table" then hidden[id] = nil end
			if QQ and type(QQ.UnhideQuest) == "function" then pcall(QQ.UnhideQuest, QQ, id) end
		end
	end
	DB.zoneHidden = nil
end

-- ------------------------------------------------------------ a row's quests
-- Click a row: its quests in a list beside the table. Click a quest there: its page with
-- objectives, description, rewards and the Wowhead link (QuestWowhead.lua). Right-click a row,
-- or "Map": the world map on that zone (a dungeon: the zone with its entrance).

local function OpenZoneMap(z)
	local zdb = QModule("ZoneDB")
	if not (z and zdb and zdb.GetUiMapIdByAreaId and WorldMapFrame) then return end
	local area = z.area
	if z.dungeon and zdb.GetDungeonLocation then
		local loc = Try(zdb.GetDungeonLocation, zdb, z.area)
		local first = type(loc) == "table" and loc[1]
		if type(first) == "table" and type(first[1]) == "number" then area = first[1] end
	end
	local map = Try(zdb.GetUiMapIdByAreaId, zdb, area)
	if not map then
		print("|cffffcc00Quests for you:|r no map for " .. tostring(z.name))
		return
	end
	-- The table would cover the map: it steps aside and comes back when the map closes.
	local wasShown = zoneWin and zoneWin:IsShown()
	if wasShown then
		zoneWin.backAfterMap = true
		zoneWin:Hide()
		if not zoneWin.mapHooked then
			zoneWin.mapHooked = true
			WorldMapFrame:HookScript("OnHide", function()
				if zoneWin.backAfterMap then
					zoneWin.backAfterMap = nil
					zoneWin:Show()
				end
			end)
		end
	end
	if not WorldMapFrame:IsShown() then
		if ToggleWorldMap then pcall(ToggleWorldMap) else pcall(WorldMapFrame.Show, WorldMapFrame) end
	end
	if WorldMapFrame:IsShown() then
		pcall(WorldMapFrame.SetMapID, WorldMapFrame, map)
	elseif wasShown then
		zoneWin.backAfterMap = nil
		zoneWin:Show()
	end
end

-- Each group of the table folds (user: collapse): the ticked rows under the
-- "Zone" header, the unticked under "Hidden zones". Kept per tab.
local function Folded(mode, part)
	return type(DB.zoneFold) == "table" and DB.zoneFold[mode .. part] or false
end

-- "+" / "-" left of the group's name, in the header's gold (the game's
-- plus/minus button pictures did not show here).
local function FoldIcon(parent)
	local t = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	t:SetPoint("LEFT", 6, 0)
	return t
end

local function SetFoldIcon(t, folded)
	t:SetText(folded and "+" or "-")
end

-- Rows as tall as the zone table's, with its lines (user: the quest list and
-- the chain panel the same height and borders as the table on the left).
local QL_W, QL_LINE, QL_MAX = 340, ZT_ROW, 22   -- list width (until filled), line height, lines before it scrolls
local QL_W_MAX = 480 -- the widest the list grows to its lines

-- The table's grid on a row: a line under it, both side edges, and a stripe
-- (shown on every other row by the caller). Also for QuestChain.lua.
local function RowGrid(f)
	f.stripe = f:CreateTexture(nil, "BACKGROUND", nil, 0)
	f.stripe:SetAllPoints(f)
	f.stripe:SetColorTexture(1, 1, 1, 0.06)
	f.stripe:Hide()
	local under = f:CreateTexture(nil, "BORDER")
	under:SetColorTexture(unpack(ZT_LINE))
	under:SetHeight(1)
	under:SetPoint("BOTTOMLEFT")
	under:SetPoint("BOTTOMRIGHT")
	for _, side in ipairs({ "LEFT", "RIGHT" }) do
		local l = f:CreateTexture(nil, "BORDER")
		l:SetColorTexture(unpack(ZT_LINE))
		l:SetWidth(1)
		l:SetPoint("TOP" .. side)
		l:SetPoint("BOTTOM" .. side)
	end
end
ns.RowGrid, ns.ROW_H = RowGrid, ZT_ROW

-- Hover a zone: its quests as a table beside the window (user: row height,
-- borders and the look of the tables, not a plain tooltip). Only to look at:
-- a click on the zone opens the clickable list.
local TIP_W, TIP_MAX = 340, 30
local zoneTip

local function TipRow(i)
	local r = zoneTip.rows[i]
	if r then return r end
	r = CreateFrame("Frame", nil, zoneTip)
	r:SetHeight(ZT_ROW)
	r:SetPoint("TOPLEFT", zoneTip, "TOPLEFT", 8, -44 - (i - 1) * ZT_ROW)
	r:SetPoint("TOPRIGHT", zoneTip, "TOPRIGHT", -8, -44 - (i - 1) * ZT_ROW)
	r.band = r:CreateTexture(nil, "BACKGROUND", nil, 1)
	r.band:SetAllPoints(r)
	r.band:SetColorTexture(1, 0.82, 0.1, 0.12)   -- in your log: the tracker's yellow
	RowGrid(r)
	r.elite = r:CreateTexture(nil, "ARTWORK")
	r.elite:SetSize(ZT_ROW, ZT_ROW)
	r.elite:SetPoint("LEFT", 2, 0)
	r.dungeon = r:CreateTexture(nil, "ARTWORK")
	r.dungeon:SetSize(ZT_ROW, ZT_ROW)
	r.dungeon:SetPoint("LEFT", 22, 0)
	r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.text:SetPoint("LEFT", 46, 0)
	r.text:SetPoint("RIGHT", -44, 0)
	r.text:SetJustifyH("LEFT")
	r.text:SetWordWrap(false)
	r.log = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.log:SetPoint("RIGHT", -4, 0)
	r.log:SetTextColor(0.75, 0.75, 0.75)
	zoneTip.rows[i] = r
	return r
end

local function MakeZoneTip()
	zoneTip = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	zoneTip:SetFrameStrata("TOOLTIP")
	zoneTip:SetClampedToScreen(true)
	zoneTip:SetWidth(TIP_W)
	-- The quest list's look, as it opens in the same place (user,
	-- 2026-12-08: the hover showed a different background): the game's
	-- window frame, the name in its title bar.
	ns.QuestLook(zoneTip)
	zoneTip.title = zoneTip:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	zoneTip.title:SetPoint("TOPLEFT", 14, -5)
	zoneTip.title:SetWidth(TIP_W - 20)
	zoneTip.title:SetJustifyH("LEFT")
	zoneTip.title:SetWordWrap(false)
	zoneTip.hint = zoneTip:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	zoneTip.hint:SetPoint("TOPLEFT", 10, -28)
	zoneTip.hint:SetTextColor(0.5, 0.8, 1)
	zoneTip.hint:SetText("Click: quest list   Right-click: map")
	zoneTip.rows = {}
	if zoneWin then zoneWin:HookScript("OnHide", function() zoneTip:Hide() end) end
	zoneTip:Hide()
end

function ZoneTipHide()
	if zoneTip then zoneTip:Hide() end
end

function ZoneRowTip(self)
	local z = self.zone
	if not z then return end
	-- One of the two beside the table, the later one in place of the other
	-- (user, 2026-12-08: list and preview showed at once). The quest list
	-- open: its own zone gives no preview; another zone, the mouse resting
	-- on it a moment (not just passing over on its way to the list), shuts
	-- the list and previews that zone.
	local p = zoneWin and zoneWin.quests
	if p and p:IsShown() then
		if p.zone and p.zone.area == z.area then return end
		local row = self
		C_Timer.After(0.3, function()
			if row.zone == z and row:IsShown() and row:IsMouseOver() and p:IsShown() then
				p:Hide()
				ZoneRowTip(row)
			end
		end)
		return
	end
	if not zoneTip then MakeZoneTip() end
	GameTooltip:Hide()
	zoneTip.title:SetText(z.name)
	local n = math.min(#z.quests, TIP_MAX)
	local more = #z.quests - n
	for i = 1, n do
		local q, r = z.quests[i], TipRow(i)
		-- Its right end below, once the widest is known.
		r.text:ClearAllPoints()
		r.text:SetPoint("LEFT", z.dungeon and 6 or 46, 0)
		if z.dungeon then
			r.elite:Hide()
			r.dungeon:Hide()
		elseif ns.SetQuestMarks then
			ns.SetQuestMarks(r.elite, r.dungeon, q.id, z.dungeon)
		end
		r.text:SetText(LevelHex(q.level, q.id) .. "[" .. q.level .. "] " .. q.name .. "|r")
		r.log:SetText(q.taken and "in log" or "")
		r.band:SetShown(q.taken and true or false)
		r.stripe:SetShown(i % 2 == 0 and not q.taken)
		r:Show()
	end
	local shown = n
	if more > 0 then
		shown = n + 1
		local r = TipRow(shown)
		r.elite:Hide()
		r.dungeon:Hide()
		r.text:ClearAllPoints()
		r.text:SetPoint("LEFT", z.dungeon and 6 or 46, 0)
		r.text:SetText(("|cff999999... %d more|r"):format(more))
		r.log:SetText("")
		r.band:Hide()
		r.stripe:SetShown(shown % 2 == 0)
		r:Show()
	end
	for i = shown + 1, #zoneTip.rows do zoneTip.rows[i]:Hide() end
	-- As wide as its widest line, as the quest list (user, 2026-12-08).
	local textW, logW = 0, 0
	for i = 1, shown do
		textW = math.max(textW, TextW(zoneTip.rows[i].text))
		logW = math.max(logW, TextW(zoneTip.rows[i].log))
	end
	local reserve = logW > 0 and (logW + 10) or 6
	local W = (z.dungeon and 6 or 46) + textW + reserve + 16
	W = math.max(W, 14 + TextW(zoneTip.title) + 14, TextW(zoneTip.hint) + 20)
	W = math.min(math.ceil(W), QL_W_MAX)
	for i = 1, shown do zoneTip.rows[i].text:SetPoint("RIGHT", -reserve, 0) end
	zoneTip:SetWidth(W)
	zoneTip.title:SetWidth(W - 28)
	zoneTip:SetHeight(44 + math.max(1, shown) * ZT_ROW + 10)
	-- Beside the window, where the quest list opens.
	zoneTip:ClearAllPoints()
	local right = zoneWin:GetRight()
	local screen = UIParent:GetWidth() * UIParent:GetEffectiveScale() / zoneWin:GetEffectiveScale()
	if right and right + W + 2 > screen then
		zoneTip:SetPoint("TOPRIGHT", zoneWin, "TOPLEFT", -2, 0)
	else
		zoneTip:SetPoint("TOPLEFT", zoneWin, "TOPRIGHT", 2, 0)
	end
	zoneTip:Show()
end

local function MakeZoneQuests()
	local p = CreateFrame("Frame", nil, zoneWin, BackdropTemplateMixin and "BackdropTemplate" or nil)
	p:SetWidth(QL_W)
	p:EnableMouse(true)
	-- The game's window frame and quest log background (Look.lua; user,
	-- 2026-12-08, a try): title, Map and close in its title bar.
	ns.QuestLook(p)
	p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	p.title:SetPoint("TOPLEFT", 14, -5)
	p.title:SetWidth(QL_W - 90)
	p.title:SetJustifyH("LEFT")
	p.title:SetWordWrap(false)
	local hint = p:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	hint:SetPoint("TOPLEFT", 10, -28)
	hint:SetText("Click a quest: description, rewards")
	p.hint = hint
	local map = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
	map:SetSize(44, 18)
	map:SetText("Map")
	map:SetPoint("TOPRIGHT", -26, -2)
	map:SetScript("OnClick", function() OpenZoneMap(p.zone) end)
	local close = CreateFrame("Button", nil, p, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 1, 0)
	close:SetScript("OnClick", function() p:Hide() end)
	local scroll = CreateFrame("ScrollFrame", "QuestKillXPZoneQuestsScroll", p, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 8, -44)
	scroll:SetPoint("BOTTOMRIGHT", -8, 8)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(QL_W - 16, 10)
	scroll:SetScrollChild(content)
	p.scroll, p.content, p.lines = scroll, content, {}
	p:HookScript("OnHide", function()
		ns.HideQuestChain()
		if ns.HideListQuest then ns.HideListQuest() end
	end)
	p:Hide()
	return p
end

local FillZoneQuests

-- A group head in the quest list ("Quests", "Hidden"): click folds it.
local function QuestHead(p, i)
	p.heads = p.heads or {}
	local h = p.heads[i]
	if h then return h end
	h = CreateFrame("Button", nil, p.content)
	h:SetHeight(QL_LINE)
	h:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	local bg = h:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(h)
	bg:SetColorTexture(0.45, 0.32, 0.08, 0.35)
	RowGrid(h)
	h.fold = FoldIcon(h)
	h.fold:SetPoint("LEFT", 3, 0)
	h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	h.text:SetPoint("LEFT", 20, 0)
	h:SetScript("OnClick", function(self)
		if type(DB.zoneFold) ~= "table" then DB.zoneFold = {} end
		DB.zoneFold[self.key] = not DB.zoneFold[self.key] or nil
		if p.zone then FillZoneQuests(p.zone) end
	end)
	p.heads[i] = h
	return h
end

local function QuestLine(p, i)
	local b = p.lines[i]
	if b then return b end
	b = CreateFrame("Button", nil, p.content)
	b:SetHeight(QL_LINE)
	b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	RowGrid(b)
	-- Ticked: in "Quests"; unticked: down in "Hidden", faded (user: as the zones).
	b.check = CreateFrame("CheckButton", nil, b, "UICheckButtonTemplate")
	b.check:SetSize(14, 14)
	b.check:SetPoint("LEFT", 2, 0)
	b.check:SetHitRectInsets(0, 0, 0, 0)
	b.check:SetScript("OnClick", function(self)
		if not b.quest then return end
		if type(DB.questOff) ~= "table" then DB.questOff = {} end
		DB.questOff[b.quest] = (not self:GetChecked()) or nil
		if p.zone then FillZoneQuests(p.zone) end
	end)
	-- Two mark columns (QuestChain.lua): elite skull, dungeon sign; empty
	-- ones keep their room, so the names stay in line (user).
	b.elite = b:CreateTexture(nil, "ARTWORK")
	b.elite:SetSize(QL_LINE, QL_LINE)
	b.elite:SetPoint("LEFT", 18, 0)
	b.dungeon = b:CreateTexture(nil, "ARTWORK")
	b.dungeon:SetSize(QL_LINE, QL_LINE)
	b.dungeon:SetPoint("LEFT", 38, 0)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.text:SetPoint("LEFT", 60, 0)
	b.text:SetPoint("RIGHT", -40, 0)
	b.text:SetJustifyH("LEFT")
	b.text:SetWordWrap(false)
	b.log = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.log:SetPoint("RIGHT", -2, 0)
	b.log:SetTextColor(0.6, 0.6, 0.6)
	b:SetScript("OnClick", function(self)
		local show = _G.QuestKillXP_ShowQuest
		-- The details right of this list (the second level).
		if self.quest and type(show) == "function" then show(self.quest, p, "right") end
	end)
	-- Its quest chain in a panel beside the list (QuestChain.lua); the panel
	-- hides itself once the mouse is off both.
	b:SetScript("OnEnter", function(self)
		if self.quest then ns.ShowQuestChain(self, self.quest, p.zone and p.zone.dungeon, p) end
	end)
	p.lines[i] = b
	return b
end

function FillZoneQuests(z)
	local p = zoneWin.quests
	p.zone = z
	p.title:SetText(z.name)
	local off = type(DB.questOff) == "table" and DB.questOff or {}
	local fold = type(DB.zoneFold) == "table" and DB.zoneFold or {}
	local groups = { { key = "qShown", name = "Quests" }, { key = "qHidden", name = "Hidden" } }
	for _, q in ipairs(z.quests) do
		local g = off[q.id] and groups[2] or groups[1]
		g[#g + 1] = q
	end
	local y, k, rows = 0, 0, 0
	for gi, g in ipairs(groups) do
		local h = QuestHead(p, gi)
		h:Hide()
		if #g > 0 then
			h.key = g.key
			h.text:SetText(g.name .. "  |cff999999(" .. #g .. ")|r")
			SetFoldIcon(h.fold, fold[g.key])
			h:ClearAllPoints()
			h:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -y)
			h:SetPoint("TOPRIGHT", p.content, "TOPRIGHT", 0, -y)
			h:Show()
			y, rows = y + QL_LINE, rows + 1
			if not fold[g.key] then
				for _, q in ipairs(g) do
					k = k + 1
					local b = QuestLine(p, k)
					b.quest = q.id
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -y)
					b:SetPoint("TOPRIGHT", p.content, "TOPRIGHT", 0, -y)
					-- A dungeon's list: no sign columns, the names move left (user).
					-- Its right end below, once the widest is known.
					b.text:ClearAllPoints()
					b.text:SetPoint("LEFT", z.dungeon and 20 or 60, 0)
					if z.dungeon then
						b.elite:Hide()
						b.dungeon:Hide()
					elseif ns.SetQuestMarks then
						ns.SetQuestMarks(b.elite, b.dungeon, q.id, z.dungeon)
					end
					b.text:SetText(LevelHex(q.level, q.id) .. "[" .. q.level .. "] " .. q.name .. "|r")
					b.log:SetText(q.taken and "in log" or "")
					b.check:SetChecked(not off[q.id])
					b:SetAlpha(off[q.id] and 0.6 or 1)
					b.stripe:SetShown(k % 2 == 0)
					b:Show()
					y, rows = y + QL_LINE, rows + 1
				end
			end
		end
	end
	for i = k + 1, #p.lines do p.lines[i]:Hide() end
	local fits = rows <= QL_MAX
	-- As wide as its widest line (user, 2026-12-08: "widths by content"),
	-- "in log" after it, and no narrower than the title bar and the hint.
	local textW, logW, headW = 0, 0, 0
	for i = 1, k do
		textW = math.max(textW, TextW(p.lines[i].text))
		logW = math.max(logW, TextW(p.lines[i].log))
	end
	for gi = 1, #groups do
		if p.heads[gi]:IsShown() then headW = math.max(headW, 20 + TextW(p.heads[gi].text) + 8) end
	end
	local reserve = logW > 0 and (logW + 10) or 6
	local edge = fits and 16 or 36
	local W = math.max((z.dungeon and 20 or 60) + textW + reserve, headW) + edge
	W = math.max(W, 14 + TextW(p.title) + 10 + 44 + 26 + 8, TextW(p.hint) + 20)
	W = math.min(math.ceil(W), QL_W_MAX)
	for i = 1, k do
		p.lines[i].text:SetPoint("RIGHT", -reserve, 0)
	end
	p:SetWidth(W)
	p.title:SetWidth(W - 90)
	local bar = p.scroll.ScrollBar or _G["QuestKillXPZoneQuestsScrollScrollBar"]
	if bar then bar:SetShown(not fits) end
	if fits then p.scroll:SetVerticalScroll(0) end
	p.scroll:SetPoint("BOTTOMRIGHT", fits and -8 or -28, 8)
	p.content:SetSize(W - edge, math.max(10, y))
	p:SetHeight(44 + math.max(1, math.min(rows, QL_MAX)) * QL_LINE + 10)
	-- Right of the table, or left of it when there is no room on the right.
	p:ClearAllPoints()
	local right = zoneWin:GetRight()
	local screen = UIParent:GetWidth() * UIParent:GetEffectiveScale() / zoneWin:GetEffectiveScale()
	if right and right + W + 2 > screen then
		p:SetPoint("TOPRIGHT", zoneWin, "TOPLEFT", -2, 0)
	else
		p:SetPoint("TOPLEFT", zoneWin, "TOPRIGHT", 2, 0)
	end
	p:Show()
end

local function ShowZoneQuests(z)
	if not (zoneWin and z) then return end
	zoneWin.quests = zoneWin.quests or MakeZoneQuests()
	local p = zoneWin.quests
	if p:IsShown() and p.zone and p.zone.area == z.area then p:Hide() return end
	GameTooltip:Hide()
	-- The click's list in place of the hover's preview.
	ZoneTipHide()
	-- Another zone: the last one's quest details go (they covered the list).
	if ns.HideListQuest then ns.HideListQuest() end
	FillZoneQuests(z)
end

local function ZoneRow(i)
	local r = zoneRows[i]
	if r then return r end
	local c = zoneWin.content
	r = CreateFrame("Button", nil, c)
	r:SetHeight(ZT_ROW)
	r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	-- Every other row a shade lighter, so the eye keeps its line across.
	r.stripe = r:CreateTexture(nil, "BACKGROUND")
	r.stripe:SetAllPoints(r)
	r.stripe:SetColorTexture(1, 1, 1, 0.06)
	r.stripe:SetShown(i % 2 == 0)
	r.under = r:CreateTexture(nil, "BORDER")
	r.under:SetColorTexture(unpack(ZT_LINE))
	r.under:SetHeight(1)
	r.under:SetPoint("BOTTOMLEFT")
	r.under:SetPoint("BOTTOMRIGHT")
	ColumnLines(r)
	r.check = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
	r.check:SetSize(14, 14)
	r.check:SetPoint("LEFT", 4, 0)
	r.check:SetHitRectInsets(0, 0, 0, 0)
	r.check:SetScript("OnClick", function(self) SetZoneShown(r.zone, self:GetChecked() and true or false) end)
	r.check:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine(self:GetChecked() and "Dim in this list" or "Show normally")
		GameTooltip:Show()
	end)
	r.check:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.name:SetPoint("LEFT", 22, 0)
	r.name:SetJustifyH("LEFT")
	r.name:SetWordWrap(false)
	-- Levels "26 - 28": the dash on the column's middle, the numbers either side of it.
	r.lvMin = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.lvMin:SetJustifyH("RIGHT")
	r.lvDash = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.lvDash:SetText("-")
	r.lvMax = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.lvMax:SetJustifyH("LEFT")
	r.lvOne = Cell(r, "GameFontHighlight", 1, 2)
	r.count = Cell(r, "GameFontHighlight", 2, 3)
	r.elite = Cell(r, "GameFontHighlight", 3, 4)
	r.dungeon = Cell(r, "GameFontHighlight", 4, 5)
	r.inLog = Cell(r, "GameFontHighlight", 5, 6)
	r.inLog:SetTextColor(0.6, 0.6, 0.6)
	r:SetScript("OnEnter", ZoneRowTip)
	r:SetScript("OnLeave", function() GameTooltip:Hide() ZoneTipHide() end)
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r:SetScript("OnClick", function(self, button)
		if button == "RightButton" then OpenZoneMap(self.zone) else ShowZoneQuests(self.zone) end
	end)
	zoneRows[i] = r
	return r
end

-- A row on the current columns.
local function PlaceRow(r)
	PlaceCells(r)
	r.name:SetWidth(ZT_SPLIT[1] - 28)
	r.lvMin:ClearAllPoints()
	r.lvMin:SetPoint("RIGHT", r, "LEFT", ZT_LVL_MID - 6, 0)
	r.lvDash:ClearAllPoints()
	r.lvDash:SetPoint("CENTER", r, "LEFT", ZT_LVL_MID, 0)
	r.lvMax:ClearAllPoints()
	r.lvMax:SetPoint("LEFT", r, "LEFT", ZT_LVL_MID + 6, 0)
end

-- The columns from the texts in rows 1..k and the heads: each its widest
-- text and ZT_PAD; the Dungeons tab without the elite and eye columns. The
-- table no narrower than minW (the title bar's needs): the rest to the
-- names.
local function ZoneColumns(k, compact, minW)
	local hc = zoneWin.headCells or {}
	local function HeadW(key) return hc[key] and TextW(hc[key]) or 0 end
	local name, lo, hi, one, count, elite, dungeon, log =
		TextW(zoneWin.headZone) + 12, 0, 0, HeadW("Levels"), HeadW("Quests"), ZT_ICON, ZT_ICON, HeadW("In log")
	for i = 1, k do
		local r = zoneRows[i]
		name = math.max(name, TextW(r.name))
		lo = math.max(lo, TextW(r.lvMin))
		hi = math.max(hi, TextW(r.lvMax))
		one = math.max(one, TextW(r.lvOne))
		count = math.max(count, TextW(r.count))
		elite = math.max(elite, TextW(r.elite))
		dungeon = math.max(dungeon, TextW(r.dungeon))
		log = math.max(log, TextW(r.inLog))
	end
	-- Levels "26 - 28": the dash in the middle, the wider number both sides.
	local levels = math.max(one, 2 * math.max(lo, hi) + 12)
	local w = {
		22 + math.ceil(name) + 8, -- the checkbox before the names
		math.ceil(levels) + ZT_PAD, math.ceil(count) + ZT_PAD,
		compact and 0 or math.ceil(elite) + ZT_PAD, compact and 0 or math.ceil(dungeon) + ZT_PAD,
		math.ceil(log) + ZT_PAD,
	}
	local total = 0
	for _, v in ipairs(w) do total = total + v end
	if minW and total < minW then w[1] = w[1] + math.ceil(minW - total) end
	total = 0
	for _, v in ipairs(w) do total = total + v end
	local x = 0
	for i = 1, 5 do
		x = x + w[i]
		ZT_SPLIT[i] = x
	end
	ZT_W = total
	ZT_LVL_MID = (ZT_SPLIT[1] + ZT_SPLIT[2]) / 2
end

-- The header on the current columns.
local function PlaceHead()
	local th = zoneWin.th
	if not th then return end
	th:SetWidth(ZT_W)
	PlaceCells(th)
	local hc = zoneWin.headCells or {}
	for key, i in pairs({ eliteHit = 3, dungeonHit = 4 }) do
		local hit = hc[key]
		if hit then
			hit:ClearAllPoints()
			hit:SetPoint("TOPLEFT", th, "TOPLEFT", ColX(i), 0)
			hit:SetPoint("BOTTOMRIGHT", th, "BOTTOMLEFT", ColX(i + 1), 0)
		end
	end
	if zoneWin.headFoldBtn then
		zoneWin.headFoldBtn:SetPoint("BOTTOMRIGHT", th, "BOTTOMLEFT", ZT_SPLIT[1], 0)
	end
	zoneWin.content:SetWidth(ZT_W)
end

local FillZones
local function ToggleFold(part)
	local mode = DB.zoneTab or "zones"
	if type(DB.zoneFold) ~= "table" then DB.zoneFold = {} end
	DB.zoneFold[mode .. part] = not Folded(mode, part) or nil
	FillZones()
end

function FillZones()
	if not zoneWin then return end
	local mode = DB.zoneTab or "zones"
	for tab, m in pairs({ [zoneWin.tabZones] = "zones", [zoneWin.tabDungeons] = "dungeons" }) do
		local on = mode == m
		tab.bg:SetColorTexture(on and 0.55 or 0, on and 0.4 or 0, on and 0.08 or 0, on and 1 or 0.75)
		for _, e in ipairs(tab.edges) do
			if on then e:SetColorTexture(1, 0.82, 0, 1) else e:SetColorTexture(0.6, 0.6, 0.6, 0.9) end
		end
		if on then tab.text:SetTextColor(1, 1, 1) else tab.text:SetTextColor(0.85, 0.85, 0.85) end
	end
	zoneWin.headZone:SetText(mode == "zones" and "Zone" or "Dungeon")
	local compact = mode ~= "zones"
	local hc = zoneWin.headCells or {}
	for _, key in ipairs({ "elite", "dungeon", "eliteHit", "dungeonHit" }) do
		if hc[key] then hc[key]:SetShown(not compact) end
	end

	local my = UnitLevel("player") or 1
	pcall(UndoQuestieZoneHide)
	local zones, dungeons = CollectQuestZones()
	local list = (mode == "zones" and zones or dungeons) or {}
	if not zones then
		zoneWin.sub:SetText("Questie data is not loaded yet.")
	elseif mode == "zones" then
		zoneWin.sub:SetText(("Quest levels %d-%d (you: %d)"):format(math.max(1, my - Span("below")), my + Span("above"), my))
	else
		zoneWin.sub:SetText(("Dungeon quest levels %d-%d (you: %d)"):format(math.max(1, my - Span("below")), my + Span("above"), my))
	end
	local here = GetRealZoneText and Plain(GetRealZoneText())
	local y = 0
	-- A band "Hidden zones" / "Hidden dungeons" above the unticked rows (they come last).
	local head = zoneWin.hiddenHead
	if not head then
		head = CreateFrame("Button", nil, zoneWin.content)
		head:SetHeight(ZT_ROW)
		head:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		head:SetScript("OnClick", function() ToggleFold("Hidden") end)
		head.fold = FoldIcon(head)
		local bg = head:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(head)
		bg:SetColorTexture(0.45, 0.32, 0.08, 0.35)
		for _, x in ipairs({ 0, ZT_W - 1 }) do
			local l = head:CreateTexture(nil, "BORDER")
			l:SetColorTexture(unpack(ZT_LINE))
			l:SetWidth(1)
			l:SetPoint("TOPLEFT", head, "TOPLEFT", x, 0)
			l:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT", x, 0)
		end
		local under = head:CreateTexture(nil, "BORDER")
		under:SetColorTexture(unpack(ZT_LINE))
		under:SetHeight(1)
		under:SetPoint("BOTTOMLEFT")
		under:SetPoint("BOTTOMRIGHT")
		head.text = head:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		head.text:SetPoint("LEFT", 22, 0)
		zoneWin.hiddenHead = head
	end
	head:Hide()
	local foldShown, foldHidden = Folded(mode, "Shown"), Folded(mode, "Hidden")
	if zoneWin.headFold then SetFoldIcon(zoneWin.headFold, foldShown) end
	SetFoldIcon(head.fold, foldHidden)
	local k = 0
	for _, z in ipairs(list) do
		if z.hidden and not head:IsShown() then
			head:ClearAllPoints()
			head:SetPoint("TOPLEFT", zoneWin.content, "TOPLEFT", 0, -y)
			head:SetPoint("TOPRIGHT", zoneWin.content, "TOPRIGHT", 0, -y)
			head.text:SetText(mode == "zones" and "Hidden zones" or "Hidden dungeons")
			head:Show()
			y = y + ZT_ROW
		end
		if (z.hidden and foldHidden) or (not z.hidden and foldShown) then
			-- folded: the row is left out
		else
		k = k + 1
		local r = ZoneRow(k)
		r.zone = z
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", zoneWin.content, "TOPLEFT", 0, -y)
		r:SetPoint("TOPRIGHT", zoneWin.content, "TOPRIGHT", 0, -y)
		r.name:SetText(z.name)
		r.check:SetChecked(not z.hidden)
		if z.hidden then
			r.name:SetTextColor(0.5, 0.5, 0.5)
		elseif z.name == here then
			r.name:SetTextColor(0.4, 1, 0.4)
		else
			r.name:SetTextColor(1, 1, 1)
		end
		-- An unticked row faded, all of it (0.3 was too faint: user).
		r:SetAlpha(z.hidden and 0.6 or 1)
		local one = z.min == z.max
		r.lvOne:SetText(one and (LevelHex(z.min, z.minId) .. z.min .. "|r") or "")
		r.lvMin:SetText(one and "" or (LevelHex(z.min, z.minId) .. z.min .. "|r"))
		r.lvMax:SetText(one and "" or (LevelHex(z.max, z.maxId) .. z.max .. "|r"))
		r.lvDash:SetShown(not one)
		r.count:SetText(#z.quests)
		r.inLog:SetText(z.taken > 0 and z.taken or "")
		local elite, dungeon = 0, 0
		for _, q in ipairs(compact and {} or z.quests) do
			local e, d   -- not "ns.QuestFlags and ns.QuestFlags(...)": an and keeps only the first value, the eye was lost
			if ns.QuestFlags then e, d = ns.QuestFlags(q.id, z.dungeon) end
			if e then elite = elite + 1 end
			if d then dungeon = dungeon + 1 end
		end
		r.elite:SetText(elite > 0 and elite or "")
		r.dungeon:SetText(dungeon > 0 and dungeon or "")
		r:Show()
		y = y + ZT_ROW
		end
	end
	for i = k + 1, #zoneRows do zoneRows[i]:Hide() end
	-- The columns by what they hold now, then everything on them; the
	-- window no narrower than its title bar and the line under it need.
	local MAX_LIST = 480            -- as the Experience window
	local fits = y <= MAX_LIST
	local edge = fits and 20 or 45 -- the window beside the table (scroll bar)
	local bar = 0
	if zoneWin.titleText then
		bar = 8 + TextW(zoneWin.titleText) + 16 + zoneWin.tabZones:GetWidth() + 4
			+ zoneWin.tabDungeons:GetWidth() + 6 + 16 + 34
	end
	ZoneColumns(k, compact, math.max(bar, TextW(zoneWin.sub) + 24) - edge)
	for i = 1, k do
		PlaceRow(zoneRows[i])
		TableCompact(zoneRows[i], zoneRows[i].inLog, compact)
	end
	PlaceHead()
	if zoneWin.th then TableCompact(zoneWin.th, hc["In log"], compact) end
	zoneWin.content:SetHeight(math.max(10, y))
	-- The game gives a quest's own difficulty (the log's colours) only once
	-- it has the quest's data; ask for the listed ones it lacks, once each.
	-- When they arrive (QUEST_DATA_LOAD_RESULT) the window is redrawn.
	if C_QuestLog and C_QuestLog.RequestLoadQuestByID and HaveQuestData then
		zoneWin.asked = zoneWin.asked or {}
		for _, z in ipairs(list) do
			for _, q in ipairs(z.quests) do
				if not zoneWin.asked[q.id] and not Try(HaveQuestData, q.id) then
					zoneWin.asked[q.id] = true
					pcall(C_QuestLog.RequestLoadQuestByID, q.id)
				end
			end
		end
	end
	-- The window as tall as its list; a scroll bar only when it doesn't fit.
	local scroll = zoneWin.scroll
	local bar = scroll.ScrollBar or _G["QuestKillXPZonesScrollScrollBar"]
	if bar then bar:SetShown(not fits) end
	if fits then scroll:SetVerticalScroll(0) end
	zoneWin:SetSize(ZT_W + edge, 44 + ZT_HEAD + math.max(ZT_ROW, math.min(y, MAX_LIST)) + 10)
	scroll:SetPoint("BOTTOMRIGHT", fits and -10 or -30, 10)
	-- The open quest list follows the redrawn rows (closed when its row is gone, e.g. other tab).
	local p = zoneWin.quests
	if p and p:IsShown() then
		local again
		for _, z in ipairs(list) do
			if p.zone and z.area == p.zone.area then again = z break end
		end
		if again then FillZoneQuests(again) else p:Hide() end
	end
end

-- Zones / Dungeons: two tab buttons, a box round each, the chosen one filled
-- gold (user: grey text on the title band was hard to read and did not look
-- like a switch). Colours set in FillZones.
local function ZoneTab(text, mode)
	local b = CreateFrame("Button", nil, zoneWin)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints(b)
	b.edges = {}
	for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", "H" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "H" },
		{ "TOPLEFT", "BOTTOMLEFT", "W" }, { "TOPRIGHT", "BOTTOMRIGHT", "W" } }) do
		local t = b:CreateTexture(nil, "BORDER")
		t:SetPoint(e[1])
		t:SetPoint(e[2])
		if e[3] == "H" then t:SetHeight(1) else t:SetWidth(1) end
		b.edges[#b.edges + 1] = t
	end
	b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.text:SetPoint("CENTER")
	b.text:SetText(text)
	b:SetSize(b.text:GetStringWidth() + 16, 19)
	b:SetScript("OnClick", function()
		DB.zoneTab = mode
		FillZones()
	end)
	return b
end

local function MakeZoneWin()
	zoneWin = CreateFrame("Frame", "QuestKillXPZones", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	zoneWin:SetSize(380, 420)
	-- Scale 1, as the Experience window (user, 2026-11-28; was 1.5x).
	zoneWin:SetScale(1)
	zoneWin:SetPoint("CENTER", 0, 20)
	zoneWin:SetFrameStrata("DIALOG")
	zoneWin:SetToplevel(true)
	zoneWin:SetClampedToScreen(true)
	zoneWin:EnableMouse(true)
	zoneWin:SetMovable(true)
	zoneWin:RegisterForDrag("LeftButton")
	zoneWin:SetScript("OnDragStart", function(self) StartHandDrag(self) end)
	zoneWin:SetScript("OnDragStop", StopHandDrag)
	-- The game's window frame and quest log background (Look.lua; user,
	-- 2026-12-08, a try): the head is its title bar now, no band of ours.
	ns.QuestLook(zoneWin)
	local head = zoneWin:CreateTexture(nil, "BORDER")
	head:SetPoint("TOPLEFT", 6, 0)
	head:SetPoint("TOPRIGHT", -4, 0)
	head:SetHeight(ns.QUEST_BAR)
	head:SetColorTexture(0, 0, 0, 0)
	local title = zoneWin:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("LEFT", head, "LEFT", 8, 0)
	zoneWin.titleText = title
	title:SetText("Quests for you")
	local close = CreateFrame("Button", nil, zoneWin, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 1, 0)
	-- Not HideUIPanel (blocked in combat): hide directly.
	close:SetScript("OnClick", function() zoneWin:Hide() end)
	-- Cogwheel: the level range (levels below / above the player's).
	local gear = CreateFrame("Button", nil, zoneWin)
	gear:SetSize(16, 16)
	gear:SetPoint("RIGHT", head, "RIGHT", -30, 0)
	local gi = gear:CreateTexture(nil, "ARTWORK")
	gi:SetAllPoints(gear)
	if not (gi.SetAtlas and pcall(gi.SetAtlas, gi, "OptionsIcon-Brown", false)) then
		gi:SetTexture("Interface\\Buttons\\UI-OptionsButton")
	end
	gi:SetAlpha(0.8)
	gear:SetScript("OnEnter", function(self)
		gi:SetAlpha(1)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Level range, hidden quests")
		GameTooltip:Show()
	end)
	gear:SetScript("OnLeave", function() gi:SetAlpha(0.8) GameTooltip:Hide() end)

	local set = CreateFrame("Frame", nil, zoneWin, BackdropTemplateMixin and "BackdropTemplate" or nil)
	set:SetSize(220, 58)
	set:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", 0, -2)
	set:SetFrameLevel(zoneWin:GetFrameLevel() + 20)
	-- The auction house lists' look (Look.lua; user, 2026-12-08).
	ns.AHLook(set)
	set:EnableMouse(true)
	set:Hide()
	local function Stepper(y, label, key)
		local l = set:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		l:SetPoint("TOPLEFT", 10, y)
		l:SetText(label)
		local v = set:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		v:SetPoint("TOPRIGHT", set, "TOPRIGHT", -36, y + 1)
		v:SetWidth(24)
		v:SetJustifyH("CENTER")
		local function Show() v:SetText(Span(key)) end
		local function Btn(text, dx, delta)
			local b = CreateFrame("Button", nil, set, "UIPanelButtonTemplate")
			b:SetSize(20, 18)
			b:SetText(text)
			b:SetPoint("TOPRIGHT", set, "TOPRIGHT", dx, y + 3)
			b:SetScript("OnClick", function()
				DB[key == "below" and "zoneBelow" or "zoneAbove"] = math.max(0, math.min(60, Span(key) + delta))
				Show()
				FillZones()
			end)
		end
		Btn("-", -60, -1)
		Btn("+", -10, 1)
		set:HookScript("OnShow", Show)
	end
	Stepper(-10, "Levels below", "below")
	Stepper(-32, "Levels above", "above")

	-- Questie's quests hidden by hand (Questie.db.char.hidden), all shown again in one click:
	-- Questie itself unhides one at a time (My Journey) or by resetting all its settings.
	-- Read from Questie.db.char.hidden AND straight from its saved table QuestieConfig.char[this
	-- character] (Forever keys it "Name Surname"): in game the first gave 0 while the save held 14.
	-- Where they were found is kept in DB.hiddenDiag (no text in the UI).
	local function HiddenTables()
		local out, seen, diag = {}, {}, {}
		local function Add(t, where)
			if type(t) == "table" and not seen[t] then
				seen[t] = true
				out[#out + 1] = t
				local n = 0
				for _ in pairs(t) do n = n + 1 end
				diag[#diag + 1] = where .. "=" .. n
			end
		end
		-- The addon object by _G: "Questie" in this file is our own local function (line 170).
		local Q = _G.Questie
		local db = type(Q) == "table" and Q.db
		Add(db and db.char and db.char.hidden, "db.char")
		local sv = type(_G.QuestieConfig) == "table" and QuestieConfig.char
		if type(sv) == "table" then
			local key = db and db.keys and db.keys.char
			if key and type(sv[key]) == "table" then Add(sv[key].hidden, "sv[" .. tostring(key) .. "]") end
			local name = (UnitNameUnmodified and UnitNameUnmodified("player")) or UnitName("player")
			for k, v in pairs(sv) do
				if type(k) == "string" and type(v) == "table" and name
					and (k == name or k:sub(1, #name + 1) == name .. " " or k:sub(1, #name + 3) == name .. " - ") then
					Add(v.hidden, "sv[" .. k .. "]")
				end
			end
		end
		DB.hiddenDiag = { key = db and db.keys and tostring(db.keys.char), found = table.concat(diag, ", ") }
		return out
	end
	local function HiddenIds()
		local ids, seen = {}, {}
		for _, t in ipairs(HiddenTables()) do
			for id in pairs(t) do
				if not seen[id] then seen[id] = true; ids[#ids + 1] = id end
			end
		end
		return ids
	end
	local unhide = CreateFrame("Button", nil, set, "UIPanelButtonTemplate")
	unhide:SetSize(204, 22)
	unhide:SetPoint("BOTTOM", set, "BOTTOM", 0, 8)
	-- Its own label, set at once and on every opening (the template's text stayed empty in game).
	local label = unhide:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	label:SetPoint("CENTER", 0, 1)
	label:SetDrawLayer("OVERLAY", 7)
	label:SetText("Show hidden quests")
	local function ShowCount()
		local ok, ids = pcall(HiddenIds)
		local n = ok and #ids or 0
		label:SetText(("Show hidden quests (%d)"):format(n))
		label:SetTextColor(1, n > 0 and 0.82 or 0.5, n > 0 and 0 or 0.5)
	end
	ShowCount()
	unhide:SetScript("OnClick", function()
		local L = _G.QuestieLoader
		local QQ = L and L._modules and L._modules.QuestieQuest
		local ok, ids = pcall(HiddenIds)
		if not ok then
			DB.hiddenErr = tostring(ids)
			print("|cffffd200Quest Assistant:|r hidden quests not read: " .. tostring(ids))
		end
		ids = ok and ids or {}
		local okT, tables = pcall(HiddenTables)
		for _, id in ipairs(ids) do
			-- Out of every list it is in first (so a failing redraw can't leave it hidden), then Questie redraws.
			for _, t in ipairs(okT and tables or {}) do t[id] = nil end
			if QQ and type(QQ.UnhideQuest) == "function" then pcall(QQ.UnhideQuest, QQ, id) end
		end
		print(("|cffffd200Quest Assistant:|r %d hidden quests shown again."):format(#ids))
		ShowCount()
		FillZones()
	end)
	set:HookScript("OnShow", ShowCount)
	set:SetHeight(88)
	zoneWin.settings = set   -- the intro opens it
	gear:SetScript("OnClick", function() set:SetShown(not set:IsShown()) end)

	zoneWin.tabDungeons = ZoneTab("Dungeons", "dungeons")
	zoneWin.tabDungeons:SetPoint("RIGHT", gear, "LEFT", -6, 0)
	zoneWin.tabZones = ZoneTab("Zones", "zones")
	zoneWin.tabZones:SetPoint("RIGHT", zoneWin.tabDungeons, "LEFT", -4, 0)

	zoneWin.sub = zoneWin:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	zoneWin.sub:SetPoint("TOPLEFT", 12, -30)
	zoneWin.sub:SetTextColor(0.8, 0.8, 0.8)
	-- The table's header: a band with the column names, lines on the column borders and under it.
	local th = CreateFrame("Frame", nil, zoneWin)
	th:SetSize(ZT_W, ZT_HEAD)
	th:SetPoint("TOPLEFT", zoneWin, "TOPLEFT", 10, -44)
	local thBg = th:CreateTexture(nil, "BACKGROUND")
	thBg:SetAllPoints(th)
	-- The band and the lines as the Experience window's section heads.
	thBg:SetColorTexture(0.45, 0.32, 0.08, 0.6)
	local thLine = th:CreateTexture(nil, "BORDER")
	thLine:SetColorTexture(unpack(ZT_LINE))
	thLine:SetHeight(1)
	thLine:SetPoint("BOTTOMLEFT")
	thLine:SetPoint("BOTTOMRIGHT")
	ColumnLines(th)
	local hZone = th:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	hZone:SetPoint("LEFT", 22, 0)   -- over the zone names (right of the checkboxes)
	hZone:SetText("Zone")
	for _, c in ipairs({
		{ 1, 2, "Levels" }, { 2, 3, "Quests" },
		{ 3, 4, nil, "elite", "Elite" }, { 4, 5, nil, "dungeon", "Dungeon" },
		{ 5, 6, "In log" },
	}) do
		local h = Cell(th, "GameFontHighlight", c[1], c[2])
		zoneWin.headCells = zoneWin.headCells or {}
		zoneWin.headCells[c[4] or c[3]] = h
		-- The elite and dungeon columns: their sign as the head, the word on hover.
		h:SetText(c[3] or (ns.MarkIcon and ns.MarkIcon(c[4], ZT_ICON)) or c[5]:sub(1, 1))
		h:SetTextColor(0.9, 0.8, 0.5)
		if c[5] then
			local hit = CreateFrame("Frame", nil, th) -- placed by PlaceHead
			hit:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				GameTooltip:SetText(c[5])
				GameTooltip:Show()
			end)
			hit:SetScript("OnLeave", GameTooltip_Hide)
			zoneWin.headCells[c[4] .. "Hit"] = hit
		end
	end
	zoneWin.th = th
	zoneWin.headZone = hZone
	-- Click the "Zone" header: fold the ticked rows.
	local fold = CreateFrame("Button", nil, th)
	fold:SetPoint("TOPLEFT")
	fold:SetPoint("BOTTOMRIGHT", th, "BOTTOMLEFT", ZT_SPLIT[1], 0)
	zoneWin.headFoldBtn = fold
	fold:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	fold:SetScript("OnClick", function() ToggleFold("Shown") end)
	zoneWin.headFold = FoldIcon(fold)

	local scroll = CreateFrame("ScrollFrame", "QuestKillXPZonesScroll", zoneWin, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 10, -44 - ZT_HEAD)
	scroll:SetPoint("BOTTOMRIGHT", -30, 10)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(ZT_W, 10)
	scroll:SetScrollChild(content)
	zoneWin.scroll = scroll
	zoneWin.content = content
	zoneWin:SetScript("OnShow", FillZones)
	zoneWin.Refresh = FillZones
	-- Quest data asked for above came in: redraw once the burst is over.
	local redraw
	pcall(zoneWin.RegisterEvent, zoneWin, "QUEST_DATA_LOAD_RESULT")
	zoneWin:SetScript("OnEvent", function(self, _, questId, ok)
		if not (ok and self:IsShown() and self.asked and self.asked[questId]) or redraw then return end
		redraw = true
		C_Timer.After(0.5, function()
			redraw = false
			if zoneWin:IsShown() then FillZones() end
		end)
	end)
	tinsert(UISpecialFrames, "QuestKillXPZones")
	zoneWin:Hide()
end

local function ToggleZones()
	if not zoneWin then MakeZoneWin() end
	if zoneWin:IsShown() then zoneWin:Hide() else zoneWin:Show() end
end

-- The button: through LibDBIcon (Questie brings it) so it sits on the
-- minimap ring like the other addon buttons and can be dragged around it.
-- A round button on the minimap's edge (LibDBIcon's when there, else our
-- own, draggable). o: key (the LibDataBroker name), global (our own
-- button's name), icon, title, hint (its tooltip's second line), onClick,
-- db (where its place is kept), pos (its first place, in degrees).
local function MinimapButton(o)
	local db = o.db
	db.minimapPos = db.minimapPos or o.pos
	local LS = _G.LibStub
	local ldb = LS and LS("LibDataBroker-1.1", true)
	local dbi = LS and LS("LibDBIcon-1.0", true)
	if ldb and dbi then
		local obj = ldb:GetDataObjectByName(o.key) or ldb:NewDataObject(o.key, {
			type = "launcher",
			icon = o.icon,
			label = o.title,
			OnClick = function() o.onClick() end,
			OnTooltipShow = function(tt)
				tt:AddLine(o.title)
				tt:AddLine(o.hint, 1, 1, 1)
			end,
		})
		if obj and not dbi:IsRegistered(o.key) then dbi:Register(o.key, obj, db) end
		return
	end
	-- No LibDBIcon: a plain round button on the minimap's edge, draggable.
	local b = CreateFrame("Button", o.global, Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetSize(20, 20)
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	bg:SetPoint("TOPLEFT", 7, -5)
	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetSize(17, 17)
	icon:SetTexture(o.icon)
	icon:SetPoint("TOPLEFT", 7, -6)
	local ring = b:CreateTexture(nil, "OVERLAY")
	ring:SetSize(53, 53)
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	ring:SetPoint("TOPLEFT")
	local function Place()
		local a = math.rad(db.minimapPos or o.pos)
		local r = (Minimap:GetWidth() / 2) + 5
		b:ClearAllPoints()
		b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
	end
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local cx, cy = GetCursorPosition()
			local s = Minimap:GetEffectiveScale()
			db.minimapPos = math.deg(math.atan2(cy / s - my, cx / s - mx)) % 360
			Place()
		end)
	end)
	b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	b:SetScript("OnClick", function() o.onClick() end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine(o.title)
		GameTooltip:AddLine(o.hint, 1, 1, 1)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Place()
end

local function MakeMinimapButton()
	DB.minimap = type(DB.minimap) == "table" and DB.minimap or {}
	MinimapButton({
		key = "QuestKillXPZones", global = "QuestKillXPMinimapButton", icon = ZONE_ICON,
		title = "Quests for you", hint = "Click: zones and dungeons with quests",
		onClick = ToggleZones, db = DB.minimap, pos = 225,
	})
end


-- ------------------------------------------------------------ for QuestKillXP.lua
ns.MakeMinimapButton = MakeMinimapButton
ns.MinimapButton = MinimapButton
-- For the intro: open (true: it was closed, now open) or close the window.
ns.ShowZones = function(show)
	if show then
		if not zoneWin then MakeZoneWin() end
		if zoneWin:IsShown() then return false end
		zoneWin:Show()
		return true
	end
	if zoneWin then zoneWin:Hide() end
end
-- For the intro: the first row's quest list, and the cogwheel's settings.
ns.ShowFirstZoneQuests = function(on)
	local p = zoneWin and zoneWin.quests
	if on then
		local r = zoneRows[1]
		if r and r.zone and not (p and p:IsShown()) then ShowZoneQuests(r.zone) end
	elseif p then
		p:Hide()
	end
end
ns.ShowZoneSettings = function(on)
	if zoneWin and zoneWin.settings then zoneWin.settings:SetShown(on and true or false) end
end
ns.FirstListedQuest = function()
	local r = zoneRows[1]
	local q = r and r.zone and r.zone.quests and r.zone.quests[1]
	return q and q.id
end
ns.ZoneFrames = function()
	return zoneWin, zoneWin and zoneWin.quests, zoneWin and zoneWin.settings
end
-- For the intro: the Zones tab (the one with the elite and eye columns).
ns.ShowZonesTab = function()
	if zoneWin and DB.zoneTab == "dungeons" then
		DB.zoneTab = "zones"
		FillZones()
	end
end
-- For the intro: the hover preview of the first zone's quests, held open
-- (no mouse over the row, so no OnLeave hides it). Returns the frame.
ns.ShowZonePreview = function(on)
	if not on then
		ZoneTipHide()
		return
	end
	local r = zoneRows[1]
	if r and r.zone and r:IsShown() then
		ZoneRowTip(r)
		return zoneTip and zoneTip:IsShown() and zoneTip or nil
	end
end
-- For the intro: a zone's quest list with one quest's chain panel beside it.
-- A quest whose chain leads to a dungeon first (its panel says so), else any
-- chain; the first zones of the Zones tab are tried in turn.
ns.ShowFirstChain = function(on)
	if not on then
		if ns.TourQuestChain then ns.TourQuestChain(nil) end
		return
	end
	if not (zoneWin and ns.TourQuestChain) then return end
	zoneWin.quests = zoneWin.quests or MakeZoneQuests()
	local p = zoneWin.quests
	for pass = 1, 2 do
		for i = 1, math.min(#zoneRows, 12) do
			local r = zoneRows[i]
			if r and r:IsShown() and r.zone and not r.zone.dungeon then
				FillZoneQuests(r.zone)
				for _, b in ipairs(p.lines) do
					if b:IsShown() and b.quest then
						local _, kind = ns.QuestMarks(b.quest, false)
						if (pass == 2 or kind == "leads") and ns.TourQuestChain(b, b.quest, false, p) then
							return true
						end
					end
				end
			end
		end
	end
	if ns.ShowFirstZoneQuests then ns.ShowFirstZoneQuests(true) end
end
