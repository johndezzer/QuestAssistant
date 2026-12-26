-- QuestAssistant: the quest log's headers in sections: zones, dungeons, your
-- class, professions (user, 2026-12-23). A click on a section folds it.
--
-- The game lays its list out itself (QuestScrollFrame.Contents, a
-- VerticalLayoutFrame); right after each layout its rows are only moved
-- (SetPoint) or hidden, nothing is written into them, and the sections'
-- lines are UIParent's, clipped to the list: a child of the world map taints
-- it (MapZones.lua). The objectives and the round marks hang on their quest's
-- row, so they move along.
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()

local _, CLASS = UnitClass("player")
local ORDER = { "zone", "dungeon", "class", "prof" }
local LOOK = {
	zone = { name = "Zones", icon = "Interface\\Icons\\INV_Misc_Map_01", r = 0.88, g = 0.72, b = 0.38 },
	dungeon = { name = "Dungeons", icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", r = 0.44, g = 0.69, b = 0.94 },
	class = { name = "Class", icon = "Interface\\Icons\\ClassIcon_" .. (CLASS or "Warrior"), r = 0.66, g = 0.61, b = 0.94 },
	prof = { name = "Professions", icon = "Interface\\Icons\\Trade_BlackSmithing", r = 0.56, g = 0.81, b = 0.42 },
}
local LINE_H = 24                        -- a section's line
local BADGE = 24                         -- right of the list's rows: a section's number of tracked quests, in a circle
local ABOVE, ABOVE_FIRST = 10, 6         -- the space over it
local HEAD_GAP, AFTER_QUEST = 6, 4       -- over a header, as the game has it

-- ------------------------------------------------------------ which section
-- Questie's quest categories (a negative zoneOrSort) that are a class or a
-- profession; its "Crafting" is an area number.
local SORT = { [16941] = "prof" }
for _, id in ipairs({ -61, -81, -82, -141, -161, -162, -261, -262, -263, -372, -395 }) do SORT[id] = "class" end
for _, id in ipairs({ -24, -101, -121, -181, -182, -201, -264, -304, -324, -371, -373, -377 }) do SORT[id] = "prof" end
local PROFS = { "Crafting", "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "First Aid", "Alchemy",
	"Blacksmithing", "Leatherworking", "Engineering", "Tailoring", "Enchanting", "Inscription", "Jewelcrafting", "Archaeology" }
-- Questie counts them as dungeons (ZoneQuests.lua).
local BATTLEGROUNDS = { [2597] = true, [3277] = true, [3358] = true, [3820] = true, [4384] = true, [4710] = true }

local function Try(f, ...)
	local ok, a = pcall(f, ...)
	if ok then return a end
end

-- A header's name -> its section; the dungeons once Questie's list is there.
local names, dungeonsRead
local function Names()
	if not names then
		names = {}
		for _, t in ipairs({ _G.LOCALIZED_CLASS_NAMES_MALE or {}, _G.LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
			for _, name in pairs(t) do names[name] = "class" end
		end
		for _, name in ipairs(PROFS) do names[name] = "prof" end
	end
	if not dungeonsRead then
		local zdb = ns.QModule and ns.QModule("ZoneDB")
		local list = zdb and zdb.GetDungeons and Try(zdb.GetDungeons, zdb)
		if type(list) == "table" and next(list) then
			dungeonsRead = ns.QuestieReady()
			for area, d in pairs(list) do
				if not BATTLEGROUNDS[area] then
					local name = zdb.GetLocalizedDungeonName and Try(zdb.GetLocalizedDungeonName, zdb, area)
					if type(name) == "string" then names[name] = names[name] or "dungeon" end
					if type(d) == "table" and type(d[1]) == "string" then names[d[1]] = names[d[1]] or "dungeon" end
				end
			end
		end
	end
	return names
end

-- ------------------------------------------------------------ the headers' levels
-- Zones by uiMap: their usual levels, those Forever added from Zone Info:
-- Forever by Vaniron, as Professions Assistant has them. No cities.
local ZONES = {
	[1416] = "30-40", [1417] = "30-40", [1418] = "35-45", [1419] = "45-55", [1428] = "50-58", -- Alterac Mountains, Arathi Highlands, Badlands, Blasted Lands, Burning Steppes
	[1430] = "55-60", [1426] = "1-10", [1431] = "18-30", [1423] = "53-60", [1429] = "1-10",   -- Deadwind Pass, Dun Morogh, Duskwood, Eastern Plaguelands, Elwynn Forest
	[1424] = "20-30", [1432] = "10-20", [1433] = "15-25", [1427] = "43-50", [1421] = "10-20", -- Hillsbrad Foothills, Loch Modan, Redridge Mountains, Searing Gorge, Silverpine Forest
	[1434] = "30-45", [1435] = "35-45", [1425] = "40-50", [1420] = "1-10", [1436] = "10-20",  -- Stranglethorn Vale, Swamp of Sorrows, The Hinterlands, Tirisfal Glades, Westfall
	[1422] = "51-58", [1437] = "20-30",                                                       -- Western Plaguelands, Wetlands
	[1440] = "18-30", [1447] = "45-55", [1439] = "10-20", [1443] = "30-40", [1411] = "1-10",  -- Ashenvale, Azshara, Darkshore, Desolace, Durotar
	[1445] = "35-45", [1448] = "48-55", [1444] = "40-50", [1450] = "1-60", [1412] = "1-10",   -- Dustwallow Marsh, Felwood, Feralas, Moonglade, Mulgore
	[1451] = "55-60", [1442] = "15-27", [1446] = "40-50", [1438] = "1-10", [1413] = "10-25",  -- Silithus, Stonetalon Mountains, Tanaris, Teldrassil, The Barrens
	[1441] = "25-35", [1449] = "48-55", [1452] = "55-60",                                     -- Thousand Needles, Un'Goro Crater, Winterspring
	[2482] = "60", [2521] = "1-12", [2548] = "35-45", [2652] = "35-45",                       -- Hyjal, Zephras Isle, Riverglades, Shen'dralas
}
-- Dungeons by area, as Dungeon Journal by Exehn has them, one with several
-- wings from its lowest to its highest; the raids are for 60.
local DUNGEONS = {
	[2437] = "13-18", [16919] = "13-20", [16611] = "15-22", [718] = "15-24", [1581] = "17-26", -- Ragefire Chasm, Hall of Thanes, Ruins of Lordaeron, Wailing Caverns, The Deadmines
	[209] = "20-30", [717] = "24-32", [719] = "24-32", [16732] = "26-33",                      -- Shadowfang Keep, The Stockade, Blackfathom Deeps, Excavation Site: Wetlands
	[279] = "28-35", [16544] = "28-35", [16560] = "28-35",                                     -- Dalaran, City of Dalaran inside and outside
	[721] = "29-38", [491] = "29-38", [796] = "30-46", [16550] = "35-42", [722] = "37-46",     -- Gnomeregan, Razorfen Kraul, Scarlet Monastery, The Drowned City, Razorfen Downs
	[16842] = "40-47", [1337] = "41-51", [1176] = "44-54", [2100] = "46-55", [16620] = "48-55", -- Krol'dok Stronghold, Uldaman, Zul'Farrak, Maraudon, Alcaz Prison
	[1417] = "50-60", [1477] = "50-60", [1584] = "52-60", [2557] = "54-60", [1583] = "55-60",  -- Sunken Temple (both), Blackrock Depths, Dire Maul, Blackrock Spire
	[16554] = "55-60", [2017] = "58-60", [2057] = "58-60", [16667] = "58-60",                  -- Blackmaw Hold, Stratholme, Scholomance, Shaper's Terrace
	[1977] = "60", [2159] = "60", [2677] = "60", [2717] = "60", [3428] = "60", [3429] = "60", [3456] = "60",
	[616] = "60", -- Mount Hyjal, should its map be named otherwise
}

-- A header's name -> its levels; nil: none known (a city, a class).
local levels
local function Levels(title)
	if not levels then
		levels = { Dalaran = "28-35", ["Sunken Temple"] = "50-60", ["The Temple of Atal'Hakkar"] = "50-60" }
		for area, range in pairs(DUNGEONS) do
			local name = C_Map.GetAreaInfo and Try(C_Map.GetAreaInfo, area)
			if type(name) == "string" then levels[name] = range end
		end
		for map, range in pairs(ZONES) do
			local info = Try(C_Map.GetMapInfo, map)
			if type(info) == "table" and type(info.name) == "string" then levels[info.name] = range end
		end
	end
	return title and levels[title]
end

-- A quest's section, for a header the names don't tell: Questie's, else the
-- game's tag (81 dungeon, 62 raid). Kept once Questie has told it.
local questKind = {}
local function QuestKind(q)
	if questKind[q] then return questKind[q] end
	local qdb, zdb = ns.QModule and ns.QModule("QuestieDB"), ns.QModule and ns.QModule("ZoneDB")
	local zos = qdb and qdb.QueryQuestSingle and Try(qdb.QueryQuestSingle, q, "zoneOrSort")
	if type(zos) == "number" and zos ~= 0 then
		local kind = SORT[zos]
		if not kind then
			local dungeon = zos > 0 and not BATTLEGROUNDS[zos] and zdb and zdb.IsDungeonZone and Try(zdb.IsDungeonZone, zos)
			kind = dungeon and "dungeon" or "zone"
		end
		if ns.QuestieReady() then questKind[q] = kind end
		return kind
	end
	local tag = C_QuestLog.GetQuestTagInfo and Try(C_QuestLog.GetQuestTagInfo, q)
	local id = type(tag) == "table" and ns.Plain(tag.tagID)
	return (id == 81 or id == 62) and "dungeon" or "zone"
end

-- By name, else what more than half of its quests are, else a zone.
local function HeaderKind(h)
	local kind = h.title and Names()[h.title]
	if kind then return kind end
	local count = {}
	for _, q in ipairs(h.quests) do
		local k = QuestKind(q)
		count[k] = (count[k] or 0) + 1
	end
	for k, n in pairs(count) do
		if n * 2 > #h.quests then return k end
	end
	return "zone"
end

-- The log's headers by their place in it: { title, quests, kind }. Quests
-- under a folded header are in the log too.
local function ReadHeaders()
	local heads, cur = {}, nil
	for i = 1, tonumber((C_QuestLog.GetNumQuestLogEntries())) or 0 do
		local info = C_QuestLog.GetInfo(i)
		if info and info.isHeader then
			cur = { title = ns.Plain(info.title), quests = {} }
			heads[i] = cur
		elseif info and cur and not (info.isTask or info.isHidden or info.isBounty) then
			local q = ns.Plain(info.questID)
			if q then cur.quests[#cur.quests + 1] = q end
		end
	end
	for _, h in pairs(heads) do h.kind = HeaderKind(h) end
	return heads
end

-- ------------------------------------------------------------ the sections' lines
local clip            -- UIParent's, over the list and cut to it
local lines = {}      -- by section: its line
local ticks = {}      -- a header's tick each: all its quests on the tracker
local Refresh

local function Folds()
	local db = QuestAssistantDB
	if type(db) ~= "table" then return {} end
	if type(db.logFold) ~= "table" then db.logFold = {} end
	return db.logFold
end

local function Searching()
	local box = QuestScrollFrame.SearchBox
	return box and (box:GetText() or "") ~= "" or false
end

-- A line scrolled out of the list must not take the clicks of what is there.
local function MouseInside()
	local scroll, h = QuestScrollFrame:GetVerticalScroll() or 0, QuestScrollFrame:GetHeight() or 0
	for _, l in pairs(lines) do
		if l:IsShown() then
			local top = l.y - scroll
			l:EnableMouse(top >= -LINE_H / 2 and top + LINE_H / 2 <= h)
		end
	end
	for _, t in ipairs(ticks) do
		if t:IsShown() then t:EnableMouse(t.y >= scroll and t.y <= scroll + h) end
	end
end

local function Line(kind)
	local l = lines[kind]
	if l then return l end
	local look = LOOK[kind]
	l = CreateFrame("Button", nil, clip)
	l:SetHeight(LINE_H)
	l.y = 0
	local icon = l:CreateTexture(nil, "ARTWORK")
	icon:SetSize(16, 16)
	icon:SetPoint("LEFT", 4, 0)
	icon:SetTexture(look.icon)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	local name = l:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	name:SetPoint("LEFT", icon, "RIGHT", 6, 0)
	local file, size, flags = name:GetFont()
	if file and size then name:SetFont(file, size + 2, flags) end   -- 2 over the game's large (user)
	name:SetText(look.name)
	name:SetTextColor(look.r, look.g, look.b)
	-- How many of its quests are tracked, in a circle right of the plus
	-- (user, 2026-12-24, 2026-12-25).
	local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
	local ring = l:CreateTexture(nil, "BORDER")
	ring:SetTexture(DISC)
	ring:SetVertexColor(look.r, look.g, look.b)
	ring:SetSize(20, 20)
	ring:SetPoint("CENTER", l, "RIGHT", -BADGE / 2 + 1, 0)
	local disc = l:CreateTexture(nil, "ARTWORK")
	disc:SetTexture(DISC)
	disc:SetVertexColor(0.08, 0.06, 0.05)
	disc:SetSize(17, 17)
	disc:SetPoint("CENTER", ring)
	l.count = l:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	l.count:SetPoint("CENTER", ring)
	l.count:SetTextColor(look.r, look.g, look.b)
	-- The game's own plus and minus, in the column of its headers' ones.
	l.sign = l:CreateTexture(nil, "ARTWORK")
	l.sign:SetPoint("CENTER", l, "RIGHT", -BADGE - 16, 0)
	local under = l:CreateTexture(nil, "ARTWORK")
	under:SetColorTexture(look.r, look.g, look.b, 0.7)
	under:SetHeight(1)
	under:SetPoint("BOTTOMLEFT")
	under:SetPoint("BOTTOMRIGHT", -BADGE, 0)
	local glow = l:CreateTexture(nil, "HIGHLIGHT")
	glow:SetPoint("TOPLEFT")
	glow:SetPoint("BOTTOMRIGHT", -BADGE, 0)
	glow:SetColorTexture(look.r, look.g, look.b, 0.12)
	l:SetScript("OnClick", function()
		if Searching() then return end   -- every section is open while searching
		local folds = Folds()
		folds[kind] = not folds[kind] or nil
		if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
		Refresh()
	end)
	lines[kind] = l
	return l
end

-- ------------------------------------------------------------ a wider panel
-- The map's quest panel this much wider, so the names and the XP both fit
-- (user, 2026-12-24). Only the panel and the window's border grow, to the
-- right: the map frame keeps its size, else the game works the map's scale
-- out anew for it. A quest's page keeps the game's width: it is made for it.
-- As wide as its columns need (user, 2026-12-25: the names' one took all the
-- room left over): worked out by Arrange.
local need = 62
local extra = 0       -- how much wider it is now
local own             -- the panel as the game has it: its width and points

local function Widen()
	local map, log = WorldMapFrame, QuestMapFrame
	local border = map.BorderFrame
	if not own then return end
	local details = log.QuestsFrame and log.QuestsFrame.DetailsFrame
	local want = (not log:IsShown() or details and details:IsShown()) and 0 or need
	if want == extra then return end
	if InCombatLockdown() and (log:IsProtected() or border:IsProtected()) then return end
	extra = want
	log:SetWidth(own.width + want)
	for _, p in ipairs(own) do log:SetPoint(p[1], p[2], p[3], p[4] + want, p[5]) end
	border:SetPoint("BOTTOMRIGHT", map, "BOTTOMRIGHT", want, 0)
	-- its background is the map frame's child: held to the border all the same
	if border.Bg then border.Bg:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -2, 2) end
	if ns.PaintMapTabs then ns.PaintMapTabs() end
end

-- ------------------------------------------------------------ the XP column
-- On each section and header: the XP of its quests ready to turn in (green)
-- and of those in progress (yellow), as the tracker and the XP bar count them:
-- the tracked ones only (user, 2026-12-24, 2026-12-25). One column (user,
-- 2026-12-25): a quest's own XP in its colour; on a section or a header
-- "green / yellow", to the left over the empty room there, so no lines
-- between columns on those. Before it a narrow column with the quest's signs,
-- the zone lists' own (elite dragon, dungeon eye), in place of the game's
-- "(Elite)", "(Dungeon)". Thin lines around the quests and between the columns.
local RIGHT = 298                        -- the headers' right edge, in the list as the game has it
local HEAD_W, QUEST_W = 289, 290         -- a header's and a quest row's width
local SIGN_W = 26                        -- the plus's button with its margin
local GAP = 4
local NAME_FROM = 16                     -- a header's name starts here
local NAME_END = 244                     -- the names' column ends here: the game's objectives, 205 wide, whole
local ICON = 16                          -- a quest's sign
local rows, labels = {}, {}              -- rows: { quests, line (a section's), head or quest (the game's row), level (a head's), y (its middle) }

-- 850, 3.7k, 12.25k
local function Short(n)
	if n < 1000 then return tostring(math.floor(n + 0.5)) end
	return (("%.2f"):format(n / 1000):gsub("0+$", ""):gsub("%.$", "")) .. "k"
end

-- "1.95k / 10.9k": ready green, in progress yellow; one of them alone, or "".
local function Sums(ready, pending)
	local a = ready > 0 and "|cff66ff66" .. Short(ready) .. "|r" or ""
	local b = pending > 0 and "|cffffd100" .. Short(pending) .. "|r" or ""
	return a .. (a ~= "" and b ~= "" and "|cff999999 / |r" or "") .. b
end

local function Label(i)
	local l = labels[i]
	if l then return l end
	l = { xp = clip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"),
		level = clip:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall") }
	for _, key in ipairs({ "elite", "dungeon" }) do
		l[key] = clip:CreateTexture(nil, "ARTWORK")
		l[key]:SetSize(ICON, ICON)
		l[key]:Hide()
	end
	labels[i] = l
	return l
end

-- The rows' right edge: the section's circles stand right of it.
local function Right() return RIGHT + extra - BADGE end

-- A header's name ends before its numbers (gap: from the plus's button).
local function NameRoom(f, gap)
	if f.ButtonText and f.CollapseButton then f.ButtonText:SetPoint("RIGHT", f.CollapseButton, "LEFT", -gap, 0) end
end

-- A quest's signs as in the tracker and the zone lists (QuestChain.lua); the
-- game's own tag until Questie has loaded.
local TAG_ELITE, TAG_DUNGEON = 1, 81
local function Marks(q)
	local elite, dungeon
	if ns.QuestMarks then elite, dungeon = ns.QuestMarks(q, false) end
	if not (elite or dungeon) and C_QuestLog.GetQuestTagInfo then
		local tag = Try(C_QuestLog.GetQuestTagInfo, q)
		local id = type(tag) == "table" and tag.tagID
		elite, dungeon = id == TAG_ELITE, id == TAG_DUNGEON and "dungeon" or nil
	end
	return elite and "elite" or nil, dungeon
end

-- A quest's row as wide as the headers, its name up to `nameTo` (in the
-- list), the game's own signs unseen. The name may take another number of
-- lines then: the row's height follows (the game worked it out for the name
-- as it was).
local muted = {}   -- the game's signs made unseen
local function ShapeQuest(f, nameTo)
	local box, text = f.Checkbox, f.Text
	if not (box and text) then return end
	for _, key in ipairs({ "TagText", "TagTexture", "StorylineTexture" }) do
		local t = f[key]
		if t then
			t:SetAlpha(0)
			muted[t] = true
		end
	end
	local before = text:GetHeight()
	local w = QUEST_W + Right() - RIGHT
	f:SetWidth(w)
	text:SetPoint("RIGHT", box, "LEFT", nameTo - ((f.leftPadding or 0) + w - 14), 0)
	local after = text:GetHeight()
	if math.abs(after - before) > 0.5 then f:SetHeight(f:GetHeight() + after - before) end
end

-- The rows' numbers and signs; returns the columns' edges, left to right:
-- { name (where the quests' names end, their signs start), x (the XP), sign
-- (the plus), level (the middle of the headers' levels) }. By every quest, a
-- folded section's too, and room for a "12.25k" always: the panel keeps its
-- width.
local function ReadXP()
	local log, xpW, slots = ns.log or {}, 0, 0
	local sums, names, levelW = 0, 0, 0   -- of the headers: the widest XP, name's end, levels
	for i, r in ipairs(rows) do
		local ready, pending = 0, 0
		for _, q in ipairs(r.quests) do
			-- a quest's own row shows its XP always
			local counts = r.quest or not ns.Watched or ns.Watched(q, log[q])
			local xp = counts and ns.QuestRewardXP and tonumber((Try(ns.QuestRewardXP, q))) or 0
			if log[q] and log[q].complete then ready = ready + xp else pending = pending + xp end
		end
		local l = Label(i)
		if i == 1 then
			l.xp:SetText("12.25k")
			xpW = l.xp:GetStringWidth() or 0
		end
		l.xp:SetText(Sums(ready, pending))
		local elite, dungeon
		if r.quest then
			xpW = math.max(xpW, l.xp:GetStringWidth() or 0)
			elite, dungeon = Marks(r.quests[1])
		end
		r.signs = {}
		for key, kind in pairs({ elite = elite or false, dungeon = dungeon or false }) do
			if ns.SetMark then ns.SetMark(l[key], kind or nil) end
			if kind and ns.SetMark then table.insert(r.signs, key == "elite" and 1 or #r.signs + 1, l[key]) end
		end
		slots = math.max(slots, #r.signs)
		l.level:SetText(r.level or "")
		if r.level then
			local text = r.head.ButtonText
			local name = text and text.GetUnboundedStringWidth and text:GetUnboundedStringWidth() or 0
			names = math.max(names, NAME_FROM + name)
			levelW = math.max(levelW, l.level:GetStringWidth() or 0)
		end
		if r.head then sums = math.max(sums, l.xp:GetStringWidth() or 0) end
	end
	local sign = Right() - SIGN_W + 1
	local x = math.floor(sign - GAP - xpW - GAP)
	-- The levels, one column without lines (user, 2026-12-26): left of the XP
	-- with some room, nearer to it when a long name needs that.
	local last = sign - GAP - sums - 2 * GAP - levelW / 2
	local level = math.min(last, math.max(sign - GAP - 1.5 * xpW - 2 * GAP - levelW / 2, names + 2 * GAP + levelW / 2))
	return { sign = sign, x = x, level = math.floor(level), name = slots > 0 and x - (slots * (ICON + 2) - 2 + 2 * GAP) or x }
end

local function PlaceXP(col)
	local contents = QuestScrollFrame.Contents
	for i, r in ipairs(rows) do
		local l = labels[i]
		l.xp:ClearAllPoints()
		l.xp:SetShown(r.y ~= nil)   -- else in a folded section
		l.level:ClearAllPoints()
		l.level:SetShown(r.y ~= nil and r.level ~= nil)
		if r.y then
			l.xp:SetPoint("RIGHT", contents, "TOPLEFT", col.sign - GAP, -r.y)
			local w = l.xp:GetStringWidth() or 0
			if r.level then
				l.level:SetPoint("CENTER", contents, "TOPLEFT", col.level, -r.y)
				NameRoom(r.head, col.sign - col.level + (l.level:GetStringWidth() or 0) / 2 + GAP)
			elseif r.head then
				NameRoom(r.head, w > 0 and w + 2 * GAP or GAP)
			end
		end
		-- Side by side in the middle of their column.
		local at = (col.name + col.x) / 2 - (#r.signs - 1) * (ICON + 2) / 2
		for _, t in ipairs(r.signs) do
			t:ClearAllPoints()
			t:SetShown(r.y ~= nil)
			if r.y then t:SetPoint("CENTER", contents, "TOPLEFT", at, -r.y) end
			at = at + ICON + 2
		end
	end
end

-- Beside the log's "Quests: 28/40": the XP of every tracked quest, whatever
-- its section, the tracker's and the XP bar's own sums (user, 2026-12-25).
-- The game's box for the count grows to the left by as much, the search box
-- gives the room.
local searchW            -- the search box as the game has it
local total
local function PlaceTotal()
	local count, text, search = _G.QuestLogCount, _G.QuestLogQuestCount, QuestScrollFrame.SearchBox
	if not (searchW and count and text and ns.ReadyXP) then return end
	if not total then
		total = { width = count:GetWidth(), xp = count:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall") }
	end
	total.xp:SetText(Sums(ns.ReadyXP()))
	local room = total.xp:GetStringWidth() or 0
	total.xp:ClearAllPoints()
	if room > 0 then
		total.xp:SetPoint("RIGHT", text, "LEFT", -2 * GAP, 0)
		room = math.ceil(room) + 2 * GAP
	end
	count:SetWidth(total.width + room)
	search:SetWidth(searchW + extra - room)
end

-- ------------------------------------------------------------ the ticks
-- Right of a header's plus, under the sections' circles: puts all its quests
-- on the tracker or takes them off, folded or not (user, 2026-12-24). The
-- box and the tick of the game's own quests (QuestMapFrame.xml,
-- QuestLogTrackCheckboxTemplate), a bit smaller and faint: under the mouse
-- only brighter. Gold tick: all are on it; grey: some, a click adds the rest.
local TICK_SCALE = 0.85

local function Watched(q)
	local ok, v = pcall(C_QuestLog.GetQuestWatchType, q)
	return ok and ns.Plain(v) ~= nil
end

local function PaintTick(t)
	local n = 0
	for _, q in ipairs(t.quests) do
		if Watched(q) then n = n + 1 end
	end
	t.all = n == #t.quests
	t.check:SetShown(n > 0)
	t.check:SetDesaturated(not t.all)
	t:SetAlpha(t:IsMouseOver() and t:IsMouseEnabled() and 1 or n > 0 and 0.75 or 0.5)
end

local function PaintTicks()
	for _, t in ipairs(ticks) do
		if t:IsShown() then PaintTick(t) end
	end
end

-- Not in combat, as the tracker's order (Tracker.lua). The game may have a
-- limit: what it did not take stays off, and the tick shows it.
local function ClickTick(t)
	if InCombatLockdown() then return end
	local off = t.all
	local manual = Enum and Enum.QuestWatchType and Enum.QuestWatchType.Manual
	for _, q in ipairs(t.quests) do
		if off then
			pcall(C_QuestLog.RemoveQuestWatch, q)
		elseif not Watched(q) then
			if manual then pcall(C_QuestLog.AddQuestWatch, q, manual) else pcall(C_QuestLog.AddQuestWatch, q) end
		end
	end
	if ns.ForgetTrackerOrder then ns.ForgetTrackerOrder() end   -- sorted anew a moment later
	-- Once the tracker is sorted and drawn.
	if not off and ns.TrackerRoom then C_Timer.After(0.6, ns.TrackerRoom) end
	if PlaySound and SOUNDKIT then
		PlaySound(off and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	end
	PaintTicks()
end

local function TickArt(t, layer, atlas, x, y)
	local a = t:CreateTexture(nil, layer)
	a:SetAtlas(atlas, true)
	local w, h = a:GetSize()
	a:SetSize(w * TICK_SCALE, h * TICK_SCALE)
	a:SetPoint("CENTER", x * TICK_SCALE, y * TICK_SCALE)
	return a
end

local function Tick(i)
	local t = ticks[i]
	if t then return t end
	t = CreateFrame("Button", nil, clip)
	t:SetSize(BADGE, 22)                   -- easier to hit than the box
	TickArt(t, "BACKGROUND", "questlog-icon-ticksquare", 0, 0)
	t.check = TickArt(t, "ARTWORK", "questlog-icon-checkmark-yellow", 1, 1)
	t:SetScript("OnClick", ClickTick)
	t:SetScript("OnEnter", function(self) self:SetAlpha(1) end)
	t:SetScript("OnLeave", PaintTick)
	ticks[i] = t
	return t
end

local function PlaceTicks()
	local n = 0
	for _, r in ipairs(rows) do
		if r.head and r.y and r.quests[1] then
			n = n + 1
			local t = Tick(n)
			t.quests, t.y = r.quests, r.y
			t:ClearAllPoints()
			t:SetPoint("CENTER", QuestScrollFrame.Contents, "TOPLEFT", Right() + BADGE / 2 + 1, -r.y)
			t:Show()
			PaintTick(t)
		end
	end
end

-- ------------------------------------------------------------ the thin lines
local strokes, used = {}, 0

-- Each line one screen pixel thick, its edges on whole pixels: with an edge
-- half way between two it was drawn on none or on both (user, 2026-12-24: a
-- line between two quests was gone). So again after each scroll.
local function PlaceStrokes()
	local s = QuestScrollFrame
	local left, top, scale = s:GetLeft(), s:GetTop(), s:GetEffectiveScale()
	local _, high = GetPhysicalScreenSize()
	if not (left and top and scale and high and high > 0) then return end
	local px = 768 / high / scale          -- one pixel, in the list's units
	top = top + (s:GetVerticalScroll() or 0)
	local function Whole(v) return math.floor(v / px + 0.5) end
	for i = 1, used do
		local t = strokes[i]
		local x1, x2 = Whole(left + t.x1), Whole(left + t.x2)
		local y1, y2 = Whole(top - t.y1), Whole(top - t.y2)
		t:ClearAllPoints()
		t:SetPoint("TOPLEFT", s.Contents, "TOPLEFT", x1 * px - left, y1 * px - top)
		t:SetSize(math.max(1, x2 - x1) * px, math.max(1, y1 - y2) * px)
	end
end

-- From x1, y1 to x2, y2 in the list; one of the two pairs is the same.
local function Stroke(x1, y1, x2, y2)
	used = used + 1
	local t = strokes[used]
	if not t then
		t = clip:CreateTexture(nil, "ARTWORK")
		t:SetColorTexture(0.62, 0.5, 0.32, 0.45)
		strokes[used] = t
	end
	t.x1, t.y1, t.x2, t.y2 = x1, y1, x2, y2
	t:Show()
end

local LEFT = 9        -- the headers' left edge
-- A box around each quest of a header (the header's own is the game's).
local function Grid(col, quests, bottom)
	if not quests[1] then return end
	local top, right = quests[1], Right()
	for _, y in ipairs(quests) do Stroke(LEFT, y, right, y) end
	Stroke(LEFT, bottom, right, bottom)
	local last
	for _, x in ipairs({ LEFT, col.name, col.x, col.sign, right }) do
		if x ~= last then Stroke(x, top, x, bottom) end
		last = x
	end
end

local function HideLines()
	for _, l in pairs(lines) do l:Hide() end
	for _, l in ipairs(labels) do
		l.xp:Hide()
		l.level:Hide()
		l.elite:Hide()
		l.dungeon:Hide()
	end
	for _, t in ipairs(strokes) do t:Hide() end
	for _, t in ipairs(ticks) do t:Hide() end
	rows, used = {}, 0
end

-- ------------------------------------------------------------ laying it out
local function Collect()
	local s, all, isHead = QuestScrollFrame, {}, {}
	for _, key in ipairs({ "campaignHeaderFramePool", "campaignHeaderMinimalFramePool", "covenantCallingsHeaderFramePool",
		"headerFramePool", "titleFramePool" }) do
		if s[key] then
			for f in s[key]:EnumerateActive() do
				if f.layoutIndex then
					all[#all + 1] = f
					if key == "headerFramePool" then isHead[f] = true end
				end
			end
		end
	end
	for _, f in ipairs({ s.Contents.StoryHeader, s.Contents.Separator }) do
		if f:IsShown() and f.layoutIndex then all[#all + 1] = f end
	end
	table.sort(all, function(a, b) return a.layoutIndex < b.layoutIndex end)
	return all, isHead
end

-- What hangs on a quest's row without being its child: objectives, the mark.
local function ShowQuest(f, objectives, shown)
	f:SetShown(shown)
	for _, o in ipairs(objectives[f.questID] or {}) do o:SetShown(shown) end
	local mark = f.questID and QuestScrollFrame.Contents:FindButtonByQuestID(f.questID)
	if mark then mark:SetShown(shown) end
end

local folded = {}   -- the rows a folded section hid
local function Arrange()
	local s = QuestScrollFrame
	local contents = s.Contents
	local all, isHead = Collect()
	local heads = ReadHeaders()

	-- What stands before the first header (campaigns) stays where it is.
	local y, groups, block = 0, {}, nil
	for _, f in ipairs(all) do
		if isHead[f] then
			local h = heads[f.questLogIndex]
			local kind = h and h.kind or "zone"
			local g = groups[kind]
			if not g then
				g = { n = 0, quests = {} }
				groups[kind] = g
			end
			for _, q in ipairs(h and h.quests or {}) do
				g.quests[#g.quests + 1] = q
				if not ns.Watched or ns.Watched(q, ns.log and ns.log[q]) then g.n = g.n + 1 end
			end
			block = { f, quests = h and h.quests or {}, level = h and kind ~= "class" and kind ~= "prof" and Levels(h.title) or nil }
			g[#g + 1] = block
		elseif block then
			block[#block + 1] = f
		else
			y = y + (f.topPadding or 0) + f:GetHeight() + (f.bottomPadding or 0)
		end
	end
	HideLines()
	s.Background:SetWidth(math.max(s.Background:GetWidth(), s:GetWidth()))
	if not block then return end

	local objectives = {}
	for o in s.objectiveFramePool:EnumerateActive() do
		local q = o.questID
		if q then
			objectives[q] = objectives[q] or {}
			table.insert(objectives[q], o)
		end
	end

	clip:SetScale(s:GetEffectiveScale() / UIParent:GetEffectiveScale())
	clip:SetFrameStrata(s:GetFrameStrata())
	clip:SetFrameLevel(math.min(9000, s:GetFrameLevel() + 40))
	local wasFolded = folded
	folded = {}
	local folds, open = Folds(), Searching()
	local first = y == 0
	-- The numbers first: how much room they take shapes the quests' rows.
	local rowOf = {}
	local function Row(key, r)
		rows[#rows + 1] = r
		rowOf[key] = r
	end
	for _, kind in ipairs(ORDER) do
		local g = groups[kind]
		if g then
			local l = Line(kind)
			l.count:SetText(g.n)
			Row(l, { quests = g.quests, line = l })
			for _, b in ipairs(g) do
				for i, f in ipairs(b) do
					if i == 1 then
						Row(f, { quests = b.quests, head = f, level = b.level })
					else
						Row(f, { quests = { f.questID }, quest = f })
					end
				end
			end
		end
	end
	local col = ReadXP()
	need = math.max(0, math.ceil(NAME_END + Right() - col.name + BADGE - RIGHT))
	for _, kind in ipairs(ORDER) do
		local g = groups[kind]
		if g then
			local fold = folds[kind] and not open
			local l = Line(kind)
			y = y + (first and ABOVE_FIRST or ABOVE)
			first = false
			l:ClearAllPoints()
			l:SetPoint("TOPLEFT", contents, "TOPLEFT", 4, -y)
			l:SetPoint("TOPRIGHT", contents, "TOPLEFT", Right() + BADGE, -y)
			l.y = y
			l.sign:SetAtlas(fold and "common-button-list-plus" or "common-button-list-minus", true)
			l:Show()
			rowOf[l].y = y + LINE_H / 2
			y = y + LINE_H
			local afterQuest = false
			for _, b in ipairs(g) do
				local tops = {}
				for i, f in ipairs(b) do
					if fold then
						if i == 1 then f:Hide() else ShowQuest(f, objectives, false) end
						folded[f] = true
					else
						if wasFolded[f] then
							if i == 1 then f:Show() else ShowQuest(f, objectives, true) end
						end
						y = y + (i > 1 and (f.topPadding or 0) or afterQuest and AFTER_QUEST or HEAD_GAP)
						f:ClearAllPoints()
						f:SetPoint("TOPLEFT", contents, "TOPLEFT", f.leftPadding or 0, -y)
						if i == 1 then
							f:SetWidth(HEAD_W + Right() - RIGHT)
							rowOf[f].y = y + f:GetHeight() / 2
						else
							ShapeQuest(f, col.name - GAP)
							rowOf[f].y = y + 15   -- the middle of its box
							tops[#tops + 1] = y + 2
						end
						y = y + f:GetHeight() + (f.bottomPadding or 0)
						afterQuest = i > 1
					end
				end
				if not fold then Grid(col, tops, y - 1) end
			end
		end
	end
	contents:SetHeight(math.max(1, y))
	PlaceXP(col)
	PlaceTotal()
	PlaceTicks()
	PlaceStrokes()
	MouseInside()
end

local broken
function Refresh()
	if broken or not clip then return end
	Widen()
	local ok, err = pcall(Arrange)
	-- Its columns need another width than the panel has: that, and once more.
	local had = extra
	if ok and need ~= extra then Widen() end
	if extra ~= had then ok, err = pcall(Arrange) end
	if not ok then
		-- once: the game's own list from its next layout on
		broken = true
		HideLines()
		for t in pairs(muted) do t:SetAlpha(1) end
		if type(QuestAssistant_ReportError) == "function" then QuestAssistant_ReportError("quest log", err) end
	end
end

-- The quests read anew (QuestKillXP.lua, a moment after the game's log
-- changed): laid out again with the new numbers.
function ns.UpdateLogXP()
	if clip and clip:IsVisible() and rows[1] then Refresh() end
end

-- ------------------------------------------------------------ driving it
local function Hook()
	local s = QuestScrollFrame
	clip = CreateFrame("Frame", nil, UIParent)
	clip:SetClipsChildren(true)
	clip:SetAllPoints(s)
	clip:SetShown(s:IsVisible())
	s:HookScript("OnShow", function() clip:Show() end)
	s:HookScript("OnHide", function() clip:Hide() end)
	s:HookScript("OnVerticalScroll", function()
		pcall(MouseInside)
		pcall(PlaceStrokes)
	end)
	hooksecurefunc(s.Contents, "Layout", Refresh)
	-- A quest put on the tracker or taken off: the ticks and the sums, once
	-- for all that changed this moment.
	local watch, soon = CreateFrame("Frame"), false
	if pcall(watch.RegisterEvent, watch, "QUEST_WATCH_LIST_CHANGED") then
		watch:SetScript("OnEvent", function()
			if soon or not clip:IsVisible() then return end
			soon = true
			C_Timer.After(0, function()
				soon = false
				ns.UpdateLogXP()
			end)
		end)
	end
	local log = QuestMapFrame
	own = { width = log:GetWidth() }
	for i = 1, log:GetNumPoints() do own[i] = { log:GetPoint(i) } end
	local function Wide() pcall(Widen) end
	log:HookScript("OnShow", Wide)
	log:HookScript("OnHide", Wide)
	local details = log.QuestsFrame and log.QuestsFrame.DetailsFrame
	if details then
		details:HookScript("OnShow", Wide)
		details:HookScript("OnHide", Wide)
	end
	-- The game sets the search box's width each time, right before this.
	if QuestLogQuests_ShowQuestCount then
		hooksecurefunc("QuestLogQuests_ShowQuestCount", function()
			searchW = s.SearchBox:GetWidth()
			if extra > 0 then s.SearchBox:SetWidth(searchW + extra) end
			pcall(PlaceTotal)
		end)
	end
end

local function Ready()
	local s = _G.QuestScrollFrame
	return s and s.Contents and s.Contents.Layout and s.headerFramePool and s.titleFramePool and s.objectiveFramePool
		and _G.QuestMapFrame and _G.WorldMapFrame and WorldMapFrame.BorderFrame
		and C_QuestLog and C_QuestLog.GetInfo and hooksecurefunc and true or false
end

if Ready() then
	Hook()
else
	local f = CreateFrame("Frame")
	f:RegisterEvent("ADDON_LOADED")
	f:SetScript("OnEvent", function(self)
		if Ready() then
			self:UnregisterAllEvents()
			Hook()
		end
	end)
end

end)
