-- Quest Kill XP: the minimap button and its "Quests for you" window
-- (zones and dungeons with quests for you, a row's quest list).
-- Moved out of QuestKillXP.lua (200-locals limit of its main chunk).
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()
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
-- the blue book, Recipe Assistant has the scroll's place no more (user, 2026-12-13)
local ZONE_ICON = "Interface\\Icons\\INV_Misc_Book_08"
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
-- Returns true (for you now), "soon" (for you once something is done: a
-- pre-quest, reputation, a profession; the "Not yet" group of a zone's list,
-- user 2026-12-12) or false (never: other faction, done, ...).
local SOON_STATES = { "NO_PREQUESTSINGLE", "NO_PREQUESTGROUP", "PARENT_INACTIVE", "MISSING_REPUTATION",
	"PROFESSION_SKILL", "PROFESSION_RANK", "ENABLING_QUEST_MISSING", "SPELL_MISSING", "MISSING_ACHIEVEMENT" }
-- A list row's place in its chain (kept on the row: q.step, q.steps, q.chainIds).
local function ChainStep(q)
	if q.step == nil then
		local okS, st, tot, ids = pcall(ns.QuestStep or function() end, q.id)
		q.step, q.steps, q.chainIds = okS and st or false, okS and tot or nil, okS and ids or nil
	end
	return q.step, q.steps, q.chainIds
end

-- The lists' order: by level; within a level a chain's quests together, in
-- step order (user, 2026-12-13: "Sunken Treasure" came as 6, 5, 3, 2, 4,
-- and "Consult Master Gadrin", step 3, before "Undamaged Venom Sac", step 2),
-- the chain placed by its first name in the alphabet; other quests by name.
-- The ID last, so the order no longer changes from one refresh to the next.
local function SortQuests(list)
	local parent = {}
	local function Root(q)
		while parent[q] ~= q do q = parent[q] end
		return q
	end
	for _, q in ipairs(list) do parent[q] = q; ChainStep(q) end
	-- Same level, and one is in the other's chain: one group.
	for i = 1, #list do
		local a = list[i]
		for j = i + 1, #list do
			local b = list[j]
			if a.level == b.level and ((a.chainIds and a.chainIds[b.id]) or (b.chainIds and b.chainIds[a.id])) then
				local ra, rb = Root(a), Root(b)
				if ra ~= rb then parent[rb] = ra end
			end
		end
	end
	local anchor, gid = {}, {}
	for _, q in ipairs(list) do
		local r = Root(q)
		if not anchor[r] or q.name < anchor[r] then anchor[r] = q.name end
		if not gid[r] or (q.id or 0) < gid[r] then gid[r] = q.id or 0 end
	end
	table.sort(list, function(a, b)
		if a.level ~= b.level then return a.level < b.level end
		local ra, rb = Root(a), Root(b)
		if ra ~= rb then
			if anchor[ra] ~= anchor[rb] then return anchor[ra] < anchor[rb] end
			return gid[ra] < gid[rb]
		end
		local sa, sb = a.step or 0, b.step or 0
		if sa ~= sb then return sa < sb end
		if a.name ~= b.name then return a.name < b.name end
		return (a.id or 0) < (b.id or 0)
	end)
end

local function ForMe(q, qdb)
	if OnQuest(q) then return true end
	-- Done, also when only a later step of its chain says so (QuestChain.lua):
	-- Questie still calls such a quest available.
	if ns.QuestDone and ns.QuestDone(q) then return false end
	if qdb.IsDoableVerbose then
		-- (questId, returnText, returnBrief): without returnText Questie records
		-- no reason and calls every quest AVAILABLE, the other faction's too
		-- (user, 2026-12-12: 65 Darkshore quests for a Horde character).
		local ok, _, _, state = pcall(qdb.IsDoableVerbose, q, true, true)
		if ok and state ~= nil then
			local states = qdb.DoableStates or {}
			if state == (states.AVAILABLE or 0) or state == (states.QUEST_LOG or 2) then return true end
			-- "Level too low" is a level rule, and levels are ours: the range above
			-- the player lists quests not takeable yet. Verbose stops at that check,
			-- so the rest (pre-quests, reputation...) comes from IsDoable, which has
			-- no level rule.
			if states.LEVEL_TOO_LOW and state == states.LEVEL_TOO_LOW then
				return Try(qdb.IsDoable, q) and true or "soon"
			end
			for _, key in ipairs(SOON_STATES) do
				if states[key] and state == states[key] then return "soon" end
			end
			return false
		end
	end
	return Try(qdb.IsDoable, q) and true or false
end

-- What a quest still needs, read from Questie's requirements (the ones not
-- met): { text = the quest page's line, short = the zone list's note }.
local STANDINGS = { { 42000, "Exalted" }, { 21000, "Revered" }, { 9000, "Honored" }, { 3000, "Friendly" },
	{ 0, "Neutral" }, { -3000, "Unfriendly" }, { -6000, "Hostile" } }
local function Standing(v)
	for _, s in ipairs(STANDINGS) do
		if v >= s[1] then return s[2] end
	end
	return "Hated"
end

local function QuestTitle(qdb, q, withLevel)
	local name = Try(qdb.QueryQuestSingle, q, "name")
	name = type(name) == "string" and name or ("Quest " .. q)
	local lvl = withLevel and Try(qdb.QueryQuestSingle, q, "questLevel")
	return (type(lvl) == "number" and lvl > 0) and ("[" .. lvl .. "] " .. name) or name
end

-- The quests of a pre-quest list still to do: this character's, not done, not in the log.
local function StillToDo(list)
	local out = {}
	for _, p in pairs(type(list) == "table" and list or {}) do
		if type(p) == "number" and not OnQuest(p) and not (ns.QuestDone and ns.QuestDone(p))
			and (not ns.QuestAllowed or ns.QuestAllowed(p)) then
			out[#out + 1] = p
		end
	end
	table.sort(out)
	return out
end

local function Cut(s, n)
	if #s <= n then return s end
	-- Not in the middle of a letter (UTF-8: a non-English client's names).
	local i = n - 2
	while i > 0 and (s:byte(i + 1) or 0) >= 0x80 and (s:byte(i + 1) or 0) < 0xC0 do i = i - 1 end
	return s:sub(1, i) .. ".."
end

function ns.QuestNeeds(q)
	local out = {}
	local qdb = QModule("QuestieDB")
	if not (qdb and qdb.IsDoableVerbose) then return out end
	local ok, _, _, _, reqs = pcall(qdb.IsDoableVerbose, q, false, false, true)
	if not ok or type(reqs) ~= "table" then return out end
	-- items: the checklist's lines (the quest page, the hover): one per quest
	-- to finish, else the text (user, 2026-12-12: "Required: [x] ...").
	local function Add(text, short, items) out[#out + 1] = { text = text, short = short, items = items or { text } } end
	local function Quests(list, oneOf)
		local todo = StillToDo(list)
		if #todo == 0 then
			Add("Finish an earlier quest", "after an earlier quest")
			return
		end
		local names = {}
		for i = 1, math.min(3, #todo) do names[i] = QuestTitle(qdb, todo[i], true) end
		if #todo > 3 then names[#names + 1] = ("%d more"):format(#todo - 3) end
		local items = (oneOf and #todo > 1) and { table.concat(names, " or ") } or names
		Add(((oneOf and #todo > 1) and "Finish one of: " or "Finish first: ") .. table.concat(names, ", "),
			"after: " .. Cut(QuestTitle(qdb, todo[1]), 26) .. (#todo > 1 and (" +" .. (#todo - 1)) or ""), items)
	end
	local rep = QModule("QuestieReputation")
	local function Faction(id)
		local name = rep and rep.GetFactionName and Try(rep.GetFactionName, id)
		return type(name) == "string" and name or ("faction " .. tostring(id))
	end
	for _, r in ipairs(reqs) do
		local v = r.value
		if r.isMet then
			-- met: nothing to say
		elseif r.field == "preQuestGroup" then
			Quests(v, false)
		elseif r.field == "preQuestSingle" then
			Quests(v, true)
		elseif r.field == "parentQuest" or r.field == "availableStartingWith" then
			local name = type(v) == "number" and QuestTitle(qdb, v, true) or "another quest"
			Add("Have in your quest log: " .. name, "with: " .. Cut(name, 26))
		elseif r.field == "requiredLevel" then
			-- "[37] Level", as "[42] Quest name" (user, 2026-12-12).
			Add("Level " .. tostring(v), "level " .. tostring(v), { "[" .. tostring(v) .. "] Level" })
		elseif r.field == "requiredMaxLevel" then
			Add("Only up to level " .. tostring(v), "max level " .. tostring(v))
		elseif r.field == "requiredMinRep" and type(v) == "table" then
			Add(("Reputation: %s %s"):format(Faction(v[1]), Standing(tonumber(v[2]) or 0)),
				"rep: " .. Cut(Faction(v[1]), 20))
		elseif r.field == "requiredMaxRep" and type(v) == "table" then
			Add(("Reputation below %s with %s"):format(Standing(tonumber(v[2]) or 0), Faction(v[1])), "rep too high")
		elseif r.field == "requiredSkill" and type(v) == "table" then
			local prof = QModule("QuestieProfessions")
			local name = prof and prof.GetProfessionName and Try(prof.GetProfessionName, prof, v[1]) or "Profession"
			local lvl = (tonumber(v[2]) or 0) > 0 and (" " .. v[2]) or ""
			Add("Profession: " .. name .. lvl, name .. lvl)
		elseif r.field == "requiredRanks" or r.field == "requiredSpecialization" then
			Add("Profession rank", "profession")
		elseif r.field == "requiredRaces" then
			Add("Not for your race", "other race")
		elseif r.field == "requiredClasses" then
			Add("Not for your class", "other class")
		elseif r.field == "requiredSpell" then
			Add("A spell", "spell")
		else
			Add(tostring(r.field), tostring(r.field))
		end
	end
	return out
end

-- Every quest of each zone, by its zone (zoneOrSort, sub-zones folded in),
-- read once: the "Done" column's whole (AreaTotal).
local areaQuests
-- Per zone, once: its quests for this character (race, class, faction),
-- repeatable ones left out, as Questie's Journey counts them.
local areaMine = {}
local function AreaTotal(area, qdb)
	local mine = areaMine[area]
	-- Not before every quest is read by zone: an empty count kept for good
	-- (a zone's "Done" and its "Not yet" stayed empty).
	if not mine and areaQuests then
		mine = {}
		for _, q in ipairs(areaQuests and areaQuests[area] or {}) do
			if not (qdb.IsRepeatable and Try(qdb.IsRepeatable, q)) and (not ns.QuestAllowed or ns.QuestAllowed(q)) then
				mine[#mine + 1] = q
			end
		end
		areaMine[area] = mine
	end
	mine = mine or {}
	local done = 0
	for _, q in ipairs(mine) do
		if ns.QuestDone and ns.QuestDone(q) then done = done + 1 end
	end
	return done, #mine
end

local function CollectQuestZones()
	DB.zoneDiag = nil   -- the one-off record of Questie's refusals (2026-11-28), no longer kept
	if not ns.QuestieReady() then return nil end
	local qdb, zdb = QModule("QuestieDB"), QModule("ZoneDB")
	if not (qdb and zdb and type(qdb.QuestPointers) == "table" and qdb.QueryQuestSingle and qdb.IsDoable
		and zdb.GetParentZoneId and zdb.IsDungeonZone) then return nil end
	local Q = qdb.QueryQuestSingle
	local my = UnitLevel("player") or 1
	local below, above = Span("below"), Span("above")
	local byArea, soonBy = {}, {}
	-- Every quest by zone, kept only once read through to the end (an error
	-- half way left it half filled for the session).
	local fillAll = not areaQuests
	local byZone = fillAll and {} or nil
	for q in pairs(qdb.QuestPointers) do
		local zos = Try(Q, q, "zoneOrSort")
		if type(zos) == "number" and zos > 0 then
			local area = Try(zdb.GetParentZoneId, zdb, zos) or zos
			if fillAll then
				byZone[area] = byZone[area] or {}
				table.insert(byZone[area], q)
				-- Also under its own zone when Questie folds that into another
				-- (Undercity's quests under Tirisfal left Undercity's map list
				-- empty: user, 2026-12-12).
				if zos ~= area then
					byZone[zos] = byZone[zos] or {}
					table.insert(byZone[zos], q)
				end
			end
			local level = Try(Q, q, "questLevel")
			if type(level) ~= "number" or level <= 0 then level = Try(Q, q, "requiredLevel") end
			if type(level) ~= "number" or level <= 0 then level = my end
			-- Within OUR level range (the cogwheel), in zones and dungeons alike;
			-- one in the log at any level (user, 2026-12-27: Hillsbrad was gone
			-- with its last quests above the range).
			local mine = ((level >= my - below and level <= my + above) or OnQuest(q)) and ForMe(q, qdb)
			local doable, soon = mine == true, mine == "soon"
			if (doable or soon) and CAPITALS[area] then area = QuestDestination(q, qdb, zdb) end
			-- Battlegrounds are not dungeons (Questie counts them as such): out.
			if area and BATTLEGROUNDS[area] then area = nil end
			local dungeon = area and Try(zdb.IsDungeonZone, area) and true or false
			if area and soon then
				soonBy[area] = soonBy[area] or {}
				table.insert(soonBy[area], { id = q, name = Try(Q, q, "name") or ("Quest " .. q), level = level, soon = true })
			end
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
	if fillAll then areaQuests = byZone end
	-- Rows the player unticked (DB.zoneOff): dimmed and put last.
	local off = type(DB.zoneOff) == "table" and DB.zoneOff or {}
	for area, z in pairs(byArea) do z.hidden = off[area] and true or nil end
	-- Per zone: its "Not yet" quests, the XP of its quests for you, how many
	-- in the log can be handed in, and done / all of its quests.
	local log = ns.log or {}
	for area, z in pairs(byArea) do
		z.soon = soonBy[area] or {}
		SortQuests(z.soon)
		z.xp, z.ready = 0, 0
		for _, q in ipairs(z.quests) do
			local xp = ns.QuestRewardXP and tonumber((select(2, pcall(ns.QuestRewardXP, q.id))))
			if xp and xp > 0 then z.xp = z.xp + xp end
			if q.taken and log[q.id] and log[q.id].complete then z.ready = z.ready + 1 end
		end
		local okT, done, total = pcall(AreaTotal, area, qdb)
		if okT then z.done, z.total = done, total end
	end
	local zones, dungeons = {}, {}
	-- Also by name, should this client number a battleground differently.
	local bgNames = { ["Warsong Gulch"] = true, ["Arathi Basin"] = true, ["Alterac Valley"] = true,
		["Eye of the Storm"] = true, ["Strand of the Ancients"] = true, ["Isle of Conquest"] = true }
	for area, z in pairs(byArea) do
		if bgNames[z.name] then byArea[area] = nil end
	end
	for _, z in pairs(byArea) do
		SortQuests(z.quests)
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

-- For the world map (MapZones.lua): zone area -> its row (your quests in
-- your levels), from one collection kept until refresh; and a summary line.
local mapZones
function ns.MapZone(area, refresh)
	if refresh or not mapZones then
		local ok, zones, dungeons = pcall(CollectQuestZones)
		if not ok and type(QuestAssistant_ReportError) == "function" then QuestAssistant_ReportError("world map zones", zones) end
		mapZones = {}
		if ok then
			for _, list in ipairs({ zones or {}, dungeons or {} }) do
				for _, z in ipairs(list) do mapZones[z.area] = z end
			end
		end
	end
	return mapZones[area]
end

-- The hover preview of a zone's quests: a small table beside the list (defined below RowGrid).
local ZoneRowTip, ZoneTipHide

-- The table's columns, in x from the list's left edge (ZT_W wide): zone | levels | quests | XP | elite | dungeon | taken | done.
-- XP: of the zone's quests for you; done: of all its quests for you, any level (user, 2026-12-12).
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
local ZT_SPLIT = { 184, 272, 328, 384, 412, 440, 490 }      -- the column borders
local ZT_COLS = #ZT_SPLIT + 1
local ZT_LVL_MID = (ZT_SPLIT[1] + ZT_SPLIT[2]) / 2
local ZT_PAD = 16 -- a column's room beside its widest text, both sides
local ZT_ICON = ZT_HEAD - 4 -- the elite and dungeon heads' signs
local function TextW(fs)
	return (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0
end
ns.TextW = TextW
-- A column border by number: 0 the left edge, 1-7 ZT_SPLIT, 8 the right.
local function ColX(i)
	if i == 0 then return 0 elseif i == ZT_COLS then return ZT_W end
	return ZT_SPLIT[i]
end
-- The tables' cell lines (rows, columns, edges), 1 px. Tried without them
-- (user, 2026-12-08), back again (user, 2026-12-12). Alpha 0 hides them.
local ZT_LINE = { 0.6, 0.45, 0.15, 0.45 }
-- A quest you have taken, in its own column of the lists (user, 2026-12-20:
-- "in log" read as nonsense, "accepted" not wanted either, and it stood
-- off to the side, not in a column). "Active", not "taken", and the columns
-- named (user, 2026-12-24: nothing said what "3 / 5" and "taken" were).
local ACTIVE = "Active"
local STEP_HEAD, STATUS_HEAD = "Chain step", "Status"
ns.ACTIVE = ACTIVE

-- Thin vertical lines on the column borders and both edges of a row (or the header).
local function ColumnLines(f)
	f.colLines = {}
	for _ = 0, ZT_COLS do
		local l = f:CreateTexture(nil, "BORDER")
		l:SetColorTexture(unpack(ZT_LINE))
		l:SetWidth(1)
		f.colLines[#f.colLines + 1] = l
	end
end

-- The Dungeons tab has no elite and eye columns (user: quests in dungeons are
-- dungeon quests, no signs needed): they are 0 wide (ZoneColumns), and their
-- two inner lines, on top of the XP column's right one, go.
local function TableCompact(f, compact)
	if f.colLines then
		f.colLines[6]:SetShown(not compact)
		f.colLines[7]:SetShown(not compact)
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

-- The world map on map: our windows would cover it, so the table steps
-- aside and comes back when the map closes; then onBack runs (the quest
-- page opens again: QuestWowhead.lua).
local mapHooked, afterMap
function ns.ShowMapAt(map, onBack)
	if not (map and WorldMapFrame) then return false end
	if not mapHooked then
		mapHooked = true
		WorldMapFrame:HookScript("OnHide", function()
			if zoneWin and zoneWin.backAfterMap then
				zoneWin.backAfterMap = nil
				zoneWin:Show()
			end
			local f = afterMap
			afterMap = nil
			if f then pcall(f) end
		end)
	end
	local wasShown = zoneWin and zoneWin:IsShown()
	if wasShown then
		zoneWin.backAfterMap = true
		zoneWin:Hide()
	end
	if not WorldMapFrame:IsShown() then
		if ToggleWorldMap then pcall(ToggleWorldMap) else pcall(WorldMapFrame.Show, WorldMapFrame) end
	end
	if WorldMapFrame:IsShown() then
		afterMap = onBack
		pcall(WorldMapFrame.SetMapID, WorldMapFrame, map)
		return true
	end
	if wasShown then
		zoneWin.backAfterMap = nil
		zoneWin:Show()
	end
	if onBack then pcall(onBack) end
	return false
end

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
	ns.ShowMapAt(map)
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

-- A column's name and the line before it, on a head row (f); in the zone
-- table's head colour. Placed by the caller.
local function HeadCell(f, label)
	local t = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	t:SetJustifyH("CENTER")
	t:SetWordWrap(false)
	t:SetTextColor(0.9, 0.8, 0.5)
	t:SetText(label)
	local l = f:CreateTexture(nil, "BORDER")
	l:SetColorTexture(unpack(ZT_LINE))
	l:SetWidth(1)
	return t, l
end

-- The head row over a list whose only named column is "Status": the zone
-- hover's and the chain panel's (QuestChain.lua). Its cell as their rows'.
function ns.StatusHead(parent)
	local h = CreateFrame("Frame", nil, parent)
	h:SetHeight(ZT_ROW)
	local bg = h:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(h)
	bg:SetColorTexture(0.45, 0.32, 0.08, 0.35)
	RowGrid(h)
	h.log, h.div = HeadCell(h, STATUS_HEAD)
	h.log:SetPoint("RIGHT", -4, 0)
	function h:SetColumn(colW)
		self.log:SetWidth(colW)
		self.div:ClearAllPoints()
		self.div:SetPoint("TOPRIGHT", self, "TOPRIGHT", -(4 + colW + 2), 0)
		self.div:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -(4 + colW + 2), 0)
	end
	h:Hide()
	return h
end

-- The gap to the windows beside the table (its hover preview, its quest
-- list). The portrait window's metal sits inside its edges: they come that
-- much closer (user, 2026-12-12: "the margin from the window is too big").
-- The sign columns quests 1..n of list need (QuestChain.lua: 0, 1 or 2).
local function ListSlots(list, n, inDungeonList)
	if not (ns.MarkSlots and ns.QuestMarks) then return 2 end
	local marks = {}
	for i = 1, n do marks[i] = { ns.QuestMarks(list[i].id, inDungeonList) } end
	return ns.MarkSlots(marks)
end

local function BesideX()
	return (zoneWin and zoneWin.left and zoneWin.left > 0) and -5 or 2
end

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
	local top = zoneTip.top or 44
	r:SetPoint("TOPLEFT", zoneTip, "TOPLEFT", 8, -top - (i - 1) * ZT_ROW)
	r:SetPoint("TOPRIGHT", zoneTip, "TOPRIGHT", -8, -top - (i - 1) * ZT_ROW)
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
	r.log:SetJustifyH("CENTER")
	r.log:SetTextColor(0.75, 0.75, 0.75)
	-- The line before the status column.
	r.div = r:CreateTexture(nil, "BORDER")
	r.div:SetColorTexture(unpack(ZT_LINE))
	r.div:SetWidth(1)
	r.div:Hide()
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
	zoneTip.head = ns.StatusHead(zoneTip)
	if zoneWin then zoneWin:HookScript("OnHide", function() zoneTip:Hide() end) end
	zoneTip:Hide()
end

function ns.ZoneTipFrame()
	if not zoneTip then MakeZoneTip() end
	return zoneTip
end

function ZoneTipHide()
	if zoneTip then zoneTip:Hide() end
end

-- The preview's lines for zone z (its quests for you; hint: the second line
-- in place of the table's hint). Placed by the caller: beside the table
-- (ZoneRowTip), beside the world map (MapZones.lua).
function ns.FillZoneTip(z, hint, owner)
	if not zoneTip then MakeZoneTip() end
	-- Owned by the world map while it shows there (above it even when it
	-- fills the screen), at the size it has beside the table.
	local parent = owner or UIParent
	if zoneTip:GetParent() ~= parent then
		zoneTip:SetParent(parent)
		zoneTip:SetFrameStrata("TOOLTIP")
	end
	zoneTip:SetScale(UIParent:GetEffectiveScale() / parent:GetEffectiveScale())
	GameTooltip:Hide()
	zoneTip.title:SetText(z.name)
	-- The second line: the table's hint, or (the world map) what is said in its place.
	-- Beside the table: no hint line (user, 2026-12-12: "remove the text"),
	-- the quests right under the title.
	zoneTip.hint:SetText(hint or "")
	zoneTip.hint:SetTextColor(1, 1, 1)
	zoneTip.hint:SetShown(hint and true or false)
	local top = hint and 44 or 26
	local n = math.min(#z.quests, TIP_MAX)
	-- The status column's name over the rows, when one of them has a status.
	local hasStatus = false
	for i = 1, n do hasStatus = hasStatus or (z.quests[i].taken and true or false) end
	zoneTip.head:SetShown(hasStatus)
	if hasStatus then
		zoneTip.head:ClearAllPoints()
		zoneTip.head:SetPoint("TOPLEFT", zoneTip, "TOPLEFT", 8, -top)
		zoneTip.head:SetPoint("TOPRIGHT", zoneTip, "TOPRIGHT", -8, -top)
		top = top + ZT_ROW
	end
	for i, r in ipairs(zoneTip.rows) do
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", zoneTip, "TOPLEFT", 8, -top - (i - 1) * ZT_ROW)
		r:SetPoint("TOPRIGHT", zoneTip, "TOPRIGHT", -8, -top - (i - 1) * ZT_ROW)
	end
	zoneTip.top = top
	local more = #z.quests - n
	local slots = z.dungeon and 0 or ListSlots(z.quests, n, z.dungeon)
	local textX = slots == 2 and 46 or slots == 1 and 26 or 6
	for i = 1, n do
		local q, r = z.quests[i], TipRow(i)
		-- Its right end below, once the widest is known.
		r.text:ClearAllPoints()
		r.text:SetPoint("LEFT", textX, 0)
		if z.dungeon then
			r.elite:Hide()
			r.dungeon:Hide()
		elseif ns.SetQuestMarks then
			ns.SetQuestMarks(r.elite, r.dungeon, q.id, z.dungeon)
			if ns.MarksAt then ns.MarksAt(r.elite, r.dungeon, slots, 2) end
		end
		r.text:SetText(LevelHex(q.level, q.id) .. "[" .. q.level .. "] " .. q.name .. "|r")
		r.log:SetText(q.taken and ACTIVE or "")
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
		r.text:SetPoint("LEFT", textX, 0)
		r.text:SetText(("|cff999999... %d more|r"):format(more))
		r.log:SetText("")
		r.band:Hide()
		r.stripe:SetShown(shown % 2 == 0)
		r:Show()
	end
	for i = shown + 1, #zoneTip.rows do zoneTip.rows[i]:Hide() end
	-- As wide as its widest line, as the quest list (user, 2026-12-08).
	local textW, logW = 0, hasStatus and TextW(zoneTip.head.log) or 0
	for i = 1, shown do
		textW = math.max(textW, TextW(zoneTip.rows[i].text))
		logW = math.max(logW, TextW(zoneTip.rows[i].log))
	end
	-- The status in a column of its own: as wide as it, its line on every
	-- row, a status or not (user, 2026-12-20).
	local colW = logW > 0 and (logW + 12) or 0
	if hasStatus then zoneTip.head:SetColumn(colW) end
	local reserve = logW > 0 and (colW + 10) or 6
	local W = textX + textW + reserve + 16
	W = math.max(W, 14 + TextW(zoneTip.title) + 14, (hint and TextW(zoneTip.hint) + 20 or 0))
	W = math.min(math.ceil(W), QL_W_MAX)
	for i = 1, shown do
		local r = zoneTip.rows[i]
		r.text:SetPoint("RIGHT", -reserve, 0)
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
	zoneTip:SetWidth(W)
	zoneTip.title:SetWidth(W - 28)
	zoneTip:SetHeight(math.max(top + math.max(1, shown) * ZT_ROW + 10, ns.LookMinHeight(zoneTip)))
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
	ns.FillZoneTip(z)
	local W = zoneTip:GetWidth()
	-- Beside the window, where the quest list opens.
	zoneTip:ClearAllPoints()
	local right = zoneWin:GetRight()
	local screen = UIParent:GetWidth() * UIParent:GetEffectiveScale() / zoneWin:GetEffectiveScale()
	if right and right + W + 2 > screen then
		zoneTip:SetPoint("TOPRIGHT", zoneWin, "TOPLEFT", -BesideX(), 0)
	else
		zoneTip:SetPoint("TOPLEFT", zoneWin, "TOPRIGHT", BesideX(), 0)
	end
	zoneTip:Show()
end

local FillZoneQuests   -- below; the search box refills the list

-- The zone's quest list: beside the table (parent zoneWin), or (forMap)
-- beside the world map, with the zone's progress over the list.
local function MakeZoneQuests(parent, forMap)
	local p = CreateFrame("Frame", nil, parent or zoneWin, BackdropTemplateMixin and "BackdropTemplate" or nil)
	p.forMap = forMap
	p.headH = forMap and 24 or QL_LINE   -- a group head's height
	-- Under the title: (the map) the progress bar
	-- of all the zone's quests for you done, the XP to get inside it (user,
	-- 2026-12-12: "not everything on one line"); then the search box.
	local searchY = -24
	p.top = 44
	if forMap then
		local bar = CreateFrame("StatusBar", nil, p)
		bar:SetPoint("TOPLEFT", 14, -44)
		bar:SetPoint("TOPRIGHT", -12, -44)
		bar:SetHeight(18)
		bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		bar:SetStatusBarColor(0.25, 0.65, 0.2)
		bar:SetMinMaxValues(0, 1)
		local bg = bar:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(bar)
		bg:SetColorTexture(0, 0, 0, 0.55)
		local edge = CreateFrame("Frame", nil, bar, BackdropTemplateMixin and "BackdropTemplate" or nil)
		edge:SetPoint("TOPLEFT", -1, 1)
		edge:SetPoint("BOTTOMRIGHT", 1, -1)
		if edge.SetBackdrop then
			edge:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
			edge:SetBackdropBorderColor(0.6, 0.45, 0.15, 0.9)
		end
		bar.done = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		bar.done:SetPoint("LEFT", 6, 0)
		bar.xp = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		bar.xp:SetPoint("RIGHT", -6, 0)
		bar:EnableMouse(true)
		bar:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine("Done: the zone's quests for you, any level", 1, 1, 1)
			GameTooltip:AddLine("XP: of the quests available now (your levels)", 0.8, 0.8, 0.8)
			GameTooltip:Show()
		end)
		bar:SetScript("OnLeave", GameTooltip_Hide)
		p.bar = bar
		searchY = -68
		p.top = 88
	end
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
	-- Search by the quest's name in place of the hint (user, 2026-12-12):
	-- the lines narrow as it is typed, every group open; Esc clears it.
	local ok, search = pcall(CreateFrame, "EditBox", nil, p, "SearchBoxTemplate")
	if not ok then
		search = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
		search:SetAutoFocus(false)
	end
	search:SetHeight(20)
	-- The lists' own font, not the template's small one (user, 2026-12-12).
	search:SetFontObject("GameFontHighlight")
	if search.Instructions then search.Instructions:SetFontObject("GameFontDisable") end
	search:SetPoint("TOPLEFT", 16, searchY)
	search:SetPoint("TOPRIGHT", -12, searchY)
	if search.Instructions then search.Instructions:SetText("Search quests") end
	search:HookScript("OnTextChanged", function(self)
		local t = strtrim(self:GetText() or ""):lower()
		if t == (p.find or "") then return end
		p.find = t
		if p.zone then FillZoneQuests(p.zone, p) end
	end)
	search:HookScript("OnEscapePressed", function(self)
		self:SetText("")
		self:ClearFocus()
	end)
	search:HookScript("OnEnterPressed", function(self) self:ClearFocus() end)
	p.search = search
	if not forMap then   -- on the map already: no "Map" button
		local map = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
		map:SetSize(44, 18)
		map:SetText("Map")
		map:SetPoint("TOPRIGHT", -26, -2)
		map:SetScript("OnClick", function() OpenZoneMap(p.zone) end)
	end
	local close = CreateFrame("Button", nil, p, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 1, 0)
	close:SetScript("OnClick", function() p:Hide() end)
	local scroll = CreateFrame("ScrollFrame", forMap and "QuestAssistantMapQuestsScroll" or "QuestKillXPZoneQuestsScroll",
		p, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 8, -p.top)
	scroll:SetPoint("BOTTOMRIGHT", -8, 8)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(QL_W - 16, 10)
	scroll:SetScrollChild(content)
	p.scroll, p.content, p.lines = scroll, content, {}
	p:HookScript("OnHide", function()
		ns.HideQuestChain()
		if ns.HideListQuest then ns.HideListQuest() end
		p.find = ""
		p.search:SetText("")
		p.search:ClearFocus()
	end)
	p:Hide()
	return p
end


-- A group head in the quest list ("Quests", "Hidden"): click folds it.
local function QuestHead(p, i)
	p.heads = p.heads or {}
	local h = p.heads[i]
	if h then return h end
	h = CreateFrame("Button", nil, p.content)
	h:SetHeight(p.headH)
	h:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	local bg = h:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(h)
	bg:SetColorTexture(0.45, 0.32, 0.08, 0.35)
	RowGrid(h)
	h.fold = FoldIcon(h)
	h.fold:SetPoint("LEFT", 3, 0)
	h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	h.text:SetPoint("LEFT", 20, 0)
	-- The columns' names, on an open group (FillZoneQuests places them).
	h.cols, h.divs = {}, {}
	for d, label in ipairs({ STEP_HEAD, STATUS_HEAD }) do
		h.cols[d], h.divs[d] = HeadCell(h, label)
		h.cols[d]:Hide()
		h.divs[d]:Hide()
	end
	-- On the map as large as the quest log's sections beside it
	-- (LogSections.lua; user, 2026-12-24).
	if p.forMap then
		for _, t in ipairs({ h.fold, h.text }) do
			t:SetFontObject("GameFontNormalLarge")
			local file, size, flags = t:GetFont()
			if file and size then t:SetFont(file, size + 2, flags) end
		end
	end
	h:SetScript("OnClick", function(self)
		if self.key == "qSoonOpen" then
			p.soonOpen = not p.soonOpen or nil
		else
			if type(DB.zoneFold) ~= "table" then DB.zoneFold = {} end
			DB.zoneFold[self.key] = not DB.zoneFold[self.key] or nil
		end
		if p.zone then FillZoneQuests(p.zone, p) end
	end)
	p.heads[i] = h
	return h
end

-- A quest's line in your log, or nil.
local function LogIndex(q)
	if GetQuestLogIndexByID then
		local ok, i = pcall(GetQuestLogIndexByID, q)
		if ok and type(i) == "number" and i > 0 then return i end
	end
	if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
		local ok, i = pcall(C_QuestLog.GetLogIndexForQuestID, q)
		if ok and type(i) == "number" and i > 0 then return i end
	end
end

-- Runs f with the quest selected in your log (the game's share reads the
-- selection), then puts your own selection back.
local function WithSelected(q, f)
	local i = LogIndex(q)
	if not (i and GetQuestLogSelection and SelectQuestLogEntry) then return end
	local prev = GetQuestLogSelection()
	SelectQuestLogEntry(i)
	local ok, v = pcall(f)
	if type(prev) == "number" then pcall(SelectQuestLogEntry, prev) end
	if ok then return v end
end

local function CanShare(q)
	if not (LogIndex(q) and IsInGroup and IsInGroup()) then return false end
	if C_QuestLog and C_QuestLog.IsPushableQuest then
		local ok, v = pcall(C_QuestLog.IsPushableQuest, q)
		if ok then return v == true end
	end
	return WithSelected(q, function() return GetQuestLogPushable and GetQuestLogPushable() and true or false end) == true
end

local function ShareQuest(q)
	if not QuestLogPushQuest then return end
	if not SelectQuestLogEntry and C_QuestLog and C_QuestLog.SetSelectedQuest then
		C_QuestLog.SetSelectedQuest(q)
		QuestLogPushQuest()
		return
	end
	WithSelected(q, QuestLogPushQuest)
end

-- Shift-click: the quest's link into the chat line (user, 2026-12-20). The
-- game's own link, so players without Questie can click it too; level 0, the
-- only one Forever keeps (Questie's Link.lua, checked in game).
local function LinkQuest(q, name)
	if not (q and name) then return end
	local link = "|cffffff00|Hquest:" .. q .. ":0|h[" .. name .. "]|h|r"
	if ChatEdit_InsertLink and ChatEdit_InsertLink(link) then return end
	if ChatFrame_OpenChat then ChatFrame_OpenChat(link) end
end

-- Right-click: Share, greyed when the game would not share it (not in your
-- log, no group, or not shareable) (user, 2026-12-20).
local function QuestMenu(owner, q)
	if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
	MenuUtil.CreateContextMenu(owner, function(_, root)
		local e = root:CreateButton(SHARE_QUEST or "Share", function() ShareQuest(q) end)
		if e and e.SetEnabled and not CanShare(q) then e:SetEnabled(false) end
	end)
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
		if p.zone then FillZoneQuests(p.zone, p) end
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
	b.log:SetJustifyH("CENTER")
	b.log:SetTextColor(0.6, 0.6, 0.6)
	-- The chain step ("2 / 4"): its own column left of the status, every line's
	-- in line (user, 2026-12-12: one text moved the step when "taken" came).
	b.step = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.step:SetJustifyH("CENTER")
	b.step:SetTextColor(0.6, 0.6, 0.6)
	-- Thin lines before the step and status columns, as the zone table's.
	b.divs = {}
	for d = 1, 2 do
		local l = b:CreateTexture(nil, "BORDER")
		l:SetColorTexture(unpack(ZT_LINE))
		l:SetWidth(1)
		l:Hide()
		b.divs[d] = l
	end
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnClick", function(self, button)
		if not self.quest then return end
		if button == "RightButton" then QuestMenu(self, self.quest) return end
		if IsShiftKeyDown and IsShiftKeyDown() then LinkQuest(self.quest, self.name) return end
		local show = _G.QuestKillXP_ShowQuest
		-- The details right of this list (the second level).
		if type(show) == "function" then show(self.quest, p, "right") end
	end)
	-- Its quest chain in a panel beside the list (QuestChain.lua); the panel
	-- hides itself once the mouse is off both.
	b:SetScript("OnEnter", function(self)
		if not self.quest then return end
		ns.ShowQuestChain(self, self.quest, p.zone and p.zone.dungeon, p)
		-- "Not yet": what it waits for, left of the line (the chain is on the right).
		if self.soon then
			local okN, needs = pcall(ns.QuestNeeds, self.quest)
			if not (okN and needs) then needs = {} end
			-- Nothing it waits for: it is outside your levels (the cogwheel).
			if #needs == 0 and self.level then
				needs = { { text = "Level " .. self.level .. ": outside your levels" } }
			end
			if #needs > 0 then
				GameTooltip:SetOwner(self, "ANCHOR_NONE")
				GameTooltip:ClearAllPoints()
				GameTooltip:SetPoint("TOPRIGHT", self, "TOPLEFT", -10, 0)
				GameTooltip:AddLine("Required", 1, 0.82, 0)
				for _, n in ipairs(needs) do
					for _, it in ipairs(n.items or { n.text }) do
						GameTooltip:AddLine("|TInterface\\RaidFrame\\ReadyCheck-NotReady:0|t " .. it, 1, 1, 1, true)
					end
				end
				GameTooltip:Show()
				self.tip = true
			end
		end
	end)
	b:SetScript("OnLeave", function(self)
		if self.tip then
			self.tip = nil
			GameTooltip:Hide()
		end
	end)
	p.lines[i] = b
	return b
end

function FillZoneQuests(z, p)
	p = p or zoneWin.quests
	-- "Not yet" opens for the zone shown only, never saved: another zone
	-- (or a /reload) folds it again (user, 2026-12-13: "fold it by default").
	local zoneKey = z.area or z.name
	if p.soonZone ~= zoneKey then p.soonOpen, p.soonZone = nil, zoneKey end
	if type(DB.zoneFold) == "table" then DB.zoneFold.qSoonOpen = nil end
	p.zone = z
	p.title:SetText(z.name)
	local off = type(DB.questOff) == "table" and DB.questOff or {}
	local fold = setmetatable({ qSoonOpen = p.soonOpen },
		{ __index = type(DB.zoneFold) == "table" and DB.zoneFold or {} })
	-- "Not yet": quests for you once something is done (a pre-quest, a
	-- reputation...), the reason on the right (user, 2026-12-12). Folded
	-- until opened (its key is "open", not "folded").
	-- "Low level": below your levels (the cogwheel), folded at first like
	-- "Not yet" (user, 2026-12-12: "Not yet" only for what is above).
	local groups = { { key = "qShown", name = "Quests" }, { key = "qSoonOpen", name = "Not yet", invert = true },
		{ key = "qLowOpen", name = "Low level", invert = true }, { key = "qHidden", name = "Hidden" } }
	local find = p.find or ""
	-- A chain's later steps are not "Not yet" when one of its quests is in
	-- the list or the log already: its line shows the step (user, 2026-12-12).
	local open = {}
	for _, q in ipairs(z.quests) do open[q.id] = true end
	for id in pairs(ns.log or {}) do open[id] = true end
	local Step = ChainStep
	local function ChainOpen(q)
		local _, _, ids = Step(q)
		if not ids then return false end
		for id in pairs(ids) do
			if id ~= q.id and open[id] then return true end
		end
		return false
	end
	local function Match(q)
		return find == "" or (q.name or ""):lower():find(find, 1, true) ~= nil
	end
	for _, q in ipairs(z.quests) do
		local g = off[q.id] and groups[4] or groups[1]
		if Match(q) then g[#g + 1] = q end
	end
	-- "Not yet" holds every quest of the zone for you
	-- still to do, any level (user, 2026-12-12: "where are the unavailable
	-- ones?"); hover one for why. Worked out once per zone row.
	-- In the zone table's list too: its "Done 50 / 56" left 4 quests nowhere
	-- (user, 2026-12-12).
	local notYet = z.soon or {}
	do
		if not z.others then
			z.others = {}
			local qdb = QModule("QuestieDB")
			if qdb and z.area then
				pcall(AreaTotal, z.area, qdb)
				local known = {}
				for _, q in ipairs(z.quests) do known[q.id] = true end
				for _, q in ipairs(z.soon or {}) do known[q.id] = true end
				for _, id in ipairs(areaMine[z.area] or {}) do
					if not known[id] and not (ns.QuestDone and ns.QuestDone(id)) and not OnQuest(id) then
						local level = Try(qdb.QueryQuestSingle, id, "questLevel")
						if type(level) ~= "number" or level <= 0 then level = Try(qdb.QueryQuestSingle, id, "requiredLevel") end
						if type(level) ~= "number" or level <= 0 then level = 1 end
						z.others[#z.others + 1] = { id = id, name = Try(qdb.QueryQuestSingle, id, "name") or ("Quest " .. id),
							level = level, soon = true, other = true }
					end
				end
			end
		end
		if #z.others > 0 then
			notYet = {}
			for _, q in ipairs(z.soon or {}) do notYet[#notYet + 1] = q end
			for _, q in ipairs(z.others) do notYet[#notYet + 1] = q end
			SortQuests(notYet)
		end
	end
	local lowBelow = (UnitLevel("player") or 1) - Span("below")
	for _, q in ipairs(notYet) do
		local g = off[q.id] and groups[4] or (q.level < lowBelow and groups[3]) or groups[2]
		if Match(q) and not ChainOpen(q) then g[#g + 1] = q end
	end
	-- The sign columns the shown lines need (0, 1 or 2), the names after them.
	local shownQ = {}
	for _, g in ipairs(groups) do
		local folded
		if g.invert then folded = not fold[g.key] else folded = fold[g.key] and true or false end
		if find ~= "" then folded = false end
		if not folded then for _, q in ipairs(g) do shownQ[#shownQ + 1] = q end end
	end
	local slots = z.dungeon and 0 or ListSlots(shownQ, #shownQ, z.dungeon)
	local left = slots == 2 and 60 or slots == 1 and 40 or 20
	local y, k = 0, 0
	for gi, g in ipairs(groups) do
		local h = QuestHead(p, gi)
		h:Hide()
		if #g > 0 then
			h.key = g.key
			h.text:SetText(g.name .. "  |cff999999(" .. #g .. ")|r")
			local folded
			if g.invert then folded = not fold[g.key] else folded = fold[g.key] and true or false end
			if find ~= "" then folded = false end   -- searching: everything found shows
			SetFoldIcon(h.fold, folded)
			h.open = not folded
			h:ClearAllPoints()
			h:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -y)
			h:SetPoint("TOPRIGHT", p.content, "TOPRIGHT", 0, -y)
			h:Show()
			y = y + p.headH
			if not folded then
				for _, q in ipairs(g) do
					k = k + 1
					local b = QuestLine(p, k)
					b.quest = q.id
					b.name = q.name
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", p.content, "TOPLEFT", 0, -y)
					b:SetPoint("TOPRIGHT", p.content, "TOPRIGHT", 0, -y)
					-- A dungeon's list: no sign columns, the names move left (user).
					-- Its right end below, once the widest is known.
					b.text:ClearAllPoints()
					b.text:SetPoint("LEFT", left, 0)
					if z.dungeon then
						b.elite:Hide()
						b.dungeon:Hide()
					elseif ns.SetQuestMarks then
						ns.SetQuestMarks(b.elite, b.dungeon, q.id, z.dungeon)
						if ns.MarksAt then ns.MarksAt(b.elite, b.dungeon, slots, 18) end
					end
					b.text:SetText(LevelHex(q.level, q.id) .. "[" .. q.level .. "] " .. q.name .. "|r")
					-- A "Not yet" quest's reasons: on hover, not in a column (user,
					-- 2026-12-12); its line as any other's, its step if in a chain.
					b.soon = q.soon and true or false
					b.level = q.level
					local st, tot = Step(q)
					b.step:SetText(st and (st .. " / " .. tot) or "")
					b.log:SetText(q.taken and ACTIVE or "")
					b.check:SetChecked(not off[q.id])
					b:SetAlpha((off[q.id] and 0.6) or (q.soon and 0.75) or 1)
					b.stripe:SetShown(k % 2 == 0)
					b:Show()
					y = y + QL_LINE
				end
			end
		end
	end
	for i = k + 1, #p.lines do p.lines[i]:Hide() end
	-- In the map's side panel (MapZones.lua) the list has that panel's height.
	local fits = y <= QL_MAX * QL_LINE
	if p.fitHeight then fits = y <= p.fitHeight - p.top - 10 end
	-- As wide as its widest line (user, 2026-12-08: "widths by content"),
	-- the status after it, and no narrower than the title bar and the hint.
	-- Each line keeps room on the right for its own note only: a long
	-- "after: ..." on one line no longer cuts every other name (user).
	-- The two right columns (the step, the status) as wide as their widest,
	-- their names on the open groups' heads included; none with nothing in it.
	local logCol, stepCol = 0, 0
	for i = 1, k do
		local b = p.lines[i]
		logCol = math.max(logCol, TextW(b.log))
		stepCol = math.max(stepCol, TextW(b.step))
	end
	local names = p.heads[1].cols
	if stepCol > 0 then stepCol = math.ceil(math.max(stepCol, TextW(names[1]))) end
	if logCol > 0 then logCol = math.ceil(math.max(logCol, TextW(names[2]))) end
	local stepRight = 5 + (logCol > 0 and (logCol + 10) or 0)
	-- A row's (or a head's) two cells and the lines before them.
	local function PlaceColumns(f, step, log)
		local cells = {
			{ step, stepCol, stepRight }, -- text, width, from the right edge
			{ log, logCol, 5 },
		}
		for d, c in ipairs(cells) do
			local t, w, right = c[1], c[2], c[3]
			local l = f.divs[d]
			t:ClearAllPoints()
			t:SetPoint("RIGHT", f, "RIGHT", -right, 0)
			t:SetWidth(w)
			t:SetShown(w > 0)
			l:ClearAllPoints()
			l:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(right + w + 5), 0)
			l:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -(right + w + 5), 0)
			l:SetShown(w > 0)
		end
	end
	local lineW, headW = 0, 0
	for i = 1, k do
		local b = p.lines[i]
		PlaceColumns(b, b.step, b.log)
		local reserve
		if (b.step:GetText() or "") ~= "" then
			reserve = stepRight + stepCol + 10
		elseif logCol > 0 then
			reserve = stepRight + 8
		else
			reserve = 6
		end
		-- the name stops at the step column's line on every row, a step or not
		-- (user, 2026-12-13: names ran into it)
		if stepCol > 0 then reserve = math.max(reserve, stepRight + stepCol + 10) end
		b.reserve = reserve
		lineW = math.max(lineW, left + TextW(b.text) + reserve)
	end
	for gi = 1, #groups do
		local h = p.heads[gi]
		if h:IsShown() then
			local cols = 0
			if h.open then
				PlaceColumns(h, h.cols[1], h.cols[2])
				cols = stepCol > 0 and (stepRight + stepCol + 5) or logCol > 0 and stepRight or 0
			else
				for d = 1, 2 do
					h.cols[d]:Hide()
					h.divs[d]:Hide()
				end
			end
			headW = math.max(headW, 20 + TextW(h.text) + 8 + cols)
		end
	end
	local edge = fits and 16 or 36
	local W = math.max(lineW, headW) + edge
	W = math.max(W, 14 + TextW(p.title) + 10 + 44 + 26 + 8, 240)
	if p.bar then
		-- Available: the zone's quests for you in your levels (not the
		-- unticked); the bar: done of all its quests for you, any level.
		-- No "N quests available" line: the "Quests (N)" head says it (user, 2026-12-12).
		local okT, done, total = pcall(AreaTotal, z.area, QModule("QuestieDB"))
		if not okT then done, total = 0, 0 end
		p.bar:SetValue((total and total > 0) and (done / total) or 0)
		p.bar.done:SetText((total and total > 0) and ("Done " .. done .. " / " .. total) or "")
		p.bar.xp:SetText((z.xp or 0) > 0 and ((BreakUpLargeNumbers and BreakUpLargeNumbers(z.xp) or z.xp) .. " XP") or "")
		W = math.max(W, 40 + TextW(p.bar.done) + TextW(p.bar.xp) + 20)
		-- Nothing to count, nothing to search: no empty bar, no search box
		-- (user, 2026-12-12: an Alliance zone showed both empty).
		local hasBar = (total or 0) > 0
		local hasAny = #z.quests > 0 or (z.soon and #z.soon > 0) or (z.others and #z.others > 0) or false
		p.bar:SetShown(hasBar)
		p.search:SetShown(hasAny)
		local top = 26
		if hasBar then
			p.bar:ClearAllPoints()
			p.bar:SetPoint("TOPLEFT", 14, -top)
			p.bar:SetPoint("TOPRIGHT", -12, -top)
			top = top + 24
		end
		if hasAny then
			p.search:ClearAllPoints()
			p.search:SetPoint("TOPLEFT", 16, -top)
			p.search:SetPoint("TOPRIGHT", -12, -top)
			top = top + 20
		end
		p.top = top
		p.scroll:SetPoint("TOPLEFT", 8, -top)
		p.empty = not hasAny
	end
	W = math.min(math.ceil(W), QL_W_MAX)
	if p.fitWidth then W = p.fitWidth end   -- the map's side panel: its width
	for i = 1, k do
		p.lines[i].text:SetPoint("RIGHT", -p.lines[i].reserve, 0)
	end
	p:SetWidth(W)
	p.title:SetWidth(W - (p.forMap and 40 or 90))
	local sbar = p.scroll.ScrollBar or _G[p.scroll:GetName() .. "ScrollBar"]
	if sbar then sbar:SetShown(not fits) end
	if fits then p.scroll:SetVerticalScroll(0) end
	-- in the map's side panel: whole lines only, no half line at the bottom
	local inset = 8
	if p.fitHeight then
		local room = p.fitHeight - p.top
		inset = room - p.headH - math.max(0, math.floor((room - 10 - p.headH) / QL_LINE)) * QL_LINE
	end
	p.scroll:SetPoint("BOTTOMRIGHT", fits and -8 or -28, inset)
	p.content:SetSize(W - edge, math.max(10, y))
	p:SetHeight(math.max(p.top + (p.empty and 0 or math.max(QL_LINE, math.min(y, QL_MAX * QL_LINE))) + 10, ns.LookMinHeight(p)))
	if p.forMap then   -- placed by MapZones.lua (false: kept hidden, its tab is not chosen)
		if p.onPlace and p.onPlace(p) == false then p:Hide() return end
		p:Show()
		return
	end
	-- Right of the table, or left of it when there is no room on the right.
	p:ClearAllPoints()
	local right = zoneWin:GetRight()
	local screen = UIParent:GetWidth() * UIParent:GetEffectiveScale() / zoneWin:GetEffectiveScale()
	if right and right + W + 2 > screen then
		p:SetPoint("TOPRIGHT", zoneWin, "TOPLEFT", -BesideX(), 0)
	else
		p:SetPoint("TOPLEFT", zoneWin, "TOPRIGHT", BesideX(), 0)
	end
	p:Show()
end

-- For MapZones.lua: the map's own quest list (made on first use) filled
-- with zone z; place(p) puts it beside the map.
local mapList
function ns.MapQuestList(z, place, fit)
	if not mapList then
		-- UIParent's, only placed by the map and hidden with it (MapZones.lua):
		-- a child of the world map tainted it ("ForceTaint_Strong has been
		-- blocked", user, 2026-12-12).
		mapList = MakeZoneQuests(UIParent, true)
		mapList:SetFrameStrata("FULLSCREEN_DIALOG")
	end
	mapList.onPlace = place
	mapList.fitWidth = fit and fit.w or nil
	mapList.fitHeight = fit and fit.h or nil
	local ok, err = pcall(FillZoneQuests, z, mapList)
	if not ok and type(QuestAssistant_ReportError) == "function" then QuestAssistant_ReportError("world map list", err) end
	return mapList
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
	r.xp = Cell(r, "GameFontHighlight", 3, 4)
	r.elite = Cell(r, "GameFontHighlight", 4, 5)
	r.dungeon = Cell(r, "GameFontHighlight", 5, 6)
	r.inLog = Cell(r, "GameFontHighlight", 6, 7)
	r.done = Cell(r, "GameFontHighlight", 7, 8)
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
	local name, lo, hi, one, count, xp, elite, dungeon, log, done =
		TextW(zoneWin.headZone) + 12, 0, 0, HeadW("Levels"), HeadW("Quests"), HeadW("XP"), math.max(ZT_ICON, HeadW("elite")), math.max(ZT_ICON, HeadW("dungeon")),
		HeadW(ACTIVE), HeadW("Done")
	for i = 1, k do
		local r = zoneRows[i]
		name = math.max(name, TextW(r.name))
		lo = math.max(lo, TextW(r.lvMin))
		hi = math.max(hi, TextW(r.lvMax))
		one = math.max(one, TextW(r.lvOne))
		count = math.max(count, TextW(r.count))
		xp = math.max(xp, TextW(r.xp))
		elite = math.max(elite, TextW(r.elite))
		dungeon = math.max(dungeon, TextW(r.dungeon))
		log = math.max(log, TextW(r.inLog))
		done = math.max(done, TextW(r.done))
	end
	-- Levels "26 - 28": the dash in the middle, the wider number both sides.
	local levels = math.max(one, 2 * math.max(lo, hi) + 12)
	local w = {
		22 + math.ceil(name) + 8, -- the checkbox before the names
		math.ceil(levels) + ZT_PAD, math.ceil(count) + ZT_PAD, math.ceil(xp) + ZT_PAD,
		compact and 0 or math.ceil(elite) + ZT_PAD, compact and 0 or math.ceil(dungeon) + ZT_PAD,
		math.ceil(log) + ZT_PAD, math.ceil(done) + ZT_PAD,
	}
	local total = 0
	for _, v in ipairs(w) do total = total + v end
	if minW and total < minW then w[1] = w[1] + math.ceil(minW - total) end
	total = 0
	for _, v in ipairs(w) do total = total + v end
	local x = 0
	for i = 1, ZT_COLS - 1 do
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
	for _, h in pairs(zoneWin.headHits or {}) do
		h:ClearAllPoints()
		h:SetPoint("TOPLEFT", th, "TOPLEFT", ColX(h.col), 0)
		h:SetPoint("BOTTOMRIGHT", th, "BOTTOMLEFT", ColX(h.col + 1), 0)
	end
	zoneWin.content:SetWidth(ZT_W)
end

-- Sorting (user, 2026-12-12): click a column's head to sort the table by it,
-- again to turn the order round. Levels (low first) until another is chosen;
-- the counts most first. Kept (DB.zoneSort); the unticked rows stay last.
local SORT_FIRST_DESC = { quests = true, xp = true, elite = true, dungeon = true, log = true, done = true }
local function SortState()
	local s = type(DB.zoneSort) == "table" and DB.zoneSort or {}
	return s.key or "levels", s.desc and true or false
end

local function SortValue(z, key)
	if key == "quests" then return #z.quests
	elseif key == "xp" then return z.xp or 0
	elseif key == "elite" then return z.nElite or 0
	elseif key == "dungeon" then return z.nDungeon or 0
	elseif key == "log" then return (z.taken or 0) + (z.ready or 0) / 100
	elseif key == "done" then return (z.total and z.total > 0) and (z.done / z.total) or -1
	end
	return 0
end

local function SortZones(list)
	local key, desc = SortState()
	table.sort(list, function(a, b)
		if (a.hidden or false) ~= (b.hidden or false) then return not a.hidden end
		if key == "name" and a.name ~= b.name then
			if desc then return a.name > b.name end
			return a.name < b.name
		end
		if key ~= "levels" and key ~= "name" then
			local va, vb = SortValue(a, key), SortValue(b, key)
			if va ~= vb then
				if desc then return va > vb end
				return va < vb
			end
		end
		local lowFirst = not (key == "levels" and desc)
		if a.min ~= b.min then
			if lowFirst then return a.min < b.min end
			return a.min > b.min
		end
		if a.max ~= b.max then
			if lowFirst then return a.max < b.max end
			return a.max > b.max
		end
		return a.name < b.name
	end)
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
		tab:SetOn(mode == m)
	end
	zoneWin.headZone:SetText(mode == "zones" and "Zone" or "Dungeon")
	local compact = mode ~= "zones"
	local hc = zoneWin.headCells or {}
	for _, key in ipairs({ "elite", "dungeon" }) do
		if hc[key] then hc[key]:SetShown(not compact) end
		local hit = zoneWin.headHits and zoneWin.headHits[key]
		if hit then hit:SetShown(not compact) end
	end

	local my = UnitLevel("player") or 1
	pcall(UndoQuestieZoneHide)
	local zones, dungeons = CollectQuestZones()
	local list = (mode == "zones" and zones or dungeons) or {}
	-- The elite and eye counts first: the rows show them and the table sorts by them.
	for _, z in ipairs(list) do
		z.nElite, z.nDungeon = 0, 0   -- not z.dungeon: that is the "dungeon entry" flag (it hid the signs)
		for _, q in ipairs(compact and {} or z.quests) do
			local e, d   -- not "ns.QuestFlags and ns.QuestFlags(...)": an and keeps only the first value, the eye was lost
			if ns.QuestFlags then e, d = ns.QuestFlags(q.id, z.dungeon) end
			if e then z.nElite = z.nElite + 1 end
			if d then z.nDungeon = z.nDungeon + 1 end
		end
	end
	SortZones(list)
	-- The sorted column's head: gold, with an arrow (up: smallest first).
	local sortKey, sortDesc = SortState()
	if zoneWin.headHits and zoneWin.headHits.name then
		zoneWin.headHits.name.label = mode == "zones" and "Zone" or "Dungeon"
	end
	for key, h in pairs(zoneWin.headHits or {}) do
		local on = key == sortKey
		h.cell:SetText(h.label .. (on and (sortDesc and " |TInterface\\Buttons\\Arrow-Down-Up:14:14|t"
			or " |TInterface\\Buttons\\Arrow-Up-Up:14:14|t") or ""))
		if on then h.cell:SetTextColor(1, 0.82, 0) else h.cell:SetTextColor(0.9, 0.8, 0.5) end
	end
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
	-- The listed rows never fold (the "Zone" head sorts now); only the hidden ones' band does.
	local foldShown, foldHidden = false, Folded(mode, "Hidden")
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
		r.xp:SetText((z.xp or 0) > 0 and (BreakUpLargeNumbers and BreakUpLargeNumbers(z.xp) or z.xp) or "")
		-- Taken, and how many of them can be handed in now: in green, no
		-- word after it (user, 2026-12-20); the column head's tip says so.
		local inLog = z.taken > 0 and tostring(z.taken) or ""
		local ready = z.ready or 0
		if ready > 0 and ready >= z.taken then
			inLog = "|cff40ff40" .. ready .. "|r"
		elseif ready > 0 then
			inLog = inLog .. ", |cff40ff40" .. ready .. "|r"
		end
		r.inLog:SetText(inLog)
		if z.total and z.total > 0 then
			local all = z.done >= z.total
			r.done:SetText((all and "|cff40ff40" or "") .. z.done .. " / " .. z.total .. (all and "|r" or ""))
		else
			r.done:SetText("")
		end
		r.elite:SetText(z.nElite > 0 and z.nElite or "")
		r.dungeon:SetText(z.nDungeon > 0 and z.nDungeon or "")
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
		-- the tabs in the middle: as much room on each side as the wider
		-- of the title (left) and the cogwheel with the close button (right)
		local left = 8 + zoneWin.left + TextW(zoneWin.titleText) + 12
		local right = 16 + 30 + 12
		bar = 2 * math.max(left, right) + zoneWin.tabZones:GetWidth() + 2 + zoneWin.tabDungeons:GetWidth()
	end
	ZoneColumns(k, compact, math.max(bar, zoneWin.left + TextW(zoneWin.sub) + 24) - edge)
	for i = 1, k do
		PlaceRow(zoneRows[i])
		TableCompact(zoneRows[i], compact)
	end
	PlaceHead()
	if zoneWin.th then TableCompact(zoneWin.th, compact) end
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
	-- Grows and shrinks downward: its top left stays where it is (user,
	-- 2026-12-12: the top jumped when switching to Dungeons).
	if zoneWin:IsShown() then
		local l, t = zoneWin:GetLeft(), zoneWin:GetTop()
		if l and t then
			zoneWin:ClearAllPoints()
			zoneWin:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
		end
	end
	zoneWin:SetSize(ZT_W + edge, zoneWin.top + ZT_HEAD + math.max(ZT_ROW, math.min(y, MAX_LIST)) + 10)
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
-- The Zones / Dungeons tabs: the game's own red buttons, the chosen one held
-- down, in the middle of the title bar; the same as Recipe Assistant's
-- (user, 2026-12-13: "the same kind, in the game's style, centred").
local TAB_W, TAB_H = 100, 22
local function ZoneTab(text, mode)
	local b = CreateFrame("Button", nil, zoneWin.topBar or zoneWin, "UIPanelButtonTemplate")
	b:SetText(text)
	b.text = b:GetFontString()
	b:SetSize(TAB_W, TAB_H)
	function b.SetOn(_, on)
		b:SetButtonState(on and "PUSHED" or "NORMAL", on)
		if b.text then b.text:SetTextColor(1, on and 1 or 0.82, on and 1 or 0) end
	end
	b:SetScript("OnClick", function()
		DB.zoneTab = mode
		FillZones()
	end)
	return b
end

local function MakeZoneWin()
	-- As Questie's Journey (user, 2026-12-12): the round portrait with our
	-- icon top left, one plain colour inside (Look.lua). The table starts
	-- under the portrait; the title and the line under it right of it.
	zoneWin = ns.PortraitWindow and ns.PortraitWindow("QuestKillXPZones", UIParent, ZONE_ICON)
	local portrait = zoneWin ~= nil
	if not portrait then
		zoneWin = CreateFrame("Frame", "QuestKillXPZones", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	end
	zoneWin.top = portrait and 60 or 44
	zoneWin.left = portrait and ns.PORTRAIT_W or 0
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
	-- Without the portrait template: the game's window frame (Look.lua).
	if not portrait then ns.QuestLook(zoneWin) end
	local head = zoneWin:CreateTexture(nil, "BORDER")
	head:SetPoint("TOPLEFT", 6, 0)
	head:SetPoint("TOPRIGHT", -4, 0)
	head:SetHeight(ns.QUEST_BAR)
	head:SetColorTexture(0, 0, 0, 0)
	-- The title bar's things above the portrait frame's metal (its NineSlice
	-- and title band are frames over the window's own: they hid the title,
	-- the Zones / Dungeons tabs and the cogwheel, user 2026-12-12).
	local topBar = CreateFrame("Frame", nil, zoneWin)
	topBar:SetAllPoints(zoneWin)
	local over = 0
	for _, k in ipairs({ "NineSlice", "TitleContainer", "PortraitContainer" }) do
		local f = zoneWin[k]
		if f and f.GetFrameLevel then over = math.max(over, f:GetFrameLevel()) end
	end
	topBar:SetFrameLevel(math.max(zoneWin:GetFrameLevel(), over) + 2)
	zoneWin.topBar = topBar
	local title = topBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("LEFT", head, "LEFT", 8 + zoneWin.left, 0)
	zoneWin.titleText = title
	title:SetText("Quest Assistant")
	local close = portrait and zoneWin.CloseButton
	if not close then
		close = CreateFrame("Button", nil, zoneWin, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", 1, 0)
	end
	-- Not HideUIPanel (blocked in combat): hide directly.
	close:SetScript("OnClick", function() zoneWin:Hide() end)
	-- Cogwheel: the level range (levels below / above the player's).
	-- the brown cogwheel, the same as Recipe Assistant's (user, 2026-12-13)
	local gear = CreateFrame("Button", nil, topBar)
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

	zoneWin.tabZones = ZoneTab("Zones", "zones")
	zoneWin.tabZones:SetPoint("RIGHT", head, "CENTER", -1, 0)
	zoneWin.tabDungeons = ZoneTab("Dungeons", "dungeons")
	zoneWin.tabDungeons:SetPoint("LEFT", zoneWin.tabZones, "RIGHT", 2, 0)

	zoneWin.sub = zoneWin:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	zoneWin.sub:SetPoint("TOPLEFT", 12 + zoneWin.left, -30)
	zoneWin.sub:SetTextColor(0.8, 0.8, 0.8)
	-- The table's header: a band with the column names, lines on the column borders and under it.
	local th = CreateFrame("Frame", nil, zoneWin)
	th:SetSize(ZT_W, ZT_HEAD)
	th:SetPoint("TOPLEFT", zoneWin, "TOPLEFT", 10, -zoneWin.top)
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
	-- Each column's head: its name (elite, dungeon: their sign), a click
	-- sorts by it (sort key, then the hover's words).
	zoneWin.headHits = {}
	for _, c in ipairs({
		{ 1, 2, "Levels", nil, nil, "levels" }, { 2, 3, "Quests", nil, nil, "quests" },
		{ 3, 4, "XP", "xp", "XP from the quests listed", "xp" },
		{ 4, 5, nil, "elite", "Elite", "elite" }, { 5, 6, nil, "dungeon", "Dungeon", "dungeon" },
		{ 6, 7, ACTIVE, nil, "Quests of the zone you are on; in green, those done, to turn in", "log" },
		{ 7, 8, "Done", "done", "Quests of the zone done / all for you, any level", "done" },
	}) do
		local h = Cell(th, "GameFontHighlight", c[1], c[2])
		zoneWin.headCells = zoneWin.headCells or {}
		zoneWin.headCells[c[3] or c[4]] = h
		-- The elite and dungeon columns: their sign as the head, the word on hover.
		local label = c[3] or (ns.MarkIcon and ns.MarkIcon(c[4], ZT_ICON)) or c[5]:sub(1, 1)
		h:SetText(label)
		h:SetTextColor(0.9, 0.8, 0.5)
		local hit = CreateFrame("Button", nil, th) -- placed by PlaceHead
		hit.col, hit.cell, hit.label = c[1], h, label
		hit:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		hit:SetScript("OnClick", function()
			local key, desc = SortState()
			if key == c[6] then
				desc = not desc
			else
				key, desc = c[6], SORT_FIRST_DESC[c[6]] or false
			end
			DB.zoneSort = { key = key, desc = desc or nil }
			FillZones()
		end)
		hit:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			if c[5] then GameTooltip:AddLine(c[5], 1, 1, 1) end
			GameTooltip:AddLine("Click: sort by this column, again: the other way round", 0.7, 0.7, 0.7)
			GameTooltip:Show()
		end)
		hit:SetScript("OnLeave", GameTooltip_Hide)
		zoneWin.headHits[c[6]] = hit
	end
	zoneWin.th = th
	zoneWin.headZone = hZone
	-- Click the "Zone" header: sort by name, as the other heads sort by
	-- theirs (it folded the rows before: user, 2026-12-12, "I folded it and
	-- did not get at once it was some accordion").
	local hZoneHit = CreateFrame("Button", nil, th)
	hZoneHit.col, hZoneHit.cell, hZoneHit.label = 0, hZone, "Zone"
	hZoneHit:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	hZoneHit:SetScript("OnClick", function()
		local key, desc = SortState()
		if key == "name" then desc = not desc else key, desc = "name", false end
		DB.zoneSort = { key = key, desc = desc or nil }
		FillZones()
	end)
	hZoneHit:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Click: sort by name, again: the other way round", 0.7, 0.7, 0.7)
		GameTooltip:Show()
	end)
	hZoneHit:SetScript("OnLeave", GameTooltip_Hide)
	zoneWin.headHits.name = hZoneHit

	local scroll = CreateFrame("ScrollFrame", "QuestKillXPZonesScroll", zoneWin, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 10, -zoneWin.top - ZT_HEAD)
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
		title = "Quest Assistant", hint = "Click: zones and dungeons with quests",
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

end)
