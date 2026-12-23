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

local _, CLASS = UnitClass("player")
local ORDER = { "zone", "dungeon", "class", "prof" }
local LOOK = {
	zone = { name = "Zones", icon = "Interface\\Icons\\INV_Misc_Map_01", r = 0.88, g = 0.72, b = 0.38 },
	dungeon = { name = "Dungeons", icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", r = 0.44, g = 0.69, b = 0.94 },
	class = { name = "Class", icon = "Interface\\Icons\\ClassIcon_" .. (CLASS or "Warrior"), r = 0.66, g = 0.61, b = 0.94 },
	prof = { name = "Professions", icon = "Interface\\Icons\\Trade_BlackSmithing", r = 0.56, g = 0.81, b = 0.42 },
}
local LINE_H = 24                        -- a section's line
local BADGE = 24                         -- right of the list's rows: a section's number of quests, in a circle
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
	-- How many quests, in a circle right of the plus (user, 2026-12-24).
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
local WIDE = 175   -- the names' column holds the game's objectives, 205 wide, whole
local extra = 0       -- how much wider it is now
local own             -- the panel as the game has it: its width and points

local function Off()
	return type(QuestAssistantDB) == "table" and QuestAssistantDB.noLogSections and true or false
end

local function Widen()
	local map, log = WorldMapFrame, QuestMapFrame
	local border = map.BorderFrame
	if not own then return end
	local details = log.QuestsFrame and log.QuestsFrame.DetailsFrame
	local want = (Off() or not log:IsShown() or details and details:IsShown()) and 0 or WIDE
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
-- and of those in progress (yellow), as the tracker and the XP bar count them
-- (user, 2026-12-24). A line between the two, no stroke; a quest's own XP
-- under its colour's; its "(Elite)" has a column of its own before them.
-- The numbers keep to their columns' right edge, the signs to the
-- middle. Thin lines around the quests and between the columns.
local RIGHT = 298                        -- the headers' right edge, in the list as the game has it
local HEAD_W, QUEST_W = 289, 290         -- a header's and a quest row's width
local SIGN_W = 26                        -- the plus's button with its margin
local GAP = 4
local rows, labels = {}, {}              -- rows: { quests, line (a section's), head or quest (the game's row), y (its middle) }

-- 850, 3.7k, 12.25k
local function Short(n)
	if n < 1000 then return tostring(math.floor(n + 0.5)) end
	return (("%.2f"):format(n / 1000):gsub("0+$", ""):gsub("%.$", "")) .. "k"
end

local GREEN, YELLOW = { 0.4, 1, 0.4 }, { 1, 0.82, 0 }
local function Label(i)
	local l = labels[i]
	if l then return l end
	l = {}
	for key, c in pairs({ ready = GREEN, pending = YELLOW }) do
		l[key] = clip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		l[key]:SetTextColor(c[1], c[2], c[3])
	end
	labels[i] = l
	return l
end

-- The rows' right edge: the section's circles stand right of it.
local function Right() return RIGHT + (Off() and extra or extra - BADGE) end

-- A header's name ends before its numbers (gap: from the plus's button).
local function NameRoom(f, gap)
	if f.ButtonText and f.CollapseButton then f.ButtonText:SetPoint("RIGHT", f.CollapseButton, "LEFT", -gap, 0) end
end

-- A quest's signs, right to left: the game's word ("(Elite)", "(Dungeon)"),
-- and its icons, which this client leaves out.
local function Signs(f)
	local out, w = {}, 0
	for _, t in ipairs({ f.TagText, f.TagTexture, f.StorylineTexture }) do
		if t:IsShown() then
			out[#out + 1] = t
			w = w + (t.GetStringWidth and t:GetStringWidth() or t:GetWidth()) + (#out > 1 and 2 or 0)
		end
	end
	return out, w
end

-- A quest's row as wide as the headers: its name up to `nameTo`, its signs
-- around `signsMid` (in the list); without them as the game has it. The name
-- may take another number of lines then: the row's height follows (the game
-- worked it out for the name as it was).
local function ShapeQuest(f, nameTo, signsMid)
	local box, tag, story, text, word = f.Checkbox, f.TagTexture, f.StorylineTexture, f.Text, f.TagText
	if not (box and tag and story and text and word) then return end
	local before = text:GetHeight()
	local w = QUEST_W + Right() - RIGHT
	f:SetWidth(w)
	if nameTo then
		local boxLeft = (f.leftPadding or 0) + w - 14
		text:SetPoint("RIGHT", box, "LEFT", nameTo - boxLeft, 0)
		local signs, wide = Signs(f)
		local to = signsMid + wide / 2
		story:ClearAllPoints()
		for _, t in ipairs(signs) do
			t:SetPoint("RIGHT", box, "LEFT", to - boxLeft, 0)
			to = to - (t.GetStringWidth and t:GetStringWidth() or t:GetWidth()) - 2
		end
	else
		tag:SetPoint("RIGHT", box, "LEFT", -4, 0)
		word:SetPoint("RIGHT", story, "LEFT", -4, 0)
	end
	local after = text:GetHeight()
	if math.abs(after - before) > 0.5 then f:SetHeight(f:GetHeight() + after - before) end
end

-- The rows' numbers; returns the columns' edges, left to right: { name (where
-- the quests' names end, their signs start), first (the green numbers), x (the
-- yellow ones), sign (the plus) }. A column with nothing
-- in it takes no room.
local function ReadXP()
	local log, signsW, firstW, pendingW = ns.log or {}, 0, 0, 0
	for i, r in ipairs(rows) do
		local ready, pending = 0, 0
		for _, q in ipairs(r.quests) do
			local xp = ns.QuestRewardXP and tonumber((Try(ns.QuestRewardXP, q))) or 0
			if log[q] and log[q].complete then ready = ready + xp else pending = pending + xp end
		end
		local l = Label(i)
		l.ready:SetText(ready > 0 and Short(ready) or "")
		l.pending:SetText(pending > 0 and Short(pending) or "")
		pendingW = math.max(pendingW, l.pending:GetStringWidth() or 0)
		firstW = math.max(firstW, l.ready:GetStringWidth() or 0)
		if r.quest and r.quest.TagText and not r.folded then signsW = math.max(signsW, (select(2, Signs(r.quest)))) end
	end
	local sign = Right() - SIGN_W + 1
	local x = math.floor(sign - GAP - pendingW - GAP)
	local first = firstW > 0 and math.floor(x - GAP - firstW - GAP) or x
	return { sign = sign, x = x, first = first, name = signsW > 0 and math.floor(first - GAP - signsW - GAP) or first }
end

local function PlaceXP(col)
	local contents, x = QuestScrollFrame.Contents, col.x
	for i, r in ipairs(rows) do
		local l = labels[i]
		for _, t in ipairs({ l.ready, l.pending }) do t:ClearAllPoints() end
		if r.y then   -- else in a folded section
			l.ready:SetPoint("RIGHT", contents, "TOPLEFT", x - GAP, -r.y)
			l.pending:SetPoint("RIGHT", contents, "TOPLEFT", col.sign - GAP, -r.y)
			l.ready:Show()
			l.pending:Show()
			if r.head then NameRoom(r.head, math.max(GAP, Right() - SIGN_W - col.first + GAP)) end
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
-- The XP columns' lines on a section or a header, the same as on the quests.
local function Columns(col, top, bottom)
	if col.first ~= col.x then Stroke(col.first, top, col.first, bottom) end
	Stroke(col.x, top, col.x, bottom)
	Stroke(col.sign, top, col.sign, bottom)
end

-- A header's (its box is the game's), and a box around each quest under it.
local function Grid(col, head, quests, bottom)
	Columns(col, head.top + 2, head.bottom - 2)
	if not quests[1] then return end
	local top, right = quests[1], Right()
	for _, y in ipairs(quests) do Stroke(LEFT, y, right, y) end
	Stroke(LEFT, bottom, right, bottom)
	local last
	for _, x in ipairs({ LEFT, col.name, col.first, col.x, col.sign, right }) do
		if x ~= last then Stroke(x, top, x, bottom) end
		last = x
	end
end

local function HideLines()
	for _, l in pairs(lines) do l:Hide() end
	for _, l in ipairs(labels) do
		l.ready:Hide()
		l.pending:Hide()
	end
	for _, t in ipairs(strokes) do t:Hide() end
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
			g.n = g.n + (h and #h.quests or 0)
			for _, q in ipairs(h and h.quests or {}) do g.quests[#g.quests + 1] = q end
			block = { f, quests = h and h.quests or {} }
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
			local fold = folds[kind] and not open
			for _, b in ipairs(g) do
				for i, f in ipairs(b) do
					if i == 1 then
						Row(f, { quests = b.quests, head = f })
					else
						Row(f, { quests = { f.questID }, quest = f, folded = fold })
					end
				end
			end
		end
	end
	local col = ReadXP()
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
			Columns(col, y + 3, y + LINE_H - 1)   -- down to its underline
			y = y + LINE_H
			local afterQuest = false
			for _, b in ipairs(g) do
				local head, tops = nil, {}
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
							head = { top = y, bottom = y + f:GetHeight() }
						else
							ShapeQuest(f, col.name - GAP, (col.name + col.first) / 2)
							rowOf[f].y = y + 15   -- the middle of its box
							tops[#tops + 1] = y + 2
						end
						y = y + f:GetHeight() + (f.bottomPadding or 0)
						afterQuest = i > 1
					end
				end
				if head then Grid(col, head, tops, y - 1) end
			end
		end
	end
	contents:SetHeight(math.max(1, y))
	PlaceXP(col)
	PlaceStrokes()
	MouseInside()
end

local broken
function Refresh()
	if broken or not clip then return end
	Widen()
	if Off() then
		-- the game's own list, its rows as they were
		HideLines()
		for f in QuestScrollFrame.headerFramePool:EnumerateActive() do
			f:SetWidth(HEAD_W + Right() - RIGHT)
			NameRoom(f, GAP)
		end
		for f in QuestScrollFrame.titleFramePool:EnumerateActive() do ShapeQuest(f) end
		return
	end
	local ok, err = pcall(Arrange)
	if not ok then
		-- once: the game's own list from its next layout on
		broken = true
		HideLines()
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
			if extra > 0 then s.SearchBox:SetWidth(s.SearchBox:GetWidth() + extra) end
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
