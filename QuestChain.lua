-- Quest Kill XP: quest chains and dungeon marks in the "Quests for you"
-- window (user, 2026-12-05, from a player's wish: "show if quests are part
-- of a quest chain, especially if it leads to a dungeon quest").
-- * A skull before a dungeon quest; a dark skull before a quest whose chain
--   leads to one, so the chain's first quests already tell it. In a column
--   of their own: quest names stay in line (user: the skull pushed them).
-- * Hover a quest in the list: a panel beside it with the whole chain (user:
--   all of it, nothing cut), each quest's step, the quest framed. It stays
--   while the mouse is on the quest or on the panel (user: a tooltip closed
--   on the way to it); click a quest there for its description.
-- Data from Questie: pre-quests (preQuestSingle, preQuestGroup), the next
-- quest (nextQuestInChain), breadcrumbs (breadcrumbForQuestId). The way
-- forward is the pre-quests read backwards: an index built once, on first use.
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()

-- Two marks, each in a column of its own (user, 2026-12-05): an elite
-- (group) quest gets the elite skull of the target frame; a dungeon quest the
-- game's dungeon sign (the "Dungeon" atlas of the world map, as Forever's
-- Dungeon Journal uses it), dim when the dungeon is further down the chain.
-- Not the raid target skull: that one means "kill this" (user).
-- The elite sign: the game's own golden dragon round the portrait of an
-- elite's target frame (user, 2026-12-12, in place of the skull), cut out
-- of that frame: x 144-256, y 0-100 of its 256x128 texture.
local ELITE_SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Elite"
local ELITE_CUT = { 144, 256, 0, 100 }   -- in the texture's pixels
-- Better: the game's small elite dragon made for nameplates (Questie shows
-- it too): the frame's dragon cut to 20 px could not be seen (user).
local ELITE_ATLAS = "nameplates-icon-elite-gold"
local hasEliteAtlas
local function HasEliteAtlas()
	if hasEliteAtlas == nil then
		hasEliteAtlas = (C_Texture and C_Texture.GetAtlasInfo and ns.Try(C_Texture.GetAtlasInfo, ELITE_ATLAS)) and true or false
	end
	return hasEliteAtlas
end
local DUNGEON_ATLAS = "Dungeon"
local DUNGEON_FALLBACK = "Interface\\Icons\\INV_Misc_Rune_01"
local BLANK = "Interface\\AddOns\\QuestAssistant\\Media\\Blank"
local LEADS_SHADE = 0.7      -- the dim sign (no eye file only): the dungeon is further down the chain
local LEADS_GREY = 1         -- the same sign grey (desaturated) on a texture: 0.45 and grey was near invisible (user)
-- The chain leads to a dungeon: the game's Looking-for-Group eye, its first
-- frame of 8x4 (user: the grey sign was hard to see, "a mini eye instead").
local LEADS_EYE = "Interface\\LFGFrame\\LFG-Eye"

local hasEye
local function HasEye()
	if hasEye == nil then
		hasEye = true
		if GetFileIDFromPath then
			local ok, id = pcall(GetFileIDFromPath, LEADS_EYE)
			hasEye = ok and id ~= nil
		end
	end
	return hasEye
end

local hasAtlas
local function HasDungeonAtlas()
	if hasAtlas == nil then
		hasAtlas = (C_Texture and C_Texture.GetAtlasInfo and ns.Try(C_Texture.GetAtlasInfo, DUNGEON_ATLAS)) and true or false
	end
	return hasAtlas
end

-- As text for a tooltip line; a blank of the same width for none.
local function MarkText(kind)
	if kind == "elite" then
		if HasEliteAtlas() then return "|A:" .. ELITE_ATLAS .. ":12:12:0:0|a" end
		return ("|T%s:12:12:0:0:256:128:%d:%d:%d:%d|t"):format(ELITE_SKULL, ELITE_CUT[1], ELITE_CUT[2], ELITE_CUT[3], ELITE_CUT[4])
	end
	-- One sign for both, the eye: a dungeon quest and a quest whose chain leads to one (user: "the eye everywhere").
	if (kind == "leads" or kind == "dungeon") and HasEye() then return "|T" .. LEADS_EYE .. ":12:12:0:0:512:256:13:51:13:51|t" end
	if kind == "dungeon" or kind == "leads" then
		local c = kind == "leads" and math.floor(255 * LEADS_SHADE) or 255
		-- Every mark 12 wide, as the blank: a wider one pushed its quest name right (user).
		if HasDungeonAtlas() then return ("|A:%s:12:12:0:0:%d:%d:%d|a"):format(DUNGEON_ATLAS, c, c, c) end
		return ("|T%s:12:12:0:0:64:64:5:59:5:59:%d:%d:%d|t"):format(DUNGEON_FALLBACK, c, c, c)
	end
	return "|T" .. BLANK .. ":12:12:0:0|t"
end

-- Alterac Valley, Warsong Gulch, Arathi Basin, Eye of the Storm,
-- Strand of the Ancients, Isle of Conquest: Questie counts them as dungeons.
local BATTLEGROUNDS = { [2597] = true, [3277] = true, [3358] = true, [3820] = true, [4384] = true, [4710] = true }
local MAX_NODES, MAX_DEPTH = 120, 60

local nextOf, prevOf            -- [quest] = { [quest] = true }: the chain index
local direct, leads, allowed = {}, {}, {}   -- caches for the session

local function Mods()
	if not ns.QuestieReady() then return end   -- nothing kept from half-loaded data
	local qdb, zdb = ns.QModule("QuestieDB"), ns.QModule("ZoneDB")
	if qdb and qdb.QueryQuestSingle and type(qdb.QuestPointers) == "table" then return qdb, zdb end
end

local function Field(qdb, q, key)
	return ns.Try(qdb.QueryQuestSingle, q, key)
end

local function Level(qdb, q)
	local l = Field(qdb, q, "questLevel")
	if type(l) ~= "number" or l <= 0 then l = Field(qdb, q, "requiredLevel") end
	return type(l) == "number" and l > 0 and l or nil
end

-- In this character's chains: known to Questie, not hidden by Questie's
-- corrections (removed and duplicate quests), for this race and class.
local function Allowed(qdb, q)
	local v = allowed[q]
	if v ~= nil then return v end
	v = qdb.QuestPointers[q] ~= nil
	local corr = ns.QModule("QuestieCorrections")
	if v and corr and type(corr.hiddenQuests) == "table" and corr.hiddenQuests[q] then v = false end
	local qp = ns.QModule("QuestiePlayer")
	if v and qp then
		if qp.HasRequiredRace then v = ns.Try(qp.HasRequiredRace, Field(qdb, q, "requiredRaces")) ~= false end
		if v and qp.HasRequiredClass then v = ns.Try(qp.HasRequiredClass, Field(qdb, q, "requiredClasses")) ~= false end
	end
	-- The character's faction (user): a quest with no race rule given only
	-- by NPCs of the other faction is not ours either.
	if v and qdb.QueryNPCSingle and qdb.IsFriendlyToPlayer then
		local by = Field(qdb, q, "startedBy")
		local npcs = type(by) == "table" and by[1]
		local other = type(by) == "table" and ((type(by[2]) == "table" and next(by[2])) or (type(by[3]) == "table" and next(by[3])))
		if type(npcs) == "table" and next(npcs) and not other then
			local friendly = false
			for _, npc in pairs(npcs) do
				if ns.Try(qdb.IsFriendlyToPlayer, ns.Try(qdb.QueryNPCSingle, npc, "friendlyToFaction")) ~= false then
					friendly = true
					break
				end
			end
			v = friendly
		end
	end
	allowed[q] = v
	return v
end

local function Link(from, to)
	if type(from) ~= "number" or type(to) ~= "number" or from <= 0 or to <= 0 or from == to then return end
	local n = nextOf[from]
	if not n then n = {}; nextOf[from] = n end
	n[to] = true
	local p = prevOf[to]
	if not p then p = {}; prevOf[to] = p end
	p[from] = true
end

-- [quest] = { [later quest] = true }: the later quest is done only after
-- this one, or this one can no longer be taken then (a breadcrumb). Not a
-- "one of these" pre-quest: the other ones stay open after it.
local mustBefore

local function Must(from, to)
	if type(from) ~= "number" or type(to) ~= "number" or from <= 0 or to <= 0 or from == to then return end
	local n = mustBefore[from]
	if not n then n = {}; mustBefore[from] = n end
	n[to] = true
end

local function LinkPre(qdb, q, key)
	local pre = Field(qdb, q, key)
	if type(pre) ~= "table" then return end
	local count = 0
	for _, p in ipairs(pre) do if type(p) == "number" then count = count + 1 end end
	-- A negative ID in preQuestGroup is still a pre-quest (Questie: no exclusiveTo check).
	for _, p in ipairs(pre) do
		if type(p) == "number" then
			Link(math.abs(p), q)
			if key == "preQuestGroup" or count == 1 then Must(math.abs(p), q) end
		end
	end
end

local function BuildIndex(qdb)
	if nextOf then return end
	nextOf, prevOf, mustBefore = {}, {}, {}
	for q in pairs(qdb.QuestPointers) do
		LinkPre(qdb, q, "preQuestSingle")
		LinkPre(qdb, q, "preQuestGroup")
		Link(q, Field(qdb, q, "nextQuestInChain"))
		Must(q, Field(qdb, q, "nextQuestInChain"))
		Link(q, Field(qdb, q, "breadcrumbForQuestId"))
		Must(q, Field(qdb, q, "breadcrumbForQuestId"))
	end
end

-- Something to kill, use, collect or reach (not just a talk or a delivery).
local function HasObjectives(qdb, q)
	local obj = Field(qdb, q, "objectives")
	if type(obj) ~= "table" then return false end
	for i = 1, 6 do
		if type(obj[i]) == "table" and next(obj[i]) ~= nil then return true end
	end
	return false
end

-- The dungeon of a dungeon quest: its area ID (0: a dungeon by the game's
-- tag, area unknown), false if it is no dungeon quest.
-- Where its objectives are (or, with none, where it is handed in) is a
-- dungeon; or it has objectives and its zone is a dungeon or the game tags
-- it as one. A talk or a delivery only counts where it is handed in:
-- "Confront Yeh'kinya" is filed under Zul'Gurub but is a talk in Tanaris
-- (user, 2026-12-05: a skull that did not belong).
local function Direct(qdb, zdb, q)
	local v = direct[q]
	if v ~= nil then return v end
	local function Dungeon(area)
		if not (zdb and zdb.IsDungeonZone) or type(area) ~= "number" or area <= 0 then return nil end
		area = (zdb.GetParentZoneId and ns.Try(zdb.GetParentZoneId, zdb, area)) or area
		if not BATTLEGROUNDS[area] and ns.Try(zdb.IsDungeonZone, area) then return area end
	end
	if ns.QuestDestination then v = Dungeon(ns.Try(ns.QuestDestination, q, qdb, zdb)) end
	if not v and HasObjectives(qdb, q) then
		v = Dungeon(Field(qdb, q, "zoneOrSort"))
		if not v and qdb.IsDungeonQuest and ns.Try(qdb.IsDungeonQuest, q) then v = 0 end
	end
	direct[q] = v or false
	return direct[q]
end

local function DungeonName(zdb, area)
	local name = area and area > 0 and zdb and zdb.GetLocalizedDungeonName and ns.Try(zdb.GetLocalizedDungeonName, zdb, area)
	if not name and area and area > 0 and C_Map and C_Map.GetAreaInfo then name = ns.Try(C_Map.GetAreaInfo, area) end
	return name or "a dungeon"
end

-- The nearest dungeon quest further down the chain: { steps, area }, or false.
local function Leads(qdb, zdb, q)
	local v = leads[q]
	if v ~= nil then return v end
	BuildIndex(qdb)
	v = false
	local dist, queue, head = { [q] = 0 }, { q }, 1
	while head <= #queue and not v do
		local cur = queue[head]
		head = head + 1
		for n in pairs(nextOf[cur] or {}) do
			if not dist[n] and Allowed(qdb, n) then
				dist[n] = dist[cur] + 1
				local area = Direct(qdb, zdb, n)
				if area then
					v = { steps = dist[n], area = area }
					break
				end
				if #queue < MAX_NODES and dist[n] < MAX_DEPTH then queue[#queue + 1] = n end
			end
		end
	end
	leads[q] = v
	return v
end

local function Flagged(q)
	local Q = _G.Questie
	local c = type(Q) == "table" and type(Q.db) == "table" and type(Q.db.char) == "table" and Q.db.char.complete
	if type(c) == "table" and c[q] then return true end
	local f = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
	return f and ns.Try(f, q) and true or false
end

-- Done: the game says so, or a later quest of its chain that needs it is
-- done (user, 2026-12-12: "[12] Lost Deathstalkers" still listed with
-- Ivar the Foul, its chain's end, completed: a skipped breadcrumb, or a
-- step the server never flagged). Done stays done: kept for the session.
local impliedDone = {}
local function Done(q)
	if Flagged(q) then return true end
	if impliedDone[q] then return true end
	local qdb = Mods()
	if not qdb then return false end
	if not pcall(BuildIndex, qdb) or not mustBefore[q] then return false end
	local seen, queue, head = { [q] = true }, { q }, 1
	while head <= #queue and #queue < MAX_NODES do
		local cur = queue[head]
		head = head + 1
		for n in pairs(mustBefore[cur] or {}) do
			if not seen[n] then
				seen[n] = true
				if impliedDone[n] or Flagged(n) then
					impliedDone[q] = true
					return true
				end
				queue[#queue + 1] = n
			end
		end
	end
	return false
end

local function InLog(q)
	if C_QuestLog and C_QuestLog.IsOnQuest then return ns.Try(C_QuestLog.IsOnQuest, q) and true or false end
	return type(ns.log) == "table" and ns.log[q] ~= nil
end

-- Every quest before (or after) q along the edges, with its step count from
-- q: the longest way, so a quest needing two others comes after both.
local function Walk(qdb, q, edges)
	local dist, list = { [q] = 0 }, {}
	local queue, head = { q }, 1
	while head <= #queue and #queue < 1000 do
		local cur = queue[head]
		head = head + 1
		for n in pairs(edges[cur] or {}) do
			local d = dist[cur] + 1
			if n ~= q and d <= MAX_DEPTH and (dist[n] or 0) < d and Allowed(qdb, n) then
				if not dist[n] then
					if #list >= MAX_NODES then break end
					list[#list + 1] = n
				end
				dist[n] = d
				queue[#queue + 1] = n
			end
		end
	end
	return list, dist
end

-- The chain through q in order: { {id, step}, ... }, q's row, q's step,
-- steps in all; nil for a quest on its own.
local function Chain(qdb, q)
	BuildIndex(qdb)
	local before, db = Walk(qdb, q, prevOf)
	local after, da = Walk(qdb, q, nextOf)
	if #before == 0 and #after == 0 then return nil end
	local function Order(dist, far)
		return function(a, b)
			if dist[a] ~= dist[b] then
				if far then return dist[a] > dist[b] end
				return dist[a] < dist[b]
			end
			local la, lb = Level(qdb, a) or 0, Level(qdb, b) or 0
			if la ~= lb then return la < lb end
			return a < b
		end
	end
	table.sort(before, Order(db, true))
	table.sort(after, Order(da, false))
	local maxB = 0
	for _, x in ipairs(before) do maxB = math.max(maxB, db[x]) end
	local rows, maxA = {}, 0
	for _, x in ipairs(before) do rows[#rows + 1] = { id = x, step = maxB + 1 - db[x] } end
	rows[#rows + 1] = { id = q, step = maxB + 1 }
	local cur = #rows
	for _, x in ipairs(after) do
		rows[#rows + 1] = { id = x, step = maxB + 1 + da[x] }
		maxA = math.max(maxA, da[x])
	end
	return rows, cur, maxB + 1, maxB + 1 + maxA
end

-- An elite (group) quest, by the game's tag through Questie.
local function Elite(qdb, q)
	return qdb.IsGroupQuest and ns.Try(qdb.IsGroupQuest, q) and true or false
end

-- A quest's two marks: elite (true/false), dungeon ("dungeon", "leads", nil).
local function Kinds(q, inDungeonList)
	local qdb, zdb = Mods()
	if not qdb then return false, nil end
	local elite = Elite(qdb, q)
	-- In the Dungeons tab every quest is one: no dungeon sign there.
	if Direct(qdb, zdb, q) then return elite, not inDungeonList and "dungeon" or nil end
	if Leads(qdb, zdb, q) then return elite, "leads" end
	return elite, nil
end

local function Report(err)
	if type(QuestAssistant_ReportError) == "function" then QuestAssistant_ReportError("quest chain", err) end
end

-- ------------------------------------------------------------ the panel
-- rows as tall as the zone table's (user), HEAD_H: their head and signs; as many as fit the screen
local PANEL_W, ROW_H, HEAD_H, MAX_ROWS = 360, ns.ITEM_H or 28, ns.ROW_H or 20, 21
local PANEL_W_MAX = 480 -- the widest it grows to its rows (PANEL_W: until filled)
local HIDE_AFTER, SWITCH_AFTER = 0.4, 0.15
local panel
local logPanel   -- the same panel docked beside the quest log (user: see the chain from the log)

-- A mark texture: "elite", "dungeon", "leads" or nil (hidden).
local function SetMark(tex, kind)
	if not kind then
		tex:Hide()
		return
	end
	tex:SetTexCoord(0, 1, 0, 1)
	-- Every sign fills the texture its row made, the row's full height (user:
	-- the icons as tall as the row, the eye the same size as the skull).
	if (kind == "leads" or kind == "dungeon") and HasEye() then
		tex:SetTexture(LEADS_EYE)
		tex:SetTexCoord(13 / 512, 51 / 512, 13 / 256, 51 / 256)   -- the eye without the empty margin of its 64x64 frame (user: half the skull's size)
		tex:SetVertexColor(1, 1, 1)
		if tex.SetDesaturated then tex:SetDesaturated(false) end
		if tex.SetBlendMode then tex:SetBlendMode("BLEND") end
		tex:Show()
		return
	end
	if kind == "elite" then
		if not (HasEliteAtlas() and tex.SetAtlas and ns.Try(tex.SetAtlas, tex, ELITE_ATLAS, false) ~= false) then
			tex:SetTexture(ELITE_SKULL)
			tex:SetTexCoord(ELITE_CUT[1] / 256, ELITE_CUT[2] / 256, ELITE_CUT[3] / 128, ELITE_CUT[4] / 128)
		end
	elseif not (HasDungeonAtlas() and tex.SetAtlas and ns.Try(tex.SetAtlas, tex, DUNGEON_ATLAS, false) ~= false) then
		tex:SetTexture(DUNGEON_FALLBACK)
		tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
	local s = kind == "leads" and LEADS_GREY or 1
	tex:SetVertexColor(s, s, s)
	if tex.SetDesaturated then tex:SetDesaturated(kind == "leads") end
	-- Grey alone was still hard to see on the dark list (user, twice): drawn
	-- additive it shows as a light grey sign, still unlike the coloured one.
	if tex.SetBlendMode then tex:SetBlendMode(kind == "leads" and "ADD" or "BLEND") end
	tex:Show()
end

ns.SetMark = SetMark   -- LogSections.lua: the quest log's signs

-- One sign alone stands where the second one would, next to the name, not
-- a slot off to the side (user, 2026-12-12).
local function PlaceMarks(eliteTex, dungeonTex, elite, dungeon)
	if not eliteTex.qaHome then eliteTex.qaHome = { eliteTex:GetPoint(1) } end
	if not dungeonTex.qaHome then dungeonTex.qaHome = { dungeonTex:GetPoint(1) } end
	if not (eliteTex.qaHome[1] and dungeonTex.qaHome[1]) then return end
	eliteTex:ClearAllPoints()
	eliteTex:SetPoint(unpack((elite and not dungeon) and dungeonTex.qaHome or eliteTex.qaHome))
end

-- How many sign columns a list needs: 0, 1 (no quest has both) or 2 (user,
-- 2026-12-12: "not two columns, one of them empty"). marks: {elite, dungeon} pairs.
local function MarkSlots(marks)
	local n = 0
	for _, m in ipairs(marks) do
		local k = (m[1] and 1 or 0) + (m[2] and 1 or 0)
		if k > n then n = k end
		if n == 2 then break end
	end
	return n
end
ns.MarkSlots = MarkSlots

-- With one column, both signs stand at x (the elite's place); with two,
-- each at its own.
local function MarksAt(eliteTex, dungeonTex, slots, x)
	if not (eliteTex.qaHome and dungeonTex.qaHome) then return end
	if slots == 1 then
		eliteTex:ClearAllPoints()
		eliteTex:SetPoint("LEFT", x, 0)
		dungeonTex:ClearAllPoints()
		dungeonTex:SetPoint("LEFT", x, 0)
	else
		dungeonTex:ClearAllPoints()
		dungeonTex:SetPoint(unpack(dungeonTex.qaHome))
	end
end
ns.MarksAt = MarksAt

local function Row(i)
	local r = panel.rows[i]
	if r then return r end
	r = CreateFrame("Button", nil, panel.content)
	r:SetHeight(ROW_H)
	-- Row background, the quest tracker's bands (user): green done, yellow the
	-- hovered quest. No border: it looked like a "Г".
	r.band = r:CreateTexture(nil, "BACKGROUND", nil, 1)
	r.band:SetAllPoints(r)
	-- The current quest: the tracker's "In progress" strip (user): dark plate,
	-- gold lines above and below, gold text.
	r.top = r:CreateTexture(nil, "BORDER")
	r.top:SetColorTexture(unpack(ns.HEAD_LINE))
	r.top:SetHeight(1)
	r.top:SetPoint("TOPLEFT")
	r.top:SetPoint("TOPRIGHT")
	r.bottom = r:CreateTexture(nil, "BORDER")
	r.bottom:SetColorTexture(unpack(ns.HEAD_LINE))
	r.bottom:SetHeight(1)
	r.bottom:SetPoint("BOTTOMLEFT")
	r.bottom:SetPoint("BOTTOMRIGHT")
	-- The zone table's lines and stripes (ZoneQuests.lua), as tall rows (user).
	if ns.RowGrid then ns.RowGrid(r) end
	ns.Hover(r)
	r.step = r:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	r.step:SetPoint("LEFT", 0, 0)
	r.step:SetWidth(20)
	r.step:SetJustifyH("RIGHT")
	r.elite = r:CreateTexture(nil, "ARTWORK")
	r.elite:SetSize(HEAD_H, HEAD_H)
	r.elite:SetPoint("LEFT", 24, 0)
	r.dungeon = r:CreateTexture(nil, "ARTWORK")
	r.dungeon:SetSize(HEAD_H, HEAD_H)
	r.dungeon:SetPoint("LEFT", 44, 0)
	r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.text:SetPoint("LEFT", 66, 0) -- its right end: Fill, by the widest
	-- Taken: "Active", as in the zone's quest list (user: the yellow "?"
	-- read as "ready to turn in", the tracker's meaning), in a column of its
	-- own with a line before it on every row (user, 2026-12-20).
	r.log = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.log:SetPoint("RIGHT", -4, 0)
	r.log:SetJustifyH("CENTER")
	r.log:SetTextColor(0.75, 0.75, 0.75)
	r.div = r:CreateTexture(nil, "BORDER")
	r.div:SetColorTexture(unpack(ns.COL_LINE))
	r.div:SetWidth(1)
	r.div:Hide()
	r.text:SetJustifyH("LEFT")
	r.text:SetWordWrap(false)
	r:SetScript("OnClick", function(self)
		local show = _G.QuestKillXP_ShowQuest
		-- The details under this panel (the third level).
		if self.quest and type(show) == "function" then show(self.quest, panel, "below") end
	end)
	panel.rows[i] = r
	return r
end

-- Who gives the quest, over its chain: the name, the zone; under them what it
-- still waits for, with a cross (user, 2026-12-28).
local GIVES, WAITS = "Interface\\GossipFrame\\AvailableQuestIcon", "Interface\\RaidFrame\\ReadyCheck-NotReady"
local function GiverRow(i)
	local r = panel.givers[i]
	if r then return r end
	r = CreateFrame("Frame", nil, panel)
	r:SetHeight(ROW_H)
	if ns.RowGrid then ns.RowGrid(r) end
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(14, 14)
	r.icon:SetPoint("LEFT", 4, 0)
	r.zone = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.zone:SetPoint("RIGHT", -4, 0)
	r.zone:SetTextColor(0.75, 0.75, 0.75)
	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.name:SetPoint("LEFT", 24, 0)
	r.name:SetPoint("RIGHT", r.zone, "LEFT", -12, 0)
	r.name:SetJustifyH("LEFT")
	r.name:SetWordWrap(false)
	panel.givers[i] = r
	return r
end

-- Stays while the mouse is on its quest line or on the panel; another
-- quest line takes over only when the mouse rests on it a moment (so the
-- way over other lines to the panel does not switch it).
local function Over(f)
	return f and f:IsVisible() and f:IsMouseOver() and true or false
end

local function PanelTick(self, elapsed)
	-- Docked by the quest log: stays while the log's quest page is open.
	if self.docked then
		if not (self.owner and self.owner:IsVisible()) then self:Hide() end
		return
	end
	if self.pinned then return end   -- the intro holds it open
	if Over(self) then
		self.away, self.pending = 0, nil
		return
	end
	local p = self.pending
	if p then
		if Over(p.line) then
			p.wait = p.wait + elapsed
			if p.wait >= SWITCH_AFTER then
				self.pending = nil
				ns.ShowQuestChain(p.line, p.quest, p.inDungeonList, p.list, true)
			end
		else
			self.pending = nil
		end
	end
	if Over(self.owner) then
		self.away = 0
		return
	end
	self.away = (self.away or 0) + elapsed
	if self.away >= HIDE_AFTER then self:Hide() end
end

local function MakePanel(name)
	name = name or "QuestKillXPChain"
	panel = CreateFrame("Frame", name, UIParent)
	panel:SetFrameStrata("FULLSCREEN_DIALOG")   -- above the world map too (its quest list: MapZones.lua)
	-- Over the map's side tabs (MapZones.lua, RecipeAssistantMapTab), in the
	-- same strata at their own low level; Raise() alone left them on top
	-- (user, 2026-12-14). Set before the rows, so they are made above it.
	panel:SetFrameLevel(100)
	panel:SetClampedToScreen(true)
	panel:SetWidth(PANEL_W)
	panel:EnableMouse(true)
	-- The quest's name in the bar on top (Look.lua).
	panel.title = ns.Titled(panel)
	panel.title:SetWidth(PANEL_W - 24)
	panel.infoMark = panel:CreateTexture(nil, "ARTWORK")
	panel.infoMark:SetSize(13, 13)
	panel.info = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.info:SetWidth(PANEL_W - 38)
	panel.info:SetJustifyH("LEFT")
	panel.info:SetTextColor(1, 0.55, 0.55)
	-- Where the quest stands in its chain, "Step 5 / 6", right in the title
	-- bar (user, 2026-12-12).
	panel.stepText = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	panel.stepText:SetTextColor(0.5, 0.8, 1)
	panel.stepText:SetPoint("RIGHT", panel, "TOPRIGHT", -12, -15)
	panel.hint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	panel.hint:SetPoint("BOTTOMLEFT", 10, 8)
	panel.hint:SetText("Click a quest: description, rewards")
	local scroll = CreateFrame("ScrollFrame", name .. "Scroll", panel, "UIPanelScrollFrameTemplate")
	panel.scroll = scroll
	panel.content = CreateFrame("Frame", nil, scroll)
	panel.content:SetSize(PANEL_W - 20, 10)
	scroll:SetScrollChild(panel.content)
	panel.rows, panel.givers = {}, {}
	panel:SetScript("OnHide", function() if ns.MapMarks then ns.MapMarks() end end)
	panel.head = ns.StatusHead(panel)   -- the status column's name, over the rows
	panel:SetScript("OnUpdate", function(self, elapsed)
		-- Forever has no global MouseIsOver: it failed every frame, so the
		-- panel stuck on the first quest and the game warned of many errors.
		local ok, err = pcall(PanelTick, self, elapsed)
		if not ok then
			Report(err)
			self:Hide()
		end
	end)
	panel:Hide()
end

local function Fill(q, inDungeonList, name, waits)
	local qdb, zdb = Mods()
	if not qdb then return false end
	local area = Direct(qdb, zdb, q)
	local lead = not area and Leads(qdb, zdb, q)
	local rows, cur, step, total = Chain(qdb, q)
	-- Beside a list, who gives it; not beside the log: it is taken.
	local okG, givers = false, nil
	if not name and ns.QuestGivers then okG, givers = pcall(ns.QuestGivers, q) end
	if not okG then
		if givers then Report(givers) end
		givers = {}
	end
	local tops = {}
	for _, g in ipairs(givers) do tops[#tops + 1] = { GIVES, g.name, g.zone } end
	for i, text in ipairs(waits or {}) do tops[#tops + 1] = { WAITS, text, i == 1 and "Required" or "" } end
	-- A quest on its own: who gives it alone, no "Dungeon quest" line (user,
	-- 2026-12-12: the eye says it); that not known either: no panel.
	if not rows and #tops == 0 then return false end
	if not rows then area, lead = nil, nil end
	if not panel then MakePanel(name) end
	panel.chain, panel.spots = rows ~= nil, givers
	panel.hint:SetShown(rows ~= nil)
	panel.scroll:SetShown(rows ~= nil)
	panel.title:SetText(Field(qdb, q, "name") or ("Quest " .. q))
	local y = ns.BAR + 4
	for i, g in ipairs(tops) do
		local r = GiverRow(i)
		r.icon:SetTexture(g[1])
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 8, -y)
		r:SetPoint("TOPRIGHT", -8, -y)
		r.name:SetText(g[2])
		r.zone:SetText(g[3])
		if r.stripe then r.stripe:Hide() end
		r:Show()
		y = y + ROW_H
	end
	for i = #tops + 1, #panel.givers do panel.givers[i]:Hide() end
	-- The chain right under who gives it and what is required, one table (user,
	-- 2026-12-28: an odd gap between them); a line of text between keeps its room.
	local seam = (#tops > 0 and not (area or lead)) and 0 or 2
	if #tops > 0 and rows and seam > 0 then y = y + 6 end
	if area or lead then
		SetMark(panel.infoMark, area and "dungeon" or "leads")
		panel.infoMark:ClearAllPoints()
		panel.infoMark:SetPoint("TOPLEFT", 10, -y)
		panel.info:ClearAllPoints()
		panel.info:SetPoint("TOPLEFT", 26, -y)
		if area then
			panel.info:SetText("Dungeon quest: " .. DungeonName(zdb, area))
		else
			-- Short (user: the quest count and the step line were slop; the rows say it).
			panel.info:SetText("Leads to " .. DungeonName(zdb, lead.area))
		end
		panel.info:Show()
		y = y + math.max(12, panel.info:GetStringHeight()) + 6
	else
		panel.infoMark:Hide()
		panel.info:Hide()
	end
	local n = rows and #rows or 0
	panel.stepText:SetText((rows and step and total) and ("Step " .. step .. " / " .. total) or "")
	panel.stepText:SetShown(rows ~= nil)
	local marks = {}
	for i = 1, n do
		local x = rows[i].id
		marks[i] = { Elite(qdb, x), Direct(qdb, zdb, x) }
	end
	local slots = MarkSlots(marks)
	local textX = slots == 2 and 66 or slots == 1 and 46 or 26
	for i = 1, n do
		local x = rows[i].id
		local r = Row(i)
		r.quest = x
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -(i - 1) * ROW_H)
		r:SetPoint("TOPRIGHT", panel.content, "TOPRIGHT", 0, -(i - 1) * ROW_H)
		r.step:SetText(rows[i].step .. ".")
		local done = Done(x)
		r.top:SetShown(i == cur)
		r.bottom:SetShown(i == cur)
		if i == cur then
			r.band:SetColorTexture(unpack(ns.HEAD_BG))
			r.band:Show()
		elseif done then
			r.band:SetColorTexture(0.3, 1, 0.3, 0.14)
			r.band:Show()
		else
			r.band:Hide()
		end
		r.log:SetText((not done and InLog(x)) and ns.ACTIVE or "")
		if i == cur then r.log:SetTextColor(1, 0.82, 0) else r.log:SetTextColor(0.75, 0.75, 0.75) end
		SetMark(r.elite, Elite(qdb, x) and "elite" or nil)
		SetMark(r.dungeon, Direct(qdb, zdb, x) and "dungeon" or nil)
		PlaceMarks(r.elite, r.dungeon, marks[i][1], marks[i][2])
		MarksAt(r.elite, r.dungeon, slots, 24)
		local lvl = Level(qdb, x)
		local colour = (i == cur and "|cffffd100") or done and "|cff70a070" or (lvl and ns.LevelHex and ns.LevelHex(lvl, x)) or "|cffffffff"
		r.text:SetText(colour .. "[" .. (lvl or "?") .. "] " .. (Field(qdb, x, "name") or ("Quest " .. x)) .. "|r")
		if r.stripe then r.stripe:SetShown(i % 2 == 0) end
		r:Show()
	end
	for i = n + 1, #panel.rows do panel.rows[i]:Hide() end
	-- Every quest of the chain; more than MAX_ROWS scroll (the hovered one in view).
	local shown = math.min(n, MAX_ROWS)
	local fits = n <= MAX_ROWS
	-- As wide as its widest row (user, 2026-12-08: "widths by content"),
	-- the status after it, and no narrower than its title, hint and note.
	local TextW = ns.TextW or function(fs) return fs:GetStringWidth() or 0 end
	local textW, logW = 0, 0
	for i = 1, n do
		-- Free of the last fill's right end while measured.
		panel.rows[i].text:ClearAllPoints()
		panel.rows[i].text:SetPoint("LEFT", textX, 0)
		textW = math.max(textW, TextW(panel.rows[i].text))
		logW = math.max(logW, TextW(panel.rows[i].log))
	end
	if logW > 0 then logW = math.max(logW, TextW(panel.head.log)) end
	local colW = logW > 0 and (logW + 12) or 0
	local reserve = logW > 0 and (colW + 10) or 6
	local edge = fits and 16 or 36
	local W = textX + textW + reserve + edge
	local stepW = panel.stepText:IsShown() and (TextW(panel.stepText) + 12) or 0
	W = math.max(W, 12 + TextW(panel.title) + 12 + stepW, rows and (TextW(panel.hint) + 20) or 0)
	for i = 1, #tops do
		local r = panel.givers[i]
		r.name:ClearAllPoints()   -- free while measured
		r.name:SetPoint("LEFT", 24, 0)
		W = math.max(W, 16 + 24 + TextW(r.name) + 16 + TextW(r.zone) + 4)
		r.name:SetPoint("RIGHT", r.zone, "LEFT", -12, 0)
	end
	if panel.info:IsShown() then W = math.max(W, 26 + TextW(panel.info) + 12) end
	W = math.min(math.ceil(W), PANEL_W_MAX)
	for i = 1, n do
		local r = panel.rows[i]
		local t = r.text
		t:ClearAllPoints()
		t:SetPoint("LEFT", textX, 0)
		t:SetPoint("RIGHT", -reserve, 0)
		r.log:SetWidth(colW > 0 and colW or 1)
		r.div:ClearAllPoints()
		if colW > 0 then
			r.div:SetPoint("TOPRIGHT", r, "TOPRIGHT", -(4 + colW + 2), 0)
			r.div:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -(4 + colW + 2), 0)
			r.div:Show()
		else
			r.div:Hide()
		end
	end
	panel:SetWidth(W)
	panel.title:SetWidth(W - 24 - stepW)
	panel.info:SetWidth(W - 38)
	local bar = panel.scroll.ScrollBar or _G[panel:GetName() .. "ScrollScrollBar"]
	if bar then bar:SetShown(not fits) end
	-- The head row, only with a status under it; it stays while the rows scroll.
	panel.head:SetShown(colW > 0)
	if colW > 0 then
		panel.head:ClearAllPoints()
		panel.head:SetPoint("TOPLEFT", 8, -(y + seam))
		panel.head:SetWidth(W - edge)
		panel.head:SetColumn(colW)
		y = y + HEAD_H
	end
	panel.scroll:ClearAllPoints()
	panel.scroll:SetPoint("TOPLEFT", 8, -(y + seam))
	panel.scroll:SetPoint("TOPRIGHT", fits and -8 or -28, -(y + seam))
	panel.scroll:SetHeight(math.max(1, shown) * ROW_H)
	panel.content:SetSize(W - edge, math.max(10, n * ROW_H))
	local maxScroll = math.max(0, (n - MAX_ROWS) * ROW_H)
	panel.scroll:SetVerticalScroll(fits and 0 or math.min(maxScroll, math.max(0, (cur - MAX_ROWS / 2) * ROW_H)))
	panel:SetHeight(rows and (y + seam + shown * ROW_H + 8 + 18) or (y + 8))
	return true
end

local function Place(list)
	panel:ClearAllPoints()
	local right = list and list:GetRight()
	local screen = UIParent:GetWidth() * UIParent:GetEffectiveScale() / panel:GetEffectiveScale()
	if list and right and right + panel:GetWidth() + 2 > screen then
		panel:SetPoint("TOPRIGHT", list, "TOPLEFT", -2, 0)
	elseif list then
		panel:SetPoint("TOPLEFT", list, "TOPRIGHT", 2, 0)
	end
end

-- ------------------------------------------------------------ for ZoneQuests.lua
-- A quest's marks: elite (true/false), dungeon ("dungeon", "leads", nil).
function ns.QuestMarks(q, inDungeonList)
	local ok, elite, dungeon = pcall(Kinds, q, inDungeonList)
	if not ok then
		Report(elite)
		return false, nil
	end
	return elite, dungeon
end

-- For the zone table's count columns: elite (true/false), has the eye
-- (true/false): a dungeon quest or one whose chain leads to one, as the
-- lists show it (user: the eye column was empty next to quests with eyes).
function ns.QuestFlags(q, inDungeonList)
	local ok, elite, dungeon = pcall(function()
		local e, kind = Kinds(q, inDungeonList)   -- Dungeons tab: no eyes there, so none counted
		return e, kind ~= nil
	end)
	if not ok then
		Report(elite)
		return false, false
	end
	return elite, dungeon
end

-- A sign alone as text ("elite", "dungeon"): the zone table's column heads.
function ns.MarkIcon(kind, size)
	local t = MarkText(kind)
	if size then t = t:gsub(":1[23]:1[23]:", ":" .. size .. ":" .. size .. ":", 1) end
	return t
end

-- The marks on a quest line's two textures.
function ns.SetQuestMarks(eliteTex, dungeonTex, q, inDungeonList)
	local elite, dungeon = ns.QuestMarks(q, inDungeonList)
	local ok, err = pcall(function()
		SetMark(eliteTex, elite and "elite" or nil)
		SetMark(dungeonTex, dungeon)
		PlaceMarks(eliteTex, dungeonTex, elite, dungeon)
	end)
	if not ok then Report(err) end
end

-- Hover on a quest line (list: the quest list frame, to stand beside).
-- While the panel shows another quest, wait until the mouse rests here.
function ns.ShowQuestChain(line, q, inDungeonList, list, now)
	if panel and panel:IsShown() and not now and panel.quest ~= q then
		panel.pending = { line = line, quest = q, inDungeonList = inDungeonList, list = list, wait = 0 }
		return
	end
	-- the line may be another quest's by now
	local waits = ns.QuestWaits and line and line.quest == q and ns.QuestWaits(line) or nil
	local ok, shown = pcall(Fill, q, inDungeonList, nil, waits)
	if not ok then
		Report(shown)
		shown = false
	end
	if not shown then
		if panel then panel:Hide() end
		return
	end
	panel.owner, panel.quest, panel.away = line, q, 0
	Place(list)
	-- FULLSCREEN_DIALOG only while the world map is up (its quest list is
	-- there); else DIALOG, so the game's popups lie over it (user,
	-- 2026-12-14: "Abandon quest?" lay under the panel).
	local strata = (WorldMapFrame and WorldMapFrame:IsShown()) and "FULLSCREEN_DIALOG" or "DIALOG"
	if panel:GetFrameStrata() ~= strata then panel:SetFrameStrata(strata) end
	panel:Show()
	-- Over the map's side tabs (MapZones.lua, the same strata) while it is up
	-- (user, 2026-12-13: the tabs lay over its rows). Only then: elsewhere a
	-- raise would put it over a popup open under it.
	if strata == "FULLSCREEN_DIALOG" then panel:Raise() end
	-- Where to take it, on the map: the panel, on top beside the list, goes to the
	-- list's foot when it would cover that.
	if ns.MapMarks then
		ns.MapMarks(panel.spots)
		if list and ns.MapMarkUnder(panel) then
			local point, _, to, x = panel:GetPoint(1)
			if point == "TOPRIGHT" then
				panel:ClearAllPoints()
				panel:SetPoint("BOTTOMRIGHT", list, "BOTTOMLEFT", x, 0)
			end
		end
	end
end

function ns.HideQuestChain()
	if panel then panel:Hide() end
end

-- For the intro: show quest q's chain beside list, held open (no mouse
-- needed); true if q has a chain. Off: let it go and hide it.
function ns.TourQuestChain(line, q, inDungeonList, list)
	if not line then
		if panel then
			panel.pinned = nil
			panel:Hide()
		end
		return
	end
	if panel then panel.pinned = nil end
	ns.ShowQuestChain(line, q, inDungeonList, list, true)
	if panel and panel:IsShown() and panel.quest == q then
		if not panel.chain then panel:Hide() return end   -- who gives it alone
		panel.pinned = true
		return true
	end
end

-- The quest log's quest page (details: its frame, q: the quest): the chain
-- beside the map, as long as that page is open. No chain: nothing.
function ns.LogQuestChain(details, q)
	if not q then
		if logPanel then logPanel:Hide() end
		return
	end
	local hover = panel
	panel = logPanel
	local ok, shown = pcall(Fill, q, false, "QuestKillXPLogChain")
	logPanel, panel = panel, hover
	if not ok then
		Report(shown)
		shown = false
	end
	if not logPanel then return end
	if not shown then logPanel:Hide() return end
	logPanel.docked, logPanel.owner, logPanel.quest = true, details, q
	local map = _G.WorldMapFrame
	local beside = (map and map:IsVisible() and map) or details
	hover, panel = panel, logPanel
	pcall(Place, beside)
	panel = hover
	-- Beside the map in the map's own strata (its border's), so a window over the
	-- map covers it too (user, 2026-12-30: it lay over the Dungeon Journal). No
	-- room at either side (a map filling the screen): over the map, as before.
	local strata = "FULLSCREEN_DIALOG"
	if beside == map then
		local f = map.BorderFrame or map
		local left, right = map:GetLeft(), map:GetRight()
		local w = logPanel:GetWidth() + 2
		local screen = UIParent:GetWidth() * UIParent:GetEffectiveScale() / logPanel:GetEffectiveScale()
		if left and right and (right + w <= screen or left - w >= 0) then strata = f:GetFrameStrata() end
	end
	if logPanel:GetFrameStrata() ~= strata then logPanel:SetFrameStrata(strata) end
	logPanel:Show()
end

-- For MapZones.lua: the chain panel docked beside the quest log (and so
-- beside the world map), when it shows.
function ns.LogChainFrame()
	return logPanel and logPanel:IsShown() and logPanel or nil
end

function ns.ChainFrame()
	return panel and panel:IsShown() and panel or nil
end

-- For ZoneQuests.lua and QuestWowhead.lua: is quest q for this character
-- (race, class, faction; not removed by Questie), and has it been done.
function ns.QuestAllowed(q)
	local qdb = Mods()
	if not qdb then return true end
	local ok, v = pcall(Allowed, qdb, q)
	return not ok or v
end
ns.QuestDone = Done

-- For ZoneQuests.lua's list: q's step in its chain, the steps in all and
-- the chain's quests ({ [id] = true }); nil for a quest on its own.
function ns.QuestStep(q)
	local qdb = Mods()
	if not qdb then return nil end
	local ok, rows, cur, step, total = pcall(Chain, qdb, q)
	if not (ok and rows) then return nil end
	local ids = {}
	for _, r in ipairs(rows) do ids[r.id] = true end
	return step, total, ids
end

end)
