local _, ns = ...

local floor = math.floor

local CLASS_IDS = { 2, 4, 3, 9, 7, 0, 5, 1, 16, 15, 12, 6, 11, 13, 8 }
local GRAY = "|cff808080"
local ENTRIES_NAME = "LootLensOptionsEntries"

local panel = CreateFrame("Frame", "LootLensOptions", InterfaceOptionsFramePanelContainer)
panel.name = "LootLens"
panel:Hide()
InterfaceOptions_AddCategory(panel)

local checks, built = {}
local dropdown, slider

function ns.OpenOptions()
	InterfaceOptionsFrame_OpenToCategory(panel)
	InterfaceOptionsFrame_OpenToCategory(panel)
end

local function Label(font, text, x, y)
	local label = panel:CreateFontString(nil, "ARTWORK", font)
	label:SetPoint("TOPLEFT", x, -y)
	label:SetText(text)
end

local function Check(name, text, x, y, get, set)
	local check = CreateFrame("CheckButton", "LootLensOptions" .. name, panel, "InterfaceOptionsCheckButtonTemplate")
	check:SetPoint("TOPLEFT", x, -y)
	_G[check:GetName() .. "Text"]:SetText(text)
	check:HookScript("OnClick", function(self)
		set(self:GetChecked() and true or false)
		ns.Refresh()
	end)
	check.get = get
	checks[#checks + 1] = check
end

local function Button(name, text, x, y, onClick)
	local button = CreateFrame("Button", "LootLensOptions" .. name, panel, "UIPanelButtonTemplate")
	button:SetWidth(150)
	button:SetHeight(22)
	button:SetPoint("TOPLEFT", x, -y)
	button:SetText(text)
	button:SetScript("OnClick", onClick)
end

local function QualityText(quality)
	return ITEM_QUALITY_COLORS[quality].hex .. _G["ITEM_QUALITY" .. quality .. "_DESC"] .. "|r"
end

local function SelectQuality(self)
	ns.db.minQuality = self.value
	UIDropDownMenu_SetSelectedValue(dropdown, self.value)
	UIDropDownMenu_SetText(dropdown, QualityText(self.value))
	ns.Refresh()
end

local function InitQuality()
	for quality = 0, 5 do
		local info = UIDropDownMenu_CreateInfo()
		info.text = QualityText(quality)
		info.value = quality
		info.func = SelectQuality
		info.checked = ns.db.minQuality == quality
		UIDropDownMenu_AddButton(info)
	end
end

local function SliderText(value)
	_G[ENTRIES_NAME .. "Text"]:SetText("Хранить розыгрышей: " .. value)
end

local function Build()
	Label("GameFontNormalLarge", "LootLens", 16, 16)
	Label("GameFontHighlightSmall", GRAY .. "Откройте /lootlens. Наведите на строку, чтобы увидеть броски, на значок — чтобы осмотреть предмет.|r", 16, 40)

	Label("GameFontNormal", "Окно", 16, 64)
	Check("AutoShow", "Открывать окно при розыгрыше", 20, 80, function()
		return ns.db.autoShow
	end, function(on)
		ns.db.autoShow = on
	end)
	Check("OnlyMine", "Показывать только роллы, в которых участвую", 20, 104, function()
		return ns.db.onlyMine
	end, function(on)
		ns.db.onlyMine = on
	end)
	Check("HideDetailsInCombat", "Скрывать подсказку с бросками в бою", 350, 104, function()
		return ns.db.hideDetailsInCombat
	end, function(on)
		ns.db.hideDetailsInCombat = on
	end)
	Check("Minimap", "Кнопка у миникарты", 350, 80, function()
		return not ns.db.minimap.hide
	end, function(on)
		ns.db.minimap.hide = not on
		if on then
			LibStub("LibDBIcon-1.0"):Show("LootLens")
		else
			LibStub("LibDBIcon-1.0"):Hide("LootLens")
		end
	end)

	Label("GameFontNormal", "Что показывать", 16, 140)
	Label("GameFontHighlight", "Качество не ниже", 24, 166)
	dropdown = CreateFrame("Frame", "LootLensOptionsQuality", panel, "UIDropDownMenuTemplate")
	dropdown:SetPoint("TOPLEFT", 150, -156)
	UIDropDownMenu_SetWidth(dropdown, 120)
	UIDropDownMenu_Initialize(dropdown, InitQuality)
	Check("HidePassed", "Не отображать отказавшихся", 20, 192, function()
		return not ns.db.showPassed
	end, function(on)
		ns.db.showPassed = not on
	end)
	Check("ShowWaiting", "Показывать тех, кто не нажал", 20, 216, function()
		return ns.db.showWaiting
	end, function(on)
		ns.db.showWaiting = on
	end)

	Label("GameFontHighlight", "Категории предметов", 24, 252)
	local shown = 0
	for _, classID in ipairs(CLASS_IDS) do
		local name = GetItemClassInfo(classID)
		if name then
			Check("Class" .. classID, name, 20 + (shown % 2) * 300, 270 + floor(shown / 2) * 24, function()
				return ns.db.classes[classID] ~= false
			end, function(on)
				if on then
					ns.db.classes[classID] = nil
				else
					ns.db.classes[classID] = false
				end
			end)
			shown = shown + 1
		end
	end

	Label("GameFontNormal", "История", 16, 480)
	slider = CreateFrame("Slider", ENTRIES_NAME, panel, "OptionsSliderTemplate")
	slider:SetPoint("TOPLEFT", 28, -520)
	slider:SetWidth(240)
	slider:SetMinMaxValues(10, 200)
	slider:SetValueStep(10)
	_G[ENTRIES_NAME .. "Low"]:SetText("10")
	_G[ENTRIES_NAME .. "High"]:SetText("200")
	slider:SetScript("OnValueChanged", function(_, value)
		value = floor(value + 0.5)
		SliderText(value)
		if value ~= ns.db.maxEntries then
			ns.db.maxEntries = value
			ns.TrimEntries()
			ns.Refresh()
		end
	end)
	Button("Clear", "Очистить историю", 290, 514, ns.ClearHistory)
	Button("Test", "Тестовый розыгрыш", 450, 514, ns.RunTest)
end

panel:SetScript("OnShow", function()
	if not built then
		built = true
		Build()
	end
	for _, check in ipairs(checks) do
		check:SetChecked(check.get())
	end
	UIDropDownMenu_SetSelectedValue(dropdown, ns.db.minQuality)
	UIDropDownMenu_SetText(dropdown, QualityText(ns.db.minQuality))
	slider:SetValue(ns.db.maxEntries)
	SliderText(ns.db.maxEntries)
end)

local launcher = LibStub("LibDataBroker-1.1"):NewDataObject("LootLens", {
	type = "launcher",
	icon = "Interface\\Icons\\INV_Misc_Dice_02",
	iconCoords = { 0.07, 0.93, 0.07, 0.93 },
	OnClick = function(_, mouseButton)
		if mouseButton == "RightButton" then
			ns.OpenOptions()
		else
			ns.Toggle()
		end
	end,
	OnTooltipShow = function(tooltip)
		tooltip:SetText("LootLens")
		tooltip:AddLine("ЛКМ: окно розыгрышей", 1, 1, 1)
		tooltip:AddLine("ПКМ: настройки", 1, 1, 1)
	end,
})

function ns.RegisterMinimapButton()
	LibStub("LibDBIcon-1.0"):Register("LootLens", launcher, ns.db.minimap)
end
