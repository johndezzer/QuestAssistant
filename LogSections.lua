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
	zone = { name = "Zones", icon = "Interface\\Icons\\INV_Misc_Map_01" },
	dungeon = { name = "Dungeons", icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01" },
	class = { name = "Class", icon = "Interface\\Icons\\ClassIcon_" .. (CLASS or "Warrior") },
	prof = { name = "Professions", icon = "Interface\\Icons\\Trade_BlackSmithing" },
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
-- A header's lowest and highest quest in the log, "32-42" or "36", not the
-- zone's or dungeon's own levels (user, 2026-12-26); nil: no quest tells one.
local function Levels(h)
	return h.low and (h.low == h.high and tostring(h.low) or h.low .. "-" .. h.high) or nil
end

-- "20-30" -> "(20-30)" in the colour of how hard that is at your level, by
-- the rule of Zone Info: Forever's label on the map (user, 2026-12-26): inside
-- the range yellow, under it by its lowest level, over it by nearly its highest.
local function ColorLevels(range)
	local low, high = range:match("^(%d+)%-?(%d*)$")
	low = tonumber(low)
	high = tonumber(high) or low
	local my = UnitLevel("player")
	local c = QuestDifficultyColors and QuestDifficultyColors.difficult
	if low and my < low then
		c = GetRelativeDifficultyColor and GetRelativeDifficultyColor(my, low) or c
	elseif low and my > high then
		c = GetRelativeDifficultyColor and GetRelativeDifficultyColor(my, high - 2) or c
	end
	if not c then return "(" .. range .. ")" end
	return ("|cff%02x%02x%02x(%s)|r"):format(c.r * 255 + 0.5, c.g * 255 + 0.5, c.b * 255 + 0.5, range)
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

-- The log's headers by their place in it: { title, quests, kind, low, high
-- (their levels) }. Quests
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
			if q then
				cur.quests[#cur.quests + 1] = q
				local level = tonumber(ns.Plain(info.level)) or 0
				if level > 0 then
					cur.low = math.min(cur.low or level, level)
					cur.high = math.max(cur.high or level, level)
				end
			end
		end
	end
	for _, h in pairs(heads) do h.kind = HeaderKind(h) end
	return heads
end

-- For the tracker (Tracker.lua): each quest of the log -> its section, as here;
-- how a section looks; their order.
function ns.QuestSections()
	local out = {}
	if not (C_QuestLog and C_QuestLog.GetInfo) then return out end
	for _, h in pairs(ReadHeaders()) do
		for _, q in ipairs(h.quests) do out[q] = h.kind end
	end
	return out
end
ns.SectionLook, ns.SectionOrder = LOOK, ORDER

-- ------------------------------------------------------------ the sections' lines
local clip            -- UIParent's, over the list and cut to it
local rim             -- UIParent's too: the tab's frame, over the rows that scroll under it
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
	icon:SetPoint("LEFT", 10, 0)
	icon:SetTexture(look.icon)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	-- a gold name over a thin line, no band, as the zone's quests on the
	-- next tab (user, 2026-12-28: one look on all the map's tabs, a light one)
	local gold = ns.Look.GOLD
	local name = l:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	ns.Look.Big(name)
	name:SetPoint("LEFT", icon, "RIGHT", 6, 0)
	name:SetText(look.name)
	name:SetTextColor(unpack(gold))
	-- How many of its quests are tracked, in a circle right of the plus
	-- (user, 2026-12-24, 2026-12-25).
	local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
	local ring = l:CreateTexture(nil, "BORDER")
	ring:SetTexture(DISC)
	ring:SetVertexColor(unpack(ns.Look.BRONZE))
	ring:SetSize(20, 20)
	ring:SetPoint("CENTER", l, "RIGHT", -BADGE / 2 + 1, 0)
	local disc = l:CreateTexture(nil, "ARTWORK")
	disc:SetTexture(DISC)
	disc:SetVertexColor(unpack(ns.Look.GROUND))
	disc:SetSize(17, 17)
	disc:SetPoint("CENTER", ring)
	l.count = l:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	l.count:SetPoint("CENTER", ring)
	l.count:SetTextColor(unpack(gold))
	-- The game's own plus and minus, in the column of its headers' ones.
	l.sign = l:CreateTexture(nil, "ARTWORK")
	l.sign:SetPoint("CENTER", l, "RIGHT", -BADGE - 16, 0)
	local under = l:CreateTexture(nil, "ARTWORK")
	under:SetColorTexture(unpack(ns.GRID))
	under:SetHeight(1)
	under:SetPoint("BOTTOMLEFT", 2, 0)
	under:SetPoint("BOTTOMRIGHT", -BADGE, 0)
	local glow = l:CreateTexture(nil, "HIGHLIGHT")
	glow:SetPoint("TOPLEFT", 2, 0)
	glow:SetPoint("BOTTOMRIGHT", -BADGE, 0)
	glow:SetColorTexture(0.35, 0.75, 0.85, 0.10)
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
	if ns.LogGlass then ns.LogGlass() end   -- the map's background, held to the border
	if ns.PaintMapTabs then ns.PaintMapTabs() end
end

-- ------------------------------------------------------------ the XP column
-- The XP of the quests ready to turn in, green; of those in progress nothing
-- (user, 2026-12-27). On each section and header the sum of its tracked ones,
-- as the tracker counts them (user, 2026-12-25), on a quest its own. Before it a narrow column with the headers' levels and
-- the quest's signs,
-- the zone lists' own (elite dragon, dungeon eye), in place of the game's
-- "(Elite)", "(Dungeon)". Each section a table of these columns in the
-- thin quiet lines of Damage's window (user, 2026-12-28).
local RIGHT = 298                        -- the headers' right edge, in the list as the game has it
local HEAD_W, QUEST_W = 289, 290         -- a header's and a quest row's width
local SIGN_W = 26                        -- the plus's button with its margin
local GAP = 4
local NAME_END = 244                     -- the names' column ends here: the game's objectives, 205 wide, whole
local ICON = 16                          -- a quest's sign
local rows, labels = {}, {}              -- rows: { quests, line (a section's), head or quest (the game's row), level (a head's), y (its middle) }

-- 850, 3.7k, 12.25k
local function Short(n)
	if n < 1000 then return tostring(math.floor(n + 0.5)) end
	return (("%.2f"):format(n / 1000):gsub("0+$", ""):gsub("%.$", "")) .. "k"
end

local function Label(i)
	local l = labels[i]
	if l then return l end
	l = { xp = clip:CreateFontString(nil, "OVERLAY", "GameFontNormal"),
		level = clip:CreateFontString(nil, "OVERLAY", "GameFontHighlight") }
	for _, key in ipairs({ "elite", "dungeon" }) do
		l[key] = clip:CreateTexture(nil, "ARTWORK")
		l[key]:SetSize(ICON, ICON)
		l[key]:Hide()
	end
	labels[i] = l
	return l
end

-- The game leaves a strip empty between its list and the scroll bar: the circles
-- and ticks go up to the bar instead, the panel is that much narrower (user,
-- 2026-12-28). Measured: the same however wide the panel is.
local spare = 0
local function Spare()
	local s = QuestScrollFrame
	local left, bar = s:GetLeft(), s.ScrollBar and s.ScrollBar:GetLeft()
	if not (left and bar) then return end
	local room = math.floor(bar - left - extra - RIGHT - GAP)
	spare = room > 0 and room < BADGE * 2 and room or 0
	clip:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", spare, 0)
end

-- The rows' right edge: the section's circles stand right of it.
local function Right() return RIGHT + extra + spare - BADGE end

-- A header's name ends before its numbers (gap: from the plus's button).
local function NameRoom(f, gap)
	if f.ButtonText and f.CollapseButton then f.ButtonText:SetPoint("RIGHT", f.CollapseButton, "LEFT", -gap, 0) end
end

-- A header of the game's in our look (user, 2026-12-28): without its button's
-- art, the name white and as large as the quests'.
local dressed = {}
local function WhiteName(f) f.ButtonText:SetTextColor(unpack(ns.Look.WHITE)) end
local function DressHead(f)
	if not (f.ButtonText and f.GetNormalTexture and f:GetNormalTexture()) then return end
	if not dressed[f] then
		dressed[f] = true
		f:SetNormalFontObject("GameFontHighlightLeft")
		f:SetHighlightFontObject("GameFontHighlightLeft")
		f:GetNormalTexture():SetColorTexture(0, 0, 0, 0)
		if f:GetHighlightTexture() then f:GetHighlightTexture():SetColorTexture(0.35, 0.75, 0.85, 0.25) end
		f:HookScript("OnLeave", WhiteName)   -- the game makes it grey again
	end
	if not f:IsMouseOver() then WhiteName(f) end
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
-- (the plus), level (the middle of the headers' levels) }. By every row, a
-- folded section's too, and room for a "12.25k" always: the panel keeps its
-- width.
local function ReadXP()
	local log, xpW, slots = ns.log or {}, 0, 0
	local levelW = 0   -- the headers' widest levels
	for i, r in ipairs(rows) do
		local ready = 0
		for _, q in ipairs(r.quests) do
			-- a quest's own row: tracked or not
			if log[q] and log[q].complete and (r.quest or not ns.Watched or ns.Watched(q, log[q])) then
				ready = ready + (ns.QuestRewardXP and tonumber((Try(ns.QuestRewardXP, q))) or 0)
			end
		end
		local l = Label(i)
		if i == 1 then
			l.xp:SetText("12.25k")
			xpW = l.xp:GetStringWidth() or 0
		end
		l.xp:SetText(ready > 0 and "|cff66ff66" .. Short(ready) .. "|r" or "")
		xpW = math.max(xpW, l.xp:GetStringWidth() or 0)
		local elite, dungeon
		if r.quest then elite, dungeon = Marks(r.quests[1]) end
		r.signs = {}
		for key, kind in pairs({ elite = elite or false, dungeon = dungeon or false }) do
			if ns.SetMark then ns.SetMark(l[key], kind or nil) end
			if kind and ns.SetMark then table.insert(r.signs, key == "elite" and 1 or #r.signs + 1, l[key]) end
		end
		slots = math.max(slots, #r.signs)
		l.level:SetText(r.level and ColorLevels(r.level) or "")
		if r.level then levelW = math.max(levelW, l.level:GetStringWidth() or 0) end
	end
	local sign = Right() - SIGN_W + 1
	local x = math.floor(sign - GAP - xpW - GAP)
	-- The levels stand over the quests' signs (user, 2026-12-26), whose column
	-- is as wide as they need.
	local signs = math.ceil(math.max(slots > 0 and slots * (ICON + 2) - 2 + 2 * GAP or 0, levelW + 2 * GAP))
	return { sign = sign, x = x, level = x - signs / 2, name = x - signs }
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
			l.xp:SetPoint("CENTER", contents, "TOPLEFT", (col.x + col.sign) / 2, -r.y)
			if r.level then l.level:SetPoint("CENTER", contents, "TOPLEFT", col.level, -r.y) end
			if r.head then NameRoom(r.head, col.sign - col.name + GAP) end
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

-- The search box over it as much wider as the panel.
local searchW            -- as the game has it
local function PlaceSearch()
	if searchW then QuestScrollFrame.SearchBox:SetWidth(searchW + extra - 8) end   -- 8: moved in from the frame (Ground)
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
		t:SetColorTexture(unpack(ns.GRID))
		strokes[used] = t
	end
	t.x1, t.y1, t.x2, t.y2 = x1, y1, x2, y2
	t:Show()
end

local LEFT = 6        -- the table's left edge, clear of the quests' round icons
-- Over each quest of a header, and under the last (or a header without any).
local function QuestLines(quests, bottom)
	for _, y in ipairs(quests) do Stroke(LEFT, y, Right(), y) end
	Stroke(LEFT, bottom, Right(), bottom)
end

-- A section's columns and its two sides, over the headers and quests alike:
-- from the line under its name to the last row's.
local function Columns(col, top, bottom)
	local last
	for _, x in ipairs({ LEFT, col.name, col.x, col.sign, Right() }) do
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

-- A section's headers by their levels, the lowest first (user, 2026-12-26):
-- by the lower number, then the higher; those without levels last,
-- equal ones in the log's own order.
local function ByLevel(a, b)
	if a.low ~= b.low then return a.low < b.low end
	if a.high ~= b.high then return a.high < b.high end
	return a.place < b.place
end

local folded = {}   -- the rows a folded section hid
-- The game's own picture behind the list, in our blue (user, 2026-12-28: a plain
-- ground was dull). It is very dark, a blue laid over it would hide it: so its light
-- alone, tinted, twice, on a ground darker than our windows', which it brings
-- back to about theirs. Without a picture the ground is the windows'.
local UNDER, TINT = { 0.004, 0.016, 0.024 }, { 0.20, 0.50, 0.65 }
local ground, pictures, pictured = nil, {}, nil
local function Picture()
	local from = QuestScrollFrame.Background
	local atlas = from.GetAtlas and from:GetAtlas()
	local file = not atlas and from:GetTexture() or nil
	local now = atlas or file
	if not ground or now == pictured then return end   -- the game may put another one
	pictured = now
	ns.Look.Paint(ground, now and UNDER or ns.Look.GROUND)
	for _, t in ipairs(pictures) do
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

local function Arrange()
	local s = QuestScrollFrame
	local contents = s.Contents
	local all, isHead = Collect()
	local heads = ReadHeaders()
	Spare()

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
			block = { f, quests = h and h.quests or {}, level = h and Levels(h) }
			local low, high = (block.level or ""):match("^(%d+)%-?(%d*)$")
			block.low = tonumber(low) or math.huge
			block.high = tonumber(high) or block.low
			block.place = #g + 1
			g[#g + 1] = block
		elseif block then
			block[#block + 1] = f
		else
			y = y + (f.topPadding or 0) + f:GetHeight() + (f.bottomPadding or 0)
		end
	end
	for _, g in pairs(groups) do table.sort(g, ByLevel) end
	HideLines()
	s.Background:SetWidth(math.max(s.Background:GetWidth(), s:GetWidth()))
	Picture()
	clip:SetScale(s:GetEffectiveScale() / UIParent:GetEffectiveScale())
	clip:SetFrameStrata(s:GetFrameStrata())
	clip:SetFrameLevel(math.min(9000, s:GetFrameLevel() + 40))
	rim:SetScale(clip:GetScale())
	rim:SetFrameStrata(clip:GetFrameStrata())
	rim:SetFrameLevel(clip:GetFrameLevel() + 5)
	if not block then return end

	local objectives = {}
	for o in s.objectiveFramePool:EnumerateActive() do
		local q = o.questID
		if q then
			objectives[q] = objectives[q] or {}
			table.insert(objectives[q], o)
		end
	end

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
	need = math.max(0, math.ceil(NAME_END + Right() - col.name + BADGE - RIGHT - spare))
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
			local afterQuest, top = false, y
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
							DressHead(f)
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
				if not fold then QuestLines(tops, y - 1) end
			end
			if not fold then Columns(col, top, y - 1) end
		end
	end
	contents:SetHeight(math.max(1, y + 3))   -- the last frame's bottom line too
	PlaceXP(col)
	PlaceSearch()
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

-- The list on the ground of our other tabs, in their frame and as large as
-- they are, the game's picture in it (Picture; user, 2026-12-28). The ground is a texture
-- of the list's: a frame of ours in the world map would taint it. Solid, as
-- the lists on the other tabs (user, 2026-12-28).
local grounded, covered = false, false
local function Ground()
	local s, Look = QuestScrollFrame, ns.Look
	local blue = Look.GROUND
	local t = s:CreateTexture(nil, "BACKGROUND", nil, -8)
	-- a little past the panel: the map's own background ends at it (Glass)
	t:SetPoint("TOPLEFT", QuestMapFrame, "TOPLEFT", 0, 4)
	t:SetPoint("BOTTOMRIGHT", QuestMapFrame, "BOTTOMRIGHT", 1, -1)
	Look.Paint(t, blue)
	ground, grounded = t, true
	for i = 1, 2 do
		pictures[i] = s:CreateTexture(nil, "BACKGROUND", nil, i - 8)
		pictures[i]:SetPoint("TOPLEFT", QuestMapFrame, "TOPLEFT")
		pictures[i]:SetPoint("BOTTOMRIGHT", QuestMapFrame, "BOTTOMRIGHT")
		pictures[i]:Hide()
	end
	Picture()
	for inset, color in pairs({ [0] = Look.BRONZE, blue, blue, Look.RIM }) do Look.Edge(rim, inset, color) end
	s.Background:SetAlpha(0)
	if s.BorderFrame then s.BorderFrame:SetAlpha(0) end
	-- the search and the number of quests: over a thin line, clear of the frame
	s.SearchBox:SetHeight(18)
	s.SearchBox:ClearAllPoints()
	s.SearchBox:SetPoint("BOTTOMLEFT", s, "TOPLEFT", 12, 3)
	ns.Field(s.SearchBox, true)
	if QuestLogCount then
		QuestLogCount:SetHeight(18)
		ns.Field(QuestLogCount, true)
	end
end

-- What lies under the side panel. The map window's own background, a stone
-- picture, ends at the panel while our ground is there, else nothing of the
-- world came through. And with one of our lists over the log (ours, Professions
-- Assistant's) the log is unseen: its quests would show through the list.
local function Glass()
	local s, log, border = QuestScrollFrame, QuestMapFrame, WorldMapFrame.BorderFrame
	local drops, was = ns.MapDropsShown and ns.MapDropsShown(), covered
	covered = (ns.MapListShown and ns.MapListShown() or drops) and true or false
	-- both of ours at once: Professions Assistant's lies on top
	if ns.MapListUnseen then ns.MapListUnseen(drops) end
	for _, f in ipairs(log.ContentFrames or { log.QuestsFrame }) do f:SetAlpha(covered and 0 or 1) end
	local on = s:IsVisible() and not covered
	clip:SetShown(on)
	rim:SetShown(on)
	if border.Bg then
		if log:IsVisible() and (covered or on and grounded) then
			border.Bg:SetPoint("BOTTOMRIGHT", log, "BOTTOMLEFT", 0, 0)
		else
			border.Bg:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -2, 2)
		end
	end
	if was and on then Refresh() end   -- not laid out while it was unseen
end

-- ------------------------------------------------------------ driving it
local function Hook()
	local s = QuestScrollFrame
	clip = CreateFrame("Frame", nil, UIParent)
	clip:SetClipsChildren(true)
	clip:SetPoint("TOPLEFT", s)
	clip:SetPoint("BOTTOMRIGHT", s)
	rim = CreateFrame("Frame", nil, UIParent)
	rim:SetAllPoints(QuestMapFrame)
	-- The game fades the map while you walk (its mapFade setting), and with it the
	-- log's ground and names, while our numbers and lines stayed: the log keeps
	-- its own solidity, as our lists on the next tabs (user, 2026-12-28).
	if QuestMapFrame.SetIgnoreParentAlpha then pcall(QuestMapFrame.SetIgnoreParentAlpha, QuestMapFrame, true) end
	local fine, err = pcall(Ground)
	if not fine and type(QuestAssistant_ReportError) == "function" then QuestAssistant_ReportError("quest log look", err) end
	ns.LogGlass = function() pcall(Glass) end
	QuestAssistant_LogGlass = ns.LogGlass   -- Professions Assistant: its list came or went
	s:HookScript("OnShow", ns.LogGlass)
	s:HookScript("OnHide", ns.LogGlass)
	ns.LogGlass()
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
			PlaceSearch()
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
