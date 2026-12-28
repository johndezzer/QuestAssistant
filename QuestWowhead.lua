-- Quest Wowhead: Ctrl-click a Questie icon (world map or minimap) and a
-- quest page opens, laid out like the game's quest log on parchment: title,
-- objectives (Questie's database), "Description" (the quest giver's words,
-- English, our copy in Data/QuestDescriptions.lua, made from Spoken's
-- SpokenQuestsText by tools/build_desc.py) and, at the bottom, the Wowhead
-- link already selected: Ctrl+C, then paste it in the browser.
-- The game does not let addons open a browser or fetch web pages.
-- Questie's own Ctrl-click only adds a TomTom waypoint (TomTom not installed).

-- Wowhead's own section for this server (Forever's custom quest IDs, e.g.
-- 97985, are not in the Classic one).
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()
local URL = "https://www.wowhead.com/forever/quest="
local WIDTH, HEIGHT = 400, 470
-- Text column inside the box; the width follows the game's quest log (CopyLogLook).
local PAD_L, PAD_R, PAD_T, PAD_B = 22, 22, 30, 66
local TEXT_W = WIDTH - PAD_L - PAD_R

-- Quest log colours on parchment.
local TITLE_R, TITLE_G, TITLE_B = 0, 0, 0
local BODY_R, BODY_G, BODY_B = 0.18, 0.12, 0.06

local box

local function QuestieDB()
	local L = _G.QuestieLoader
	return L and L._modules and L._modules.QuestieDB
end

local function Query(id, field)
	local qdb = QuestieDB()
	if qdb and type(qdb.QueryQuestSingle) == "function" then
		local ok, v = pcall(qdb.QueryQuestSingle, id, field)
		if ok then return v end
	end
end

local function QuestName(id)
	local name = Query(id, "name")
	if type(name) == "string" then return name end
	if C_QuestLog and C_QuestLog.GetTitleForQuestID then
		local ok, n = pcall(C_QuestLog.GetTitleForQuestID, id)
		if ok and type(n) == "string" then return n end
	end
end

-- The game's placeholders for this character: $N name, $C class, $R race,
-- $G male:female; and $B a line break.
local function Fill(text)
	local name = UnitName("player") or ""
	local class = UnitClass("player") or ""
	local race = UnitRace("player") or ""
	local female = UnitSex("player") == 3
	text = text:gsub("%$[Gg]%s*([^:;]*):([^;]*);", function(m, f) return female and f or m end)
	text = text:gsub("%$[Bb]", "\n")
	text = text:gsub("%$[Nn]", name):gsub("%$[Cc]", class:lower()):gsub("%$[Rr]", race)
	return text
end

local function Description(id)
	-- Our own copy (Data/QuestDescriptions.lua): no other addon needed.
	local own = type(ns.questDesc) == "table" and ns.questDesc[id]
	if type(own) == "string" and own ~= "" then return Fill(own) end
	local texts = type(_G.SpokenQuestsText) == "table" and _G.SpokenQuestsText[id]
	local accept = type(texts) == "table" and texts.accept
	if type(accept) == "string" and accept ~= "" then return Fill(accept) end
end

local function Objectives(id)
	local objectives = Query(id, "objectivesText")
	if type(objectives) ~= "table" then return end
	local lines = {}
	for _, line in ipairs(objectives) do
		if type(line) == "string" and line ~= "" then lines[#lines + 1] = Fill(line) end
	end
	if #lines > 0 then return table.concat(lines, "\n") end
end

-- ------------------------------------------------------------ rewards
-- XP: Questie's table (any quest, scaled to the character's level).
-- Items and money: the game tells them only for quests in the log.
local function Number(n)
	n = math.floor(tonumber(n) or 0)
	if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
	return tostring(n)
end

local function RewardXP(id, inLog)
	-- The game's own number first once the quest is in the log: Forever's quest XP differs from
	-- Questie's classic table (Tiara of the Deep: game 12,100, Questie 6,050).
	if inLog and GetQuestLogRewardXP and C_QuestLog and C_QuestLog.SetSelectedQuest then
		local ok, xp = pcall(GetQuestLogRewardXP, id)
		xp = ok and tonumber(xp)
		if xp and xp > 0 then return xp end
	end
	local L = _G.QuestieLoader
	local qxp = L and L._modules and L._modules.QuestXP
	if qxp and type(qxp.GetQuestLogRewardXP) == "function" then
		local ok, xp = pcall(qxp.GetQuestLogRewardXP, qxp, id, false)
		if ok and tonumber(xp) and xp > 0 then return xp end
	end
end

local function LogIndex(id)
	if not (GetNumQuestLogEntries and GetQuestLogTitle) then return end
	local ok, n = pcall(GetNumQuestLogEntries)
	for i = 1, (ok and tonumber(n) or 0) do
		local ok2, _, _, _, isHeader, _, _, _, questID = pcall(GetQuestLogTitle, i)
		if ok2 and not isHeader and questID == id then return i end
	end
end

local function ItemLine(name, texture, count)
	if type(name) ~= "string" or name == "" then return nil end
	local icon = texture and ("|T" .. texture .. ":18:18:0:0|t ") or ""
	local n = tonumber(count)
	return icon .. name .. ((n and n > 1) and (" x" .. n) or "")
end

-- The quest log's reward lists, read with the quest selected (the old
-- selection is put back).
local function InLog(id)
	if C_QuestLog and C_QuestLog.IsOnQuest then
		local ok, on = pcall(C_QuestLog.IsOnQuest, id)
		if ok then return on and true or false end
	end
	return LogIndex(id) ~= nil
end

-- Forever's client selects by quest ID (C_QuestLog.SetSelectedQuest) and has no
-- SelectQuestLogEntry; older clients select by log line. The quest ID is passed to the
-- reward calls too (newer clients take it, older ones ignore it).
local function LogRewards(id)
	if not InLog(id) then return end
	local restore
	if C_QuestLog and C_QuestLog.SetSelectedQuest then
		local old = C_QuestLog.GetSelectedQuest and select(2, pcall(C_QuestLog.GetSelectedQuest))
		pcall(C_QuestLog.SetSelectedQuest, id)
		restore = function() if tonumber(old) and old > 0 then pcall(C_QuestLog.SetSelectedQuest, old) end end
	elseif SelectQuestLogEntry then
		local index = LogIndex(id)
		if not index then return end
		local old = GetQuestLogSelection and GetQuestLogSelection()
		pcall(SelectQuestLogEntry, index)
		restore = function() if old and old > 0 then pcall(SelectQuestLogEntry, old) end end
	else
		return
	end
	local choices, fixed, money = {}, {}, 0
	local ok, n = pcall(GetNumQuestLogChoices, id)
	for i = 1, (ok and tonumber(n) or 0) do
		local ok2, name, texture, count = pcall(GetQuestLogChoiceInfo, i)
		local line = ok2 and ItemLine(name, texture, count)
		if line then choices[#choices + 1] = line end
	end
	ok, n = pcall(GetNumQuestLogRewards, id)
	for i = 1, (ok and tonumber(n) or 0) do
		local ok2, name, texture, count = pcall(GetQuestLogRewardInfo, i)
		local line = ok2 and ItemLine(name, texture, count)
		if line then fixed[#fixed + 1] = line end
	end
	if GetQuestLogRewardMoney then
		local ok2, m = pcall(GetQuestLogRewardMoney, id)
		money = ok2 and tonumber(m) or 0
	end
	-- The giver's words as the log shows them (used when Spoken has no text for the quest).
	local desc
	if GetQuestLogQuestText then
		local ok3, d = pcall(GetQuestLogQuestText, id)
		if ok3 and type(d) == "string" and d ~= "" then desc = d end
	end
	restore()
	return choices, fixed, money, desc
end

-- The reward numbers in one column (user, 2026-12-12), right-aligned (user,
-- 2026-12-13): each "label:\001number" padded with a clear texture to the
-- widest label plus the widest number, measured in the text's font.
local BLANK = "Interface\\AddOns\\QuestAssistant\\Media\\Blank"
local measure
local function AlignRewards(fs, text)
	if not text:find("\001", 1, true) then return text end
	measure = measure or fs:GetParent():CreateFontString(nil, "BACKGROUND")
	measure:Hide()
	local file, size, flags = fs:GetFont()
	if not file then return (text:gsub("\001", " ")) end
	measure:SetFont(file, size, flags or "")
	local function W(t)
		measure:SetText(t)
		return measure:GetStringWidth() or 0
	end
	local widest, widestNum = 0, 0
	for label, num in text:gmatch("([^\n]-)\001([^\n]*)") do
		widest = math.max(widest, W(label))
		widestNum = math.max(widestNum, W(num))
	end
	local space = W("  ")
	return (text:gsub("([^\n]-)\001([^\n]*)", function(label, num)
		local pad = math.floor(widest - W(label) + space + widestNum - W(num) + 0.5)
		return label .. "|T" .. BLANK .. ":1:" .. math.max(1, pad) .. "|t" .. num
	end))
end

local function Rewards(id)
	local lines = {}
	local choices, fixed, money, logDesc = LogRewards(id)
	if choices and #choices > 0 then
		lines[#lines + 1] = (_G.REWARD_CHOICES or "You will be able to choose one of these rewards:")
		for _, l in ipairs(choices) do lines[#lines + 1] = "   " .. l end
	end
	local also = {}
	for _, l in ipairs(fixed or {}) do also[#also + 1] = "   " .. l end
	local xp = RewardXP(id, choices ~= nil)
	-- All in the page's ink, no blue (user, 2026-12-13).
	-- "\001": where AlignRewards lines the numbers up in one column.
	if xp then also[#also + 1] = "   Experience:\001" .. Number(xp) end
	if money and money > 0 then
		-- Gold / silver / copper with coin icons, as the log shows it (not a raw copper sum).
		local coins = (GetMoneyString and GetMoneyString(money)) or (GetCoinTextureString and GetCoinTextureString(money))
		if not coins or coins == "" then
			local parts = {}
			local g, s, c = math.floor(money / 10000), math.floor(money / 100) % 100, money % 100
			if g > 0 then parts[#parts + 1] = g .. "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t" end
			if s > 0 then parts[#parts + 1] = s .. "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t" end
			if c > 0 then parts[#parts + 1] = c .. "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t" end
			coins = table.concat(parts, " ")
		end
		also[#also + 1] = "   " .. coins
	end
	if #also > 0 then
		local head = (#lines > 0) and (_G.REWARD_ITEMS or "You will also receive:")
			or (_G.REWARD_ITEMS_ONLY or "You will receive:")
		lines[#lines + 1] = head
		for _, l in ipairs(also) do lines[#lines + 1] = l end
	end
	-- No note about items and money for quests not in the log (user: the
	-- rewards are already shown; the note only took room).
	return table.concat(lines, "\n"), logDesc
end

-- ------------------------------------------------------------ status, where
-- Under the title: where the quest stands for this character (user,
-- 2026-12-12): in the log, ready, available, or what it still needs.
local INK_GOOD, INK_LOG, INK_NO, INK_GREY = { 0.05, 0.38, 0.05 }, { 0.08, 0.18, 0.5 }, { 0.55, 0.08, 0.03 }, { 0.3, 0.27, 0.22 }
local Where   -- below
local function Status(id)
	if InLog(id) then
		local info = ns.log and ns.log[id]
		if info and info.complete then return "Ready to turn in", INK_GOOD end
		return "In your quest log", INK_LOG
	end
	if ns.QuestDone and ns.QuestDone(id) then return "Completed", INK_GREY end
	local qdb = QuestieDB()
	if not (qdb and qdb.IsDoableVerbose) then return end
	local ok, text, _, state = pcall(qdb.IsDoableVerbose, id, true, true)
	if not ok then return end
	local S = qdb.DoableStates or {}
	if state == (S.AVAILABLE or 0) then return "Available", INK_GOOD end
	-- "Missing Requirement:", as the list's group is called, and a line with a cross for each thing still missing
	-- (user, 2026-12-12: simpler than "Not yet: ... Finish first: ...").
	-- A quest there: a click opens its page; under it who gives it and where
	-- (user, 2026-12-28). All in the word's red, to stand apart (user, 2026-12-28).
	local X = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:0|t "
	local lines = {}
	local function Line(t) lines[#lines + 1] = { text = X .. t, ink = INK_NO } end
	local okN, needs = pcall(ns.QuestNeeds or function() return {} end, id)
	for _, n in ipairs(okN and needs or {}) do
		if n.quests then
			for i, q in ipairs(n.quests) do
				local lvl = tonumber(Query(q, "questLevel"))
				-- one of a few will do: "or" before the others
				lines[#lines + 1] = { quest = q, ink = INK_NO, gap = #lines > 0 and 5 or nil, text = X .. ((n.oneOf and i > 1) and "or " or "")
					.. ((lvl and lvl > 0) and ("[" .. lvl .. "] ") or "") .. (QuestName(q) or ("Quest " .. q)) }
				local okW, where = pcall(Where, q, true)
				local w = okW and where[1]
				if w then
					local plain = w.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
					lines[#lines + 1] = { text = plain, way = w.way, ink = INK_NO }
				end
			end
			if (n.more or 0) > 0 then Line((n.oneOf and "or %d more" or "%d more"):format(n.more)) end
		else
			for _, it in ipairs(n.items or { n.text }) do Line(it) end
		end
	end
	if #lines == 0 and type(text) == "string" and text ~= "" then Line(text) end
	if #lines == 0 then return end
	return "Missing Requirement:", INK_NO, lines
end

local function Mod(name) return ns.QModule and ns.QModule(name) end

-- The place to name for an NPC or object: in the zone you are in, its spawn
-- nearest to you; else the zone with most of its spawns, its first one.
-- { area, map, x, y } (no x, y: inside an instance).
local function Spot(spawns)
	if type(spawns) ~= "table" then return end
	local zdb = Mod("ZoneDB")
	local function UiMap(area)
		if not (zdb and zdb.GetUiMapIdByAreaId) then return end
		local m = ns.Try(zdb.GetUiMapIdByAreaId, zdb, area)
		if not m and zdb.GetParentZoneId then
			m = ns.Try(zdb.GetUiMapIdByAreaId, zdb, ns.Try(zdb.GetParentZoneId, zdb, area) or area)
		end
		return m
	end
	local here = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	local px, py
	if here and C_Map.GetPlayerMapPosition then
		local pos = ns.Try(C_Map.GetPlayerMapPosition, here, "player")
		if pos then
			px, py = pos:GetXY()
			if px then px, py = px * 100, py * 100 end
		end
	end
	local near, nearD, most, mostN
	for area, points in pairs(spawns) do
		if type(area) == "number" and type(points) == "table" then
			local map = UiMap(area)
			local first
			for _, pt in ipairs(points) do
				if type(pt) == "table" and type(pt[1]) == "number" and pt[1] >= 0 and type(pt[2]) == "number" then
					first = first or pt
					if px and map and map == here then
						local d = (pt[1] - px) ^ 2 + (pt[2] - py) ^ 2
						if not nearD or d < nearD then near, nearD = { area = area, map = map, x = pt[1], y = pt[2] }, d end
					end
				end
			end
			if not mostN or #points > mostN then
				mostN = #points
				most = { area = area, map = map, x = first and first[1], y = first and first[2] }
			end
		end
	end
	return near or most
end

local function AreaName(area)
	local name = C_Map and C_Map.GetAreaInfo and ns.Try(C_Map.GetAreaInfo, area)
	return type(name) == "string" and name or ""
end

-- Who gives the quest, for its line in a list (QuestChain.lua; user, 2026-12-28):
-- { name, zone, map, x, y }, two of a kind at most. An item that starts it: who
-- drops it, when that is one or two, is where.
function ns.QuestGivers(id)
	local qdb = QuestieDB()
	local by = qdb and Query(id, "startedBy")
	local out = {}
	if type(by) ~= "table" then return out end
	local function Add(query, eid, item)
		local name = query and ns.Try(query, eid, "name")
		if type(name) ~= "string" then return end
		local sp = Spot(ns.Try(query, eid, "spawns")) or {}
		out[#out + 1] = { name = item and (item .. " (" .. name .. ")") or name, zone = sp.area and AreaName(sp.area) or "",
			map = sp.map, x = sp.x, y = sp.y }
		return true
	end
	for i, query in ipairs({ qdb.QueryNPCSingle or false, qdb.QueryObjectSingle or false }) do
		local n = 0
		for _, eid in pairs(type(by[i]) == "table" and by[i] or {}) do
			if n < 2 and Add(query, eid) then n = n + 1 end
		end
	end
	for _, item in pairs(type(by[3]) == "table" and by[3] or {}) do
		local query = qdb.QueryItemSingle
		local name = query and ns.Try(query, item, "name")
		if type(name) == "string" then
			local drops, some = ns.Try(query, item, "npcDrops"), false
			if type(drops) == "table" and #drops <= 2 then
				for _, npc in ipairs(drops) do some = Add(qdb.QueryNPCSingle, npc, name) or some end
			end
			if not some then out[#out + 1] = { name = name, zone = "Item" } end
		end
	end
	return out
end

-- Who gives the quest and who takes it in, as lines for the page: { text,
-- way = { map, x, y, note } }, and the other quests there: { text, quest }.
-- takeOnly: just who gives it.
local STAR = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:0|t"
function Where(id, takeOnly)
	local qdb = QuestieDB()
	if not qdb then return {} end
	local lines = {}
	local function Entity(kind, eid)
		local q = kind == "npc" and qdb.QueryNPCSingle or qdb.QueryObjectSingle
		if not q then return end
		local name = ns.Try(q, eid, "name")
		if type(name) ~= "string" then return end
		return { kind = kind, id = eid, name = name, spot = Spot(ns.Try(q, eid, "spawns")),
			starts = ns.Try(q, eid, "questStarts"), ends = ns.Try(q, eid, "questEnds") }
	end
	local by, fin = Query(id, "startedBy"), not takeOnly and Query(id, "finishedBy")
	local people, order = {}, {}
	local function Add(kind, eid, role)
		local key = kind .. eid
		if not people[key] then
			local e = Entity(kind, eid)
			if not e then return end
			people[key] = e
			order[#order + 1] = e
		end
		people[key][role] = true
	end
	for i, kind in ipairs({ "npc", "object" }) do
		local n = 0
		for _, eid in pairs(type(by) == "table" and type(by[i]) == "table" and by[i] or {}) do
			n = n + 1
			if n <= 2 then Add(kind, eid, "gives") end
		end
		n = 0
		for _, eid in pairs(type(fin) == "table" and type(fin[i]) == "table" and fin[i] or {}) do
			n = n + 1
			if n <= 2 then Add(kind, eid, "takes") end
		end
	end
	-- An item that starts the quest: its name, no place.
	for _, item in pairs(type(by) == "table" and type(by[3]) == "table" and by[3] or {}) do
		local name = qdb.QueryItemSingle and ns.Try(qdb.QueryItemSingle, item, "name")
		if type(name) == "string" then lines[#lines + 1] = { text = "Started by an item: |cff000000" .. name .. "|r" } end
	end
	local others = {}
	for _, e in ipairs(order) do
		local role = (e.gives and e.takes) and "Take and turn in" or e.gives and "Take" or "Turn in"
		local where = ""
		local sp = e.spot
		if sp then
			-- No coordinates: a click puts the star and the arrow there (user,
			-- 2026-12-12: "why show them then?").
			where = " - " .. AreaName(sp.area)
		end
		local line = { text = role .. ": |cff000000" .. e.name .. "|r|cff5a4a38" .. where .. "|r" }
		if sp and sp.x and sp.map and ns.AddWayAt then
			line.text = line.text .. "  " .. STAR
			line.way = { sp.map, sp.x, sp.y, e.name }
		end
		lines[#lines + 1] = line
		-- The other quests there: those you can take, those in your log to hand in.
		local S = qdb.DoableStates or {}
		for _, q in pairs(not takeOnly and e.gives and type(e.starts) == "table" and e.starts or {}) do
			if q ~= id and not others[q] and qdb.IsDoableVerbose then
				local ok, _, _, state = pcall(qdb.IsDoableVerbose, q, true, true)
				if ok and state == (S.AVAILABLE or 0) then others[q] = "take" end
			end
		end
		for _, q in pairs(e.takes and type(e.ends) == "table" and e.ends or {}) do
			if q ~= id and not others[q] and InLog(q) then others[q] = "hand" end
		end
	end
	for _, what in ipairs({ { "take", "Also to take there:" }, { "hand", "Also turned in there:" } }) do
		local list = {}
		for q, k in pairs(others) do
			if k == what[1] then list[#list + 1] = q end
		end
		table.sort(list, function(a, b)
			local la, lb = tonumber(Query(a, "questLevel")) or 0, tonumber(Query(b, "questLevel")) or 0
			if la ~= lb then return la < lb end
			return a < b
		end)
		if #list > 0 then
			lines[#lines + 1] = { text = "|cff5a4a38" .. what[2] .. "|r", gap = 4 }
			for i = 1, math.min(5, #list) do
				local q = list[i]
				local lvl = tonumber(Query(q, "questLevel"))
				lines[#lines + 1] = { text = "   " .. ((lvl and lvl > 0) and ("[" .. lvl .. "] ") or "") .. (QuestName(q) or ("Quest " .. q)),
					quest = q }
			end
			if #list > 5 then lines[#lines + 1] = { text = ("   |cff5a4a38and %d more|r"):format(#list - 5) } end
		end
	end
	return lines
end

local function Font(parent, template, r, g, b)
	local fs = parent:CreateFontString(nil, "OVERLAY", template)
	fs:SetWidth(TEXT_W)
	fs:SetJustifyH("LEFT")
	fs:SetJustifyV("TOP")
	fs:SetTextColor(r, g, b)
	fs:SetShadowColor(0, 0, 0, 0)
	return fs
end

local function MakeBox()
	box = CreateFrame("Frame", "QuestWowheadBox", UIParent)
	box:SetSize(WIDTH, HEIGHT)
	box:SetPoint("TOP", UIParent, "TOP", 0, -120)
	box:SetFrameStrata("FULLSCREEN_DIALOG")
	box:SetToplevel(true)
	box:EnableMouse(true)
	box:SetMovable(true)
	box:SetClampedToScreen(true)
	box:RegisterForDrag("LeftButton")
	box:SetScript("OnDragStart", box.StartMoving)
	box:SetScript("OnDragStop", box.StopMovingOrSizing)
	ns.Box(box)   -- Look.lua; the paper inside it
	local parchment = box:CreateTexture(nil, "BACKGROUND")
	parchment:SetPoint("TOPLEFT", 6, -6)
	parchment:SetPoint("BOTTOMRIGHT", -6, 6)
	parchment:SetTexture("Interface\\QuestFrame\\QuestBG")
	-- The paper fills only the top-left part of the file (about 58% x 65%,
	-- measured on the in-game screenshot): stretch just that part.
	parchment:SetTexCoord(0, 0.575, 0, 0.645)
	box.parchment = parchment

	ns.Close(box, 22, -9, -9)

	-- The page: no scroll, the box grows to fit the text (Layout).
	local content = CreateFrame("Frame", nil, box)
	content:SetPoint("TOPLEFT", PAD_L, -PAD_T)
	content:SetSize(TEXT_W, 10)

	box.title = Font(content, "QuestTitleFont", TITLE_R, TITLE_G, TITLE_B)
	box.status = Font(content, "QuestFont", BODY_R, BODY_G, BODY_B)
	box.backLines, box.needLines = {}, {}   -- the quest this one was opened from; what is required
	box.whereHeader = Font(content, "QuestTitleFont", TITLE_R, TITLE_G, TITLE_B)
	box.whereHeader:SetText("Where")
	box.whereLines = {}
	box.objectives = Font(content, "QuestFont", BODY_R, BODY_G, BODY_B)
	box.descHeader = Font(content, "QuestTitleFont", TITLE_R, TITLE_G, TITLE_B)
	box.descHeader:SetText(_G.QUEST_DESCRIPTION or "Description")
	box.desc = Font(content, "QuestFont", BODY_R, BODY_G, BODY_B)
	box.rewardsHeader = Font(content, "QuestTitleFont", TITLE_R, TITLE_G, TITLE_B)
	box.rewardsHeader:SetText(_G.QUEST_REWARDS or "Rewards")
	box.rewards = Font(content, "QuestFont", BODY_R, BODY_G, BODY_B)
	box.rewards:SetSpacing(3)
	box.content = content

	local hint = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	hint:SetPoint("BOTTOMLEFT", 22, 44)
	hint:SetTextColor(BODY_R, BODY_G, BODY_B)
	hint:SetShadowColor(0, 0, 0, 0)
	hint:SetText("Wowhead  (Ctrl+C)")

	local edit = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
	edit:SetPoint("BOTTOMLEFT", 27, 18)
	edit:SetPoint("BOTTOMRIGHT", -22, 18)
	edit:SetHeight(20)
	ns.Field(edit)
	edit:SetAutoFocus(false)
	edit:SetScript("OnEscapePressed", function() box:Hide() end)
	edit:SetScript("OnEnterPressed", function() box:Hide() end)
	-- Typing would change the link: put it back.
	edit:SetScript("OnTextChanged", function(self, user)
		if user and box.url and self:GetText() ~= box.url then
			self:SetText(box.url)
			self:HighlightText()
		end
	end)
	edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
	edit:SetScript("OnMouseUp", function(self) self:HighlightText() end)
	edit:SetScript("OnKeyUp", function(self, key)
		if key == "C" and IsControlKeyDown() then
			UIErrorsFrame:AddMessage("Link copied", 0.4, 1, 0.4)
		end
	end)
	box.edit = edit

	box:SetScript("OnHide", function() edit:ClearFocus() end)
	tinsert(UISpecialFrames, "QuestWowheadBox")
	box:Hide()
end

-- A line of "Where" or "Required", or the way back on top: a button when it
-- does something (a place: a /way mark there; a quest: its page), plain text
-- otherwise.
local function WhereLine(pool, i)
	local b = pool[i]
	if b then return b end
	b = CreateFrame("Button", nil, box.content)
	b.text = Font(b, "QuestFont", BODY_R, BODY_G, BODY_B)
	b.text:SetPoint("TOPLEFT")
	ns.Hover(b)
	b:SetScript("OnClick", function(self)
		if self.way and ns.AddWayAt then
			-- The star, the arrow, and the map on that zone with the star on
			-- it (user, 2026-12-12: as Questie's "Show Map"). The page steps
			-- aside for the map and opens again when it closes.
			if ns.AddWayAt(self.way[1], self.way[2], self.way[3], self.way[4]) and ns.ShowMapAt then
				local id, a, w, trail = box.questId, box.placeBy, box.placeWhere, box.trail
				box:Hide()
				ns.ShowMapAt(self.way[1], function()
					if id and _G.QuestKillXP_ShowQuest then
						_G.QuestKillXP_ShowQuest(id, (a and a:IsVisible()) and a or nil, w, trail)
					end
				end)
			end
		elseif self.quest and _G.QuestKillXP_ShowQuest then
			-- The quests gone through, for the way back; one of them again
			-- (the way back itself): from there on they go.
			local trail = {}
			for _, q in ipairs(box.trail or {}) do
				if q == self.quest then break end
				trail[#trail + 1] = q
			end
			if #trail == #(box.trail or {}) and box.questId ~= self.quest then trail[#trail + 1] = box.questId end
			_G.QuestKillXP_ShowQuest(self.quest, nil, nil, trail)
		end
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if self.way then
			GameTooltip:AddLine("Click: the map of this zone with a star here,", 1, 1, 1)
			GameTooltip:AddLine("and the arrow with the distance to it (/way)", 1, 1, 1)
			GameTooltip:AddLine("One star at a time: another line moves it,", 0.6, 0.6, 0.6)
			GameTooltip:AddLine("this line again removes it", 0.6, 0.6, 0.6)
		else
			GameTooltip:AddLine(self.back and "Click: back to this quest" or "Click: open this quest", 1, 1, 1)
		end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	pool[i] = b
	return b
end

local function FillLines(pool, lines)
	local file, size, flags = box.desc:GetFont()
	for i, l in ipairs(lines) do
		local b = WhereLine(pool, i)
		if file then pcall(b.text.SetFont, b.text, file, size, flags or "") end
		b.text:SetText(l.text)
		local ink = l.ink
		b.text:SetTextColor(ink and ink[1] or BODY_R, ink and ink[2] or BODY_G, ink and ink[3] or BODY_B)
		b.way, b.quest, b.gap, b.back = l.way, l.quest, l.gap, l.back
		b:EnableMouse((l.way or l.quest) and true or false)
		b:Show()
	end
	for i = #lines + 1, #pool do pool[i]:Hide() end
end

-- Look of the game's own quest log, read from its parts (nothing hardcoded):
-- font file, size and ink of each text, and the paper behind the details.
local function Like(fs, src, withColor)
	if not (fs and src and src.GetFont) then return end
	local ok, file, size, flags = pcall(src.GetFont, src)
	-- Size as given: scaling it by the map's scale made everything huge (in game).
	if ok and file and tonumber(size) and size > 0 then pcall(fs.SetFont, fs, file, size, flags or "") end
	if withColor and src.GetTextColor then
		local r, g, b = src:GetTextColor()
		-- White means the log has not drawn a quest yet (or it is the light text on the
		-- dark rewards band): unreadable on paper, so keep ours.
		if r and (r + g + b) < 1.5 then
			fs:SetTextColor(r, g, b)
			-- The log's headings look bold from their shadow: take it too.
			if src.GetShadowColor and src.GetShadowOffset then
				local sr, sg, sb, sa = src:GetShadowColor()
				local sx, sy = src:GetShadowOffset()
				if sr then fs:SetShadowColor(sr, sg, sb, sa or 1) end
				if sx then fs:SetShadowOffset(sx, sy) end
			end
		end
	end
end

local function BiggestTexture(frame, depth)
	local best, bestArea
	local function Scan(f, d)
		if not (f and f.GetRegions) then return end
		for _, r in ipairs({ f:GetRegions() }) do
			if r.GetObjectType and r:GetObjectType() == "Texture" and r:GetDrawLayer() == "BACKGROUND" then
				local a = (r:GetWidth() or 0) * (r:GetHeight() or 0)
				local tex = (r.GetAtlas and r:GetAtlas()) or r:GetTexture()
				if tex and a > (bestArea or 0) then best, bestArea = r, a end
			end
		end
		if d > 0 and f.GetChildren then
			for _, c in ipairs({ f:GetChildren() }) do Scan(c, d - 1) end
		end
	end
	Scan(frame, depth)
	return best
end

-- The "Description" heading the map's quest log really shows (its title uses the
-- same font): found by its text, since this client's log is not the QuestInfo one.
local function ShownHeading(frame, text, depth)
	if not (frame and frame.GetRegions) then return end
	for _, r in ipairs({ frame:GetRegions() }) do
		if r.GetObjectType and r:GetObjectType() == "FontString" and r:GetText() == text then return r end
	end
	if depth > 0 and frame.GetChildren then
		for _, c in ipairs({ frame:GetChildren() }) do
			local found = ShownHeading(c, text, depth - 1)
			if found then return found end
		end
	end
end

local function CopyLogLook()
	local rf = _G.QuestInfoRewardsFrame
	local dt = _G.QuestInfoDescriptionText
	local w = dt and dt.GetWidth and tonumber(dt:GetWidth())
	if w and w > 150 then box.textW = w end
	local details = _G.QuestMapFrame and _G.QuestMapFrame.DetailsFrame
	if details and not box.headSrc then
		box.headSrc = ShownHeading(details, _G.QUEST_DESCRIPTION or "Description", 8)
	end
	local head = box.headSrc or _G.QuestInfoDescriptionHeader
	Like(box.title, box.headSrc or _G.QuestInfoTitleHeader, true)
	Like(box.objectives, _G.QuestInfoObjectivesText, true)
	Like(box.status, _G.QuestInfoObjectivesText)
	Like(box.whereHeader, head, true)
	Like(box.descHeader, head, true)
	Like(box.desc, _G.QuestInfoDescriptionText, true)
	-- The log's "Rewards" is light text on a dark band: its font, but our paper's ink.
	Like(box.rewardsHeader, head, true)
	Like(box.rewards, (rf and rf.ItemReceiveText) or _G.QuestInfoItemReceiveText or _G.QuestInfoDescriptionText)
	if box.paperCopied then return end
	local src = details and BiggestTexture(details, 2)
	if not src then return end
	local atlas = src.GetAtlas and src:GetAtlas()
	if atlas then
		box.parchment:SetTexCoord(0, 1, 0, 1)
		box.parchment:SetAtlas(atlas)
	else
		box.parchment:SetTexture(src:GetTexture())
		box.parchment:SetTexCoord(src:GetTexCoord())
	end
	box.paperCopied = true
end

-- Title, objectives, "Description", description: one under the other.
local function Layout()
	local y = 0
	local w = box.textW or TEXT_W
	box.content:SetWidth(w)
	box:SetWidth(w + PAD_L + PAD_R)
	local function Place(fs, gap)
		if not fs:IsShown() then return end
		fs:SetWidth(w)
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", box.content, "TOPLEFT", 0, -y)
		y = y + fs:GetStringHeight() + (gap or 0)
	end
	-- A block of lines, and the room under it.
	local function Lines(pool, gap)
		local any
		for _, b in ipairs(pool) do
			if b:IsShown() then
				any = true
				y = y + (b.gap or 0)
				b.text:SetWidth(w)
				local h = math.max(1, b.text:GetStringHeight())
				b:SetSize(w, h)
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", box.content, "TOPLEFT", 0, -y)
				y = y + h + 2
			end
		end
		if any then y = y + gap end
	end
	Lines(box.backLines, 6)
	Place(box.title, 4)
	Place(box.status, (box.needLines[1] and box.needLines[1]:IsShown()) and 2 or 10)
	Lines(box.needLines, 18)
	Place(box.objectives, 16)
	Place(box.whereHeader, 6)
	Lines(box.whereLines, 14)
	Place(box.descHeader, 8)
	Place(box.desc, 16)
	Place(box.rewardsHeader, 8)
	Place(box.rewards, 4)
	box.content:SetHeight(math.max(10, y))
	-- Exactly as tall as the text (never taller than the screen).
	box:SetHeight(math.min(y + PAD_T + PAD_B, UIParent:GetHeight() * UIParent:GetEffectiveScale() / box:GetEffectiveScale() - 20))
end

-- Opened from one of our lists (user, 2026-12-08): beside the list it came
-- from ("right": the zone's quest list, the second level; under it when
-- that list is short) or under it
-- ("below": the chain panel, the third). Put where the list is now, and
-- held to the window the lists hang from (Root), so it goes along when that
-- is dragged (user, 2026-12-08); not to the list itself: the chain panel
-- goes and moves with the mouse.
local function Root(f)
	for _ = 1, 10 do
		local parent = f:GetParent()
		if parent and parent ~= UIParent then
			f = parent
		else
			-- A frame of UIParent's hung on another (the chain panel on the
			-- list): follow what it hangs on.
			local _, rel = f:GetPoint(1)
			if rel and rel ~= UIParent and rel ~= f then f = rel else break end
		end
	end
	return f
end

local function PlaceBy(anchor, where)
	local l, r, t, b = anchor:GetLeft(), anchor:GetRight(), anchor:GetTop(), anchor:GetBottom()
	if not (l and r and t and b) then return end
	local k = anchor:GetEffectiveScale() / box:GetEffectiveScale()
	local root = Root(anchor)
	-- The zone's quest list at most half as tall as the table it hangs from
	-- (user, 2026-12-08): under the list, in the room beside the table.
	if where == "right" and root ~= anchor and root ~= UIParent then
		local h, rh = anchor:GetHeight(), root:GetHeight()
		if h and rh and rh > 0 and h * anchor:GetEffectiveScale() <= rh * root:GetEffectiveScale() / 2 then
			where = "below"
		end
	end
	-- Never over the window it came from (user, 2026-12-12: the page, taller
	-- with "Where", was pushed up over the chain panel by the screen's
	-- bottom edge). Its size is known here (Show lays it out first): under
	-- the anchor if it fits there, else beside it, else left of the whole
	-- window; on the right or the left it may slide up or down, never over.
	local bw, bh = box:GetWidth() or 0, box:GetHeight() or 0
	local sk = UIParent:GetEffectiveScale() / box:GetEffectiveScale()
	local screenW = UIParent:GetWidth() * sk
	local rootL = (root ~= UIParent and root:GetLeft()) and root:GetLeft() * root:GetEffectiveScale() / box:GetEffectiveScale() or l * k
	-- On the right, the windows it hangs from may step left to make room:
	-- the table, its list, the chain panel and this page side by side
	-- (user, 2026-12-12: the page was cut off by the screen's edge).
	-- Not the world map (its quest list: MapZones.lua): that stays put.
	local room = (root ~= UIParent and root ~= WorldMapFrame and not root.forMap) and math.max(0, rootL - 2) or 0
	local below = { l * k, b * k - 2, (b * k - 2) - bh >= 0 }
	local right = { r * k + 2, t * k, r * k + 2 + bw <= screenW + room, true }
	local left = { rootL - 2 - bw, t * k, rootL - 2 - bw >= 0 }
	local order = where == "below" and { below, right, left } or { right, left, below }
	local x, y, shift = order[1][1], order[1][2], false
	for _, c in ipairs(order) do
		if c[3] then
			x, y, shift = c[1], c[2], c[4]
			break
		end
	end
	-- The root's corner before any step left: x and y were worked out from
	-- it (read again after the step, the page went back over its parent and
	-- the screen's edge pushed it onto the chain panel: user, 2026-12-12).
	local rl, rt = root:GetLeft(), root:GetTop()
	local over = shift and (x + bw + 4 - screenW) or 0
	if over > 0 and root ~= UIParent then
		over = math.min(over, room)
		local rk = box:GetEffectiveScale() / root:GetEffectiveScale()
		if rl and rt then
			root:ClearAllPoints()
			root:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", rl - over * rk, rt)
		end
	end
	box:ClearAllPoints()
	if root ~= UIParent and rl and rt then
		local rk = root:GetEffectiveScale() / box:GetEffectiveScale()
		box:SetPoint("TOPLEFT", root, "TOPLEFT", x - rl * rk, y - rt * rk)
	else
		box:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
	end
end

-- anchor, where: see PlaceBy; without them the box stays where it was.
-- trail: the quests gone through on this page to come here, the last on top.
local function Show(id, anchor, where, trail)
	if not box then MakeBox() end
	box.trail = trail or {}
	-- Placed once laid out (its height decides where it fits): below.
	if anchor then
		box.placeBy, box.placeWhere = anchor, where
	elseif not box:IsShown() then
		box.placeBy = nil
	end
	-- From a list: goes with it. A quest opened from this page's own lines
	-- ("Also to take there") keeps what the page was.
	if anchor then box.fromList = true elseif not box:IsShown() then box.fromList = false end
	local name = QuestName(id)
	local level = tonumber(Query(id, "questLevel"))
	box.url = URL .. id
	box.questId = id
	box.title:SetText(((level and level > 0) and ("[" .. level .. "] ") or "") .. (name or "Quest"))

	local objectives = Objectives(id)
	box.objectives:SetText(objectives or "")
	box.objectives:SetShown(objectives ~= nil)

	local rewards, logDesc = Rewards(id)
	box.desc:SetText(Description(id) or (logDesc and Fill(logDesc)) or "No description.")

	box.rewards:SetText(rewards)
	box.rewards:SetShown(rewards ~= "")
	box.rewardsHeader:SetShown(rewards ~= "")

	local status, ink, needs = Status(id)
	box.status:SetText(status or "")
	if ink then box.status:SetTextColor(ink[1], ink[2], ink[3]) end
	box.status:SetShown(status ~= nil)

	pcall(CopyLogLook)
	-- Lined up in the font the log's look gave it.
	local okA, aligned = pcall(AlignRewards, box.rewards, rewards)
	box.rewards:SetText(okA and aligned or (rewards:gsub("\001", " ")))
	local okW, where = pcall(Where, id)
	if not okW and type(QuestAssistant_ReportError) == "function" then QuestAssistant_ReportError("quest page", where) end
	where = okW and where or {}
	FillLines(box.whereLines, where)
	box.whereHeader:SetShown(#where > 0)
	FillLines(box.needLines, needs or {})
	local from = box.trail[#box.trail]
	local fromLevel = from and tonumber(Query(from, "questLevel"))
	FillLines(box.backLines, from and { { quest = from, back = true,
		text = "|TInterface\\Buttons\\UI-SpellbookIcon-PrevPage-Up:0|t " .. ((fromLevel and fromLevel > 0) and ("[" .. fromLevel .. "] ") or "")
			.. (QuestName(from) or ("Quest " .. from)) } } or {})
	box:Show()
	box:Raise()
	Layout()
	local function Place()
		local a = box.placeBy
		if a and a:IsVisible() then pcall(PlaceBy, a, box.placeWhere) end
	end
	Place()
	-- Lines with item / coin icons get their real height a frame later: fit again,
	-- or the last reward line ran over the Wowhead label; and placed again by it.
	if C_Timer and C_Timer.After then
		C_Timer.After(0, function()
			if box:IsShown() then
				Layout()
				Place()
			end
		end)
	end
	box.edit:SetText(box.url)
	box.edit:SetFocus()
	box.edit:SetCursorPosition(0)
	box.edit:HighlightText()
end

-- The "Quests for you" table opens this page when a quest in its list is clicked.
_G.QuestKillXP_ShowQuest = Show
-- A quest's description, for Professions Assistant's quest points on the map.
_G.QuestKillXP_QuestDescription = Description
-- Shut when its list goes (another zone, the list closed: user, 2026-12-08:
-- it covered the next list); one opened elsewhere stays.
function ns.HideListQuest()
	if box and box:IsShown() and box.fromList then box:Hide() end
end

-- ------------------------------------------------------------ link only
-- A "Wowhead" button right of the quest's title on the game's quest pages
-- (the quest log's details and the quest giver's dialog; their text is
-- already there): it opens a small box with just the link, selected.
local linkBox
local function MakeLinkBox()
	linkBox = CreateFrame("Frame", "QuestWowheadLinkBox", UIParent)
	linkBox:SetSize(380, ns.BAR + 38)
	linkBox:SetPoint("TOP", UIParent, "TOP", 0, -140)
	linkBox:SetFrameStrata("FULLSCREEN_DIALOG")
	linkBox:SetToplevel(true)
	linkBox:EnableMouse(true)
	linkBox:SetMovable(true)
	linkBox:SetClampedToScreen(true)
	linkBox:RegisterForDrag("LeftButton")
	linkBox:SetScript("OnDragStart", linkBox.StartMoving)
	linkBox:SetScript("OnDragStop", linkBox.StopMovingOrSizing)
	linkBox.title = ns.Titled(linkBox)
	linkBox.title:SetWidth(380 - 12 - 32)
	ns.Close(linkBox)
	local edit = CreateFrame("EditBox", nil, linkBox, "InputBoxTemplate")
	edit:SetPoint("BOTTOMLEFT", 17, 10)
	edit:SetPoint("BOTTOMRIGHT", -12, 10)
	edit:SetHeight(20)
	ns.Field(edit)
	edit:SetAutoFocus(false)
	edit:SetScript("OnEscapePressed", function() linkBox:Hide() end)
	edit:SetScript("OnEnterPressed", function() linkBox:Hide() end)
	edit:SetScript("OnTextChanged", function(self, user)
		if user and linkBox.url and self:GetText() ~= linkBox.url then
			self:SetText(linkBox.url)
			self:HighlightText()
		end
	end)
	edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
	edit:SetScript("OnMouseUp", function(self) self:HighlightText() end)
	edit:SetScript("OnKeyUp", function(self, key)
		if key == "C" and IsControlKeyDown() then
			UIErrorsFrame:AddMessage("Link copied", 0.4, 1, 0.4)
		end
	end)
	linkBox.edit = edit
	linkBox:SetScript("OnHide", function() edit:ClearFocus() end)
	tinsert(UISpecialFrames, "QuestWowheadLinkBox")
	linkBox:Hide()
end

local function ShowLink(id)
	if not linkBox then MakeLinkBox() end
	linkBox.url = URL .. id
	linkBox.title:SetText((QuestName(id) or "Quest") .. "  |cff999999Ctrl+C|r")
	linkBox:Show()
	linkBox:Raise()
	linkBox.edit:SetText(linkBox.url)
	linkBox.edit:SetFocus()
	linkBox.edit:SetCursorPosition(0)
	linkBox.edit:HighlightText()
end

local function SelectedQuest()
	if C_QuestLog and C_QuestLog.GetSelectedQuest then
		local ok, q = pcall(C_QuestLog.GetSelectedQuest)
		if ok and tonumber(q) and q > 0 then return q end
	end
	if GetQuestLogSelection and GetQuestLogTitle then
		local okS, index = pcall(GetQuestLogSelection)
		if okS and tonumber(index) and index > 0 then
			local ok, _, _, _, _, _, _, _, q = pcall(GetQuestLogTitle, index)
			if ok and tonumber(q) and q > 0 then return q end
		end
	end
end

local titleButtons = {}
-- After QuestInfo_Display(template, parent): the button by the title, when
-- the title was laid out in `parent`.
local function TitleButton(template, parent)
	local title = _G.QuestInfoTitleHeader
	if type(template) ~= "table" or not (title and parent and title.GetParent) or title:GetParent() ~= parent then return end
	local id
	if template.questLog then
		id = SelectedQuest()
	elseif GetQuestID then
		local ok, q = pcall(GetQuestID)
		id = ok and tonumber(q) or nil
	end
	local b = titleButtons[parent]
	if not b then
		b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
		b:SetSize(70, 18)
		b:SetText("Wowhead")
		local fs = b:GetFontString()
		if fs then fs:SetFontObject("GameFontNormalSmall") end
		b:SetScript("OnClick", function(self) if self.quest then ShowLink(self.quest) end end)
		titleButtons[parent] = b
	end
	b.quest = id
	-- The quest's chain beside the log (QuestChain.lua).
	if template.questLog and ns.LogQuestChain then ns.LogQuestChain(parent, id and id > 0 and id or nil) end
	if not id or id <= 0 then b:Hide() return end
	-- Right after the title's text (kept inside the title's width).
	local width = title:GetWidth() or 0
	local x = math.min((title:GetStringWidth() or 0) + 8, math.max(0, width - 70))
	b:ClearAllPoints()
	b:SetPoint("TOPLEFT", title, "TOPLEFT", x, 1)
	b:Show()
end

-- Map before Questie's own click handler runs: Questie's plain click on a world-map icon
-- only zooms the map to the icon's zone when another map is shown.
local function OnIconPreClick(self)
	self.qkxMapBefore = WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame:GetMapID() or nil
end

-- Quest page on a Questie quest icon (a quest not taken yet included):
-- Ctrl-click anywhere, or a plain click when Questie would not use it
-- (the icon's zone is already on the world map, or the minimap icon).
local function OnIconClick(self, button)
	if button ~= "LeftButton" then return end
	local data = self.data
	if type(data) ~= "table" then return end
	local quest = type(data.QuestData) == "table" and data.QuestData
	local id = tonumber((quest and quest.Id) or (quest and data.Id))
	if not (id and id > 0) then return end
	if IsControlKeyDown() then Show(id) return end
	if IsModifierKeyDown() then return end
	if ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow() then return end
	if self.miniMapIcon or not self.UiMapID or self.qkxMapBefore == self.UiMapID then Show(id) end
end

local hooked = {}
local function Hook(frame)
	if frame and not hooked[frame] and frame.HookScript then
		hooked[frame] = true
		frame:HookScript("PreClick", OnIconPreClick)
		frame:HookScript("OnClick", OnIconClick)
	end
end

-- Icons Questie made before this file ran, then every new one.
local function HookAll()
	local i = 1
	while _G["QuestieFrame" .. i] do
		Hook(_G["QuestieFrame" .. i])
		i = i + 1
	end
end

local L = _G.QuestieLoader
local QF = L and L._modules and L._modules.QuestieFrame
if QF and type(QF.CreateIconFrame) == "function" then
	local create = QF.CreateIconFrame
	QF.CreateIconFrame = function(...)
		local frame = create(...)
		Hook(frame)
		return frame
	end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
	HookAll()
	if hooksecurefunc and _G.QuestInfo_Display then
		hooksecurefunc("QuestInfo_Display", function(template, parent) pcall(TitleButton, template, parent) end)
	end
	-- In case icons are made some other way: check again whenever the map opens.
	if WorldMapFrame then WorldMapFrame:HookScript("OnShow", HookAll) end
end)

end)
