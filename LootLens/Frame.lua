local _, ns = ...

local format, floor, ceil = string.format, math.floor, math.ceil

local ROW_HEIGHT = 22
local NUM_ROWS = 10
local HEADER_HEIGHT = 30
local QUESTION_MARK = "Interface\\Icons\\INV_Misc_QuestionMark"
local CHOICE_TEXTURES = {
	need = "Interface\\Buttons\\UI-GroupLoot-Dice-Up",
	greed = "Interface\\Buttons\\UI-GroupLoot-Coin-Up",
	disenchant = "Interface\\Buttons\\UI-GroupLoot-DE-Up",
	pass = "Interface\\Buttons\\UI-GroupLoot-Pass-Up",
}
local CHOICES = { "winner", "need", "greed", "disenchant", "pass", "waiting" }
local LABELS = {
	winner = "Победитель",
	need = "Нужно",
	greed = "Не откажусь",
	disenchant = "Распылить",
	pass = "Отказ",
	waiting = "Ожидаем",
}
local WHITE = "|cffffffff"
local GRAY = "|cffaaaaaa"
local GOLD = "|cffffd100"

local rows, entries = {}, {}
local Update

local frame = CreateFrame("Frame", "LootLensFrame", UIParent)
frame:SetWidth(238)
frame:SetHeight(HEADER_HEIGHT)
frame:SetFrameStrata("MEDIUM")
frame:SetPoint("TOPLEFT", UIParent, "CENTER", 60, 120)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:SetClampedToScreen(true)
frame:SetBackdrop({
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
})
frame:SetBackdropColor(0.025, 0.025, 0.025, 0.95)
frame:SetBackdropBorderColor(0.72, 0.68, 0.61)

local function AnchorTop()
	local x, y = frame:GetLeft(), frame:GetTop() - UIParent:GetHeight()
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x, y)
	return x, y
end

frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", function(self)
	self:StopMovingOrSizing()
	ns.db.point = { "TOPLEFT", "TOPLEFT", AnchorTop() }
end)
frame:Hide()
frame:SetScript("OnHide", ns.StopTest)
table.insert(UISpecialFrames, "LootLensFrame")

local header = frame:CreateTexture(nil, "BORDER")
header:SetPoint("TOPLEFT", 5, -5)
header:SetPoint("TOPRIGHT", -5, -5)
header:SetHeight(20)
header:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
header:SetVertexColor(0.23, 0.21, 0.19, 1)

local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
title:SetPoint("LEFT", header, "LEFT", 9, 0)
title:SetText("LootLens")

local close = CreateFrame("Button", nil, frame, "DF_UIPanelCloseButton")
close:SetPoint("RIGHT", header, "RIGHT", 1, 0)
local collapse = CreateFrame("Button", "LootLensCollapseButton", frame)
collapse:SetSize(20, 20)
collapse:SetPoint("RIGHT", close, "LEFT", -1, 0)
collapse:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
collapse:SetScript("OnClick", function()
	ns.db.collapsed = not ns.db.collapsed
	Update()
end)

local empty = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
empty:SetPoint("TOP", 0, -34)
empty:SetText("Нет розыгрышей")

local scroll = CreateFrame("ScrollFrame", "LootLensFrameScroll", frame, "FauxScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 8, -HEADER_HEIGHT + 3)
scroll:SetPoint("BOTTOMRIGHT", -32, 7)
scroll:SetScript("OnVerticalScroll", function(self, offset)
	FauxScrollFrame_OnVerticalScroll(self, offset, ROW_HEIGHT, Update)
end)

local function ClassHex(class)
	local color = class and RAID_CLASS_COLORS[class]
	if not color then
		return WHITE
	end
	return format("|cff%02x%02x%02x", floor(color.r * 255 + 0.5), floor(color.g * 255 + 0.5), floor(color.b * 255 + 0.5))
end

local function CountWaiting(entry)
	local waiting = 0
	for _, name in ipairs(entry.roster) do
		if not entry.players[name].choice then
			waiting = waiting + 1
		end
	end
	return waiting
end

local function TimeLeft(entry)
	if entry.rollID then
		return (GetLootRollTimeLeft(entry.rollID) or 0) / 1000
	elseif entry.rollTime then
		return entry.rollTime / 1000 - (GetTime() - entry.startTime)
	end
	return 0
end

local details = CreateFrame("GameTooltip", "LootLensDetails", UIParent, "SharedNoHeaderTooltipTemplate")
local measure = frame:CreateFontString(nil, "ARTWORK", "GameTooltipText")
measure:Hide()
local hovered

local function PlayerRoll(entry, name)
	if entry.winner == name and entry.winRoll then
		return entry.winRoll
	end
	local player = entry.players[name]
	return player and player.roll
end

local function AddNames(entry, names, choice, compact)
	local players = entry.players
	table.sort(names, function(a, b)
		local ra, rb = PlayerRoll(entry, a) or -1, PlayerRoll(entry, b) or -1
		if ra ~= rb then
			return ra > rb
		end
		return a < b
	end)
	local icon = CHOICE_TEXTURES[choice]
	local prefix = icon and ("|T" .. icon .. ":15:15|t ") or ""
	local line = ""
	if compact and icon then
		line = prefix
	else
		details:AddLine(prefix .. LABELS[choice] .. " (" .. #names .. ")", 1, 0.82, 0.45)
	end
	for i, name in ipairs(names) do
		local player = players[name]
		local color = choice == "waiting" and GRAY or ClassHex(player.class)
		local text = color .. name .. "|r"
		local roll = PlayerRoll(entry, name)
		if roll and choice ~= "pass" then
			text = text .. (entry.winner == name and GOLD or WHITE) .. " (" .. roll .. ")|r"
		end
		if i < #names then
			text = text .. ","
		end
		local nextLine = i == 1 and line .. text or line .. " " .. text
		measure:SetText(nextLine)
		if i > 1 and measure:GetStringWidth() > 284 then
			details:AddLine(line, 1, 1, 1)
			line = text
		else
			line = nextLine
		end
	end
	details:AddLine(line, 1, 1, 1)
end

local function ShowDetails(row)
	local entry = row.entry
	if not entry or (ns.db.hideDetailsInCombat and InCombatLockdown()) then
		details:Hide()
		return
	end
	local groups, count = {}, 0
	for _, name in ipairs(entry.roster) do
		local choice = entry.players[name].choice or (entry.winner == name and "winner" or "waiting")
		if (choice ~= "pass" or ns.db.showPassed) and (choice ~= "waiting" or ns.db.showWaiting) then
			local names = groups[choice] or {}
			groups[choice] = names
			names[#names + 1] = name
			count = count + 1
		end
	end
	if count == 0 then
		details:Hide()
		return
	end
	details:SetOwner(row, "ANCHOR_NONE")
	details:ClearLines()
	details:ClearAllPoints()
	if UIParent:GetWidth() - frame:GetRight() < 320 then
		details:SetPoint("TOPRIGHT", frame, "TOPLEFT", -3, row:GetTop() - frame:GetTop())
	else
		details:SetPoint("TOPLEFT", frame, "TOPRIGHT", 3, row:GetTop() - frame:GetTop())
	end
	details:AddLine("Участников: " .. count, 0.75, 0.75, 0.75)
	for _, choice in ipairs(CHOICES) do
		local names = groups[choice]
		if names then
			AddNames(entry, names, choice, #entry.roster <= 5)
		end
	end
	details:Show()
end

local function RowEnter(row)
	hovered = row
	ShowDetails(row)
end

local function RowLeave(row)
	if hovered == row then
		hovered = nil
		details:Hide()
	end
end

local function ItemEnter(item)
	local entry = item:GetParent().entry
	if entry then
		item.tipLink = entry.link
		GameTooltip:SetOwner(item, "ANCHOR_RIGHT")
		GameTooltip:SetHyperlink(entry.link)
		GameTooltip:Show()
	end
end

local function ItemLeave(item)
	item.tipLink = nil
	if GameTooltip:IsOwned(item) then
		GameTooltip:Hide()
	end
end

local function RowClick(row)
	if row.entry and IsModifiedClick() then
		HandleModifiedItemClick(row.entry.link)
	end
end

local function UpdateTimer(row, entry)
	local seconds = TimeLeft(entry)
	row.right:SetText(seconds > 0 and format("%d с", ceil(seconds)) or "…")
end

local function SetItemRow(row, entry)
	row.entry = entry
	row.icon:SetTexture(entry.texture or QUESTION_MARK)
	local color = ITEM_QUALITY_COLORS[entry.quality] or ITEM_QUALITY_COLORS[1]
	row.border:SetVertexColor(color.r, color.g, color.b, 1)
	row.count:SetText(entry.count and entry.count > 1 and entry.count or "")
	row.choice:Hide()
	local prefix = entry.test and GOLD .. "[Тест]|r " or ""
	if entry.cancelled then
		row.text:SetText(GRAY .. "Розыгрыш отменён|r")
		row.right:SetText("")
	elseif not entry.done then
		local waiting = CountWaiting(entry)
		row.text:SetText(prefix .. GRAY .. (waiting > 0 and "Ждём выбора: " .. waiting or "Идёт розыгрыш") .. "|r")
		UpdateTimer(row, entry)
	elseif entry.winner then
		local winner = entry.players[entry.winner]
		local roll = PlayerRoll(entry, entry.winner)
		row.text:SetText(prefix .. ClassHex(winner and winner.class) .. entry.winner .. "|r")
		row.right:SetText(roll or "")
		local texture = winner and CHOICE_TEXTURES[winner.choice]
		if texture then
			row.choice:SetTexture(texture)
			row.choice:Show()
		end
	else
		row.text:SetText(prefix .. GRAY .. (entry.allPassed and "Все отказались" or "Нет результата") .. "|r")
		row.right:SetText("")
	end
	if row.item.tipLink and row.item.tipLink ~= entry.link and GameTooltip:IsOwned(row.item) then
		ItemEnter(row.item)
	end
end

for i = 1, NUM_ROWS do
	local row = CreateFrame("Button", nil, frame)
	row:SetHeight(ROW_HEIGHT)
	row:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
	row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	local divider = row:CreateTexture(nil, "BACKGROUND")
	divider:SetPoint("BOTTOMLEFT")
	divider:SetPoint("BOTTOMRIGHT")
	divider:SetHeight(1)
	divider:SetTexture("Interface\\Buttons\\WHITE8X8")
	divider:SetVertexColor(1, 1, 1, 0.09)

	row.item = CreateFrame("Button", nil, row)
	row.item:SetSize(20, 20)
	row.item:SetPoint("LEFT", 1, 0)
	row.border = row.item:CreateTexture(nil, "BACKGROUND")
	row.border:SetAllPoints()
	row.border:SetTexture("Interface\\Buttons\\WHITE8X8")
	row.icon = row.item:CreateTexture(nil, "ARTWORK")
	row.icon:SetPoint("TOPLEFT", 1, -1)
	row.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	row.count = row.item:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	row.count:SetPoint("BOTTOMRIGHT", 1, 0)
	row.item:SetScript("OnEnter", ItemEnter)
	row.item:SetScript("OnLeave", ItemLeave)
	row.item:SetScript("OnHide", ItemLeave)
	row.item:SetScript("OnClick", function() RowClick(row) end)

	row.right = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.right:SetPoint("RIGHT", -4, 0)
	row.right:SetJustifyH("RIGHT")
	row.choice = row:CreateTexture(nil, "ARTWORK")
	row.choice:SetSize(16, 16)
	row.choice:SetPoint("RIGHT", -30, 0)
	row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.text:SetPoint("LEFT", 28, 0)
	row.text:SetPoint("RIGHT", row.choice, "LEFT", -4, 0)
	row.text:SetJustifyH("LEFT")
	row.text:SetHeight(16)
	if row.text.SetWordWrap then
		row.text:SetWordWrap(false)
	end
	row:SetScript("OnClick", RowClick)
	row:SetScript("OnEnter", RowEnter)
	row:SetScript("OnLeave", RowLeave)
	row:SetScript("OnHide", RowLeave)
	rows[i] = row
end

local function AddEntries(source)
	for _, entry in ipairs(source) do
		if ns.PassesFilter(entry) then
			entries[#entries + 1] = entry
		end
	end
end

function Update()
	local collapsed = ns.db.collapsed
	if collapse.collapsed ~= collapsed then
		collapse.collapsed = collapsed
		local atlas = collapsed and "Campaign_HeaderIcon_Closed" or "Campaign_HeaderIcon_Open"
		collapse:SetNormalAtlas(atlas)
		collapse:SetPushedAtlas(atlas .. "Pressed")
	end
	wipe(entries)
	if not collapsed then
		AddEntries(ns.testEntries)
		AddEntries(ns.db.entries)
	end

	local count = #entries
	local visible = collapsed and 0 or math.max(1, math.min(count, NUM_ROWS))
	frame:SetHeight(HEADER_HEIGHT + (collapsed and 0 or visible * ROW_HEIGHT + 4))
	if count == 0 and not collapsed then
		empty:Show()
	else
		empty:Hide()
	end
	if collapsed then
		scroll:Hide()
	else
		FauxScrollFrame_Update(scroll, count, NUM_ROWS, ROW_HEIGHT)
	end
	local offset = count > NUM_ROWS and math.min(FauxScrollFrame_GetOffset(scroll), count - NUM_ROWS) or 0
	for i, row in ipairs(rows) do
		local entry = entries[offset + i]
		if entry then
			row:SetWidth(frame:GetWidth() - (count > NUM_ROWS and 40 or 16))
			SetItemRow(row, entry)
			row:Show()
		else
			row.entry = nil
			row:Hide()
		end
	end
	if hovered then
		ShowDetails(hovered)
	end
end

local elapsed = 0
frame:SetScript("OnUpdate", function(_, delta)
	elapsed = elapsed + delta
	if elapsed < 0.2 then
		return
	end
	elapsed = 0
	for _, row in ipairs(rows) do
		if row.entry and not row.entry.done then
			UpdateTimer(row, row.entry)
		end
	end
end)

frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event)
	if hovered and ns.db.hideDetailsInCombat then
		if event == "PLAYER_REGEN_DISABLED" then
			details:Hide()
		else
			ShowDetails(hovered)
		end
	end
end)

function ns.Refresh()
	if frame:IsShown() then
		Update()
	end
end

function ns.Show()
	frame:Show()
	Update()
end

function ns.Toggle()
	if frame:IsShown() then
		frame:Hide()
	else
		ns.Show()
	end
end

function ns.RestorePosition()
	local point = ns.db.point
	if type(point) == "table" and point[1] then
		frame:ClearAllPoints()
		frame:SetPoint(point[1], UIParent, point[2], point[3], point[4])
		AnchorTop()
	end
end
