-- Quest Kill XP: the damage table (you and your pet). Moved out of
-- QuestKillXP.lua (its main chunk had hit Lua's 200-locals limit). Shared
-- helpers come from QuestKillXP.lua through the addon table; DB is the
-- saved table, handed over on login (ns.db).
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
local Plain, Num = ns.Plain, ns.Num
local StartHandDrag, StopHandDrag = ns.StartHandDrag, ns.StopHandDrag
local DB

-- ------------------------------------------------------------ damage table
-- Damage done by the player and the pet, each spell with its share: the
-- last fight and all time. Facts from this client (saved diagnostics):
-- the combat log event is closed to addons, and the Combat Log tab's
-- damage lines reach addons only as hidden "|K...|k" references, not text.
-- So the numbers come from the game's own damage meter (C_DamageMeter):
-- after each fight its Current session (the fight just over) is read once,
-- retried while its values are still secret.
local dmgWin, dmgRows = nil, {}

local function SpellName(id)
	if C_Spell and C_Spell.GetSpellName then
		local ok, n = pcall(C_Spell.GetSpellName, id)
		if ok and type(n) == "string" then return n end
	end
	if GetSpellInfo then
		local ok, n = pcall(GetSpellInfo, id)
		if ok and type(n) == "string" then return n end
	end
	return "Spell " .. tostring(id)
end

local function Secret(v) return type(issecretvalue) == "function" and issecretvalue(v) end

local function DamageDB()
	if type(DB.damage) ~= "table" then DB.damage = {} end
	local d = DB.damage
	d.total = type(d.total) == "table" and d.total or { me = {}, pet = {} }
	d.last = type(d.last) == "table" and d.last or { me = {}, pet = {} }
	d.icons = type(d.icons) == "table" and d.icons or {}   -- spell name -> icon
	return d
end

local UpdateDamage
local fightToRead = false   -- a fight ended and is not in the table yet
local dmgDirty = false

-- What the meter gave, saved (no UI) so the SavedVariables file shows it.
local function Diag()
	if type(DB.dmgDiag) ~= "table" then DB.dmgDiag = {} end
	return DB.dmgDiag
end

-- The fight just over, by who and spell name; nil + why when unreadable.
local function ReadCurrentFight()
	local M = C_DamageMeter
	if not (M and M.GetCombatSessionFromType and M.GetCombatSessionSourceFromType) then return nil, "no api" end
	local ST = (Enum and Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Current) or 1
	local DT = (Enum and Enum.DamageMeterType and Enum.DamageMeterType.DamageDone) or 0
	local ok, session = pcall(M.GetCombatSessionFromType, ST, DT)
	if not ok then return nil, "session error: " .. tostring(session) end
	if type(session) ~= "table" then return nil, "no session" end
	if Secret(session.combatSources) then return nil, "secret" end
	local petName = Plain(UnitName("pet"))
	local fight = { me = {}, pet = {} }
	local nSources, nSpells = 0, 0
	local function Add(who, spellID, amount)
		if Secret(spellID) or Secret(amount) then return false end
		amount = tonumber(amount)
		if not amount or amount <= 0 then return true end
		local name = SpellName(spellID)
		fight[who][name] = (fight[who][name] or 0) + amount
		nSpells = nSpells + 1
		local icons = DamageDB().icons
		if not icons[name] then
			local tex
			if C_Spell and C_Spell.GetSpellTexture then
				local okT, t = pcall(C_Spell.GetSpellTexture, spellID)
				tex = okT and t or nil
			elseif GetSpellTexture then
				local okT, t = pcall(GetSpellTexture, spellID)
				tex = okT and t or nil
			end
			icons[name] = tex
		end
		return true
	end
	-- Facts about what the meter returned, for the SavedVariables file.
	local function Show(v)
		if Secret(v) then return "SECRET" end
		return tostring(v)
	end
	local g = Diag()
	g.sources = {}
	local myGUID = Plain(UnitGUID("player"))
	for _, src in ipairs(session.combatSources or {}) do
		nSources = nSources + 1
		local rec = {
			isLocalPlayer = Show(src.isLocalPlayer), name = Show(src.name), sourceGUID = Show(src.sourceGUID),
			sourceCreatureID = Show(src.sourceCreatureID), classFilename = Show(src.classFilename),
			totalAmount = Show(src.totalAmount),
		}
		g.sources[#g.sources + 1] = rec
		local guid = Plain(src.sourceGUID)
		local mine = (not Secret(src.isLocalPlayer) and src.isLocalPlayer == true)
			or (myGUID ~= nil and guid == myGUID)
		local name = Plain(src.name)
		-- The pet, should the meter list it as a source of its own.
		local isPetSource = not mine and petName and name == petName
		if mine or isPetSource then
			local ok2, detail = pcall(M.GetCombatSessionSourceFromType, ST, DT, src.sourceGUID, src.sourceCreatureID)
			if not ok2 then return nil, "source error: " .. tostring(detail) end
			if type(detail) ~= "table" or Secret(detail.combatSpells) then return nil, "source secret" end
			rec.spells = type(detail.combatSpells) == "table" and #detail.combatSpells or Show(detail.combatSpells)
			rec.detailTotal = Show(detail.totalAmount)
			local first = type(detail.combatSpells) == "table" and detail.combatSpells[1]
			if type(first) == "table" then
				rec.firstSpell = { spellID = Show(first.spellID), totalAmount = Show(first.totalAmount),
					creatureName = Show(first.creatureName), details = type(first.combatSpellDetails) }
			end
			-- In game (saved diagnostics): the player's source holds the pet's
			-- spells too, each spell's creatureName is who cast it ("Piecemaker"
			-- for Auto Attack 6603), and its totalAmount is the damage; the
			-- per-unit details gave no amounts. So: creatureName other than the
			-- player's name = the pet.
			local me = Plain(UnitName("player"))
			for _, sp in ipairs(detail.combatSpells or {}) do
				local caster = Plain(sp.creatureName)
				local isPet = isPetSource
					or (type(caster) == "string" and caster ~= "" and caster ~= me and caster ~= name)
				if not Add(isPet and "pet" or "me", sp.spellID, sp.totalAmount) then return nil, "spell secret" end
			end
		end
	end
	return fight, ("ok: %d sources, %d spells"):format(nSources, nSpells)
end

local function Merge(into, from)
	for who, spells in pairs(from) do
		into[who] = into[who] or {}
		for name, amount in pairs(spells) do into[who][name] = (into[who][name] or 0) + amount end
	end
end

-- Once per finished fight (called twice a second until it succeeds).
local function ReadFinishedFight()
	if not fightToRead or (InCombatLockdown and InCombatLockdown()) then return end
	local fight, why = ReadCurrentFight()
	local g = Diag()
	g.lastRead = why
	g.tries = (g.tries or 0) + 1
	if not fight then return end
	fightToRead = false
	if next(fight.me) or next(fight.pet) then
		local d = DamageDB()
		d.last = fight
		Merge(d.total, fight)
		dmgDirty = true
	end
end

-- The window, in the style of the game's meters: a bar per line, filled by
-- its share; the player and the pet in their colours, their spells under
-- them with icons, a bar each. "Last fight" / "All time" are tabs in the
-- header (click to switch), so one amount and one share per line, in two
-- fixed right-hand columns.
-- Sizes as the Experience window (user, 2026-11-28: same fonts and borders;
-- it was drawn 1.5x before).
local WIN_W, ROW_H, HEAD_H = 280, 15, 24
local LINE = { 0.6, 0.45, 0.15, 0.45 }   -- grid lines, as the Experience window's

local function ClassColor()
	local _, class = UnitClass("player")
	local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	if c then return c.r, c.g, c.b end
	return 0.67, 0.83, 0.45
end

local function DmgRow(i)
	local r = dmgRows[i]
	if r then return r end
	r = CreateFrame("StatusBar", nil, dmgWin)
	r:SetHeight(ROW_H)
	r:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	r.bg = r:CreateTexture(nil, "BACKGROUND")
	r.bg:SetAllPoints(r)
	r.bg:SetColorTexture(0, 0, 0, 0.35)
	r.icon = r:CreateTexture(nil, "OVERLAY")
	r.icon:SetSize(ROW_H - 2, ROW_H - 2)
	r.icon:SetPoint("LEFT", r, "LEFT", 1, 0)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.name:SetJustifyH("LEFT")
	r.name:SetWordWrap(false)
	r.pct = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.pct:SetJustifyH("RIGHT")
	r.pct:SetWidth(34)
	r.pct:SetPoint("RIGHT", r, "RIGHT", -3, 0)
	r.amount = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.amount:SetJustifyH("RIGHT")
	r.amount:SetWidth(56)
	r.amount:SetPoint("RIGHT", r.pct, "LEFT", -2, 0)
	r.name:SetPoint("RIGHT", r.amount, "LEFT", -4, 0)
	-- Grid: left and right edges, a line before the amount and before the %,
	-- one under the row.
	local function Line()
		local t = r:CreateTexture(nil, "OVERLAY", nil, -1)
		t:SetColorTexture(unpack(LINE))
		return t
	end
	for _, at in ipairs({ { "LEFT", 0 }, { "RIGHT", -1 }, { "RIGHT", -37 }, { "RIGHT", -95 } }) do
		local t = Line()
		t:SetWidth(1)
		t:SetPoint("TOP", r, "TOP" .. at[1], at[2], 0)
		t:SetPoint("BOTTOM", r, "BOTTOM" .. at[1], at[2], 0)
	end
	local under = Line()
	under:SetHeight(1)
	under:SetPoint("BOTTOMLEFT")
	under:SetPoint("BOTTOMRIGHT")
	dmgRows[i] = r
	return r
end

local function ShowTabs()
	local last = (DB.dmgMode or "last") == "last"
	dmgWin.tabLast.text:SetTextColor(last and 1 or 0.55, last and 0.82 or 0.55, last and 0 or 0.55)
	dmgWin.tabAll.text:SetTextColor(last and 0.55 or 1, last and 0.55 or 0.82, last and 0.55 or 0)
end

-- Names in the player's / the pet's spellbook. The meter also credits us
-- with damage of group buffs (Retribution Aura, Windfury Totem): those are
-- not our spells and are left out of the table (the data itself stays).
local function SpellBookNames(pet)
	local set, n = {}, 0
	local function Put(name) if type(name) == "string" and name ~= "" then set[name] = true; n = n + 1 end end
	local SB = C_SpellBook
	if SB and SB.GetSpellBookItemName and Enum and Enum.SpellBookSpellBank then
		local bank = pet and Enum.SpellBookSpellBank.Pet or Enum.SpellBookSpellBank.Player
		local count = 0
		if pet then
			local ok, c = pcall(SB.HasPetSpells)
			count = ok and tonumber(c) or 0
		elseif SB.GetNumSpellBookSkillLines and SB.GetSpellBookSkillLineInfo then
			local ok, lines = pcall(SB.GetNumSpellBookSkillLines)
			for l = 1, (ok and tonumber(lines) or 0) do
				local ok2, info = pcall(SB.GetSpellBookSkillLineInfo, l)
				if ok2 and type(info) == "table" then
					count = math.max(count, (info.itemIndexOffset or 0) + (info.numSpellBookItems or 0))
				end
			end
		end
		for i = 1, count do
			local ok, name = pcall(SB.GetSpellBookItemName, i, bank)
			if ok then Put(Plain(name)) end
		end
	end
	if n == 0 and GetSpellBookItemName then
		local book = pet and (BOOKTYPE_PET or "pet") or (BOOKTYPE_SPELL or "spell")
		local count = 0
		if pet then
			local ok, c = pcall(HasPetSpells)
			count = ok and tonumber(c) or 0
		elseif GetNumSpellTabs and GetSpellTabInfo then
			for t = 1, GetNumSpellTabs() do
				local _, _, offset, num = GetSpellTabInfo(t)
				count = math.max(count, (offset or 0) + (num or 0))
			end
		end
		for i = 1, count do
			local ok, name = pcall(GetSpellBookItemName, i, book)
			if ok then Put(Plain(name)) end
		end
	end
	if pet then
		-- The pet's spellbook gave nothing in game (Retribution Aura stayed
		-- in the pet's list), so the pet bar's spells too, and every pet
		-- spell ever seen is remembered for when there is no pet.
		if GetPetActionInfo then
			for i = 1, (NUM_PET_ACTION_SLOTS or 10) do
				local ok, name, _, isToken = pcall(GetPetActionInfo, i)
				if ok and not isToken then Put(Plain(name)) end
			end
		end
		if type(DB.petSpells) ~= "table" then DB.petSpells = {} end
		for name in pairs(set) do DB.petSpells[name] = true end
		for name in pairs(DB.petSpells) do Put(name) end
	end
	return n > 0 and set or nil
end

UpdateDamage = function()
	if not dmgWin then return end
	if not (DB.personal and DB.personal.damage) then dmgWin:Hide() return end
	ShowTabs()
	local d = DamageDB()
	local raw = ((DB.dmgMode or "last") == "last") and d.last or d.total
	-- Only spells of the hunter / the pet; melee (6603) and Auto Shot (75)
	-- always. No spellbook read at all: show everything.
	local data = {}
	local always = { [SpellName(6603)] = true, [SpellName(75)] = true }
	for _, who in ipairs({ "me", "pet" }) do
		local book = SpellBookNames(who == "pet")
		data[who] = {}
		for n, v in pairs(raw[who] or {}) do
			if not book or book[n] or always[n] then data[who][n] = v end
		end
	end
	local function Sum(t) local s = 0 for _, v in pairs(t or {}) do s = s + v end return s end
	local meT, petT = Sum(data.me), Sum(data.pet)
	local all = meT + petT
	local rows = {}
	local function Group(who, label, r, g, b, total)
		rows[#rows + 1] = { group = true, name = label, value = total, of = all, r = r, g = g, b = b }
		local list = {}
		for n, v in pairs(data[who] or {}) do if v > 0 then list[#list + 1] = n end end
		table.sort(list, function(x, y) return data[who][x] > data[who][y] end)
		for _, n in ipairs(list) do
			-- No icon kept yet (spells recorded before icons were): ask the game by
		-- the spell's name; the next fight with that spell fills it otherwise.
		if not d.icons[n] then
			local get = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
			if get then
				local okT, t = pcall(get, n)
				if okT and t then d.icons[n] = t end
			end
		end
		rows[#rows + 1] = { name = n, value = data[who][n], of = total, r = r, g = g, b = b,
				icon = d.icons[n] }
		end
	end
	local cr, cg, cb = ClassColor()
	Group("me", Plain(UnitName("player")) or "Me", cr, cg, cb, meT)
	Group("pet", Plain(UnitName("pet")) or "Pet", 1, 0.6, 0.25, petT)

	-- Collapsed (header clicked): the header alone.
	if DB.dmgCollapsed then
		for i = 1, #dmgRows do dmgRows[i]:Hide() end
		dmgWin:SetSize(WIN_W, HEAD_H + 4)
		dmgWin:Show()
		return
	end

	local y = -HEAD_H - 2
	for i, row in ipairs(rows) do
		local r = DmgRow(i)
		local indent = row.group and 0 or 12
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", dmgWin, "TOPLEFT", 5 + indent, y)
		r:SetPoint("TOPRIGHT", dmgWin, "TOPRIGHT", -5, y)
		r:SetMinMaxValues(0, math.max(1, row.of))
		r:SetValue(row.value)
		if row.group then
			r:SetStatusBarColor(row.r, row.g, row.b, 0.85)
			r.name:SetFontObject("GameFontNormal")
			r.name:SetTextColor(1, 1, 1)
			r.icon:Hide()
			r.name:SetPoint("LEFT", r, "LEFT", 4, 0)
		else
			r:SetStatusBarColor(row.r * 0.6, row.g * 0.6, row.b * 0.6, 0.75)
			r.name:SetFontObject("GameFontHighlightSmall")
			r.icon:SetTexture(row.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
			r.icon:Show()
			r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
		end
		r.name:SetText(row.name)
		r.amount:SetText(Num(row.value))
		r.pct:SetText(row.of > 0 and (math.floor(row.value / row.of * 100 + 0.5) .. "%") or "")
		r:Show()
		-- Rows touch (the grid joins up); a gap before the pet's group.
		y = y - ROW_H - (rows[i + 1] and rows[i + 1].group and 6 or 0)
	end
	for i = #rows + 1, #dmgRows do dmgRows[i]:Hide() end
	dmgWin:SetSize(WIN_W, -y + 4)
	dmgWin:Show()
end

-- The damage window, like "Quests for you", is drawn 1.5x (the user found it too small).
local DMG_SCALE = 1.5   -- the old scale: a saved place in its units is converted once
local DMG_DRAW = 1      -- drawn at 1 since 2026-11-28 (as the Experience window)

local function SaveDmgPoint()
	local point, _, rel, x, y = dmgWin:GetPoint(1)
	DB.dmgPos = { point, rel, x, y }
end

local function PlaceDamage()
	if not dmgWin then return end
	dmgWin:ClearAllPoints()
	local p = DB.dmgPos or DB.pos
	-- The window is drawn 1.5x since 2026-11-27 and its offsets count in its own scale: a place
	-- saved before is divided once, so the window stays where it was on screen.
	if type(p) == "table" and p[1] and not DB.dmgPosScaled then
		DB.dmgPos = { p[1], p[2], (p[3] or 0) / DMG_SCALE, (p[4] or 0) / DMG_SCALE }
		p = DB.dmgPos
	end
	DB.dmgPosScaled = true
	-- Back to scale 1 (2026-11-28): offsets saved at 1.5 are multiplied once,
	-- so the window's corner stays where it was on screen.
	if type(p) == "table" and p[1] and not DB.dmgPosScale1 then
		DB.dmgPos = { p[1], p[2], (p[3] or 0) * DMG_SCALE, (p[4] or 0) * DMG_SCALE }
		p = DB.dmgPos
	end
	DB.dmgPosScale1 = true
	if type(p) == "table" and p[1] then
		dmgWin:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
	else
		dmgWin:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 20, -20)
	end
end

local function Tab(text, mode)
	local b = CreateFrame("Button", nil, dmgWin)
	b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	b.text:SetPoint("CENTER")
	b.text:SetText(text)
	b:SetSize(b.text:GetStringWidth() + 8, HEAD_H - 4)
	b:SetScript("OnClick", function()
		DB.dmgMode = mode
		UpdateDamage()
	end)
	return b
end

local function MakeDamage()
	dmgWin = CreateFrame("Frame", "QuestKillXPDamage", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	dmgWin:SetScale(DMG_DRAW)
	dmgWin:SetFrameStrata("LOW")
	dmgWin:SetClampedToScreen(true)
	if dmgWin.SetBackdrop then
		dmgWin:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		dmgWin:SetBackdropColor(0.05, 0.05, 0.08, 0.8)
		dmgWin:SetBackdropBorderColor(0.5, 0.5, 0.5, 0.9)
	end
	local head = dmgWin:CreateTexture(nil, "BORDER")
	head:SetPoint("TOPLEFT", 4, -4)
	head:SetPoint("TOPRIGHT", -4, -4)
	head:SetHeight(HEAD_H - 4)
	head:SetColorTexture(0.45, 0.32, 0.08, 0.85)
	local title = dmgWin:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("LEFT", head, "LEFT", 6, 0)
	title:SetText("Damage")
	-- Click on the header: collapse to the header / open again. Dragging it
	-- still moves the window.
	local fold = CreateFrame("Button", nil, dmgWin)
	fold:SetAllPoints(head)
	fold:RegisterForClicks("LeftButtonUp")
	fold:RegisterForDrag("LeftButton")
	fold:SetScript("OnDragStart", function() fold.dragged = true StartHandDrag(dmgWin, SaveDmgPoint) end)
	fold:SetScript("OnDragStop", StopHandDrag)
	fold:SetScript("OnClick", function()
		if fold.dragged then fold.dragged = false return end
		DB.dmgCollapsed = not DB.dmgCollapsed
		UpdateDamage()
	end)
	fold:SetScript("OnMouseDown", function() fold.dragged = false end)
	dmgWin.tabAll = Tab("All time", "all")
	dmgWin.tabAll:SetPoint("RIGHT", head, "RIGHT", -2, 0)
	dmgWin.tabLast = Tab("Last fight", "last")
	dmgWin.tabLast:SetPoint("RIGHT", dmgWin.tabAll, "LEFT", -2, 0)
	dmgWin.tabAll:SetFrameLevel(fold:GetFrameLevel() + 2)
	dmgWin.tabLast:SetFrameLevel(fold:GetFrameLevel() + 2)
	dmgWin:SetMovable(true)
	dmgWin:EnableMouse(true)
	dmgWin:RegisterForDrag("LeftButton")
	dmgWin:SetScript("OnDragStart", function(self) StartHandDrag(self, SaveDmgPoint) end)
	dmgWin:SetScript("OnDragStop", StopHandDrag)
	PlaceDamage()
	-- Diagnostics: a fresh record each login, so the file shows this run.
	DB.dmgDiag = nil
	local g = Diag()
	g.loaded = date and date("%H:%M:%S") or true
	UpdateDamage()
end


-- ------------------------------------------------------------ for QuestKillXP.lua
ns.UpdateDamage = function() if DB then UpdateDamage() end end
ns.PlaceDamage = function() if DB then PlaceDamage() end end
ns.MakeDamage = function() DB = ns.db MakeDamage() end
-- A fight over: read it twice a second until it is read (the meter may not
-- have it at once), then redraw; no timer between fights (user, 2026-12-13:
-- nothing running for nothing). Given up after a minute; the next fight's
-- end tries again.
local readTicker
ns.DamageFightOver = function()
	fightToRead = true
	if readTicker or not (C_Timer and C_Timer.NewTicker) then return end
	local tries = 0
	readTicker = C_Timer.NewTicker(0.5, function()
		tries = tries + 1
		if DB then
			pcall(ReadFinishedFight)
			if dmgDirty then dmgDirty = false pcall(UpdateDamage) end
		end
		if not fightToRead or tries >= 120 then
			readTicker:Cancel()
			readTicker = nil
		end
	end)
end
