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
-- The addon's table: shared with Damage.lua and Way.lua (split out of this
-- file, whose main chunk had hit Lua's 200-locals limit).
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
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
	-- is taken; to us it is not done until handed in (user, 2026-11-28).
	for q, info in pairs(list) do
		if info.complete then
			local n
			if C_QuestLog and C_QuestLog.GetQuestObjectives then
				local ok, objs = pcall(C_QuestLog.GetQuestObjectives, q)
				if ok and type(objs) == "table" then n = #objs end
			end
			if n == nil and GetNumQuestLeaderBoards and info.index then
				local ok, v = pcall(GetNumQuestLeaderBoards, info.index)
				n = ok and tonumber(Plain(v)) or nil
			end
			if n == 0 then info.complete, info.noObjectives = false, true end
		end
	end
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
					end
				end
			end
		end
	end
end

-- The quest log now: which objectives are done, and since when.
local function Refresh()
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
	panel = CreateFrame("Frame", "QuestKillXPPanel", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	panel:SetFrameStrata("LOW")
	panel:SetClampedToScreen(true)
	-- The auction house lists' look (Look.lua; user, 2026-12-08).
	ns.AHLook(panel)
	-- Header: a band of its own above the quests.
	local head = panel:CreateTexture(nil, "BORDER")
	head:SetPoint("TOPLEFT", 4, -4)
	head:SetPoint("TOPRIGHT", -4, -4)
	head:SetHeight(18)
	head:SetColorTexture(0.45, 0.32, 0.08, 0.85)
	local headLine = panel:CreateTexture(nil, "ARTWORK")
	headLine:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, 0)
	headLine:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", 0, 0)
	headLine:SetHeight(1)
	headLine:SetColorTexture(1, 0.82, 0, 0.6)
	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("LEFT", head, "LEFT", 6, 0)
	title:SetText("Kill XP")

	-- Total under the list.
	panel.line = panel:CreateTexture(nil, "ARTWORK")
	panel.line:SetHeight(1)
	panel.line:SetColorTexture(1, 0.82, 0, 0.4)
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

-- A colour square for text, as the bar draws that colour.
local function Swatch(r, g, b)
	return ("|TInterface\\Buttons\\WHITE8X8:10:10:0:0:8:8:0:8:0:8:%d:%d:%d|t"):format(math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
end

-- What each part of our XP bar is, left to right, with this moment's
-- numbers (hover tooltip and the Experience window).
local function BarLegend()
	local xp, max = PlayerXP()
	if not xp then return {} end
	local kills = math.min(KillState().xp, xp)
	local rested = GetXPExhaustion and Plain(GetXPExhaustion())
	rested = type(rested) == "number" and rested or 0
	local ready, pending = ReadyXP()
	local list = {
		{ key = "xp", c = { 0.58, 0.0, 0.55 }, text = "Purple: this level's XP, of " .. Num(max), value = Num(xp) },
		{ key = "kills", c = { 0.95, 0.45, 0.1 }, text = "Orange: this level's XP from kills", value = Num(kills) },
		{ key = "ready", c = { 0.3, 1, 0.3 }, text = "Green: ready quests, XP on hand-in", value = "+" .. Num(ready) },
		{ key = "pending", c = { 1, 0.82, 0.1 }, text = "Yellow: tracked quests not done yet", value = "+" .. Num(pending) },
		{ key = "rested", c = { 0.0, 0.39, 0.88 }, text = "Blue: rested, kill XP doubled up to here", value = Num(rested) },
		{ key = "left", c = { 0.3, 0.25, 0.3 }, text = "Dark: XP still needed for the level", value = Num(max - xp) },
	}
	-- Which one lies under the cursor on the bar (none when not hovered).
	local at
	if killBar and killBar:IsMouseOver() and max > 0 then
		local x = GetCursorPosition() / (killBar:GetEffectiveScale() or 1)
		local left, width = killBar:GetLeft(), killBar:GetWidth()
		if left and width and width > 2 then
			local v = (x - left - 1) / (width - 2) * max
			if v <= kills then at = "kills"
			elseif v <= xp then at = "xp"
			elseif v <= xp + ready then at = "ready"
			elseif v <= xp + ready + pending then at = "pending"
			elseif v <= xp + rested then at = "rested"
			else at = "left" end
		end
	end
	for _, e in ipairs(list) do e.hot = (e.key == at) end
	return list, at
end

-- The game's XP bar: a visible status bar holding the player's XP now.
local function FindXPBar()
	for _, name in ipairs({ "MainMenuExpBar", "MainStatusTrackingBarContainer" }) do
		local f = _G[name]
		if f and f.IsVisible and f:IsVisible() then return f end
	end
	local xp, max = PlayerXP()
	if not xp or not EnumerateFrames then return end
	local f = EnumerateFrames()
	while f do
		local okT, kind = pcall(f.GetObjectType, f)
		local okV, shown = pcall(f.IsVisible, f)
		local okP, parent = pcall(f.GetParent, f)
		local ours = killBar and okP and parent == killBar
		if okT and kind == "StatusBar" and okV and shown and not ours then
			local ok, _, hi = pcall(f.GetMinMaxValues, f)
			local ok2, v = pcall(f.GetValue, f)
			if ok and ok2 and Plain(hi) == max and Plain(v) == xp and max > 0 then return f end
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
	-- Name | Mobs, its % | Quests, its % — each number in its own column so
	-- they line up (with "(37%)" in the same string they wandered: user).
	l = { name = FS("LEFT"), mobs = FS("RIGHT"), mobsPct = FS("RIGHT"),
		quests = FS("RIGHT"), questsPct = FS("RIGHT"),
		bg = c:CreateTexture(nil, "BACKGROUND"), lines = {} }
	for k = 1, 5 do l.lines[k] = c:CreateTexture(nil, "BORDER") end
	-- Section heads fold: a click on the head, "+"/"-" before its name.
	l.fold = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	l.btn = CreateFrame("Button", nil, c)
	local hl = l.btn:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.08)
	statLines[i] = l
	return l
end

local function HideStatLine(l)
	for _, f in ipairs({ l.name, l.mobs, l.mobsPct, l.quests, l.questsPct, l.bg, l.fold, l.btn }) do f:Hide() end
	for _, t in ipairs(l.lines) do t:Hide() end
end

local function FillStats()
	if not statsWin then return end
	local s = Stats()
	local _, _, curLevel = PlayerXP()
	local curZone = ZoneName()
	local rows = {}
	local folded = type(DB.statFold) == "table" and DB.statFold or {}
	local skip = false
	local function Head(text, plain)
		skip = folded[text] and true or false
		rows[#rows + 1] = { head = true, name = text, plain = plain, folded = skip }
	end
	local function Add(name, t, current)
		if skip then return end
		t = t or {}
		rows[#rows + 1] = { name = name, mobs = t.mobs or 0, quests = t.quests or 0, current = current }
	end

	Head("All time")
	Add("Everywhere", s.total)

	Head("Zones")
	local zones = {}
	for name, t in pairs(s.zones) do zones[#zones + 1] = { name = name, t = t } end
	table.sort(zones, function(a, b)
		return ((a.t.mobs or 0) + (a.t.quests or 0)) > ((b.t.mobs or 0) + (b.t.quests or 0))
	end)
	for _, z in ipairs(zones) do Add(z.name, z.t, z.name == curZone) end

	Head("Levels")
	local levels = {}
	for lvl in pairs(s.levels) do levels[#levels + 1] = lvl end
	table.sort(levels, function(a, b) return a > b end)
	for _, lvl in ipairs(levels) do Add("Level " .. lvl, s.levels[lvl], lvl == curLevel) end

	-- What the XP bar's colours are, with this moment's numbers.
	local legend = BarLegend()
	if #legend > 0 then
		Head("Bar colours", true)
		for _, e in ipairs(skip and {} or legend) do
			rows[#rows + 1] = { legend = true, name = Swatch(e.c[1], e.c[2], e.c[3]) .. " " .. e.text, value = e.value }
		end
	end

	-- A table with borders: a gold band per section head, striped rows, grid
	-- lines; every number right-aligned in its own column.
	local c = statsWin.content
	-- Wider and taller for the game's standard font (user, 2026-12-08).
	local X_NAME, SEP1, MOBS, MOBSP, SEP2, QUESTS, QUESTSP, RIGHT = 6, 206, 270, 318, 324, 390, 436, 442
	local LINE = { 0.6, 0.45, 0.15, 0.45 }
	local y, stripe = 0, 0
	for i, r in ipairs(rows) do
		local l = StatLine(i)
		if r.head and i > 1 then y = y + 8 end
		local h = r.head and 20 or 18
		local cy = -(y + h / 2)
		l.bg:ClearAllPoints()
		l.bg:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -y)
		l.bg:SetSize(RIGHT, h)
		if r.head then
			l.bg:SetColorTexture(0.45, 0.32, 0.08, 0.6)
			stripe = 0
		else
			stripe = stripe + 1
			l.bg:SetColorTexture(1, 1, 1, stripe % 2 == 0 and 0.06 or 0)
		end
		l.bg:Show()
		-- Grid: left edge, name | mobs (not in the colour rows, whose text
		-- spans both), mobs | quests, right edge; a line under the row.
		local xs = { 0, (not r.legend) and SEP1 or false, SEP2, RIGHT - 1 }
		for k = 1, 4 do
			local t = l.lines[k]
			if xs[k] then
				t:ClearAllPoints()
				t:SetPoint("TOPLEFT", c, "TOPLEFT", xs[k], -y)
				t:SetSize(1, h)
				t:SetColorTexture(unpack(LINE))
				t:Show()
			else
				t:Hide()
			end
		end
		local under = l.lines[5]
		under:ClearAllPoints()
		under:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -(y + h - 1))
		under:SetSize(RIGHT, 1)
		under:SetColorTexture(unpack(LINE))
		under:Show()

		for _, f in ipairs({ l.name, l.mobs, l.mobsPct, l.quests, l.questsPct }) do f:ClearAllPoints() f:SetText("") end
		l.fold:Hide()
		l.btn:Hide()
		l.name:SetPoint("LEFT", c, "TOPLEFT", X_NAME, cy)
		l.mobs:SetPoint("RIGHT", c, "TOPLEFT", MOBS, cy)
		l.mobsPct:SetPoint("RIGHT", c, "TOPLEFT", MOBSP, cy)
		l.quests:SetPoint("RIGHT", c, "TOPLEFT", QUESTS, cy)
		l.questsPct:SetPoint("RIGHT", c, "TOPLEFT", QUESTSP, cy)
		l.name:SetWidth(r.legend and (SEP2 - X_NAME - 6) or (SEP1 - X_NAME - 4))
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
			l.name:SetFontObject("GameFontNormal")
			l.name:SetText(r.name)
			-- Column heads over the number and its % together.
			l.mobsPct:SetText(r.plain and "" or "Mobs")
			l.questsPct:SetText(r.plain and "" or "Quests")
			if r.plain then l.quests:SetText("XP") end
			for _, f in ipairs({ l.mobsPct, l.quests, l.questsPct }) do f:SetTextColor(0.9, 0.8, 0.5) end
		elseif r.legend then
			l.name:SetFontObject("GameFontHighlight")
			l.name:SetTextColor(1, 1, 1)
			l.name:SetText(r.name)
			l.quests:SetText(r.value)
			l.quests:SetTextColor(1, 1, 1)
		else
			l.name:SetFontObject("GameFontHighlight")
			l.name:SetText(r.name)
			if r.current then l.name:SetTextColor(0.4, 1, 0.4) else l.name:SetTextColor(1, 1, 1) end
			-- Each with its share of the row's whole (mobs + quests).
			local all = r.mobs + r.quests
			l.mobs:SetText(Num(r.mobs))
			l.quests:SetText(Num(r.quests))
			if all > 0 then
				l.mobsPct:SetText(math.floor(r.mobs / all * 100 + 0.5) .. "%")
				l.questsPct:SetText(math.floor(r.quests / all * 100 + 0.5) .. "%")
			end
			l.mobs:SetTextColor(1, 0.65, 0.3)
			l.quests:SetTextColor(1, 0.82, 0)
			l.mobsPct:SetTextColor(0.6, 0.6, 0.6)
			l.questsPct:SetTextColor(0.6, 0.6, 0.6)
		end
		for _, f in ipairs({ l.name, l.mobs, l.mobsPct, l.quests, l.questsPct }) do f:Show() end
		y = y + h
	end
	for i = #rows + 1, #statLines do HideStatLine(statLines[i]) end
	statsWin.content:SetHeight(math.max(10, y))
	-- The window as tall as its list; a scroll bar only when it doesn't fit.
	local MAX_LIST = 480
	local fits = y <= MAX_LIST
	local scroll = statsWin.scroll
	local bar = scroll.ScrollBar or _G["QuestKillXPStatsScrollScrollBar"]
	if bar then bar:SetShown(not fits) end
	if fits then scroll:SetVerticalScroll(0) end
	statsWin:SetSize(fits and 462 or 490, 30 + math.max(14, math.min(y, MAX_LIST)) + 10)
	scroll:SetPoint("BOTTOMRIGHT", fits and -10 or -30, 10)
end

local function MakeStatsWin()
	statsWin = CreateFrame("Frame", "QuestKillXPStats", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	statsWin:SetSize(490, 420)
	statsWin:SetPoint("CENTER", 0, 40)
	statsWin:SetFrameStrata("DIALOG")
	statsWin:SetToplevel(true)
	statsWin:SetClampedToScreen(true)
	statsWin:EnableMouse(true)
	statsWin:SetMovable(true)
	statsWin:RegisterForDrag("LeftButton")
	statsWin:SetScript("OnDragStart", statsWin.StartMoving)
	statsWin:SetScript("OnDragStop", statsWin.StopMovingOrSizing)
	-- The auction house lists' look (Look.lua; user, 2026-12-08).
	ns.AHLook(statsWin)
	local head = statsWin:CreateTexture(nil, "BORDER")
	head:SetPoint("TOPLEFT", 4, -4)
	head:SetPoint("TOPRIGHT", -4, -4)
	head:SetHeight(20)
	head:SetColorTexture(0.45, 0.32, 0.08, 0.85)
	local title = statsWin:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("LEFT", head, "LEFT", 6, 0)
	title:SetText("Experience: mobs and quests")
	local close = CreateFrame("Button", nil, statsWin, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)
	-- The template's click goes through HideUIPanel, which the game blocks
	-- in combat ("Interface action failed because of an AddOn"): hide directly.
	close:SetScript("OnClick", function() statsWin:Hide() end)

	local scroll = CreateFrame("ScrollFrame", "QuestKillXPStatsScroll", statsWin, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 10, -30)
	scroll:SetPoint("BOTTOMRIGHT", -30, 10)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(384, 10)
	scroll:SetScrollChild(content)
	statsWin.content, statsWin.scroll = content, scroll
	statsWin:SetScript("OnShow", FillStats)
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
	tip = CreateFrame("Frame", "QuestKillXPTip", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	tip:SetFrameStrata("TOOLTIP")
	tip:SetClampedToScreen(true)
	if tip.SetBackdrop then
		tip:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 16,
			insets = { left = 4, right = 4, top = 4, bottom = 4 },
		})
		tip:SetBackdropColor(0.06, 0.06, 0.1, 0.92)
		tip:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
	end
	tip.title = TipCell("LEFT", "GameFontNormalLarge")
	tip.title:SetText("Experience")
	-- XP of the level, right of the title.
	tip.titleRight = TipCell("RIGHT")
	tip.lines = {}
	tip.hint = TipCell("LEFT", "GameFontDisable")
	tip.hint:SetText("Click: all zones and levels, what the bar shows")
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
--   [band] Bar                            XP
--   one row per bar colour (the one under the cursor lit), its amount in
--   the Total column.
local function StatsTooltip(owner)
	if not tip then MakeTip() end
	local s = Stats()
	local xp, max, lvl = PlayerXP()
	local ORANGE, GOLD, WHITE, GREY = { 1, 0.65, 0.3 }, { 1, 0.82, 0 }, { 1, 1, 1 }, { 0.65, 0.65, 0.65 }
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
	local legend = BarLegend()
	if #legend > 0 then
		rows[#rows + 1] = { kind = "head", label = "Bar", c = { "", "", "XP" }, gapBefore = true }
		for _, e in ipairs(legend) do
			rows[#rows + 1] = { kind = "legend", label = Swatch(e.c[1], e.c[2], e.c[3]) .. "  " .. e.text,
				c = { "", "", e.value }, hot = e.hot }
		end
	end

	tip.titleRight:SetText(xp and max > 0 and (Num(xp) .. " / " .. Num(max) .. "  |cff999999("
		.. math.floor(xp / max * 100) .. "%)|r") or "")

	-- Column widths: the label column from the table rows; the three number
	-- columns from every row; the bar rows' labels span the first two.
	local wl, w, wLeg = 0, { 0, 0, 0 }, 0
	for i, r in ipairs(rows) do
		local l = TipLine(i)
		l.label:SetText(r.label)
		for j = 1, 3 do l.c[j]:SetText(r.c[j]) end
		if r.kind == "legend" then
			wLeg = math.max(wLeg, l.label:GetStringWidth())
		else
			wl = math.max(wl, l.label:GetStringWidth())
		end
		for j = 1, 3 do w[j] = math.max(w[j], l.c[j]:GetStringWidth()) end
	end
	local PAD, GAP = 12, 18
	local inner = math.max(wl + GAP + w[1] + GAP + w[2] + GAP + w[3], wLeg + GAP + w[3],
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
		if r.gapBefore then y = y - 8 end
		local h = r.kind == "head" and 17 or 15
		l.bg:ClearAllPoints()
		l.bg:SetPoint("TOPLEFT", tip, "TOPLEFT", 5, y + 1)
		l.bg:SetSize(width - 10, h)
		if r.kind == "head" then
			l.bg:SetColorTexture(0.45, 0.32, 0.08, 0.55)
			stripe = 0
		elseif r.hot then
			l.bg:SetColorTexture(1, 0.82, 0, 0.18)
		else
			stripe = stripe + 1
			l.bg:SetColorTexture(1, 1, 1, stripe % 2 == 0 and 0.05 or 0)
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
		elseif r.kind == "legend" then
			local col = r.hot and WHITE or GREY
			l.label:SetTextColor(unpack(col))
			l.c[3]:SetTextColor(unpack(r.hot and GOLD or GREY))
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

-- Our own XP bar, drawn over the game's one at twice its height (half of
-- the extra above it, half below, into the gaps to the action buttons):
-- blue = rested, purple = this level's XP, orange = the part of it from
-- kills; "Kills ..." on the left, "XP: x / y" in the middle.
-- ---- action bars raised for a taller XP bar (user 2026-11-28: the bar
-- taller, the buttons above it moved up so it does not cover them). Only
-- out of combat; the buttons' frames are put back when the bar is off.
-- Our bar's height: x the game bar's. 3 looked like two rows (user: "one row,
-- the rest dashed over it"): now one row, the parts drawn as dashes on it.
-- In a do-block: the file's main chunk may hold at most 200 locals (Lua's
-- limit; at 201 the whole file failed to load, 2026-11-28). Only
-- PlaceKillBar and RaiseTick are seen outside.
local PlaceKillBar, RaiseTick
do
local BAR_TALL = 1.6
local BAR_SHRINK = 0.7 -- the bar and its texts at 70% (user: "30% less tall")
local raised, raisePending = {}, false

local function Points(f)
	local t = {}
	for i = 1, (f:GetNumPoints() or 0) do t[i] = { f:GetPoint(i) } end
	return t
end

local function SetPoints(f, pts, dy)
	f:ClearAllPoints()
	for _, p in ipairs(pts) do f:SetPoint(p[1], p[2], p[3], p[4] or 0, (p[5] or 0) + dy) end
end

local function SamePoints(a, b)
	if #a ~= #b then return false end
	for i = 1, #a do
		local p, q = a[i], b[i]
		if p[1] ~= q[1] or p[2] ~= q[2] or p[3] ~= q[3]
			or math.abs((p[4] or 0) - (q[4] or 0)) > 0.05 or math.abs((p[5] or 0) - (q[5] or 0)) > 0.05 then
			return false
		end
	end
	return true
end

local function Contains(frame, child)
	local p = child
	for _ = 1, 15 do
		if not p then return false end
		if p == frame then return true end
		p = p.GetParent and p:GetParent()
	end
	return false
end

-- Put back what we moved (unless the game has placed it anew meanwhile).
local function LowerBars()
	for f, r in pairs(raised) do
		if SamePoints(Points(f), r.set) then pcall(SetPoints, f, r.points, 0) end
		raised[f] = nil
	end
end

-- Free space from the game XP bar to the nearest action button above and
-- below (screen pixels), and the buttons above it.
local BUTTONS = { "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
	"MultiBarLeftButton", "MultiBarRightButton", "MultiBar5Button", "MultiBar6Button",
	"MultiBar7Button", "PetActionButton", "StanceButton" }
local function Gaps(bar)
	local s = bar:GetEffectiveScale() or 1
	local top, bottom, left, right = bar:GetTop(), bar:GetBottom(), bar:GetLeft(), bar:GetRight()
	if not (top and bottom and left and right) then return end
	top, bottom, left, right = top * s, bottom * s, left * s, right * s
	local gapUp, gapDown, above = nil, nil, {}
	for _, prefix in ipairs(BUTTONS) do
		for i = 1, 12 do
			local b = _G[prefix .. i]
			if b and b.IsVisible and b:IsVisible() and b:GetTop() and b:GetLeft() then
				local bs = b:GetEffectiveScale() or 1
				local bt, bb = b:GetTop() * bs, b:GetBottom() * bs
				local bl, br = b:GetLeft() * bs, b:GetRight() * bs
				if br > left and bl < right then
					if bb >= top - 2 then
						gapUp = math.min(gapUp or math.huge, bb - top)
						above[#above + 1] = b
					elseif bt <= bottom + 2 then
						gapDown = math.min(gapDown or math.huge, bottom - bt)
					end
				end
			end
		end
	end
	return gapUp, gapDown, above, top
end

-- Moves the buttons above the XP bar up by dy screen pixels: for each, the
-- largest frame holding it that lies wholly above the XP bar and does not
-- hold the XP bar; a frame anchored to another moved one follows it.
local function RaiseBars(bar, above, xpTop, dy)
	local movers, order = {}, {}
	for _, b in ipairs(above) do
		local m = b
		for _ = 1, 10 do
			local p = m:GetParent()
			if not p or p == UIParent or Contains(p, bar) then break end
			local pb = p:GetBottom()
			if not pb or pb * (p:GetEffectiveScale() or 1) < xpTop - 2 then break end
			m = p
		end
		if not movers[m] then movers[m] = true order[#order + 1] = m end
	end
	for _, m in ipairs(order) do
		local pts = Points(m)
		local follows = false
		for _, p in ipairs(pts) do
			for o in pairs(movers) do
				if o ~= m and p[2] and Contains(o, p[2]) then follows = true end
			end
		end
		if #pts > 0 and not follows then
			if pcall(SetPoints, m, pts, dy / (m:GetEffectiveScale() or 1)) then
				raised[m] = { points = pts, set = Points(m) }
			end
		end
	end
end

function PlaceKillBar()
	if not killBar then return end
	xpBar = xpBar or FindXPBar()
	killBar:ClearAllPoints()
	if xpBar then
		local h = xpBar:GetHeight() or 12
		killBar:SetParent(xpBar)
		-- Wanted: BAR_TALL x the game bar's height. Below it grows into the
		-- free gap to the lower buttons (half the extra at most); the rest goes
		-- up, and the buttons above are raised to make room. Never over a
		-- button: each side is capped by the gap measured afterwards.
		local s = xpBar:GetEffectiveScale() or 1
		local inCombat = InCombatLockdown and InCombatLockdown()
		if not inCombat then LowerBars() end
		local gapUp, gapDown, above, xpTop = Gaps(xpBar)
		local down = h * (BAR_TALL - 1) / 2
		if gapDown then down = math.min(down, math.max(0, gapDown - 1) / s) end
		local up = h * BAR_TALL - h - down
		-- Raising the action bars is OFF (2026-11-28): moving the game's bars
		-- from addon code tainted them ("Interface action failed because of an
		-- AddOn") and the right part of the upper bar vanished. The bar now only
		-- grows into the free gaps; LowerBars above still puts back anything
		-- moved earlier in this session.
		if gapUp then up = math.min(up, math.max(0, gapUp - 1) / s) end
		-- The whole bar and its texts 30% lower (user, 2026-11-29): the same
		-- middle, half the cut off the top and half off the bottom.
		local total = h + up + down
		local cut = total * (1 - BAR_SHRINK)
		up, down = up - cut / 2, down - cut / 2
		killBar:SetPoint("TOPLEFT", xpBar, "TOPLEFT", 0, up)
		killBar:SetPoint("BOTTOMRIGHT", xpBar, "BOTTOMRIGHT", 0, -down)
		killBar:SetFrameLevel(xpBar:GetFrameLevel() + 20)
		-- Text: twice the small font, but no taller than the bar allowed
		-- before, then 30% smaller with it.
		for _, fs in ipairs(killBar.texts or {}) do
			local font = fs:GetFont()
			if font and fs.baseSize then
				-- The small ones (kills, "+N") keep their old size: shrunk too,
				-- they were unreadable (user, 2026-11-29).
				local size = math.min(fs.baseSize * 2, math.floor(total * 0.7))
					* (fs.sizeFactor and fs.sizeFactor or BAR_SHRINK)
				fs:SetFont(font, math.max(6, math.floor(size + 0.5)), "OUTLINE")
			end
		end
	else
		killBar:SetParent(UIParent)
		killBar:SetSize(600, 16)
		killBar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 100)
	end
	killBar.holder:SetFrameLevel(killBar:GetFrameLevel() + 10)
end

-- Out of combat: true when the buttons should be raised again (left
-- unmoved by a fight, or put back by the game).
function RaiseTick()
	if InCombatLockdown and InCombatLockdown() then return false end
	local redo = raisePending
	for f, r in pairs(raised) do
		if not SamePoints(Points(f), r.set) then redo = true end
	end
	raisePending = false
	return redo
end
end -- do (action bars raised)

-- A level-up sign over the bar's right end when the XP and the ready
-- tracked quests (the green, ReadyXP) make the level (user, 2026-12-08:
-- "an icon like level up's"). Its own frame, not the bar's child: the bar
-- is unseen until hovered, the sign is seen all the time.
-- TEST true: shown always, to try its look; off now (user, 2026-12-08,
-- the look settled). Fields of ns: the main chunk is at Lua's
-- 200-locals limit.
ns.LEVELUP_TEST = false
function ns.ShowLevelUpSign(xp, max, ready)
	local s = killBar.levelUp
	if not s then
		s = CreateFrame("Frame", nil, UIParent)
		s:SetSize(20, 20)
		s:SetFrameStrata(killBar:GetFrameStrata())
		s:SetFrameLevel(killBar:GetFrameLevel() + 10)
		-- On the XP bar's right end, not over it: above is the reputation
		-- bar (user, 2026-12-08).
		s:SetPoint("CENTER", killBar, "RIGHT", -12, 0)
		-- A gold burst behind, as the game's flashes.
		local glow = s:CreateTexture(nil, "BACKGROUND")
		glow:SetPoint("CENTER")
		glow:SetSize(38, 38)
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
	if DB.noBar or not xp or max <= 0 then
		killBar:Hide()
		if killBar.levelUp then killBar.levelUp:Hide() end
		return
	end
	local kills = math.min(KillState().xp, xp)
	local rested = GetXPExhaustion and Plain(GetXPExhaustion())
	rested = type(rested) == "number" and rested or 0
	local ready, pending = ReadyXP()
	for _, b in ipairs({ killBar.rest, killBar.pending, killBar.ready, killBar.xp, killBar.bar }) do
		b:SetMinMaxValues(0, max)
	end
	-- Purple XP (and blue rested behind it) solid at full height. Orange
	-- kills (a part of the purple), green ready and yellow tracked quests:
	-- see-through dashes over it, full height (user: one row, not two).
	for _, b in ipairs({ killBar.bar, killBar.ready, killBar.pending }) do b:Hide() end
	local dl = killBar.dashLayer
	dl:SetFrameLevel(killBar.xp:GetFrameLevel() + 2)
	if killBar.holder:GetFrameLevel() <= dl:GetFrameLevel() then
		killBar.holder:SetFrameLevel(dl:GetFrameLevel() + 2)
	end
	do
		-- Each part: a faint wash of its colour over the full height, and a
		-- thin dashed line of it along the bottom edge (full-height stripes
		-- at 0.55 looked solid and rough: user, 2026-11-28).
		local DASH, GAP, LINE, WASH = 4, 3, 2, 0.18
		local w = (killBar:GetWidth() or 0) - 2
		local hgt = math.max(1, (killBar:GetHeight() or 0) - 2)
		local n = 0
		local function Tex()
			n = n + 1
			local t = killBar.dashTex[n]
			if not t then
				t = dl:CreateTexture(nil, "ARTWORK")
				killBar.dashTex[n] = t
			end
			t:ClearAllPoints()
			t:Show()
			return t
		end
		local function Dashes(from, to, r, g, b)
			from, to = math.max(0, math.min(from, max)), math.max(0, math.min(to, max))
			if to <= from or w <= 0 then return end
			local x, x2 = w * from / max, w * to / max
			local wash = Tex()
			wash:SetColorTexture(r, g, b, WASH)
			wash:SetPoint("TOPLEFT", killBar, "TOPLEFT", 1 + x, -1)
			wash:SetSize(math.max(1, x2 - x), hgt)
			while x < x2 and n < 500 do
				local t = Tex()
				t:SetColorTexture(r, g, b, 0.9)
				t:SetPoint("BOTTOMLEFT", killBar, "BOTTOMLEFT", 1 + x, 1)
				t:SetSize(math.max(1, math.min(DASH, x2 - x)), LINE)
				x = x + DASH + GAP
			end
		end
		Dashes(0, kills, 0.95, 0.45, 0.1)
		Dashes(xp, xp + ready, 0.3, 1, 0.3)
		Dashes(xp + ready, xp + ready + pending, 1, 0.82, 0.1)
		for i = n + 1, #killBar.dashTex do killBar.dashTex[i]:Hide() end
	end
	killBar.rest:SetValue(math.min(max, xp + rested))
	-- After the XP: green = ready quests handed in, then yellow = the
	-- tracked quests not done yet.
	killBar.ready:SetValue(math.min(max, xp + ready))
	killBar.pending:SetValue(math.min(max, xp + ready + pending))
	killBar.xp:SetValue(xp)
	killBar.bar:SetValue(kills)
	-- Just the number, in orange (user: no word, no percent; the tooltip says what it is).
	killBar.text:SetText(Num(kills))
	killBar.xpText:SetText(("XP: %s / %s"):format(Num(xp), Num(max)))
	-- Each "+N" in the middle of its own stretch: green over the green,
	-- yellow over the yellow (that one may run past the level's end; then
	-- it sits at the bar's right end). Never over the "XP: x / y" text.
	local inner = (killBar:GetWidth() or 0) - 2
	local half = (killBar.xpText:GetStringWidth() or 0) / 2 + 6
	local xpL, xpR = (inner + 2) / 2 - half, (inner + 2) / 2 + half
	-- Nor over "Kills N (x%)" on the left (at a level's start the green
	-- stretch begins under it).
	local floor = 15 + (killBar.text:GetStringWidth() or 0) + 8
	local function Put(fs, amount, from, to)
		if amount <= 0 or inner <= 0 then fs:Hide() return end
		fs:SetText("+" .. Num(amount))
		local w = fs:GetStringWidth() or 0
		local a = 1 + inner * math.min(from, max) / max
		local b = 1 + inner * math.min(to, max) / max
		local x = (a + b) / 2 - w / 2
		x = math.min(x, inner + 1 - w - 4)
		x = math.max(x, floor)
		if x < xpR and x + w > xpL then x = xpR end
		fs:ClearAllPoints()
		fs:SetPoint("LEFT", killBar.holder, "LEFT", x, 1)
		fs:Show()
		floor = x + w + 6
	end
	Put(killBar.readyText, ready, xp, xp + ready)
	Put(killBar.pendingText, pending, xp + ready, xp + ready + pending)
	killBar.kills, killBar.max = kills, max
	killBar:Show()
	ns.ShowLevelUpSign(xp, max, ready)
end
ns.UpdateKillBar = UpdateKillBar   -- Tracker.lua: its sums changed

local function MakeKillBar()
	killBar = CreateFrame("Frame", "QuestKillXPBar", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	if killBar.SetBackdrop then
		killBar:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8X8",
			edgeFile = "Interface\\Buttons\\WHITE8X8",
			edgeSize = 1,
		})
		killBar:SetBackdropColor(0.05, 0.03, 0.06, 1)
		killBar:SetBackdropBorderColor(0, 0, 0, 1)
	end
	local function Fill(r, g, b, a)
		local s = CreateFrame("StatusBar", nil, killBar)
		s:SetPoint("TOPLEFT", 1, -1)
		s:SetPoint("BOTTOMRIGHT", -1, 1)
		s:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		s:SetStatusBarColor(r, g, b, a)
		return s
	end
	killBar.rest = Fill(0.0, 0.39, 0.88, 0.6)
	-- At 0.4 the yellow looked olive on the dark backing (user: "nothing
	-- yellow there"); both are nearly solid now.
	killBar.pending = Fill(1, 0.82, 0.1, 0.85) -- yellow: tracked, not done
	killBar.ready = Fill(0.3, 1, 0.3, 0.7)     -- green: ready to hand in
	killBar.xp = Fill(0.58, 0.0, 0.55, 1)
	killBar.bar = Fill(0.95, 0.45, 0.1, 1)
	killBar.pending:SetFrameLevel(killBar.rest:GetFrameLevel() + 1)
	killBar.ready:SetFrameLevel(killBar.pending:GetFrameLevel() + 1)
	killBar.xp:SetFrameLevel(killBar.ready:GetFrameLevel() + 1)
	killBar.bar:SetFrameLevel(killBar.xp:GetFrameLevel() + 1)
	-- The dashes (kills, ready, tracked quests): over the purple, under the texts.
	killBar.dashLayer = CreateFrame("Frame", nil, killBar)
	killBar.dashLayer:SetAllPoints(killBar)
	killBar.dashTex = {}
	-- The texts: a frame above the fills.
	local holder = CreateFrame("Frame", nil, killBar)
	holder:SetAllPoints(killBar)
	local text = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	-- 1 up: at 2x height the bar's bottom went under the lower button row's
	-- frame and the text looked low; at 1.3x most of that is gone.
	-- 15 in (user's number): the bar's left end lies under the action
	-- bar's corner art.
	text:SetPoint("LEFT", holder, "LEFT", 15, 1)
	text:SetTextColor(1, 0.75, 0.45)
	local xpText = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	xpText:SetPoint("CENTER", holder, "CENTER", 0, 1)
	text:SetJustifyV("MIDDLE")
	xpText:SetJustifyV("MIDDLE")
	local readyText = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	readyText:SetTextColor(0.4, 1, 0.4)
	local pendingText = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	pendingText:SetTextColor(1, 0.82, 0)
	-- Twice the small font's size, as the bar went twice as tall (user);
	-- PlaceKillBar caps it to the bar's real height.
	killBar.texts = { text, xpText, readyText, pendingText }
	for _, fs in ipairs(killBar.texts) do
		local font, size = fs:GetFont()
		fs.baseSize = size or 10
		if font then fs:SetFont(font, fs.baseSize * 2, "OUTLINE") end
	end
	-- Kills and the two "+N": 30% smaller than "XP: x / y" (user's test, 2026-11-28).
	text.sizeFactor, readyText.sizeFactor, pendingText.sizeFactor = 0.7, 0.7, 0.7
	killBar.holder, killBar.text, killBar.xpText = holder, text, xpText
	killBar.readyText, killBar.pendingText = readyText, pendingText
	killBar:SetScript("OnSizeChanged", function() UpdateKillBar() end)
	killBar:EnableMouse(true)
	-- Seen only under the mouse (user, 2026-11-29): else the game's own XP
	-- bar shows through (alpha 0 still takes the mouse); on hover ours with
	-- the table.
	killBar:SetAlpha(0)
	-- The table: only on a right-click (user, 2026-11-29), not on hover.
	-- The colour under the cursor is lit in the tooltip: follow the cursor,
	-- only while the mouse is on the bar and only when it moved (user,
	-- 2026-12-13: not every frame for nothing).
	local function Follow(self, elapsed)
		if not (tip and tip:IsShown()) then return end
		self.tipAt = (self.tipAt or 0) + elapsed
		if self.tipAt <= 0.15 then return end
		self.tipAt = 0
		local x, y = GetCursorPosition()
		if x == self.tipX and y == self.tipY then return end
		self.tipX, self.tipY = x, y
		StatsTooltip(self)
	end
	killBar:SetScript("OnEnter", function(self)
		self:SetAlpha(1)
		self.tipX, self.tipY = nil, nil
		self:SetScript("OnUpdate", Follow)
	end)
	killBar:SetScript("OnLeave", function(self)
		self:SetAlpha(0)
		self:SetScript("OnUpdate", nil)
		HideStatsTooltip()
	end)
	killBar:SetScript("OnMouseUp", function(_, button)
		if button == "LeftButton" then ToggleStats()
		elseif button == "RightButton" then
			if tip and tip:IsShown() then HideStatsTooltip() else killBar.tipAt = 0 StatsTooltip(killBar) end
		end
	end)
	killBar:Hide()
	PlaceKillBar()
	UpdateKillBar()
	-- No ticker to raise the buttons again: raising them is off (PlaceKillBar,
	-- 2026-11-28), so nothing is ever raised (user, 2026-12-13: a check every
	-- second for nothing).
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
local function UpdateTrackerXP() if ns.UpdateTrackerXP then return ns.UpdateTrackerXP() end end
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
-- Under Questie's "[14%]" in a mob tooltip: kills still needed at that drop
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
						local name = qdb and Try(qdb.QueryNPCSingle, npcID, "name")
						-- Only mobs whose kills are counted (quest mobs).
						local d = Key(name) and DropStats(Key(name))
						if d then d.items[itemID] = (d.items[itemID] or 0) + qty end
					end
				end
			end
		end
	end
end

-- Kills and XP on the right of the mob's name, not a line of their own
-- (user, 2026-12-14: the tooltip was empty on the right, the line apart).
local function PutRight(tooltip, text)
	local fs = tooltip.GetName and _G[(tooltip:GetName() or "") .. "TextRight1"]
	if not fs then tooltip:AddLine("   " .. text, 1, 1, 1) return end
	local old = fs:IsShown() and Plain(fs:GetText())
	if type(old) == "string" and old ~= "" then text = old .. "   " .. text end
	fs:SetText(text)
	fs:SetTextColor(1, 1, 1)
	fs:Show()
	tooltip:Show()
end

local function AddDropForecast(tooltip, data)
	if tooltip ~= GameTooltip or DB.noDropForecast then return end
	if IsInInstance and IsInInstance() then return end
	local guid = type(data) == "table" and Plain(data.guid)
	if type(guid) ~= "string" then return end
	local kind, _, _, _, _, npcId = strsplit("-", guid)
	npcId = tonumber(npcId)
	if (kind ~= "Creature" and kind ~= "Vehicle") or not npcId then return end
	local name, unit = tooltip:GetUnit()
	name, unit = Plain(name), Plain(unit)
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
			PutRight(tooltip, Num(allK) .. " |cff999999kills ·|r " .. Num(allX) .. " |cff999999XP|r")
		end
	end

	local tt, qdb = QModule("QuestieTooltips"), QModule("QuestieDB")
	local entries = tt and type(tt.lookupByKey) == "table" and tt.lookupByKey["m_" .. npcId]
	if type(entries) ~= "table" or not qdb or type(qdb.GetItemDroprate) ~= "function" then AllTime() return end

	local perKill = KillXPFor(name, unit)
	local own = Key(name) and type(DB.drops) == "table" and DB.drops[Key(name)]
	local lines, seen, doneShown = {}, {}, {}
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
			local rate = Try(qdb.GetItemDroprate, o.Id, npcId)
			rate = type(rate) == "table" and tonumber(rate[1])
			-- Our own count for this mob, once it has a kill: items looted from
			-- it / its kills while one of its quests was open. It replaces
			-- Questie's "[x%]" on the objective line; no drop yet = no forecast.
			if rate and type(own) == "table" and (own.kills or 0) > 0 then
				local got = type(own.items) == "table" and own.items[o.Id] or 0
				rate = got > 0 and (got / own.kills * 100) or nil
				local mine = ("[%d%% %d/%d]"):format(math.floor(got / own.kills * 100 + 0.5), got, own.kills)
				for i = 1, tooltip:NumLines() do
					local fs = _G["GameTooltipTextLeft" .. i]
					local t = fs and Plain(fs:GetText())
					if type(t) == "string" and o.Description and t:find(o.Description, 1, true)
						and t:find("%[[%d%.]+%%%]") then
						fs:SetText((t:gsub("%[[%d%.]+%%%]", (mine:gsub("%%", "%%%%")), 1)))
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
	-- the quest's kills so far: right of the name; the forecasts stay below
	local left = {}
	for _, l in ipairs(lines) do
		if l.total then
			local text = l.kills:gsub(",|r$", " ·|r") .. " " .. l.xp
			if l.finished then text = "|cff66ff66" .. text:gsub("|r", "|r|cff66ff66") .. "|r" end
			PutRight(tooltip, text)
		else
			left[#left + 1] = l
		end
	end
	if #left > 0 then
		-- A table: labels in one column, kills in the next, XP in the last,
		-- lined up by padding with spaces to the widest cell (measured in the
		-- tooltip's own font). A blank line keeps it apart from the count.
		local w1, w2 = 0, 0
		for _, l in ipairs(left) do
			w1 = math.max(w1, TextWidth(l.label))
			w2 = math.max(w2, TextWidth(l.kills))
		end
		tooltip:AddLine(" ")
		for _, l in ipairs(left) do
			local r, g, b = 1, 1, 1
			if l.finished then r, g, b = 0.4, 1, 0.4 end
			tooltip:AddLine("   |cff999999" .. PadTo(l.label, w1) .. "|r " .. PadTo(l.kills, w2) .. " " .. l.xp, r, g, b)
		end
	end
	if #lines == 0 then AllTime() end
end

-- After Questie's own tooltip hook, so the line lands under its "[x%]".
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

-- ------------------------------------------------------------ options
local RefreshSoon -- defined with the events below; the options call it

local function MakeOptions()
	if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
	local f = CreateFrame("Frame")
	local head = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	head:SetPoint("TOPLEFT", 16, -16)
	head:SetText("Quest Assistant")

	-- Other authors' addons this one needs, right under the heading (user: in
	-- plain sight, in words): each one's state and what it gives here.
	-- Checked on each opening.
	local needHead = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	needHead:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -12)
	needHead:SetText("This addon needs these addons to work:")
	local NEEDED = {
		{ "Questie", "map icons, quest mobs and XP, Quests for you, /way" },
		{ "QuestieDB", "Questie's quest data for this server" },
	}
	local needRows = {}
	for i, n in ipairs(NEEDED) do
		local y = -6 - (i - 1) * 18
		local name = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		name:SetPoint("TOPLEFT", needHead, "BOTTOMLEFT", 12, y)
		name:SetWidth(90)
		name:SetJustifyH("LEFT")
		name:SetText(n[1])
		local state = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		state:SetPoint("LEFT", name, "RIGHT", 4, 0)
		state:SetWidth(190)
		state:SetJustifyH("LEFT")
		local what = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		what:SetPoint("LEFT", state, "RIGHT", 4, 0)
		what:SetJustifyH("LEFT")
		what:SetTextColor(0.65, 0.65, 0.65)
		what:SetText(n[2])
		needRows[i] = { addon = n[1], state = state }
	end
	local function AddonState(name)
		local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
		if loaded and Try(loaded, name) then return "on" end
		local info = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
		local reason = info and select(5, Try(info, name))
		if reason == "MISSING" then return "missing" end
		return "off"
	end
	local function ShowNeeded()
		for _, r in ipairs(needRows) do
			local s = AddonState(r.addon)
			if s == "on" then
				r.state:SetText("installed and on")
				r.state:SetTextColor(0.3, 1, 0.3)
			elseif s == "missing" then
				r.state:SetText("not installed")
				r.state:SetTextColor(1, 0.3, 0.3)
			else
				r.state:SetText("installed, but turned off")
				r.state:SetTextColor(1, 0.3, 0.3)
			end
		end
	end

	-- The cards scroll under the fixed heading and addons list.
	local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", needHead, "BOTTOMLEFT", 0, -6 - #NEEDED * 18 - 12)
	scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -30, 10)
	local body = CreateFrame("Frame", nil, scroll)
	scroll:SetScrollChild(body)

	-- Cards, two in a row (user: bigger pictures): a picture from the game
	-- (Media/Options, built by tools/build_option_pics.py), a checkbox and a
	-- short name; the longer words in the tooltip. Off: the picture greys out.
	-- Cards that need another one (the tracker's XP column) grey out while it is off.
	local CW, GAP, COLS = 295, 10, 2
	local PH = math.floor((CW - 8) / 2)
	local CH = PH + 36
	local MEDIA = "Interface\\AddOns\\QuestAssistant\\Media\\Options\\"
	local cards = {}
	local function Refresh()
		for _, c in ipairs(cards) do
			local on = c.get() and true or false
			local parentOn = not c.parent or (c.parent.get() and true or false)
			c.check:SetChecked(on)
			c.check:SetEnabled(parentOn)
			c.pic:SetDesaturated(not (on and parentOn))
			c.pic:SetAlpha((on and parentOn) and 1 or 0.35)
			if parentOn then c.label:SetTextColor(1, 1, 1) else c.label:SetTextColor(0.5, 0.5, 0.5) end
		end
	end
	local function Border(card, r, g, b, a)
		if card.SetBackdropBorderColor then card:SetBackdropBorderColor(r, g, b, a) end
	end
	-- pic: a file in Media/Options, or { icon = path } while a card has no screenshot yet.
	local function Card(pic, name, tip, get, set, parent)
		local i = #cards
		local card = CreateFrame("Frame", nil, body, BackdropTemplateMixin and "BackdropTemplate" or nil)
		card:SetSize(CW, CH)
		card:SetPoint("TOPLEFT", (i % COLS) * (CW + GAP), -math.floor(i / COLS) * (CH + GAP))
		if card.SetBackdrop then
			card:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
				edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
			card:SetBackdropColor(0.05, 0.04, 0.03, 0.9)
		end
		Border(card, 0.6, 0.5, 0.3, 0.8)
		local t = card:CreateTexture(nil, "ARTWORK")
		if type(pic) == "table" then
			t:SetPoint("CENTER", card, "TOP", 0, -4 - PH / 2)
			t:SetSize(64, 64)
			t:SetTexture(pic.icon)
		else
			t:SetPoint("TOPLEFT", 4, -4)
			t:SetSize(CW - 8, PH)
			t:SetTexture(MEDIA .. pic)
		end
		local c = CreateFrame("CheckButton", nil, card, "UICheckButtonTemplate")
		c:SetSize(26, 26)
		c:SetPoint("BOTTOMLEFT", 4, 3)
		local l = card:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		l:SetPoint("LEFT", c, "RIGHT", 2, 0)
		l:SetPoint("RIGHT", card, "RIGHT", -6, 0)
		l:SetJustifyH("LEFT")
		l:SetText(name)
		local entry = { get = get, check = c, pic = t, label = l, parent = parent, name = name }
		c:SetScript("OnClick", function(self)
			set(self:GetChecked() and true or false)
			Refresh()
		end)
		-- The whole card is the switch, and tells what it does under the mouse.
		card:EnableMouse(true)
		card:SetScript("OnMouseUp", function() if c:IsEnabled() then c:Click() end end)
		local function Tip()
			Border(card, 1, 0.82, 0, 1)
			GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
			GameTooltip:AddLine(name)
			GameTooltip:AddLine(tip, 1, 1, 1, true)
			if parent and not parent.get() then GameTooltip:AddLine("Turn on \"" .. parent.name .. "\" first.", 1, 0.4, 0.4, true) end
			GameTooltip:Show()
		end
		local function Untip()
			Border(card, 0.6, 0.5, 0.3, 0.8)
			GameTooltip:Hide()
		end
		card:SetScript("OnEnter", Tip)
		card:SetScript("OnLeave", Untip)
		c:SetScript("OnEnter", Tip)
		c:SetScript("OnLeave", Untip)
		cards[#cards + 1] = entry
		return entry
	end

	-- The damage table (DB.personal.damage): its fights are still read while
	-- it is hidden, so it is up to date when shown again.
	Card("damage", "Damage table", "Damage of your last fight and of all time, yours and your pet's, by spell.",
		function() return DB.personal and DB.personal.damage end,
		function(v)
			if type(DB.personal) ~= "table" then DB.personal = {} end
			DB.personal.damage = v
			if ns.UpdateDamage then ns.UpdateDamage() end
		end)
	Card("killbar", "Kill XP bar", "XP bar with the part from kills, ready quests and quests in progress. Right-click it: the table.",
		function() return not DB.noBar end,
		function(v) DB.noBar = not v; PlaceKillBar(); UpdateKillBar() end)
	Card("tooltip", "Mob tooltips", "Hover a mob your quest needs: kills so far and kills left, with their XP.",
		function() return not DB.noDropForecast end,
		function(v) DB.noDropForecast = not v end)
	Card("order", "Quest order", "Tracker: quests not done first, lowest level on top; ready to turn in below, dimmed.",
		function() return not DB.noTrackerSort end,
		function(v) DB.noTrackerSort = not v; if v then RefreshSoon() end; UpdateTrackerXP() end)
	local xpCol = Card("xpcol", "XP on the tracker", "Tracker: the XP of every quest in a column, totals at the bottom.",
		function() return not DB.noTrackerXP end,
		function(v) DB.noTrackerXP = not v; UpdateTrackerXP() end)
	-- The user's experiment: the game's own tracker, ours only under the mouse.
	Card("hover", "Only under the mouse", "Tracker: the game's own until you point at it; then the XP column and totals.",
		function() return not DB.trackerAlways end,
		function(v) DB.trackerAlways = not v; UpdateTrackerXP() end, xpCol)
	-- The grip in the tracker's corner that sets its height (Tracker.lua).
	Card("grip", "Resize grip", "Tracker: a grip in its corner. Drag: height. Right-click: back to normal.",
		function() return not DB.noTrackerGrip end,
		function(v) DB.noTrackerGrip = not v; UpdateTrackerXP() end, xpCol)

	local rows = math.ceil(#cards / COLS)
	local reset = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
	reset:SetSize(120, 22)
	reset:SetPoint("TOPLEFT", 0, -rows * (CH + GAP) - 4)
	reset:SetText("Reset position")
	reset:SetScript("OnClick", function()
		DB.pos, DB.dmgPos = nil, nil
		if ns.PlaceDamage then ns.PlaceDamage() end
	end)
	-- The first-run tour again (Intro.lua); the Options window is closed first,
	-- since the tour lights parts of the screen behind it.
	local intro = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
	intro:SetSize(140, 22)
	intro:SetPoint("LEFT", reset, "RIGHT", 8, 0)
	intro:SetText("Show intro again")
	intro:SetScript("OnClick", function()
		if SettingsPanel and SettingsPanel:IsShown() then pcall(HideUIPanel, SettingsPanel) end
		C_Timer.After(0.2, function() if ns.StartIntro then ns.StartIntro() end end)
	end)
	-- The author's own button (user: not for other players): a screenshot of
	-- every tour step, for docs/tour. Shown only with the author's helper
	-- addon JohnDezzerDev, which is not in this addon's repository or release.
	local photos = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
	photos:SetSize(150, 22)
	photos:SetPoint("LEFT", intro, "RIGHT", 8, 0)
	photos:SetText("Screenshot the intro")
	photos:SetScript("OnClick", function()
		if SettingsPanel and SettingsPanel:IsShown() then pcall(HideUIPanel, SettingsPanel) end
		if ns.StartIntroPhotos then C_Timer.After(0.2, ns.StartIntroPhotos) end
	end)
	local function ShowDev()
		local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
		local dev = _G.JohnDezzerDev or (loaded and Try(loaded, "JohnDezzerDev"))
		-- Not on the tour's own settings screenshot (Intro.lua's photo run).
		photos:SetShown(dev and not ns.introPhotos and true or false)
	end
	body:SetSize(COLS * CW + (COLS - 1) * GAP, rows * (CH + GAP) + 34)

	ShowNeeded()
	Refresh()
	ShowDev()
	f:HookScript("OnShow", function() ShowNeeded(); Refresh(); ShowDev() end)
	-- Hidden until the Options window shows it: then OnShow runs on every opening
	-- (a frame made visible never got it, so checkboxes and On/Off stayed blank).
	f:Hide()

	local cat = Settings.RegisterCanvasLayoutCategory(f, "Quest Assistant")
	Settings.RegisterAddOnCategory(cat)
	ns.optionsCategory = cat   -- the intro opens this page
end

-- /exp: this addon's settings page (user, 2026-11-29); again: closed.
SLASH_QUESTKILLXPEXP1 = "/exp"
SlashCmdList.QUESTKILLXPEXP = function()
	local panel = _G.SettingsPanel
	if panel and panel:IsShown() then pcall(HideUIPanel, panel) return end
	local cat = ns.optionsCategory
	if cat and Settings and Settings.OpenToCategory then
		pcall(Settings.OpenToCategory, cat.GetID and cat:GetID() or cat)
	end
end

-- ------------------------------------------------------------ events
local pending
function RefreshSoon()
	if pending then return end
	pending = true
	C_Timer.After(0.3, function()
		pending = false
		Refresh()
		UpdatePanel()
		UpdateKillBar()   -- ready quests may have changed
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
	Refresh()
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
	if onQuest then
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
		-- Personal parts (the damage table, Ukrainian quest text): off on a new
		-- install and not in the settings. The install that existed on
		-- 2026-11-28 keeps them as they were.
		if type(DB.personal) ~= "table" then
			-- Also on for a new character on the owner's PC: his own local addons are there.
			local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
			local owner = loaded and (Try(loaded, "Spoken_Order") or Try(loaded, "LoreCard_ukUA"))
			local existing = next(DB.quests) ~= nil or DB.stats ~= nil or DB.damage ~= nil or owner and true or false
			DB.personal = { damage = existing and not DB.noDamage, ua = existing }
		end
		-- Each part on its own: one failing no longer takes the rest (the minimap icon)
		-- with it, and its error is printed in chat (Errors.lua).
		local function Step(name, f)
			local ok, err = pcall(f)
			if not ok and type(QuestAssistant_ReportError) == "function" then QuestAssistant_ReportError(name, err) end
		end
		-- The per-quest Kill XP list is gone (user: not needed); the damage
		-- table takes its place.
		Step("damage window", function() ns.MakeDamage() end)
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
		Step("options", MakeOptions)
		Step("minimap button", function() ns.MakeMinimapButton() end)
		Step("drop forecast", HookDropForecast)
		-- The arrow exists from login: it listens for the game's map pin.
		Step("arrow", function() ns.ShowArrow() end)
		lastXP, lastMax, lastLevel = PlayerXP()
		for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN",
			"QUEST_REMOVED", "CHAT_MSG_COMBAT_XP_GAIN", "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP",
			"QUEST_WATCH_LIST_CHANGED", "QUEST_WATCH_UPDATE", "UPDATE_EXHAUSTION",
			"PLAYER_REGEN_ENABLED", "UNIT_PET", "LOOT_OPENED" }) do
			pcall(self.RegisterEvent, self, e)
		end
		-- After a fight: read from the meter by Damage.lua (DamageFightOver),
		-- no timer between fights.
		-- The XP bar may not be laid out yet at login: look again.
		C_Timer.After(2, function() xpBar = nil; PlaceKillBar(); UpdateKillBar() end)
		C_Timer.After(10, function() if not xpBar then PlaceKillBar() UpdateKillBar() end end)
		C_Timer.After(3, RefreshSoon)
		-- The tracker's own changes: followed by Tracker.lua (no timer).
		-- Questie builds its data a few seconds after login.
		C_Timer.After(15, RefreshSoon)
	elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
		OnXP((...))
	elseif event == "LOOT_OPENED" then
		pcall(OnLoot)
	elseif event == "PLAYER_REGEN_ENABLED" then
		-- A fight is over: the ticker reads it from the meter.
		if ns.DamageFightOver then ns.DamageFightOver() end
		-- The tracker is not re-sorted in combat: catch up now.
		RefreshSoon()
	elseif event == "UNIT_PET" then
		if (...) == "player" and ns.UpdateDamage then ns.UpdateDamage() end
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
		RefreshSoon()
	else
		RefreshSoon()
		-- Questie adds a new quest's mobs a moment after the game does.
		if event == "QUEST_ACCEPTED" then C_Timer.After(3, RefreshSoon) end
	end
end)

-- ------------------------------------------------------------ shared
-- Helpers the other files of this addon use (they load after this one).
ns.Plain, ns.Num, ns.Try, ns.QModule = Plain, Num, Try, QModule
ns.StartHandDrag, ns.StopHandDrag = StartHandDrag, StopHandDrag
ns.log, ns.QuestRewardXP = log, QuestRewardXP
-- For the intro: the XP bar's tooltip shown (true) or hidden, as on hover.
ns.ShowBarTip = function(on)
	-- The bar is seen only under the mouse: shown for the tour's step too.
	if killBar then killBar:SetAlpha((on or killBar:IsMouseOver()) and 1 or 0) end
	if on then
		if killBar and killBar:IsVisible() then StatsTooltip(killBar) end
	else
		HideStatsTooltip()
	end
end

-- ------------------------------------------------------------ Questie's tracker off
-- The game's own tracker by default (user, 2026-12-04): Questie's "Enable
-- Tracker" turned off once per account, on our load, before Questie starts
-- its tracker (after login), so no reload is needed. Turned on again by hand
-- in Questie's options: left so (QuestAssistantGlobal.questieTrackerOff).
do
	local f = CreateFrame("Frame")
	f:RegisterEvent("ADDON_LOADED")
	f:SetScript("OnEvent", function(self, _, name)
		if name ~= "QuestAssistant" then return end
		self:UnregisterEvent("ADDON_LOADED")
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
	end)
end
