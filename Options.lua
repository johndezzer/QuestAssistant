-- Esc > Options > AddOns > Quest Assistant: the addon on or off, the addons it
-- needs, a card for each setting, the intro. Its own file, run also while the
-- addon is turned off (Guard.lua): it is turned on again here.
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
local DB

local function Try(f, ...)
	local ok, v = pcall(f, ...)
	if ok then return v end
end

local function UpdateTrackerXP() if ns.UpdateTrackerXP then return ns.UpdateTrackerXP() end end

-- The look of the options (user, 2026-12-28), the same block in each of John
-- Dezzer's addons: a deep blue ground, frames of bronze with a bright gold line
-- inside a window's, one quiet colour for every line inside, gold names, white words on
-- the buttons. Drawn here of plain colours and the game's own pictures.
local BRONZE, RIM = { 0.57, 0.35, 0.09 }, { 0.76, 0.54, 0.16 }   -- frames; a window's inner line
local DIM = { 0.12, 0.22, 0.25 }   -- every line inside a window (user, 2026-12-28: frames gold, lines of one colour)
local LINE = DIM                   -- under a name
local GOLD, WHITE, GREY = { 1, 0.80, 0.39 }, { 0.90, 0.92, 0.92 }, { 0.65, 0.72, 0.74 }
local Look = { BRONZE = BRONZE, RIM = RIM, LINE = LINE, DIM = DIM, GOLD = GOLD, WHITE = WHITE, GREY = GREY,
	MID = { 0.40, 0.26, 0.08 },          -- a quieter frame: what is not chosen, fields
	GROUND = { 0.020, 0.071, 0.098 },    -- a window
	GLASS = 0.94,                        -- how solid it is: the world a little through it
	CARD = { 0.035, 0.098, 0.129 },      -- what lies on it
	BUTTON = { 0.055, 0.106, 0.141 },
	PICKED = { 0.090, 0.157, 0.188 },    -- the chosen tab
	WELL = { 0.012, 0.027, 0.031 },      -- a field to write in, a bar's bed
	LIGHT = { 0.35, 0.75, 0.85 } }       -- under the mouse, nearly see-through
local function Paint(t, c, alpha) t:SetColorTexture(c[1], c[2], c[3], alpha or 1) end
Look.Paint = Paint
-- Our own words in the game's rounder letters. Not where the game's language
-- is not in Latin ones: its own font stays there, and wherever this one fails.
local ROUND = not ({ ruRU = true, koKR = true, zhCN = true, zhTW = true })[GetLocale()] and "Fonts\\2002.TTF"
function Look.Font(fs, size)
	local face, old, flags = fs:GetFont()
	if not (ROUND and face) then return end
	local ok, set = pcall(fs.SetFont, fs, ROUND, size or old, flags or "")
	if not ok or set == false then fs:SetFont(face, old, flags or "") end
end
-- A heading is larger than what stands under it (user, 2026-12-28): a window's
-- name 16, the heads of its tables and parts 14, their rows 12. One font for all
-- the addons; Look.Big makes a text one, its colour and side as they were.
Look.HEAD = _G.JohnDezzerHeadFont
if not Look.HEAD then
	Look.HEAD = CreateFont("JohnDezzerHeadFont")
	Look.HEAD:CopyFontObject(GameFontNormal)
	local face, _, flags = GameFontNormal:GetFont()
	Look.HEAD:SetFont(face, 14, flags or "")
end
function Look.Big(fs)
	local side, r, g, b, a = fs:GetJustifyH(), fs:GetTextColor()
	fs:SetFontObject(Look.HEAD)
	fs:SetJustifyH(side)
	fs:SetTextColor(r, g, b, a)
	return fs
end
-- One-pixel lines around f, that far inside it; gives a function that colours them.
function Look.Edge(f, inset, color)
	local lines = {}
	for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
		local t = f:CreateTexture(nil, "BORDER")
		local flat = side == "TOP" or side == "BOTTOM"
		if flat then t:SetHeight(1) else t:SetWidth(1) end
		t:SetPoint(flat and side .. "LEFT" or "TOP" .. side, (side == "RIGHT") and -inset or inset,
			(side == "BOTTOM") and inset or -inset)
		t:SetPoint(flat and side .. "RIGHT" or "BOTTOM" .. side, (side == "LEFT") and inset or -inset,
			(side == "TOP") and -inset or inset)
		lines[#lines + 1] = t
	end
	local function Color(c) for _, t in ipairs(lines) do Paint(t, c) end end
	Color(color)
	return Color
end
-- The ground with its double frame: a window's, or a card's, quieter. Gives the
-- outer line's colour function.
function Look.Box(f, window)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(f)
	Paint(bg, window and Look.GROUND or Look.CARD, window and Look.GLASS or 1)
	Look.Edge(f, window and 3 or 2, window and RIM or Look.MID)
	return Look.Edge(f, 0, BRONZE)
end
-- Light on what is under the mouse.
function Look.Hover(b, alpha)
	local t = b:CreateTexture(nil, "HIGHLIGHT")
	t:SetAllPoints(b)
	Paint(t, Look.LIGHT, alpha or 0.10)
	return t
end
-- Half seen while it can't be used.
function Look.Dims(b)
	b:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
	b:SetScript("OnDisable", function(self) self:SetAlpha(0.5) end)
end
-- A small square with a gold tick.
function Look.Check(parent, size)
	local c = CreateFrame("CheckButton", nil, parent)
	c:SetSize(size, size)
	local bg = c:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(c)
	Paint(bg, Look.WELL)
	Look.Edge(c, 0, BRONZE)
	c:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
	local tick = c:GetCheckedTexture()
	tick:ClearAllPoints()
	tick:SetPoint("CENTER", 0, 1)
	tick:SetSize(size * 1.5, size * 1.5)
	Look.Hover(c, 0.2)
	Look.Dims(c)
	return c
end
-- A small button with a word or a sign on it.
function Look.Button(parent, w, h, text)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(b)
	Paint(bg, Look.BUTTON)
	Look.Edge(b, 2, Look.MID)
	Look.Edge(b, 0, BRONZE)
	b.text = b:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	b.text:SetPoint("CENTER")
	b.text:SetTextColor(unpack(WHITE))
	Look.Font(b.text)
	b:SetFontString(b.text)
	b:SetText(text)
	if b.text:GetStringWidth() > w - 8 then Look.Font(b.text, 10) end
	Look.Hover(b, 0.15)
	Look.Dims(b)
	return b
end
-- The game's close button as a small square with a white cross, that far inside
-- it. Gives a function that shows ours (true) or the game's again (false).
function Look.Close(b, inset)
	local art = CreateFrame("Frame", nil, b)
	art:SetPoint("TOPLEFT", inset or 3, -(inset or 3))
	art:SetPoint("BOTTOMRIGHT", -(inset or 3), inset or 3)
	local bg = art:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(art)
	Paint(bg, Look.BUTTON)
	Look.Edge(art, 0, BRONZE)
	for _, up in ipairs({ 1, -1 }) do
		local l = art:CreateLine(nil, "OVERLAY")
		l:SetThickness(2)
		Paint(l, WHITE)
		l:SetStartPoint("CENTER", art, -4, -4 * up)
		l:SetEndPoint("CENTER", art, 4, 4 * up)
	end
	b:HookScript("OnEnter", function() Paint(bg, Look.LIGHT, 0.35) end)
	b:HookScript("OnLeave", function() Paint(bg, Look.BUTTON) end)
	local function Show(on)
		art:SetShown(on)
		for _, get in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
			local t = b[get] and b[get](b)
			if t then t:SetAlpha(on and 0 or 1) end
		end
	end
	Show(true)
	return Show
end
-- A round picture in the ring of the minimap's buttons, whose middle is 16 of
-- 52 from the corner of its file.
function Look.Icon(parent, file)
	local icon = parent:CreateTexture(nil, "ARTWORK")
	icon:SetSize(22, 22)
	icon:SetTexture(file)
	if icon.SetMask then icon:SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask") end
	local ring = parent:CreateTexture(nil, "OVERLAY")
	ring:SetSize(52, 52)
	ring:SetPoint("TOPLEFT", icon, "CENTER", -16, 16)
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	return icon
end
-- The page's head: a round icon, the addon's name, by it the tick that turns
-- the addon off, smaller than the name (user, 2026-12-24), under the name one
-- line of words if any, and a line under it all, lower by the addons listed
-- across from the name (NeededList) after the first. Gives the tick, a function
-- that shows its state, and the line, under which the page goes on.
function Look.Head(p, width, iconFile, name, words, needed)
	local down = 54 + 18 * math.max(0, (needed or 0) - 1)
	local icon = Look.Icon(p, iconFile)
	icon:SetPoint("CENTER", p, "TOPLEFT", 32, -down / 2 - 3)
	local head = p:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	head:SetPoint("LEFT", icon, "CENTER", 25, words and 8 or 0)
	head:SetTextColor(unpack(GOLD))
	Look.Font(head)
	head:SetText(name)
	if words then
		local sub = p:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		sub:SetPoint("LEFT", icon, "CENTER", 25, -10)
		sub:SetTextColor(unpack(GREY))
		Look.Font(sub)
		sub:SetText(words)
	end
	local power = Look.Check(p, 14)
	power:SetPoint("LEFT", head, "RIGHT", 12, 0)
	local plabel = p:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	plabel:SetPoint("LEFT", power, "RIGHT", 6, 0)
	plabel:SetTextColor(unpack(WHITE))
	Look.Font(plabel)
	local line = p:CreateTexture(nil, "ARTWORK")
	Paint(line, LINE)
	line:SetSize(width, 1)
	line:SetPoint("TOPLEFT", 16, -down)
	return power, function(on)
		power:SetChecked(on)
		plabel:SetText(on and "The addon is |cff66ff66on|r" or "The addon is |cffff6060off|r")
	end, line
end

-- A card for a setting (user, 2026-12-24), w wide and as high as its picture,
-- at the right of it, pw x ph, the left `right` of the file: a tick (not with
-- noTick), a short name, under them what it does. The whole card is the
-- switch; under the mouse its frame lights up (card.Tip and card.Untip, if
-- set, run too). card.State(on, usable): off, the picture greys out; not
-- usable, all of it.
function Look.Card(parent, w, pw, ph, picture, right, name, words, noTick)
	local PAD = 14
	local room = w - pw - 4 - 2 * PAD
	local card = CreateFrame("Frame", nil, parent)
	card:SetSize(w, ph + 8)
	local Border = Look.Box(card)
	local pic = card:CreateTexture(nil, "ARTWORK")
	pic:SetPoint("TOPRIGHT", -4, -4)
	pic:SetSize(pw, ph)
	pic:SetTexture(picture)
	pic:SetTexCoord(0, right, 0, 1)
	local label = card:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	label:SetJustifyH("LEFT")
	Look.Font(label)
	label:SetText(name)
	local text = card:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	text:SetWidth(room)
	text:SetJustifyH("LEFT")
	text:SetSpacing(3)
	Look.Font(text)
	text:SetText(words)
	card.words = text
	local check
	if noTick then
		label:SetPoint("TOPLEFT", PAD, -PAD - 2)
		label:SetWidth(room)
		text:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -12)
	else
		check = Look.Check(card, 16)
		check:SetPoint("TOPLEFT", PAD, -PAD)
		label:SetPoint("TOPLEFT", check, "TOPRIGHT", 8, -2)
		label:SetWidth(room - 24)
		text:SetPoint("TOPLEFT", label, "BOTTOMLEFT", -24, -12)
		card.check = check
		card:EnableMouse(true)
		card:SetScript("OnMouseUp", function() if check:IsEnabled() then check:Click() end end)
		for _, f in ipairs({ card, check }) do
			f:SetScript("OnEnter", function() Border(GOLD) if card.Tip then card.Tip() end end)
			f:SetScript("OnLeave", function() Border(BRONZE) if card.Untip then card.Untip() end end)
		end
	end
	function card.State(on, usable)
		if check then
			check:SetChecked(on)
			check:SetEnabled(usable)
		end
		pic:SetDesaturated(not (on and usable))
		pic:SetAlpha((on and usable) and 1 or 0.35)
		local shade = usable and 1 or 0.5
		label:SetTextColor(GOLD[1] * shade, GOLD[2] * shade, GOLD[3] * shade)
		text:SetTextColor(WHITE[1] * shade, WHITE[2] * shade, WHITE[3] * shade)
	end
	return card
end

ns.Look = Look   -- the windows' too (Look.lua)

-- The addons this one needs, at the top right across from its name: a heading,
-- then a line for each, "* name  status". The same words, look and code in all
-- of John Dezzer's addons (user, 2026-12-24). right: where the longest line
-- ends. Returns what looks at the states anew, true if all are on; an entry's
-- ready() can say that a loaded addon is still turned off.
local function NeededList(f, right, addons)
	local box = CreateFrame("Frame", nil, f)
	box:SetPoint("TOPRIGHT", f, "TOPLEFT", right, -12)
	box:SetSize(200, 12 + #addons * 18)
	local head = box:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	head:SetPoint("TOPLEFT")
	head:SetTextColor(unpack(GOLD))
	Look.Big(head)
	Look.Font(head)
	head:SetText("Requires next addons:")
	local rows = {}
	for i in ipairs(addons) do
		rows[i] = box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		rows[i]:SetTextColor(unpack(WHITE))
		rows[i]:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6 - (i - 1) * 18)
	end
	return function()
		local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
		local info = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
		local width, all = head:GetStringWidth(), true
		for i, a in ipairs(addons) do
			local state = "|cff4dff4dinstalled and on|r"
			if not (loaded and loaded(a.addon) and (not a.ready or a.ready())) then
				all = false
				local reason = info and select(6, pcall(info, a.addon))   -- pcall's own, then the 5th
				state = reason == "MISSING" and "|cffff4d4dnot installed|r" or "|cffff4d4dinstalled, but turned off|r"
			end
			rows[i]:SetText("\226\128\162 " .. (a.title or a.addon) .. "  " .. state)
			width = math.max(width, rows[i]:GetStringWidth())
		end
		box:SetWidth(width)
		return all
	end
end

local function MakeOptions()
	if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
	local f = CreateFrame("Frame")
	local CW = 600   -- a card's width, below
	local NEEDED = { { addon = "Questie" }, { addon = "QuestieDB" } }
	-- The whole addon off and on again, by its name: the interface reloads
	-- (Guard.lua). This page stays, to turn it on again.
	local off = ns.TurnedOff()
	local power, ShowPower, line = Look.Head(f, CW, "Interface\\Icons\\INV_Misc_Book_08", "Quest Assistant", nil, #NEEDED)
	ShowPower(not off)
	power:SetScript("OnClick", function(self) ns.SetTurnedOff(not self:GetChecked()) end)
	power:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Reloads the interface.", 1, 1, 1)
		GameTooltip:Show()
	end)
	power:SetScript("OnLeave", function() GameTooltip:Hide() end)

	local ShowNeeded = NeededList(f, 16 + CW, NEEDED)

	-- The cards scroll under the fixed heading and addons list.
	local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", line, "BOTTOMLEFT", 0, -12)
	scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -30, 10)
	local body = CreateFrame("Frame", nil, scroll)
	scroll:SetScrollChild(body)

	-- The pictures are from the game (Media/Options: 984 x 512 at the left of
	-- a 1024 x 512 file). Greyed out are also cards that need another one that
	-- is off (needs).
	local GAP = 10
	local PW, PH = 400, 208
	local CH = PH + 8
	local MEDIA = "Interface\\AddOns\\QuestAssistant\\Media\\Options\\"
	local cards = {}
	local function Refresh()
		for _, c in ipairs(cards) do
			c.State(c.get() and true or false, not off and (not c.needs or (c.needs.get() and true or false)))
		end
	end
	local function Card(pic, name, text, get, set, needs)
		local card = Look.Card(body, CW, PW, PH, MEDIA .. pic, 984 / 1024, name, text)
		card:SetPoint("TOPLEFT", 0, -#cards * (CH + GAP))
		card.get, card.needs, card.title = get, needs, name
		card.check:SetScript("OnClick", function(self)
			set(self:GetChecked() and true or false)
			Refresh()
		end)
		-- Greyed out, it says what to turn on.
		function card.Tip()
			if needs and not off and not needs.get() then
				GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
				GameTooltip:AddLine("Turn on \"" .. needs.title .. "\" first.", 1, 0.4, 0.4, true)
				GameTooltip:Show()
			end
		end
		function card.Untip() GameTooltip:Hide() end
		cards[#cards + 1] = card
		return card
	end

	local xpCol = Card("xpcol", "XP on the tracker",
		"Adds a column to the quest tracker with the XP each quest gives, and two totals: in progress and ready to turn in.",
		function() return not DB.noTrackerXP end,
		function(v) DB.noTrackerXP = not v; UpdateTrackerXP() end)
	-- Off by default. On: the game's own tracker, ours only under the mouse.
	Card("hover", "Only under the mouse",
		"Shows the XP column and totals only while the mouse is over the tracker. Off: always there.",
		function() return not DB.trackerAlways end,
		function(v) DB.trackerAlways = not v; UpdateTrackerXP() end, xpCol)

	-- The first-run tour again (Intro.lua); the Options window is closed first,
	-- since the tour lights parts of the screen behind it.
	local intro = Look.Button(body, 140, 22, "Show intro again")
	intro:SetPoint("TOPLEFT", 0, -#cards * (CH + GAP) - 4)
	intro:SetEnabled(not off)
	intro:SetScript("OnClick", function()
		if SettingsPanel and SettingsPanel:IsShown() then pcall(HideUIPanel, SettingsPanel) end
		C_Timer.After(0.2, function() if ns.StartIntro then ns.StartIntro() end end)
	end)
	-- The author's own button (user: not for other players): a screenshot of
	-- every tour step, for docs/tour. Shown only with the author's helper
	-- addon JohnDezzerDev, which is not in this addon's repository or release.
	local photos = Look.Button(body, 160, 22, "Screenshot the intro")
	photos:SetPoint("LEFT", intro, "RIGHT", 8, 0)
	photos:Hide()   -- until ShowDev finds the helper addon
	photos:SetScript("OnClick", function()
		if SettingsPanel and SettingsPanel:IsShown() then pcall(HideUIPanel, SettingsPanel) end
		if ns.StartIntroPhotos then C_Timer.After(0.2, ns.StartIntroPhotos) end
	end)
	local function ShowDev()
		local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
		local dev = _G.JohnDezzerDev or (loaded and Try(loaded, "JohnDezzerDev"))
		-- Not on the tour's own settings screenshot (Intro.lua's photo run).
		photos:SetShown(dev and not off and not ns.introPhotos and true or false)
	end
	body:SetSize(CW, #cards * (CH + GAP) + 34)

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

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
	DB = QuestAssistantDB
	local ok, err = pcall(MakeOptions)
	if not ok and type(QuestAssistant_ReportError) == "function" then QuestAssistant_ReportError("options", err) end
end)
