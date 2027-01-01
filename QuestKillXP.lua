-- Quest Kill XP: for every quest in the log, the XP its mobs gave.
-- A quest's mobs are the ones it asks to kill and the ones that drop its
-- items (from Questie's data; without Questie, the "X slain: 1/6" lines).
-- A kill counts while the part of the quest that mob is for is not done,
-- so the count stops at "6/6 slain" or once the items are all collected.
-- XP comes from the chat line "<mob> dies, you gain N experience." (the
-- combat log is closed to addons on Forever). Inside dungeons the game may
-- hide that line; those kills are not counted.

local GRACE = 2 -- seconds: the kill that finished an objective still counts

local DB
-- The addon's table: shared with Way.lua and the others (split out of this
-- file, whose main chunk had hit Lua's 200-locals limit).
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()
local log, state = {}, {}
local panel, rows = nil, {}

local function Plain(v)
	if type(issecretvalue) == "function" and issecretvalue(v) then return nil end
	return v
end

local function Clock() return GetTime and GetTime() or 0 end

local function Key(name)
	name = Plain(name)
	if type(name) ~= "string" or name == "" then return nil end
	return (name:lower():gsub("\226\128\153", "'"))
end

local function Num(n)
	n = math.floor(tonumber(n) or 0)
	if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
	return tostring(n)
end

local function QModule(name)
	local L = _G.QuestieLoader
	if type(L) ~= "table" or type(L.ImportModule) ~= "function" then return end
	local ok, m = pcall(L.ImportModule, L, name)
	if ok and type(m) == "table" then return m end
end

local function Try(f, ...)
	local ok, v = pcall(f, ...)
	if ok then return v end
end

-- A game format string ("%s dies, you gain %d experience.") as a pattern
-- matching the start of the line; captures in argument order.
local function MakePattern(fmt)
	if type(fmt) ~= "string" or fmt == "" then return nil end
	local out, order, i = {}, {}, 1
	while i <= #fmt do
		local c = fmt:sub(i, i)
		if c == "%" then
			local pos, conv = fmt:match("^%%(%d)%$([sd])", i)
			local skip = 4
			if not conv then conv = fmt:match("^%%([sd])", i); skip = 2 end
			if conv then
				order[#order + 1] = tonumber(pos) or (#order + 1)
				out[#out + 1] = conv == "d" and "([%d%.,]+)" or "(.-)"
				i = i + skip
			else
				out[#out + 1] = "%%"
				i = i + (fmt:sub(i + 1, i + 1) == "%" and 2 or 1)
			end
		elseif c:find("[%(%)%.%+%-%*%?%[%]%^%$]") then
			out[#out + 1] = "%" .. c
			i = i + 1
		else
			out[#out + 1] = c
			i = i + 1
		end
	end
	return { pattern = "^" .. table.concat(out), order = order }
end

local function Match(p, text)
	if not p or type(text) ~= "string" then return nil end
	local caps = { text:match(p.pattern) }
	if #caps == 0 then
		local clean = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
		caps = { clean:match(p.pattern) }
		if #caps == 0 then return nil end
	end
	local args = {}
	for k, argIndex in ipairs(p.order) do args[argIndex] = caps[k] end
	return args
end

local xpPattern, slainPattern
local function ParseXP(text)
	xpPattern = xpPattern or MakePattern(_G.COMBATLOG_XPGAIN_FIRSTPERSON or "%s dies, you gain %d experience.")
	local args = Match(xpPattern, text)
	if not args then return nil end
	local amount = tonumber((tostring(args[2] or ""):gsub("[^%d]", "")))
	if type(args[1]) ~= "string" or not amount or amount <= 0 then return nil end
	return args[1], amount
end

local function MonsterName(text)
	slainPattern = slainPattern or MakePattern(_G.QUEST_MONSTERS_KILLED or "%s slain: %d/%d")
	local args = Match(slainPattern, text)
	return args and args[1]
end

-- ------------------------------------------------------------ quest log
local function ReadLog()
	local list = {}
	if GetNumQuestLogEntries and GetQuestLogTitle then
		local ok, n = pcall(GetNumQuestLogEntries)
		for i = 1, (ok and tonumber(n) or 0) do
			local ok2, title, level, _, isHeader, _, isComplete, _, questID = pcall(GetQuestLogTitle, i)
			questID = ok2 and Plain(questID)
			if ok2 and not isHeader and type(questID) == "number" and questID > 0 then
				list[questID] = { title = Plain(title), level = Plain(level), index = i,
					complete = isComplete == 1 or isComplete == true }
			end
		end
	elseif C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
		local ok, n = pcall(C_QuestLog.GetNumQuestLogEntries)
		for i = 1, (ok and tonumber(n) or 0) do
			local ok2, info = pcall(C_QuestLog.GetInfo, i)
			local questID = ok2 and type(info) == "table" and Plain(info.questID)
			if questID and not info.isHeader and questID > 0 then
				list[questID] = { title = Plain(info.title), level = Plain(info.level), index = i }
			end
		end
	end
	-- Ready to hand in: the game's own answer where it has one (its quest
	-- info record has no such field, as Questie's compat layer notes).
	if C_QuestLog and C_QuestLog.IsComplete then
		for q, info in pairs(list) do
			local ok, v = pcall(C_QuestLog.IsComplete, q)
			if ok and Plain(v) ~= nil then info.complete = Plain(v) and true or false end
		end
	end
	-- A quest with no objectives ("Find one of the Desolace marauders",
	-- "Deliver the crate to ...") is complete to the game from the moment it
	-- is taken, and ready here too, as its "?" in the quest log (user,
	-- 2026-12-30; from 2026-11-28 it stood in progress until handed in).
	return list
end

local function Objectives(questID, logIndex)
	local out = {}
	if C_QuestLog and C_QuestLog.GetQuestObjectives then
		local ok, objs = pcall(C_QuestLog.GetQuestObjectives, questID)
		if ok and type(objs) == "table" and #objs > 0 then
			for i, o in ipairs(objs) do
				out[i] = { finished = Plain(o.finished) and true or false, text = Plain(o.text), type = Plain(o.type) }
			end
			return out
		end
	end
	if logIndex and GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
		local ok, n = pcall(GetNumQuestLeaderBoards, logIndex)
		for i = 1, (ok and tonumber(n) or 0) do
			local ok2, text, kind, finished = pcall(GetQuestLogLeaderBoard, i, logIndex)
			if ok2 then out[i] = { finished = Plain(finished) and true or false, text = Plain(text), type = Plain(kind) } end
		end
	end
	return out
end

-- ------------------------------------------------------------ records
local function Record(q)
	local rec = DB.quests[q]
	if not rec then
		rec = { xp = 0, kills = 0, mobs = {} }
		DB.quests[q] = rec
	end
	return rec
end

local function AddMob(q, name, idx)
	local key = Key(name)
	if not key then return end
	local rec = Record(q)
	rec.mobs[key] = rec.mobs[key] or {}
	rec.mobs[key][tonumber(idx) or 0] = true
end

-- Mobs from Questie: its tooltip keys "m_<npcID>" for the quests in the log
-- (kill objectives and the mobs that drop the quest's items).
local npcNames = {}
local function Questie()
	local L = _G.QuestieLoader
	if type(L) ~= "table" or type(L.ImportModule) ~= "function" then return end
	local ok, tt = pcall(L.ImportModule, L, "QuestieTooltips")
	local ok2, qdb = pcall(L.ImportModule, L, "QuestieDB")
	if not ok or type(tt) ~= "table" then return end
	return tt, ok2 and qdb or nil
end

-- The objective's entry for that NPC. Questie marks the ones that are
-- fought as Hostile (kill targets, mobs dropping the item); vendors selling
-- the item and other friendly sources are not, and are left out.
local function SpawnEntry(npc, key, objective)
	local list = type(objective) == "table" and objective.spawnList
	if type(list) ~= "table" then return end
	local s = list[npc]
	if type(s) == "table" and s.TooltipKey == key then return s end
	for _, v in pairs(list) do
		if type(v) == "table" and v.TooltipKey == key then return v end
	end
end

local function NpcName(npc, entry, qdb)
	if npcNames[npc] then return npcNames[npc] end
	local name = entry and entry.Name
	if not name and type(qdb) == "table" and type(qdb.QueryNPCSingle) == "function" then
		local ok, n = pcall(qdb.QueryNPCSingle, npc, "name")
		if ok then name = n end
	end
	if type(name) == "string" and name ~= "" then npcNames[npc] = name return name end
end

-- NPCs friendly to the player's faction (Questie's friendlyToFaction: "A",
-- "H" or "AH") are not fought, even when Questie lists them as a source.
local function Friendly(npc, qdb)
	if type(qdb) ~= "table" or type(qdb.QueryNPCSingle) ~= "function" then return false end
	local ok, f = pcall(qdb.QueryNPCSingle, npc, "friendlyToFaction")
	if not ok or type(f) ~= "string" then return false end
	local faction = UnitFactionGroup and UnitFactionGroup("player")
	local letter = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
	return letter ~= nil and f:find(letter, 1, true) ~= nil
end

local function LearnFromQuestie()
	local tt, qdb = Questie()
	if not tt or type(tt.lookupKeysByQuestId) ~= "table" or type(tt.lookupByKey) ~= "table" then return end
	-- Mobs dropping an item a quest needs on the way (Questie's own extra
	-- objectives): no kills or XP of the quest, only their drop rate's kills.
	ns.sourceMobs = {}
	for q in pairs(log) do
		local n = state[q] and state[q].n or 0
		for _, key in pairs(tt.lookupKeysByQuestId[q] or {}) do
			local npc = type(key) == "string" and tonumber(key:match("^m_(%d+)$"))
			if npc then
				for _, e in pairs(tt.lookupByKey[key] or {}) do
					-- Only the objectives the quest log lists (Questie's own
					-- extra objectives are numbered 64 and up).
					local idx = type(e) == "table" and type(e.objective) == "table" and tonumber(e.objective.Index)
					if idx and idx >= 1 and idx <= n and e.questId == q then
						local entry = SpawnEntry(npc, key, e.objective)
						if entry and entry.Hostile and not Friendly(npc, qdb) then
							local name = NpcName(npc, entry, qdb)
							if name then AddMob(q, name, e.objective.Index) end
						end
					elseif idx and idx > n and e.questId == q and e.objective.Type == "item" and not log[q].complete then
						local entry = SpawnEntry(npc, key, e.objective)
						if entry and entry.Hostile and not Friendly(npc, qdb) then
							local k = Key(NpcName(npc, entry, qdb))
							if k then ns.sourceMobs[k] = true end
						end
					end
				end
			end
		end
	end
end

-- What the mobs of the quests hang on: the quests, how many objectives each
-- has, which are ready, and what Questie has of them.
local logWas
local function LogNow()
	local tt = Questie()
	local keys = tt and type(tt.lookupKeysByQuestId) == "table" and tt.lookupKeysByQuestId or {}
	local parts = { tostring(_G.Questie and _G.Questie.started) }
	for q, info in pairs(log) do
		local n = 0
		for _ in pairs(type(keys[q]) == "table" and keys[q] or {}) do n = n + 1 end
		parts[#parts + 1] = ("%d:%s:%s:%s:%d:%d"):format(q, tostring(info.title), tostring(info.level),
			tostring(info.complete), state[q].n, n)
	end
	table.sort(parts)
	return table.concat(parts, ",")
end

-- The quest log now: which objectives are done, and since when. The rest only
-- when the log changed (user, 2026-12-30: all of it with every kill) or all is
-- asked for. True: it changed.
local function Refresh(all)
	local now = Clock()
	-- Filled in place: Tracker.lua and ZoneQuests.lua hold this same table.
	local fresh = ReadLog()
	for q in pairs(log) do if not fresh[q] then log[q] = nil end end
	for q, info in pairs(fresh) do log[q] = info end
	for q, info in pairs(log) do
		local st = state[q] or { obj = {} }
		state[q] = st
		local objs = Objectives(q, info.index)
		for i, o in ipairs(objs) do
			local s = st.obj[i]
			if not s then
				st.obj[i] = { done = o.finished, at = 0 }
			elseif o.finished and not s.done then
				s.done, s.at = true, now
			elseif not o.finished then
				s.done = false
			end
			if o.type == "monster" and o.text then
				local mob = MonsterName(o.text)
				if mob then AddMob(q, mob, i) end
			end
		end
		st.n = #objs
	end
	local is = LogNow()
	if is == logWas and not all then return false end
	logWas = is
	LearnFromQuestie()
	-- Quests no longer in the log (only when the log has been read at all):
	-- records with counted kills stay for good (user: all time, never wipe);
	-- only empty ones go.
	if next(log) then
		for q, rec in pairs(DB.quests) do
			if log[q] then
				if log[q].title then rec.title = log[q].title end
			elseif (rec.xp or 0) <= 0 then
				DB.quests[q] = nil
			end
		end
	end
	return true
end

local function ObjectiveOpen(s, now)
	return s and (not s.done or (now - (s.at or 0)) <= GRACE)
end

-- Does a kill for objective idx of quest q still count?
local function Open(q, idx, now)
	local st = state[q]
	if not st or not st.n or st.n == 0 then return false end
	local s = idx and idx > 0 and st.obj[idx]
	if s then return ObjectiveOpen(s, now) end
	for i = 1, st.n do
		if ObjectiveOpen(st.obj[i], now) then return true end
	end
	return false
end

local function Counting(q)
	local rec = DB.quests[q]
	if not rec then return false end
	local now = Clock()
	for _, idxs in pairs(rec.mobs) do
		for idx in pairs(idxs) do
			if Open(q, idx, now) then return true end
		end
	end
	return false
end

-- ------------------------------------------------------------ panel
local function SavePoint()
	local point, _, rel, x, y = panel:GetPoint(1)
	DB.pos = { point, rel, x, y }
end

local function PlacePanel()
	panel:ClearAllPoints()
	local p = DB.pos
	if type(p) == "table" and p[1] then
		panel:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
	else
		panel:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -280, -300)
	end
end

local function Row(i)
	local r = rows[i]
	if r then return r end
	r = {}
	r.left = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.left:SetJustifyH("LEFT")
	r.left:SetWordWrap(false)
	r.right = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.right:SetJustifyH("RIGHT")
	rows[i] = r
	return r
end

-- Is the quest on the tracker? Questie's answer (its own tracker or the
-- game's), else the game's quest watch.
local function Tracked(q, info)
	local L = _G.QuestieLoader
	local qq = L and L._modules and L._modules.QuestieQuest
	if qq and type(qq.IsQuestTracked) == "function" then
		local ok, v = pcall(qq.IsQuestTracked, qq, q)
		if ok then return v and true or false end
	end
	if C_QuestLog and C_QuestLog.GetQuestWatchType then
		local ok, v = pcall(C_QuestLog.GetQuestWatchType, q)
		if ok then return v ~= nil end
	end
	if IsQuestWatched and info and info.index then
		local ok, v = pcall(IsQuestWatched, info.index)
		if ok then return v and true or false end
	end
	return true
end

local function UpdatePanel()
	if not panel then return end
	local list = {}
	for q, rec in pairs(DB.quests) do
		local info = log[q]
		if info and (next(rec.mobs) or (rec.xp or 0) > 0) and Tracked(q, info) then
			list[#list + 1] = { q = q, info = info, rec = rec, on = Counting(q) }
		end
	end
	table.sort(list, function(a, b) return (a.info.index or 0) < (b.info.index or 0) end)
	if DB.hidden or #list == 0 then panel:Hide() return end

	-- 16 apart: the game's standard font (user, 2026-12-08), not the small one.
	local ROW_STEP = 16
	local leftW, rightW, y = 0, 0, -28
	local total = 0
	for i, item in ipairs(list) do
		total = total + (item.rec.xp or 0)
		local r = Row(i)
		local title = item.info.title or ("Quest " .. item.q)
		if item.info.level then title = "[" .. item.info.level .. "] " .. title end
		r.left:SetText(title)
		r.right:SetText(Num(item.rec.xp))
		if item.on then
			r.left:SetTextColor(1, 0.82, 0)
			r.right:SetTextColor(0.5, 1, 0.5)
		else
			r.left:SetTextColor(0.55, 0.55, 0.55)
			r.right:SetTextColor(0.55, 0.55, 0.55)
		end
		leftW = math.max(leftW, math.min(r.left:GetStringWidth(), 270))
		rightW = math.max(rightW, r.right:GetStringWidth())
		r.left:Show() r.right:Show()
	end
	for i = #list + 1, #rows do rows[i].left:Hide() rows[i].right:Hide() end
	for i = 1, #list do
		local r = rows[i]
		r.left:ClearAllPoints()
		r.left:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, y - (i - 1) * ROW_STEP)
		r.left:SetWidth(leftW)
		r.right:ClearAllPoints()
		r.right:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, y - (i - 1) * ROW_STEP)
	end

	-- Total of the quests in the list (all still in the log).
	local ty = y - #list * ROW_STEP - 6
	panel.line:ClearAllPoints()
	panel.line:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, ty + 3)
	panel.line:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, ty + 3)
	panel.totalLabel:ClearAllPoints()
	panel.totalLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, ty)
	panel.total:ClearAllPoints()
	panel.total:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, ty)
	panel.total:SetText(Num(total))
	rightW = math.max(rightW, panel.total:GetStringWidth())

	panel:SetWidth(math.max(160, leftW + rightW + 32))
	panel:SetHeight(-ty + 20)
	panel:Show()
end

local function MakePanel()
	panel = CreateFrame("Frame", "QuestKillXPPanel", UIParent)
	panel:SetFrameStrata("LOW")
	panel:SetClampedToScreen(true)
	ns.Box(panel)   -- Look.lua
	-- Header: a band of its own above the quests.
	local head = panel:CreateTexture(nil, "BORDER")
	head:SetPoint("TOPLEFT", 4, -4)
	head:SetPoint("TOPRIGHT", -4, -4)
	head:SetHeight(18)
	head:SetColorTexture(unpack(ns.HEAD_BG))
	local headLine = panel:CreateTexture(nil, "ARTWORK")
	headLine:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, 0)
	headLine:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", 0, 0)
	headLine:SetHeight(1)
	headLine:SetColorTexture(unpack(ns.HEAD_LINE))
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	ns.Look.Big(title)
	title:SetPoint("LEFT", head, "LEFT", 6, 0)
	title:SetTextColor(unpack(ns.Look.GOLD))
	title:SetText("Kill XP")

	-- Total under the list.
	panel.line = panel:CreateTexture(nil, "ARTWORK")
	panel.line:SetHeight(1)
	panel.line:SetColorTexture(unpack(ns.LINE))
	panel.totalLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	panel.totalLabel:SetText("Total")
	panel.total = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	panel.total:SetJustifyH("RIGHT")
	panel:SetMovable(true)
	panel:EnableMouse(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", function(self) self:StartMoving() end)
	panel:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() SavePoint() end)
	panel:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("Kill XP")
		GameTooltip:AddLine("Drag to move", 1, 1, 1)
		GameTooltip:Show()
	end)
	panel:SetScript("OnLeave", function() GameTooltip:Hide() end)
	PlacePanel()
	panel:Hide()
end

-- ------------------------------------------------------------ ready quests
-- The XP a quest gives when handed in (Questie's table, for this level).
-- The game's own reward XP for a quest in the log (what its page shows, "XP 9,400"): Questie's
-- table has none for Forever's own quests (e.g. 96984/96986/96988, the Dalaran dungeon ones).
-- On Forever's modern client asked by quest ID; on an old client (SelectQuestLogEntry, which reads
-- the selected quest only) by selecting its log line for a moment, the old selection put back.
-- Kept per quest and level; a miss is asked again after 30 s, not every tick.
local gameXP = {}
local function GameRewardXP(q)
	local lvl = UnitLevel("player")
	local c = gameXP[q]
	if c and c.level == lvl and (c.xp or GetTime() - c.at < 30) then return c.xp or nil end
	local xp
	if GetQuestLogRewardXP and C_QuestLog and C_QuestLog.SetSelectedQuest then
		-- Forever's modern client (no SelectQuestLogEntry): GetQuestLogRewardXP takes the quest ID,
		-- as ForeverDungeonJournal reads it (Core\Journal.lua GetLiveQuestXP).
		local ok, v = pcall(GetQuestLogRewardXP, q)
		xp = ok and tonumber(Plain(v)) or nil
	elseif GetQuestLogRewardXP then
		local info = log[q]
		if info and info.index and SelectQuestLogEntry and GetQuestLogSelection then
			local okS, old = pcall(GetQuestLogSelection)
			pcall(SelectQuestLogEntry, info.index)
			local ok2, v2 = pcall(GetQuestLogRewardXP)
			xp = ok2 and tonumber(Plain(v2)) or nil
			if okS and old then pcall(SelectQuestLogEntry, old) end
		end
	end
	if not (xp and xp > 0) then xp = nil end
	gameXP[q] = { level = lvl, xp = xp, at = GetTime() }
	return xp
end

-- The game's own number first for quests in the log: Forever's quest XP differs from Questie's
-- classic table (Tiara of the Deep: game 12,100, Questie 6,050 — user 2026-12-06).
local function QuestRewardXP(q)
	if log[q] then
		local g = GameRewardXP(q)
		if g then return g end
	end
	-- Questie's number, once per quest and level (user, 2026-12-13: "counted
	-- already, why count it again"): the tracker asked for it every tick.
	-- A field of ns: this file's main chunk is at Lua's 200-locals limit.
	local lvl = UnitLevel("player")
	local cache = ns.questieXP
	if not cache or cache.level ~= lvl then
		cache = { level = lvl, xp = {} }
		ns.questieXP = cache
	end
	local c = cache.xp[q]
	if c == nil then
		c = false
		local L = _G.QuestieLoader
		local qxp = L and L._modules and L._modules.QuestXP
		if qxp and type(qxp.GetQuestLogRewardXP) == "function" then
			local ok, xp = pcall(qxp.GetQuestLogRewardXP, qxp, q, false)
			if ok and tonumber(xp) and xp > 0 then c = xp end
		end
		-- "None" kept only once Questie has built its data (a few seconds
		-- after login); before that it is asked again.
		if c or (_G.Questie and _G.Questie.started) then cache.xp[q] = c end
	end
	if c then return c end
	if log[q] then return GameRewardXP(q) end
end

-- XP waiting in the log: `ready` from quests that can be handed in now,
-- `pending` from tracked quests not done yet.
-- A quest counts as tracked when the game watches it OR Questie tracks it.
-- Every tracked quest counts, also those the game's tracker has no room
-- for: the list was longer than fits, the ready ones (sorted last) were cut
-- off, and the bar counted only the lines shown (user 2026-11-29).
-- The tracker's sums use the same (ns.Watched), so both agree.
-- Not a local: this file's main chunk is at Lua's 200-locals limit.
function ns.Watched(q, info)
	if C_QuestLog and C_QuestLog.GetQuestWatchType then
		local ok, v = pcall(C_QuestLog.GetQuestWatchType, q)
		if ok and Plain(v) ~= nil then return true end
	end
	return Tracked(q, info)
end

local function ReadyXP()
	local ready, pending = 0, 0
	-- Tracked quests only, both colours (user: the bar's green = the
	-- tracker's "Ready", not every finished quest in the log); every one of
	-- them, also those the game's tracker has no line for.
	for q, info in pairs(log) do
		if ns.Watched(q, info) then
			local xp = QuestRewardXP(q) or 0
			if info.complete then ready = ready + xp else pending = pending + xp end
		end
	end
	return ready, pending
end

-- ------------------------------------------------------------ kill XP bar
-- A thin bar on the game's XP bar: the XP of this level that came from
-- killing mobs, nothing from quests. Kills are the "dies, you gain" chat
-- lines; inside instances, where the game may hide those lines, any XP
-- gain that no chat line and no quest turn-in explains counts as a kill.
local killBar, xpBar
local chatCredit, chatClock, questCredit, questClock = 0, 0, 0, 0
local lastXP, lastMax, lastLevel
local xpQueue = {}

local function PlayerXP()
	local xp, max, lvl = Plain(UnitXP("player")), Plain(UnitXPMax("player")), Plain(UnitLevel("player"))
	if type(xp) ~= "number" or type(max) ~= "number" or type(lvl) ~= "number" then return end
	return xp, max, lvl
end

local function KillState()
	local _, _, lvl = PlayerXP()
	if type(DB.kill) ~= "table" then DB.kill = { level = lvl, xp = 0 } end
	if lvl and DB.kill.level ~= lvl then DB.kill = { level = lvl, xp = 0 } end
	return DB.kill
end

-- The game's XP bar: a visible status bar holding the player's XP now.
-- At the top level there is none, so nothing is looked for. A frame whose
-- visibility the game keeps secret is passed over: testing it is an error.
local function FindXPBar()
	local xp, max = PlayerXP()
	if not xp or max <= 0 then return end
	for _, name in ipairs({ "MainMenuExpBar", "MainStatusTrackingBarContainer" }) do
		local f = _G[name]
		if f and f.IsVisible and Plain(f:IsVisible()) then return f end
	end
	if not EnumerateFrames then return end
	local f = EnumerateFrames()
	while f do
		local okT, kind = pcall(f.GetObjectType, f)
		local okV, shown = pcall(f.IsVisible, f)
		local okP, parent = pcall(f.GetParent, f)
		local ours = killBar and okP and parent == killBar
		if okT and kind == "StatusBar" and okV and Plain(shown) and not ours then
			local ok, _, hi = pcall(f.GetMinMaxValues, f)
			local ok2, v = pcall(f.GetValue, f)
			if ok and ok2 and Plain(hi) == max and Plain(v) == xp then return f end
		end
		f = EnumerateFrames(f)
	end
end

-- ------------------------------------------------------------ XP stats
-- XP from mobs and from quests, kept apart: per character level, per zone
-- (where the XP came in; a quest counts where it was handed in) and all
-- time. Counted from the moment the addon was installed.
local function Stats()
	if type(DB.stats) ~= "table" then DB.stats = {} end
	local s = DB.stats
	s.total = type(s.total) == "table" and s.total or {}
	s.levels = type(s.levels) == "table" and s.levels or {}
	s.zones = type(s.zones) == "table" and s.zones or {}
	return s
end

local function ZoneName()
	local z = GetRealZoneText and Plain(GetRealZoneText())
	if type(z) ~= "string" or z == "" then z = GetZoneText and Plain(GetZoneText()) end
	if type(z) ~= "string" or z == "" then return "Unknown" end
	return z
end

local statsWin, statLines = nil, {}

local function StatLine(i)
	local l = statLines[i]
	if l then return l end
	local c = statsWin.content
	local function FS(justify)
		local f = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		f:SetJustifyH(justify)
		f:SetWordWrap(false)
		return f
	end
	-- Name | Mobs, its % | Quests, its % | Total — each number in its own column so
	-- they line up (with "(37%)" in the same string they wandered: user).
	l = { name = FS("LEFT"), mobs = FS("RIGHT"), mobsPct = FS("RIGHT"),
		quests = FS("RIGHT"), questsPct = FS("RIGHT"), total = FS("RIGHT"),
		bg = c:CreateTexture(nil, "BACKGROUND"), lines = {} }
	for k = 1, 6 do l.lines[k] = c:CreateTexture(nil, "BORDER") end
	-- Section heads fold: a click on the head, "+"/"-" before its name.
	l.fold = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	ns.Look.Big(l.fold)
	l.btn = CreateFrame("Button", nil, c)
	ns.Hover(l.btn)
	statLines[i] = l
	return l
end

local function HideStatLine(l)
	for _, f in ipairs({ l.name, l.mobs, l.mobsPct, l.quests, l.questsPct, l.total, l.bg, l.fold, l.btn }) do f:Hide() end
	for _, t in ipairs(l.lines) do t:Hide() end
end

-- A part's own scroll bar and its rows' wheel: only that part's rows move.
-- A value is a row.
local STAT_ROWS = 10   -- a part shows this many, so the parts under it are in sight (user, 2026-12-28)
local FillStats
local function StatBar(key)
	local b = statsWin.bars[key]
	if b then return b end
	b = CreateFrame("Slider", "QuestAssistantStats" .. key .. "Bar", statsWin.content, "UIPanelScrollBarTemplate")
	b.scrollStep = 1   -- the template's arrows
	b:SetScript("OnValueChanged", function(_, v)
		v = math.floor(v + 0.5)
		if statsWin.filling or v == statsWin.at[key] then return end
		statsWin.at[key] = v
		FillStats()
	end)
	b:SetValueStep(1)
	b.area = CreateFrame("Frame", nil, statsWin.content)
	b.area:EnableMouseWheel(true)
	b.area:SetScript("OnMouseWheel", function(_, d) b:SetValue(b:GetValue() - d) end)
	statsWin.bars[key] = b
	return b
end

function FillStats()
	if not statsWin then return end
	local s = Stats()
	local _, _, curLevel = PlayerXP()
	local curZone = ZoneName()
	local rows = {}
	local folded = type(DB.statFold) == "table" and DB.statFold or {}
	local skip = false
	local function Head(text)
		skip = folded[text] and true or false
		rows[#rows + 1] = { head = true, name = text, folded = skip }
	end
	local function Add(name, t, current)
		if skip then return end
		t = t or {}
		rows[#rows + 1] = { name = name, mobs = t.mobs or 0, quests = t.quests or 0, current = current }
	end

	-- Ten rows of a list, from where it is scrolled to.
	local lists, wide = {}, false
	local function List(key, all)
		local max = math.max(0, #all - STAT_ROWS)
		local at = math.min(statsWin.at[key] or 0, max)
		statsWin.at[key] = at
		wide = wide or max > 0   -- folded or not: the window keeps its width
		for i = at + 1, math.min(#all, at + STAT_ROWS) do
			Add(all[i].name, all[i].t, all[i].current)
			if not skip then rows[#rows].n = i end
		end
		if max > 0 and not skip then
			lists[#lists + 1] = { key = key, at = at, max = max, first = #rows - STAT_ROWS + 1, last = #rows }
		end
	end

	Head("All time")
	Add("Everywhere", s.total)

	Head("Zones")
	local zones = {}
	for name, t in pairs(s.zones) do
		zones[#zones + 1] = { name = name, t = t, current = name == curZone, all = (t.mobs or 0) + (t.quests or 0) }
	end
	if not s.zones[curZone] and curZone ~= "Unknown" then
		zones[#zones + 1] = { name = curZone, t = {}, current = true, all = 0 }
	end
	-- The zone you are in on top, then the most XP first (user, 2026-12-28).
	table.sort(zones, function(a, b)
		if a.current ~= b.current then return a.current end
		if a.all ~= b.all then return a.all > b.all end
		return a.name < b.name
	end)
	List("Zones", zones)

	Head("Levels")
	local levels = {}
	for lvl in pairs(s.levels) do levels[#levels + 1] = lvl end
	table.sort(levels, function(a, b) return a > b end)
	for i, lvl in ipairs(levels) do
		levels[i] = { name = "Level " .. lvl, t = s.levels[lvl], current = lvl == curLevel }
	end
	List("Levels", levels)

	-- A table with borders: a gold band per section head, striped rows, grid
	-- lines; every number right-aligned in its own column.
	local c = statsWin.content
	-- Wider and taller for the game's standard font (user, 2026-12-08).
	-- Total: what the zones are sorted by (user, 2026-12-25: the order looked
	-- random without it).
	local X_NAME, SEP1, MOBS, MOBSP, SEP2, QUESTS, QUESTSP = 6, 206, 270, 318, 324, 390, 436
	local SEP3, TOTAL, RIGHT = 442, 512, 518
	local LINE = ns.LINE
	local y, tops = 0, {}
	for i, r in ipairs(rows) do
		local l = StatLine(i)
		if r.head and i > 1 then y = y + 8 end
		local h = r.head and 20 or 18
		local cy = -(y + h / 2)
		tops[i] = y
		l.bg:ClearAllPoints()
		l.bg:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -y)
		l.bg:SetSize(RIGHT, h)
		if r.head then
			l.bg:SetColorTexture(unpack(ns.HEAD_BG))
		else
			l.bg:SetColorTexture(ns.STRIPE[1], ns.STRIPE[2], ns.STRIPE[3], (r.n or 1) % 2 == 0 and ns.STRIPE[4] or 0)
		end
		l.bg:Show()
		-- Grid: left edge, name | mobs | quests | total, right edge; a line
		-- under the row.
		for k, x in ipairs({ 0, SEP1, SEP2, SEP3, RIGHT - 1 }) do
			local t = l.lines[k]
			t:ClearAllPoints()
			t:SetPoint("TOPLEFT", c, "TOPLEFT", x, -y)
			t:SetSize(1, h)
			t:SetColorTexture(unpack(LINE))
			t:Show()
		end
		local under = l.lines[6]
		under:ClearAllPoints()
		under:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -(y + h - 1))
		under:SetSize(RIGHT, 1)
		under:SetColorTexture(unpack(r.head and ns.HEAD_LINE or LINE))
		under:Show()

		for _, f in ipairs({ l.name, l.mobs, l.mobsPct, l.quests, l.questsPct, l.total }) do f:ClearAllPoints() f:SetText("") end
		l.fold:Hide()
		l.btn:Hide()
		l.name:SetPoint("LEFT", c, "TOPLEFT", X_NAME, cy)
		l.mobs:SetPoint("RIGHT", c, "TOPLEFT", MOBS, cy)
		l.mobsPct:SetPoint("RIGHT", c, "TOPLEFT", MOBSP, cy)
		l.quests:SetPoint("RIGHT", c, "TOPLEFT", QUESTS, cy)
		l.questsPct:SetPoint("RIGHT", c, "TOPLEFT", QUESTSP, cy)
		l.total:SetPoint("RIGHT", c, "TOPLEFT", TOTAL, cy)
		l.name:SetWidth(SEP1 - X_NAME - 4)
		for _, f in ipairs({ l.name, l.mobsPct, l.questsPct, l.total }) do   -- a part's head larger than its rows
			local side = f:GetJustifyH()
			f:SetFontObject(r.head and ns.Look.HEAD or "GameFontHighlight")
			f:SetJustifyH(side)
		end
		if r.head then
			l.fold:ClearAllPoints()
			l.fold:SetPoint("LEFT", c, "TOPLEFT", X_NAME, cy)
			l.fold:SetText(r.folded and "+" or "-")
			l.fold:Show()
			l.name:ClearAllPoints()
			l.name:SetPoint("LEFT", c, "TOPLEFT", X_NAME + 12, cy)
			l.btn:ClearAllPoints()
			l.btn:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -y)
			l.btn:SetSize(RIGHT, h)
			l.btn.key = r.name
			l.btn:SetScript("OnClick", function(self)
				if type(DB.statFold) ~= "table" then DB.statFold = {} end
				DB.statFold[self.key] = not DB.statFold[self.key] or nil
				FillStats()
			end)
			l.btn:Show()
			l.name:SetTextColor(unpack(ns.Look.GOLD))
			l.name:SetText(r.name)
			-- Column heads over the number and its % together.
			l.mobsPct:SetText("Mobs")
			l.questsPct:SetText("Quests")
			l.total:SetText("Total")
			for _, f in ipairs({ l.mobsPct, l.questsPct, l.total }) do f:SetTextColor(0.9, 0.8, 0.5) end
		else
			l.name:SetText(r.name)
			if r.current then l.name:SetTextColor(0.4, 1, 0.4) else l.name:SetTextColor(1, 1, 1) end
			-- Each with its share of the row's whole (mobs + quests).
			local all = r.mobs + r.quests
			l.mobs:SetText(Num(r.mobs))
			l.quests:SetText(Num(r.quests))
			l.total:SetText(Num(all))
			l.total:SetTextColor(1, 1, 1)
			if all > 0 then
				l.mobsPct:SetText(math.floor(r.mobs / all * 100 + 0.5) .. "%")
				l.questsPct:SetText(math.floor(r.quests / all * 100 + 0.5) .. "%")
			end
			l.mobs:SetTextColor(1, 0.65, 0.3)
			l.quests:SetTextColor(1, 0.82, 0)
			l.mobsPct:SetTextColor(0.6, 0.6, 0.6)
			l.questsPct:SetTextColor(0.6, 0.6, 0.6)
		end
		for _, f in ipairs({ l.name, l.mobs, l.mobsPct, l.quests, l.questsPct, l.total }) do f:Show() end
		y = y + h
	end
	for i = #rows + 1, #statLines do HideStatLine(statLines[i]) end
	for _, b in pairs(statsWin.bars) do b:Hide() b.area:Hide() end
	statsWin.filling = true
	for _, p in ipairs(lists) do
		local b, top, bottom = StatBar(p.key), tops[p.first], tops[p.last] + 18
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", c, "TOPLEFT", RIGHT + 5, -top - 16)
		b:SetPoint("BOTTOMLEFT", c, "TOPLEFT", RIGHT + 5, -bottom + 16)
		b:SetMinMaxValues(0, p.max)
		b:SetValue(p.at)
		b.ScrollUpButton:SetEnabled(p.at > 0)
		b.ScrollDownButton:SetEnabled(p.at < p.max)
		b.area:ClearAllPoints()
		b.area:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -top)
		b.area:SetPoint("BOTTOMRIGHT", c, "TOPLEFT", RIGHT, -bottom)
		b:Show()
		b.area:Show()
	end
	statsWin.filling = false
	c:SetHeight(math.max(10, y))
	statsWin:SetSize(RIGHT + (wide and 42 or 20), ns.BAR + 6 + y + 10)
end

local function MakeStatsWin()
	statsWin = CreateFrame("Frame", "QuestKillXPStats", UIParent)
	statsWin:SetSize(566, 420)
	statsWin:SetPoint("CENTER", 0, 40)
	statsWin:SetFrameStrata("DIALOG")
	statsWin:SetToplevel(true)
	statsWin:SetClampedToScreen(true)
	statsWin:EnableMouse(true)
	statsWin:SetMovable(true)
	statsWin:RegisterForDrag("LeftButton")
	statsWin:SetScript("OnDragStart", statsWin.StartMoving)
	statsWin:SetScript("OnDragStop", statsWin.StopMovingOrSizing)
	ns.Titled(statsWin, "Experience: mobs and quests")
	ns.Close(statsWin)

	local content = CreateFrame("Frame", nil, statsWin)
	content:SetPoint("TOPLEFT", 10, -ns.BAR - 6)
	content:SetSize(518, 10)
	statsWin.content, statsWin.bars, statsWin.at = content, {}, {}
	statsWin:SetScript("OnShow", function()
		statsWin.at = {}   -- from the top each time
		FillStats()
	end)
	-- Another zone: on top now.
	statsWin:RegisterEvent("ZONE_CHANGED_NEW_AREA")
	statsWin:SetScript("OnEvent", function(self) if self:IsShown() then FillStats() end end)
	tinsert(UISpecialFrames, "QuestKillXPStats")
	statsWin:Hide()
end

local function ToggleStats()
	if not statsWin then MakeStatsWin() end
	if statsWin:IsShown() then statsWin:Hide() else statsWin:Show() end
end

local function AddStat(kind, amount)
	amount = tonumber(amount)
	if not amount or amount <= 0 then return end
	local s = Stats()
	local _, _, lvl = PlayerXP()
	s.total[kind] = (s.total[kind] or 0) + amount
	if lvl then
		s.levels[lvl] = s.levels[lvl] or {}
		s.levels[lvl][kind] = (s.levels[lvl][kind] or 0) + amount
	end
	local z = ZoneName()
	s.zones[z] = s.zones[z] or {}
	s.zones[z][kind] = (s.zones[z][kind] or 0) + amount
	if statsWin and statsWin:IsShown() then FillStats() end
end

-- The bar's tooltip, our own frame so the numbers stand in columns:
-- XP now, rested, then Mobs | Quests for this level, this zone, all time.
local tip
local function TipCell(justify, font)
	local fs = tip:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
	fs:SetJustifyH(justify)
	fs:SetWordWrap(false)
	return fs
end

local function MakeTip()
	tip = CreateFrame("Frame", "QuestKillXPTip", UIParent)
	tip:SetFrameStrata("TOOLTIP")
	tip:SetClampedToScreen(true)
	ns.Box(tip)
	tip.title = TipCell("LEFT", "GameFontNormalLarge")
	tip.title:SetTextColor(unpack(ns.Look.GOLD))
	tip.title:SetText("Experience")
	-- XP of the level, right of the title.
	tip.titleRight = TipCell("RIGHT")
	tip.lines = {}
	tip.hint = TipCell("LEFT", "GameFontDisable")
	tip.hint:SetText("Click: all zones and levels")
	-- The hint is a button: the Experience window instead of the table.
	local more = CreateFrame("Button", nil, tip)
	more:SetPoint("TOPLEFT", tip.hint, "TOPLEFT", -4, 4)
	more:SetPoint("BOTTOMRIGHT", tip, "BOTTOMRIGHT", -5, 5)
	more:SetScript("OnEnter", function() tip.hint:SetFontObject("GameFontHighlight") end)
	more:SetScript("OnLeave", function() tip.hint:SetFontObject("GameFontDisable") end)
	more:SetScript("OnClick", function()
		tip:Hide()
		if not (statsWin and statsWin:IsShown()) then ToggleStats() end
	end)
	tip.more = more
	-- It stays until a click elsewhere, not till the mouse leaves the bar
	-- (user, 2026-12-25). The bar's own clicks: its OnMouseUp. tour: the
	-- intro shows it, clicks do not close it.
	tip:EnableMouse(true)
	tip:SetScript("OnShow", function(self) pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_DOWN") end)
	tip:SetScript("OnHide", function(self) pcall(self.UnregisterEvent, self, "GLOBAL_MOUSE_DOWN") end)
	tip:SetScript("OnEvent", function(self)
		if self.tour or self:IsMouseOver() or (killBar and killBar:IsMouseOver()) then return end
		self:Hide()
	end)
	tip:Hide()
end

-- One table line: a band behind it, the label, three right-aligned numbers.
local function TipLine(i)
	local l = tip.lines[i]
	if l then return l end
	l = { bg = tip:CreateTexture(nil, "BORDER"), label = TipCell("LEFT"),
		c = { TipCell("RIGHT"), TipCell("RIGHT"), TipCell("RIGHT") } }
	tip.lines[i] = l
	return l
end

-- The bar's tooltip, a real table (user: numbers aligned under each other):
--   title                      XP x / y (n%)
--   [band]            Mobs   Quests    Total
--   Level 37 / zone / All time (striped rows)
local function StatsTooltip(owner)
	if not tip then MakeTip() end
	local s = Stats()
	local xp, max, lvl = PlayerXP()
	local ORANGE, GOLD, WHITE = { 1, 0.65, 0.3 }, { 1, 0.82, 0 }, { 1, 1, 1 }
	local HEAD = { 0.9, 0.8, 0.5 }

	local rows = {}
	rows[#rows + 1] = { kind = "head", label = "", c = { "Mobs", "Quests", "Total" } }
	local function Add(label, t)
		t = t or {}
		local m, q = t.mobs or 0, t.quests or 0
		rows[#rows + 1] = { kind = "row", label = label, c = { Num(m), Num(q), Num(m + q) },
			colors = { ORANGE, GOLD, WHITE } }
	end
	Add("Level " .. tostring(lvl or "?"), lvl and s.levels[lvl])
	local z = ZoneName()
	Add(z, s.zones[z])
	Add("All time", s.total)

	tip.titleRight:SetText(xp and max > 0 and (Num(xp) .. " / " .. Num(max) .. "  |cff999999("
		.. math.floor(xp / max * 100) .. "%)|r") or "")

	-- Column widths, from every row.
	local wl, w = 0, { 0, 0, 0 }
	for i, r in ipairs(rows) do
		local l = TipLine(i)
		if r.kind == "head" then for j = 1, 3 do ns.Look.Big(l.c[j]) end end   -- always the first line
		l.label:SetText(r.label)
		for j = 1, 3 do l.c[j]:SetText(r.c[j]) end
		wl = math.max(wl, l.label:GetStringWidth())
		for j = 1, 3 do w[j] = math.max(w[j], l.c[j]:GetStringWidth()) end
	end
	local PAD, GAP = 12, 18
	local inner = math.max(wl + GAP + w[1] + GAP + w[2] + GAP + w[3],
		tip.title:GetStringWidth() + 24 + tip.titleRight:GetStringWidth(), tip.hint:GetStringWidth())
	local x3 = PAD + inner
	local x2 = x3 - w[3] - GAP
	local x1 = x2 - w[2] - GAP
	local width = inner + 2 * PAD

	tip.title:ClearAllPoints()
	tip.title:SetPoint("TOPLEFT", PAD, -10)
	tip.titleRight:ClearAllPoints()
	tip.titleRight:SetPoint("BOTTOMRIGHT", tip, "TOPLEFT", x3, -10 - (tip.title:GetStringHeight() or 16) + 2)
	tip.titleRight:SetTextColor(1, 1, 1)

	local y, stripe = -34, 0
	for i, r in ipairs(rows) do
		local l = TipLine(i)
		local h = r.kind == "head" and 20 or 15
		l.bg:ClearAllPoints()
		l.bg:SetPoint("TOPLEFT", tip, "TOPLEFT", 5, y + 1)
		l.bg:SetSize(width - 10, h)
		if r.kind == "head" then
			l.bg:SetColorTexture(unpack(ns.HEAD_BG))
			stripe = 0
		else
			stripe = stripe + 1
			l.bg:SetColorTexture(ns.STRIPE[1], ns.STRIPE[2], ns.STRIPE[3], stripe % 2 == 0 and ns.STRIPE[4] or 0)
		end
		l.bg:Show()
		local ty = y - (h - 12) / 2
		l.label:ClearAllPoints()
		l.label:SetPoint("TOPLEFT", tip, "TOPLEFT", PAD, ty)
		for j, x in ipairs({ x1, x2, x3 }) do
			l.c[j]:ClearAllPoints()
			l.c[j]:SetPoint("TOPRIGHT", tip, "TOPLEFT", x, ty)
		end
		if r.kind == "head" then
			l.label:SetTextColor(unpack(GOLD))
			for j = 1, 3 do l.c[j]:SetTextColor(unpack(HEAD)) end
		else
			l.label:SetTextColor(unpack(WHITE))
			for j = 1, 3 do l.c[j]:SetTextColor(unpack(r.colors[j])) end
		end
		l.label:Show()
		for j = 1, 3 do l.c[j]:Show() end
		y = y - h
	end
	for i = #rows + 1, #tip.lines do
		local l = tip.lines[i]
		l.bg:Hide() l.label:Hide()
		for j = 1, 3 do l.c[j]:Hide() end
	end
	tip.hint:ClearAllPoints()
	tip.hint:SetPoint("TOPLEFT", tip, "TOPLEFT", PAD, y - 6)
	tip:SetSize(width, -y + 26)
	tip:ClearAllPoints()
	tip:SetPoint("BOTTOM", owner, "TOP", 0, 6)
	tip:Show()
end

local function HideStatsTooltip()
	if tip then tip:Hide() end
end

-- On the game's own XP bar, which stays as it is: its colour, height, marks
-- and text (user, 2026-12-25: ours, drawn over it when hovered, was another
-- purple, taller and without the marks). Ours over it, always seen: dashed
-- lines and their numbers only.
local function PlaceKillBar()
	if not killBar then return end
	xpBar = xpBar or FindXPBar()
	if not xpBar then return end
	killBar:SetParent(xpBar)
	killBar:ClearAllPoints()
	killBar:SetAllPoints(xpBar)
	killBar:SetFrameLevel(xpBar:GetFrameLevel() + 20)
	killBar.holder:SetFrameLevel(killBar:GetFrameLevel() + 2)
	-- The numbers as tall as the bar has room for.
	local size = math.max(8, math.min(11, math.floor((xpBar:GetHeight() or 12) * 0.72 + 0.5)))
	for _, fs in ipairs(killBar.texts) do
		local font = fs:GetFont()
		if font then fs:SetFont(font, size, "OUTLINE") end
	end
end

-- A level-up sign over the bar's right end when the XP and the ready
-- tracked quests (the green, ReadyXP) make the level (user, 2026-12-08:
-- "an icon like level up's"). Its own frame, not the bar's child.
-- TEST true: shown always, to try its look; off now (user, 2026-12-08,
-- the look settled). Fields of ns: the main chunk is at Lua's
-- 200-locals limit.
ns.LEVELUP_TEST = false
function ns.ShowLevelUpSign(xp, max, ready)
	local s = killBar.levelUp
	if not s then
		s = CreateFrame("Frame", nil, UIParent)
		-- Twice as big as it was (user, 2026-12-27); the mouse still only on
		-- its middle: the backpack's button is right under it.
		s:SetSize(40, 40)
		s:SetHitRectInsets(10, 10, 10, 10)
		s:SetFrameStrata(killBar:GetFrameStrata())
		s:SetFrameLevel(killBar:GetFrameLevel() + 10)
		-- On the XP bar's right end, not over it: above is the reputation
		-- bar (user, 2026-12-08).
		s:SetPoint("CENTER", killBar, "RIGHT", -12, 0)
		-- A gold burst behind, as the game's flashes.
		local glow = s:CreateTexture(nil, "BACKGROUND")
		glow:SetPoint("CENTER")
		glow:SetSize(76, 76)
		glow:SetTexture("Interface\\Cooldown\\star4")
		glow:SetBlendMode("ADD")
		glow:SetVertexColor(1, 0.82, 0.2, 0.8)
		-- A green up arrow: the game's own where it has one, else the
		-- minimap's stream arrow turned up.
		local arrow = s:CreateTexture(nil, "ARTWORK")
		arrow:SetAllPoints()
		local set
		for _, a in ipairs({ "bags-greenarrow", "loottoast-arrow-green" }) do
			if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(a)
				and pcall(arrow.SetAtlas, arrow, a, false) then
				set = true
				break
			end
		end
		if not set then
			arrow:SetTexture("Interface\\Buttons\\UI-MicroStream-Green")
			arrow:SetTexCoord(0, 1, 1, 0)
		end
		-- A slow pulse, so it is seen.
		local ag = s:CreateAnimationGroup()
		ag:SetLooping("BOUNCE")
		local fade = ag:CreateAnimation("Alpha")
		fade:SetFromAlpha(1)
		fade:SetToAlpha(0.45)
		fade:SetDuration(0.8)
		ag:Play()
		s:EnableMouse(true)
		s:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine("Level up ready")
			GameTooltip:AddLine(("Ready tracked quests: +%s XP; the level needs %s.")
				:format(Num(self.ready or 0), Num(self.need or 0)), 1, 1, 1, true)
			if (self.ready or 0) < (self.need or 0) then
				GameTooltip:AddLine("Test: shown before it is true.", 0.6, 0.6, 0.6)
			end
			GameTooltip:Show()
		end)
		s:SetScript("OnLeave", function() GameTooltip:Hide() end)
		killBar.levelUp = s
	end
	s.need, s.ready = max - xp, ready
	s:SetShown(ready >= max - xp or ns.LEVELUP_TEST)
end

local function UpdateKillBar()
	if not killBar then return end
	local xp, max = PlayerXP()
	if not xp or max <= 0 or not xpBar then
		killBar:Hide()
		if killBar.levelUp then killBar.levelUp:Hide() end
		return
	end
	local kills = math.min(KillState().xp, xp)
	local rested = GetXPExhaustion and Plain(GetXPExhaustion())
	rested = type(rested) == "number" and rested or 0
	local ready, pending = ReadyXP()
	-- Dashed lines, nothing under them: a wash of their colour would change the
	-- bar's own (user, 2026-12-25). Orange kills, green ready, yellow tracked
	-- quests along the bottom edge.
	do
		local DASH, GAP, LINE = 4, 3, 2
		local w = (killBar:GetWidth() or 0) - 2
		local n = 0
		local function Tex()
			n = n + 1
			local t = killBar.dashTex[n]
			if not t then
				t = killBar:CreateTexture(nil, "ARTWORK")
				killBar.dashTex[n] = t
			end
			t:ClearAllPoints()
			t:Show()
			return t
		end
		local function Dashes(from, to, r, g, b, top)
			from, to = math.max(0, math.min(from, max)), math.max(0, math.min(to, max))
			if to <= from or w <= 0 then return end
			local x, x2 = w * from / max, w * to / max
			while x < x2 and n < 500 do
				local t = Tex()
				t:SetColorTexture(r, g, b, 0.9)
				if top then
					t:SetPoint("TOPLEFT", killBar, "TOPLEFT", 1 + x, -1)
				else
					t:SetPoint("BOTTOMLEFT", killBar, "BOTTOMLEFT", 1 + x, 1)
				end
				t:SetSize(math.max(1, math.min(DASH, x2 - x)), LINE)
				x = x + DASH + GAP
			end
		end
		Dashes(0, kills, 0.95, 0.45, 0.1)
		Dashes(xp, xp + ready, 0.3, 1, 0.3)
		Dashes(xp + ready, xp + ready + pending, 1, 0.82, 0.1)
		-- Rested runs from the same place as the green, which hid it (user,
		-- 2026-12-24): along the top edge, theirs along the bottom.
		Dashes(xp, xp + rested, 0.2, 0.6, 1, true)
		for i = n + 1, #killBar.dashTex do killBar.dashTex[i]:Hide() end
	end
	-- Just the number, in orange (user: no word, no percent; the tooltip says what it is).
	killBar.text:SetText(Num(kills))
	-- The game's text in the bar's middle: ours is unseen, for its width.
	killBar.xpText:SetText(("XP: %s / %s"):format(Num(xp), Num(max)))
	-- Each "+N" in the middle of its own stretch: green over the green,
	-- yellow over the yellow (that one may run past the level's end; then
	-- it sits at the bar's right end). Never over the game's text.
	local inner = (killBar:GetWidth() or 0) - 2
	local half = (killBar.xpText:GetStringWidth() or 0) / 2 + 6
	local xpL, xpR = (inner + 2) / 2 - half, (inner + 2) / 2 + half
	-- Nor over "Kills N (x%)" on the left (at a level's start the green
	-- stretch begins under it).
	local floor = 15 + (killBar.text:GetStringWidth() or 0) + 8
	-- The level-up sign on the right end: the numbers stop before it.
	local edge = (ready >= max - xp or ns.LEVELUP_TEST) and 34 or 4
	local function Put(fs, amount, from, to, sign)
		if amount <= 0 or inner <= 0 then fs:Hide() return end
		fs:SetText((sign or "+") .. Num(amount))
		local w = fs:GetStringWidth() or 0
		local a = 1 + inner * math.min(from, max) / max
		local b = 1 + inner * math.min(to, max) / max
		local x = (a + b) / 2 - w / 2
		x = math.min(x, inner + 1 - w - edge)
		x = math.max(x, floor)
		if x < xpR and x + w > xpL then x = xpR end
		-- Rested, no room left after the others: left of the XP text.
		if sign and x + w > inner then x = xpL - w end
		fs:ClearAllPoints()
		fs:SetPoint("LEFT", killBar.holder, "LEFT", x, 1)
		fs:Show()
		floor = x + w + 6
	end
	Put(killBar.readyText, ready, xp, xp + ready)
	Put(killBar.pendingText, pending, xp + ready, xp + ready + pending)
	-- No "+": not XP to come by itself, kills up to here give double.
	Put(killBar.restedText, rested, xp, xp + rested, "")
	killBar:Show()
	ns.ShowLevelUpSign(xp, max, ready)
	-- The table left open: its numbers too.
	if tip and tip:IsShown() then StatsTooltip(killBar) end
end
ns.UpdateKillBar = UpdateKillBar   -- Tracker.lua: its sums changed

local function MakeKillBar()
	killBar = CreateFrame("Frame", "QuestKillXPBar", UIParent)
	killBar.dashTex = {}
	-- The texts: a frame above the dashes.
	local holder = CreateFrame("Frame", nil, killBar)
	holder:SetAllPoints(killBar)
	local text = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	-- 15 in (user's number): the bar's left end lies under the action
	-- bar's corner art.
	text:SetPoint("LEFT", holder, "LEFT", 15, 1)
	text:SetTextColor(1, 0.75, 0.45)
	local xpText = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	xpText:SetPoint("CENTER", holder, "CENTER", 0, 1)
	xpText:Hide()
	text:SetJustifyV("MIDDLE")
	local readyText = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	readyText:SetTextColor(0.4, 1, 0.4)
	local pendingText = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	pendingText:SetTextColor(1, 0.82, 0)
	local restedText = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	restedText:SetTextColor(0.45, 0.75, 1)
	killBar.texts = { text, xpText, readyText, pendingText, restedText }
	killBar.holder, killBar.text, killBar.xpText = holder, text, xpText
	killBar.readyText, killBar.pendingText, killBar.restedText = readyText, pendingText, restedText
	killBar:SetScript("OnSizeChanged", function() UpdateKillBar() end)
	killBar:EnableMouse(true)
	-- The table: only on a right-click (user, 2026-11-29), not on hover.
	killBar:SetScript("OnMouseUp", function(_, button)
		if button == "LeftButton" then HideStatsTooltip() ToggleStats()
		elseif button == "RightButton" then
			if tip and tip:IsShown() then HideStatsTooltip() else StatsTooltip(killBar) end
		end
	end)
	killBar:Hide()
	PlaceKillBar()
	UpdateKillBar()
end

local function AddKillXP(amount)
	amount = tonumber(amount)
	if not amount or amount <= 0 then return end
	local st = KillState()
	st.xp = st.xp + amount
	AddStat("mobs", amount)
	UpdateKillBar()
end

-- XP gains not explained by a kill line or a quest: kills inside instances.
local function ProcessXP()
	local now = Clock()
	if now - chatClock > 3 then chatCredit = 0 end
	if now - questClock > 3 then questCredit = 0 end
	while #xpQueue > 0 do
		local amount = table.remove(xpQueue, 1)
		local used = math.min(amount, chatCredit)
		chatCredit, amount = chatCredit - used, amount - used
		used = math.min(amount, questCredit)
		questCredit, amount = questCredit - used, amount - used
		if amount > 0 and IsInInstance and IsInInstance() then AddKillXP(amount) end
	end
	UpdateKillBar()
end

local function OnXPUpdate()
	local xp, max, lvl = PlayerXP()
	if not xp then return end
	if lastXP then
		local delta
		if lvl > lastLevel then
			delta = (lastMax - lastXP) + xp
		elseif lvl == lastLevel and xp < lastXP then
			-- Level-up seen before the level number changes.
			delta = (lastMax - lastXP) + xp
			lvl = lvl + 1
		elseif lvl == lastLevel then
			delta = xp - lastXP
		end
		if delta and delta > 0 then
			xpQueue[#xpQueue + 1] = delta
			C_Timer.After(0.5, ProcessXP)
		end
	end
	lastXP, lastMax, lastLevel = xp, max, math.max(lvl, lastLevel or lvl)
	UpdateKillBar()
end

local function OnKillLine(amount)
	local now = Clock()
	if now - chatClock > 3 then chatCredit = 0 end
	chatCredit, chatClock = chatCredit + amount, now
	AddKillXP(amount)
end

local function OnQuestXP(xp)
	xp = tonumber(Plain(xp))
	if not xp or xp <= 0 then return end
	local now = Clock()
	if now - questClock > 3 then questCredit = 0 end
	questCredit, questClock = questCredit + xp, now
	AddStat("quests", xp)
end

-- ------------------------------------------------------------ tracker (Tracker.lua)
-- Tracker XP labels, ready quests dimmed, tracker order: in Tracker.lua.
local function SortTracker() if ns.SortTracker then return ns.SortTracker() end end

-- The 1.5x windows are moved by hand, not with StartMoving: on this client a scaled frame
-- dragged with StartMoving runs away from the cursor. Here the window's top-left moves by
-- exactly the cursor's movement, converted to the window's own scale, and stays on screen.
local dragDriver = CreateFrame("Frame")
local dragging
local function StopHandDrag()
	if not dragging then return end
	local d = dragging
	dragging = nil
	dragDriver:SetScript("OnUpdate", nil)
	if d.onStop then d.onStop() end
end
local function StartHandDrag(frame, onStop)
	local l, t = frame:GetLeft(), frame:GetTop()
	if not (l and t) then return end
	local cx, cy = GetCursorPosition()
	dragging = { frame = frame, onStop = onStop, cx = cx, cy = cy, l = l, t = t }
	dragDriver:SetScript("OnUpdate", function()
		if not IsMouseButtonDown("LeftButton") then StopHandDrag() return end
		local d = dragging
		local s = frame:GetEffectiveScale()
		local x, y = GetCursorPosition()
		local nl = d.l + (x - d.cx) / s
		local nt = d.t + (y - d.cy) / s
		local ps = UIParent:GetEffectiveScale() / s
		nl = math.max(0, math.min(nl, UIParent:GetWidth() * ps - frame:GetWidth()))
		nt = math.max(frame:GetHeight(), math.min(nt, UIParent:GetHeight() * ps))
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", nl, nt)
	end)
end

-- ------------------------------------------------------------ drop forecast
-- A quest item's line in a mob tooltip: our own drop rate, "[56% 5/9]" (looted
-- / kills), always and only ours, never Questie's (user, 2026-12-29). Under
-- it: kills still needed at that drop
-- chance (items left / chance) and the XP those kills give. XP per kill is
-- the last kill line for that mob name at the current level, without the
-- rested bonus; until one is seen, the classic kill-XP rules by level.

-- Classic: mobs this far below you give reduced XP (zero difference).
local function ZeroDiff(p)
	if p <= 7 then return 5 elseif p <= 9 then return 6 elseif p <= 11 then return 7
	elseif p <= 15 then return 8 elseif p <= 19 then return 9 elseif p <= 29 then return 11
	elseif p <= 39 then return 12 elseif p <= 44 then return 13 elseif p <= 49 then return 14
	elseif p <= 54 then return 15 elseif p <= 59 then return 16 end
	return 17
end

local function GrayLevel(p)
	if p <= 5 then return 0 elseif p <= 39 then return p - math.floor(p / 10) - 5
	elseif p <= 59 then return p - math.floor(p / 5) - 1 end
	return p - 9
end

local function RuleXP(p, m, elite)
	if not p or not m or m <= 0 then return nil end
	local base = p * 5 + 45
	local xp
	if m >= p then
		xp = base * (1 + 0.05 * (math.min(m, p + 4) - p))
	elseif m <= GrayLevel(p) then
		xp = 0
	else
		xp = base * (1 - (p - m) / ZeroDiff(p))
	end
	if elite then xp = xp * 2 end
	return math.floor(xp + 0.5)
end

-- Remember the XP of a kill: "<mob> dies, you gain N experience. (+R exp Rested bonus)".
local function LearnMobXP(name, amount, text)
	local key = Key(name)
	if not key or not amount then return end
	local bonus = tonumber(((type(text) == "string" and text:match("%(%+?([%d,%.]+)") or ""):gsub("[^%d]", "")))
	local base = amount - (bonus or 0)
	DB.mobXP = type(DB.mobXP) == "table" and DB.mobXP or {}
	local rec = type(DB.mobXP[key]) == "table" and DB.mobXP[key] or {}
	DB.mobXP[key] = rec
	-- All time for this mob name: kills and the XP they gave (rested included).
	rec.kills = (rec.kills or 0) + 1
	rec.total = (rec.total or 0) + amount
	if base > 0 then rec.xp, rec.level = base, UnitLevel("player") end
end

local function KillXPFor(name, unit)
	local key = Key(name)
	local rec = key and type(DB.mobXP) == "table" and DB.mobXP[key]
	local p = UnitLevel("player")
	if rec and rec.level == p and (rec.xp or 0) > 0 then return rec.xp end
	if not unit then return nil end
	local m = Plain(UnitLevel(unit))
	local cls = Plain(UnitClassification(unit))
	return RuleXP(p, tonumber(m), cls == "elite" or cls == "rareelite" or cls == "worldboss")
end

local function DropProgress(q, objective)
	local idx = tonumber(objective.Index)
	if idx and C_QuestLog and C_QuestLog.GetQuestObjectives then
		local objs = Try(C_QuestLog.GetQuestObjectives, q)
		local o = type(objs) == "table" and objs[idx]
		if type(o) == "table" then
			local have, need = tonumber(Plain(o.numFulfilled)), tonumber(Plain(o.numRequired))
			if have and need then return have, need end
		end
	end
	return tonumber(objective.Collected), tonumber(objective.Needed)
end

-- Own drop counts, per mob name: DB.drops[key] = { kills, items = { [itemID] = n } }.
-- kills = its kill lines while one of its quests' objectives was open;
-- items = what was looted from its corpses (each corpse/item once).
local function DropStats(key, create)
	DB.drops = type(DB.drops) == "table" and DB.drops or {}
	local d = DB.drops[key]
	if not d and create then
		d = { kills = 0, items = {} }
		DB.drops[key] = d
	end
	return d
end

-- Width of a text in the tooltip's font, and padding with spaces to a width.
local measure
local function TextWidth(s)
	if not measure then
		measure = UIParent:CreateFontString(nil, "OVERLAY")
		measure:SetFontObject(GameTooltipText)
		measure:Hide()
	end
	measure:SetText(s or "")
	return measure:GetStringWidth() or 0
end

-- Trailing spaces may not count in a string's width: measure with a
-- character after them and take that character's width off.
local function PadTo(s, width)
	local x = TextWidth("x")
	for _ = 1, 40 do
		if TextWidth(s .. "x") - x >= width - 1 then break end
		s = s .. " "
	end
	return s
end

local lootSeen = {}
local function OnLoot()
	if not (GetNumLootItems and GetLootSlotLink and GetLootSourceInfo) then return end
	local qdb = QModule("QuestieDB")
	local n = tonumber(Plain(Try(GetNumLootItems))) or 0
	for slot = 1, n do
		local link = Plain(Try(GetLootSlotLink, slot))
		local itemID = type(link) == "string" and tonumber(link:match("item:(%d+)"))
		if itemID then
			local src = { pcall(GetLootSourceInfo, slot) }
			if src[1] then
				for i = 2, #src, 2 do
					local guid = Plain(src[i])
					local qty = tonumber(Plain(src[i + 1])) or 1
					local kind, npcID
					if type(guid) == "string" then
						local k, _, _, _, _, id = strsplit("-", guid)
						kind, npcID = k, tonumber(id)
					end
					if kind == "Creature" and npcID and not lootSeen[guid .. ":" .. itemID] then
						lootSeen[guid .. ":" .. itemID] = true
						local name = npcNames[npcID] or (qdb and Try(qdb.QueryNPCSingle, npcID, "name"))
						-- Only mobs whose kills are counted (quest mobs).
						local d = Key(name) and DropStats(Key(name))
						if d then d.items[itemID] = (d.items[itemID] or 0) + qty end
					end
				end
			end
		end
	end
end

local function AddDropForecast(tooltip, data)
	if tooltip ~= GameTooltip then return end
	if IsInInstance and IsInInstance() then return end
	local guid = type(data) == "table" and Plain(data.guid)
	if type(guid) ~= "string" then return end
	local kind, _, _, _, _, npcId = strsplit("-", guid)
	npcId = tonumber(npcId)
	if (kind ~= "Creature" and kind ~= "Vehicle") or not npcId then return end
	local name, unit = tooltip:GetUnit()
	name, unit = Plain(name), Plain(unit)
	-- The game's own name for it, for the loot of its corpse (OnLoot).
	if type(name) == "string" and name ~= "" then npcNames[npcId] = name end
	-- No quest line of ours for this mob (quest handed in, or none): its
	-- all-time kills and XP, if any were seen.
	local function AllTime()
		local key = Key(name)
		if not key then return end
		-- One line, no label: kills and XP (user: no quest names after
		-- hand-in, no "All time" word).
		-- All time = this mob's own count (kept since the per-mob counter came,
		-- on quest or not) + the quests counted before that counter existed
		-- (their kills are in no per-mob count, so nothing is counted twice).
		local m = type(DB.mobXP) == "table" and DB.mobXP[key]
		local allK = type(m) == "table" and (m.kills or 0) or 0
		local allX = type(m) == "table" and (m.total or 0) or 0
		for q, rec in pairs(DB.quests or {}) do
			if rec.legacy and type(rec.mobs) == "table" and rec.mobs[key] then
				allK, allX = allK + (rec.kills or 0), allX + (rec.xp or 0)
			end
		end
		if allK > 0 then
			tooltip:AddLine("   " .. Num(allK) .. " |cff999999kills,|r " .. Num(allX) .. " |cff999999XP|r", 1, 1, 1)
		end
	end

	local tt = QModule("QuestieTooltips")
	local entries = tt and type(tt.lookupByKey) == "table" and tt.lookupByKey["m_" .. npcId]
	if type(entries) ~= "table" then AllTime() return end

	local perKill = KillXPFor(name, unit)
	local own = Key(name) and type(DB.drops) == "table" and DB.drops[Key(name)]
	local lines, seen, doneShown, marked = {}, {}, {}, {}
	for _, e in pairs(entries) do
		local o, q = type(e) == "table" and e.objective, type(e) == "table" and e.questId
		if not e.name and type(o) == "table" and q and o.Id and o.Index and not seen[q .. ":" .. o.Index] then
			seen[q .. ":" .. o.Index] = true
			-- Questie's data did not link Stone Tokens (556) to the Dalaran mobs
			-- (its spawn flags didn't pass LearnFromQuestie). The tooltip is
			-- proof enough: Questie shows this objective on a mob the game says
			-- we can attack -> it is one of the quest's mobs.
			local idx = tonumber(o.Index)
			if log[q] and unit and idx and idx >= 1 and idx <= ((state[q] and state[q].n) or 0)
				and Plain(UnitCanAttack("player", unit)) then
				AddMob(q, name, idx)
			end
			-- Our own count for this mob: items looted from it / its kills while
			-- one of its quests was open. It stands on the item's line whether
			-- Questie has a "[x%]" there (then in its place) or not (Forever's
			-- new items are not in its drop tables). Before the first kill
			-- "[0/0]"; no drop yet = no forecast.
			local rate
			if o.Type == "item" then
				local kills = type(own) == "table" and own.kills or 0
				local got = type(own) == "table" and type(own.items) == "table" and own.items[o.Id] or 0
				local mine = "[0/0]"
				if kills > 0 then
					mine = ("[%d%% %d/%d]"):format(math.floor(got / kills * 100 + 0.5), got, kills)
					rate = got > 0 and (got / kills * 100) or nil
				end
				for i = 2, tooltip:NumLines() do
					local fs = _G["GameTooltipTextLeft" .. i]
					local t = fs and Plain(fs:GetText())
					-- Objective lines are indented; the quest's title is not.
					if type(t) == "string" and not marked[i] and o.Description and o.Description ~= ""
						and t:find("^%s") and t:find(o.Description, 1, true) then
						marked[i] = true
						local new, n = t:gsub("%[[%d%.]+%%%]", (mine:gsub("%%", "%%%%")), 1)
						if n == 0 then new = t .. "|r  |cff999999" .. mine .. "|r" end
						fs:SetText(new)
						break
					end
				end
			end
			local have, need = DropProgress(q, o)
			local rec = type(DB.quests) == "table" and DB.quests[q]
			-- Always (open or done), once per quest: what this quest's mobs
			-- gave so far, kills and XP (the per-quest count since install).
			if log[q] and rec and not doneShown[q] then
				doneShown[q] = true
				local finished = have and need and need > 0 and have >= need
				lines[#lines + 1] = { q = q, total = true, finished = finished, label = "Killed:",
					kills = Num(rec.kills or 0) .. " |cff999999kills,|r", xp = Num(rec.xp or 0) .. " |cff999999XP|r" }
			end
			-- Still open: the forecast, labelled so it is not taken for a count.
			if rate and rate > 0 and have and need and need > have then
				local kills = math.ceil((need - have) / (rate / 100))
				local withXP = perKill and perKill > 0
				lines[#lines + 1] = { q = q, label = "Left:", desc = o.Description,
					kills = Num(kills) .. " |cff999999kills" .. (withXP and "," or "") .. "|r",
					xp = withXP and (Num(kills * perKill) .. " |cff999999XP|r") or "" }
			end
		end
	end
	local forecasts = 0
	for _, l in ipairs(lines) do if not l.total then forecasts = forecasts + 1 end end
	if forecasts > 1 then
		for _, l in ipairs(lines) do if not l.total and l.desc then l.label = l.desc .. ":" end end
	end
	if #lines > 0 then
		-- A table: labels in one column, kills in the next, XP in the last,
		-- lined up by padding with spaces to the widest cell (measured in the
		-- tooltip's own font). A blank line keeps it apart from the count.
		local w1, w2 = 0, 0
		for _, l in ipairs(lines) do
			w1 = math.max(w1, TextWidth(l.label))
			w2 = math.max(w2, TextWidth(l.kills))
		end
		tooltip:AddLine(" ")
		for _, l in ipairs(lines) do
			local r, g, b = 1, 1, 1
			if l.finished then r, g, b = 0.4, 1, 0.4 end
			tooltip:AddLine("   |cff999999" .. PadTo(l.label, w1) .. "|r " .. PadTo(l.kills, w2) .. " " .. l.xp, r, g, b)
		end
	end
	if #lines == 0 then AllTime() end
end

-- After Questie's own tooltip hook, so its objective lines are there already.
local function HookDropForecast()
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then return end
	local tries = 0
	local function Register()
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip, data)
			pcall(AddDropForecast, tooltip, data)
		end)
	end
	local function Wait()
		tries = tries + 1
		if (_G.Questie and _G.Questie.started) or tries > 60 then Register() else C_Timer.After(1, Wait) end
	end
	Wait()
end

local RefreshSoon -- defined with the events below

-- ------------------------------------------------------------ events
local pending, sortDue, allDue
-- all: Questie may have more by now, read whatever the log says.
function RefreshSoon(all)
	allDue = allDue or all == true
	if pending then return end
	pending = true
	C_Timer.After(0.3, function()
		pending = false
		local whole = allDue
		allDue = false
		if Refresh(whole) then sortDue = true end
		UpdatePanel()
		UpdateKillBar()   -- ready quests may have changed
		if ns.UpdateLog then ns.UpdateLog() end   -- the quest log's sections (LogSections.lua)
		if not sortDue then return end
		sortDue = false
		local ok, err = pcall(SortTracker)
		if not ok and type(QuestAssistant_ReportError) == "function" then QuestAssistant_ReportError("tracker order", err) end
	end)
end

-- Own kills only (user, 2026-12-12): in a group the XP line "<mob> dies,
-- you gain N experience" comes for the party's kills too, and those went
-- into the kill counts. The combat log is closed on this client, so: the
-- mobs this character (or its pet) fought, from their threat lists, the
-- target and its own casts. A kill line counts as ours when such a mob of
-- that name was seen; solo every kill line is ours.
do
	local engaged = {}   -- [guid, or name when unreadable] = { key = mob name, t = time }
	local TOKENS = { "target", "focus", "mouseover", "pettarget", "targettarget" }
	local function Mark(unit, cast)
		if not Plain(Try(UnitExists, unit)) or Plain(Try(UnitIsPlayer, unit)) then return end
		if not Plain(Try(UnitCanAttack, "player", unit)) then return end
		if not cast and UnitThreatSituation then
			local me = Plain(Try(UnitThreatSituation, "player", unit))
			local pet = Plain(Try(UnitExists, "pet")) and Plain(Try(UnitThreatSituation, "pet", unit))
			if me == nil and not pet then return end
		elseif not cast then
			return
		end
		local key = Key(Try(UnitName, unit))
		if not key then return end
		engaged[Plain(Try(UnitGUID, unit)) or key] = { key = key, t = Clock() }
	end
	local function Scan()
		for _, u in ipairs(TOKENS) do Mark(u) end
		for i = 1, 40 do
			local u = "nameplate" .. i
			if Plain(Try(UnitExists, u)) then Mark(u) end
		end
	end
	local function InGroup()
		if IsInGroup then return Plain(Try(IsInGroup)) and true or false end
		return ((tonumber(Plain(Try(GetNumGroupMembers))) or 0) > 0)
	end
	function ns.OwnKill(name)
		if not InGroup() then return true end
		local key = Key(name)
		if not key then return false end
		local now = Clock()
		local best, bestT
		for id, e in pairs(engaged) do
			if now - e.t > 300 then
				engaged[id] = nil
			elseif e.key == key and (not bestT or e.t < bestT) then
				best, bestT = id, e.t
			end
		end
		if best then engaged[best] = nil return true end
		return false
	end
	local f = CreateFrame("Frame")
	for _, e in ipairs({ "UNIT_THREAT_LIST_UPDATE", "PLAYER_TARGET_CHANGED", "UNIT_SPELLCAST_SUCCEEDED", "PLAYER_REGEN_DISABLED" }) do
		pcall(f.RegisterEvent, f, e)
	end
	-- Solo every kill line is ours (OwnKill): nothing to watch (user,
	-- 2026-12-13: nothing running that is not needed). In a group, in a
	-- fight: a look twice a second (a mob on our threat list), only while
	-- the fight lasts.
	local ticker
	local function Fighting()
		return Plain(Try(UnitAffectingCombat, "player")) or Plain(Try(UnitAffectingCombat, "pet"))
	end
	f:SetScript("OnEvent", function(_, event, unit)
		if not InGroup() then return end
		if event == "UNIT_THREAT_LIST_UPDATE" then
			if type(unit) == "string" then pcall(Mark, unit) end
		elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
			-- Its own (or its pet's) spell at a hostile target: fought.
			if unit == "player" then pcall(Mark, "target", true)
			elseif unit == "pet" then pcall(Mark, "pettarget", true) end
		else
			pcall(Scan)
			if event == "PLAYER_REGEN_DISABLED" and not ticker and C_Timer and C_Timer.NewTicker then
				ticker = C_Timer.NewTicker(0.5, function()
					if Fighting() and InGroup() then pcall(Scan) return end
					ticker:Cancel()
					ticker = nil
				end)
			end
		end
	end)
end

local function OnXP(text)
	text = Plain(text)
	if type(text) ~= "string" then return end
	local name, amount = ParseXP(text)
	if not amount then return end
	OnKillLine(amount)
	-- A party member's kill: the XP is ours (the bar), the kill is not.
	if ns.OwnKill and not ns.OwnKill(name) then return end
	LearnMobXP(name, amount, text)
	local key = Key(name)
	if not key then return end
	if Refresh() then sortDue = true end
	local now = Clock()
	local onQuest = false
	for q, rec in pairs(DB.quests) do
		local idxs = log[q] and rec.mobs[key]
		if idxs then
			for idx in pairs(idxs) do
				if Open(q, idx, now) then
					rec.xp = rec.xp + amount
					rec.kills = rec.kills + 1
					-- This mob's part of the quest's count (the quest's own
					-- total spans all its mob kinds).
					rec.byMob = type(rec.byMob) == "table" and rec.byMob or {}
					local b = rec.byMob[key] or { kills = 0, xp = 0 }
					b.kills, b.xp = b.kills + 1, b.xp + amount
					rec.byMob[key] = b
					onQuest = true
					break
				end
			end
		end
	end
	-- Own drop rate: a kill of this mob while its quest needs it.
	if onQuest or (ns.sourceMobs and ns.sourceMobs[key]) then
		local d = DropStats(key, true)
		d.kills = d.kills + 1
	end
	UpdatePanel()
end

local function OnTurnIn(q, questXP)
	q = tonumber(Plain(q))
	-- The quest's kill count is kept after hand-in (all time); mark it done.
	local rec = q and DB.quests[q]
	if rec then
		rec.done = true
		if log[q] and log[q].title then rec.title = log[q].title end
	end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, ...)
	if event == "PLAYER_LOGIN" then
		QuestAssistantDB = type(QuestAssistantDB) == "table" and QuestAssistantDB or {}
		DB = QuestAssistantDB
		ns.db = DB
		-- The XP on the tracker is always there from the start (user, 2026-12-25);
		-- false: "Only under the mouse" was ticked in the options, and stays.
		if DB.trackerAlways == nil then DB.trackerAlways = true end
		DB.quests = type(DB.quests) == "table" and DB.quests or {}
		-- v2: vendors and other friendly item sources were taken for quest
		-- mobs; forget the learned mobs (the XP counted stays) and relearn.
		-- v3: also not friendly NPCs, nor Questie's extra objectives.
		-- Once: quest counts made before the per-mob counter existed. The
		-- saved data from just before it (2026-11-26 14:41) had kills in one
		-- quest only, Souvenirs of Death (546): 103 kills, 8,831 XP. Every
		-- other quest's kills came later and are in the per-mob counts too.
		if not DB.legacyMarked then
			if DB.quests[546] and (DB.quests[546].kills or 0) > 0 then DB.quests[546].legacy = true end
			DB.legacyMarked = true
		end
		if DB.mobsVersion ~= 3 then
			for _, rec in pairs(DB.quests) do rec.mobs = {} end
			DB.mobsVersion = 3
		end
		-- Each part on its own: one failing no longer takes the rest (the minimap icon)
		-- with it, and its error is printed in chat (Errors.lua).
		local function Step(name, f)
			local ok, err = pcall(f)
			if not ok and type(QuestAssistant_ReportError) == "function" then QuestAssistant_ReportError(name, err) end
		end
		Step("XP bar", MakeKillBar)
		-- Once: the stats table started later than the orange bar's counter
		-- (mob XP of this level since the bar was added, which includes all
		-- the stats counted since). Bring the level and all-time mob XP up to
		-- it; the zone can't be known for those older kills.
		if not DB.statsSeeded then
			local k = type(DB.kill) == "table" and DB.kill
			local _, _, lvl = PlayerXP()
			if k and lvl and k.level == lvl and (k.xp or 0) > 0 then
				local s = Stats()
				s.levels[lvl] = s.levels[lvl] or {}
				local had = s.levels[lvl].mobs or 0
				if k.xp > had then
					s.levels[lvl].mobs = k.xp
					s.total.mobs = (s.total.mobs or 0) + (k.xp - had)
				end
			end
			DB.statsSeeded = true
		end
		-- Once more: the older kills taken over above had no zone. All of
		-- them were in the one zone the stats hold so far (the user started
		-- counting in Thousand Needles), so that zone gets them too.
		if not DB.statsSeededZone then
			local s = Stats()
			local only, n = nil, 0
			for name in pairs(s.zones) do only, n = name, n + 1 end
			if n == 1 and (s.total.mobs or 0) > (s.zones[only].mobs or 0) then
				s.zones[only].mobs = s.total.mobs
			end
			DB.statsSeededZone = true
		end
		Step("minimap button", function() ns.MakeMinimapButton() end)
		Step("drop forecast", HookDropForecast)
		-- The arrow exists from login: it listens for the game's map pin.
		Step("arrow", function() ns.ShowArrow() end)
		lastXP, lastMax, lastLevel = PlayerXP()
		for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN",
			"QUEST_REMOVED", "CHAT_MSG_COMBAT_XP_GAIN", "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP",
			"QUEST_WATCH_LIST_CHANGED", "QUEST_WATCH_UPDATE", "UPDATE_EXHAUSTION",
			"PLAYER_REGEN_ENABLED", "LOOT_OPENED" }) do
			pcall(self.RegisterEvent, self, e)
		end
		-- The XP bar may not be laid out yet at login: look again.
		C_Timer.After(2, function() xpBar = nil; PlaceKillBar(); UpdateKillBar() end)
		C_Timer.After(10, function() if not xpBar then PlaceKillBar() UpdateKillBar() end end)
		C_Timer.After(3, function() RefreshSoon(true) end)
		-- The tracker's own changes: followed by Tracker.lua (no timer).
		-- Questie builds its data a few seconds after login.
		C_Timer.After(15, function() RefreshSoon(true) end)
	elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
		OnXP((...))
	elseif event == "LOOT_OPENED" then
		pcall(OnLoot)
	elseif event == "PLAYER_REGEN_ENABLED" then
		-- The tracker is not re-sorted in combat: catch up now.
		sortDue = true
		RefreshSoon()
	elseif event == "PLAYER_XP_UPDATE" then
		OnXPUpdate()
	elseif event == "UPDATE_EXHAUSTION" then
		UpdateKillBar()
	elseif event == "PLAYER_LEVEL_UP" then
		-- The level itself may update a moment later: redraw then.
		C_Timer.After(1, UpdateKillBar)
	elseif event == "QUEST_TURNED_IN" then
		local q, xp = ...
		OnQuestXP(xp)
		OnTurnIn(q, xp)
		sortDue = true
		RefreshSoon()
	else
		-- These two come with every step of a quest: sorted only if the log changed.
		if event ~= "QUEST_LOG_UPDATE" and event ~= "QUEST_WATCH_UPDATE" then sortDue = true end
		RefreshSoon()
		-- Questie adds a new quest's mobs a moment after the game does.
		if event == "QUEST_ACCEPTED" then C_Timer.After(3, function() RefreshSoon(true) end) end
	end
end)

-- ------------------------------------------------------------ shared
-- Helpers the other files of this addon use (they load after this one).
ns.Plain, ns.Num, ns.Try, ns.QModule = Plain, Num, Try, QModule
-- Questie has loaded all of its data. For some seconds after a login or a
-- /reload it gives quests but does not know your race yet: every quest was
-- "not yours", and that was kept until the next /reload (user, 2026-12-24:
-- no "Not yet", no "Done", no chain steps in the zone's list).
function ns.QuestieReady() return _G.Questie and _G.Questie.started and true or false end
ns.StartHandDrag, ns.StopHandDrag = StartHandDrag, StopHandDrag
ns.log, ns.QuestRewardXP = log, QuestRewardXP
-- For the intro: the XP bar's tooltip shown (true) or hidden, as on a
-- right-click.
ns.ShowBarTip = function(on)
	if on then
		if killBar and killBar:IsVisible() then StatsTooltip(killBar) end
	else
		HideStatsTooltip()
	end
	if tip then tip.tour = on or nil end
end

-- ------------------------------------------------------------ Questie's tracker off
-- The game's own tracker by default (user, 2026-12-04): Questie's "Enable
-- Tracker" turned off once per account, on our load, before Questie starts
-- its tracker (after login), so no reload is needed. Turned on again by hand
-- in Questie's options: left so (QuestAssistantGlobal.questieTrackerOff).
do
	-- This file runs on our load (Guard.lua), Questie's before it.
	local function TrackerOff()
		QuestAssistantGlobal = type(QuestAssistantGlobal) == "table" and QuestAssistantGlobal or {}
		if QuestAssistantGlobal.questieTrackerOff then return end
		-- _G: "Questie" in this file is our own helper function (line ~202).
		local Q = _G.Questie
		-- Its real settings (AceDB), not the placeholder it sets before loading them.
		local db = type(Q) == "table" and type(Q.db) == "table" and type(Q.db.GetCurrentProfile) == "function"
			and Q.db.profile
		if type(db) ~= "table" then return end   -- Questie off or not set up: next time
		db.trackerEnabled = false
		QuestAssistantGlobal.questieTrackerOff = true
	end
	TrackerOff()
end

end)
