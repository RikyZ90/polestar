-- The dungeon's boss list as a native All Objectives section.
local ADDON, ns = ...
local UI, L = ns.UI, ns.L
local Dungeons, C = ns.Dungeons, ns.Compat
local Native = {}
UI.DungeonObjectives = Native

local TEMPLATE = "ObjectiveTrackerModuleTemplate"
local ROW, LOOT_ROW, VISIBLE_ROWS = 18, 24, 8
local panel, loot, activeTracker, activeKey, activeRoster
local questStates, openedTracker
local deferred = false

function Native.IsActive() return activeTracker ~= nil end

local function hideTooltip(row)
	if GameTooltip:GetOwner() == row then GameTooltip:Hide() end
end

local function rowLabel(row, font)
	local text = row:CreateFontString(nil, "OVERLAY", font)
	text:SetPoint("LEFT", 26, 0)
	text:SetPoint("RIGHT", -8, 0)
	text:SetJustifyH("LEFT")
	text:SetWordWrap(false)
	return text
end

local function setLootName(row)
	row.text:SetText(C.GetItemName(row.item) or (L["Item %d"]):format(row.item))
end

local function makeLootRow(index)
	local row = CreateFrame("Button", nil, loot.list.Child)
	row:SetPoint("TOPLEFT", 0, -(index - 1) * LOOT_ROW)
	row:SetPoint("TOPRIGHT", 0, -(index - 1) * LOOT_ROW)
	row:SetHeight(LOOT_ROW)
	row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(18, 18)
	row.icon:SetPoint("LEFT", 2, 0)
	row.text = rowLabel(row, "GameFontHighlightSmall")
	row:SetScript("OnEnter", ns.Safe(function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetHyperlink("item:" .. self.item)
		GameTooltip:Show()
	end))
	row:SetScript("OnLeave", hideTooltip)
	row:SetScript("OnHide", hideTooltip)
	loot.rows[index] = row
	return row
end

local function openLoot(row)
	local boss = row.boss
	hideTooltip(row)
	if loot and loot:IsShown() and loot.boss == boss then loot:Hide(); return end
	local W = ns.Widgets
	if not loot then
		loot = CreateFrame("Frame", nil, UIParent)
		loot:SetFrameStrata("DIALOG")
		loot:SetClampedToScreen(true)
		loot:SetWidth(264)
		loot:EnableMouse(true)
		local bg = loot:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.08, 0.06, 0.04, 0.97)
		local close = CreateFrame("Button", nil, loot, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT")
		close:SetScript("OnClick", function() loot:Hide() end)
		loot.title = loot:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		loot.title:SetPoint("TOPLEFT", 10, -10)
		loot.title:SetPoint("RIGHT", close, "LEFT", -4, 0)
		loot.title:SetJustifyH("LEFT")
		loot.title:SetWordWrap(false)
		loot.empty = loot:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		loot.empty:SetPoint("TOPLEFT", 10, -34)
		loot.empty:SetText(L["No known drops"])
		loot.list = W.Scroll(loot)
		loot.list:SetPoint("TOPLEFT", 8, -32)
		loot.list:SetPoint("TOPRIGHT", -8, -32)
		loot.list.Child:SetWidth(238)
		loot.rows = {}
	end

	loot.boss = boss
	loot:ClearAllPoints()
	loot:SetPoint("TOPRIGHT", row, "TOPLEFT", -6, 0)
	loot.title:SetText(boss.name or L["Boss"])
	local items = boss.loot or {}
	for index, id in ipairs(items) do
		local item = loot.rows[index] or makeLootRow(index)
		item.item = id
		local icon = C_Item and C_Item.GetItemIconByID and C.Readable(C_Item.GetItemIconByID(id))
		item.icon:SetTexture(icon or 134400)
		setLootName(item)
		item:Show()
		C.RequestItem(id)
	end
	for index = #items + 1, #loot.rows do loot.rows[index]:Hide() end
	local height = math.max(LOOT_ROW, math.min(VISIBLE_ROWS, #items) * LOOT_ROW)
	loot.empty:SetShown(#items == 0)
	loot.list:SetShown(#items > 0)
	loot.list:SetHeight(height)
	W.SetScrollContent(loot.list, #items * LOOT_ROW, height)
	W.ScrollTo(loot.list, 0)
	loot:SetHeight(height + 38)
	loot:Show()
end

local function makeBossRow(index)
	local row = ns.CreateFrameUnder("Button", nil, panel.list.body)
	row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW)
	row:SetPoint("TOPRIGHT", 0, -(index - 1) * ROW)
	row:SetHeight(ROW)
	row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	row.mark = row:CreateTexture(nil, "ARTWORK")
	row.mark:SetPoint("LEFT", 7, 0)
	row.mark:SetSize(13, 13)
	row.mark:SetAtlas("UI-LFG-ReadyMark-Raid")
	row.text = rowLabel(row, "ObjectiveTrackerLineFont")
	row:SetScript("OnClick", ns.Safe(openLoot))
	row:SetScript("OnEnter", ns.Safe(function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(self.boss.name or L["Boss"])
		GameTooltip:AddLine(self.defeated and L["Defeated"] or L["Defeat not confirmed for this visit"])
		GameTooltip:AddLine(L["Click to view loot"])
		GameTooltip:Show()
	end))
	row:SetScript("OnLeave", hideTooltip)
	row:SetScript("OnHide", hideTooltip)
	panel.rows[index] = row
	return row
end

local function scrollTo(list, offset)
	local maxOffset = math.max(0, list.body:GetHeight() - list:GetHeight())
	list:SetVerticalScroll(math.max(0, math.min(maxOffset, offset)))
end

local function layout(module)
	local list = module.list
	local room = module.availableHeight - module.contentsHeight + module.fromHeaderOffsetY
	-- Retain this section's header when the container or the section is collapsed.
	module.hasContents = module.availableHeight >= module.contentsHeight
	if module:IsCollapsed() or module.parentContainer:IsCollapsed() or room < ROW then
		list:Hide()
		return
	end
	-- Leave room for the collapsed quest headers under the boss list.
	local rows = math.max(1, math.floor((room - 126) / ROW))
	list.height = math.min(module.bossCount, VISIBLE_ROWS, rows) * ROW
	if module:LayoutBlock(list) then
		list:UpdateScrollChildRect()
		scrollTo(list, list:GetVerticalScroll())
	else
		list:Hide()
	end
end

local function buildPanel()
	local module = ns.CreateFrameUnder("Frame", nil, nil, TEMPLATE)
	module.uiOrder = 0
	module.LayoutContents = layout
	module.rows = {}
	module.Header.Text:SetWidth(181)
	module.count = module.Header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	module.count:SetPoint("RIGHT", module.Header.MinimizeButton, "LEFT", -5, 0)

	local list = ns.CreateFrameUnder("ScrollFrame", nil, module.ContentsFrame)
	list.offsetX = 7
	list.body = ns.CreateFrameUnder("Frame", nil, list)
	list.body:SetSize(246, 1)
	list:SetScrollChild(list.body)
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", ns.Safe(function(self, delta)
		scrollTo(self, self:GetVerticalScroll() - delta * ROW)
	end))
	module.list = list
	module:HookScript("OnHide", function() if loot then loot:Hide() end end)
	module.ContentsFrame:HookScript("OnHide", function() if loot then loot:Hide() end end)
	return module
end

local function activate(tracker)
	activeTracker = tracker
	questStates = {}
	for _, quest in pairs({ QuestObjectiveTracker, CampaignQuestObjectiveTracker }) do
		if quest.IsCollapsed and quest.SetCollapsed and not quest:IsCollapsed() then
			questStates[#questStates + 1] = quest
			quest:SetCollapsed(true)
		end
	end
	tracker:AddModule(panel)
	openedTracker = tracker:IsCollapsed()
	if openedTracker then tracker:SetCollapsed(false) end
	ns.Fire("DUNGEON_OBJECTIVES_CHANGED", true)
end

local function deactivate()
	if not activeTracker then return end
	local tracker = activeTracker
	activeTracker, activeKey, activeRoster = nil, nil, nil
	tracker:RemoveModule(panel)
	panel:Hide()
	for _, quest in ipairs(questStates) do
		if quest:IsCollapsed() then quest:SetCollapsed(false) end
	end
	if openedTracker and not tracker:IsCollapsed() then tracker:SetCollapsed(true) end
	questStates, openedTracker = nil, nil
	ns.Fire("DUNGEON_OBJECTIVES_CHANGED", false)
end

local function inNativeDungeon(tracker)
	local options = UI.Trackers
	if not (options and options.Get("dungeon", "nativeObjectives") and options.Get("dungeon", "enabled") ~= false
		and Dungeons.IsEnabled() and not ns.Hidden() and not ns.GamepadUI()
		and tracker and tracker.AddModule and tracker.RemoveModule and tracker.IsCollapsed and tracker.SetCollapsed) then
		return false
	end
	local inside, kind = C.IsInInstance()
	return inside and kind == "party"
end

local function paintDefeats(run)
	local defeated = 0
	for index = 1, panel.bossCount do
		local row = panel.rows[index]
		row.defeated = not not run.IsDefeated(row.boss.order)
		row.mark:SetShown(row.defeated)
		if row.defeated then defeated = defeated + 1 end
	end
	panel.count:SetText(("%d/%d"):format(defeated, panel.bossCount))
end

local function refresh()
	local tracker, run = ObjectiveTrackerFrame, Dungeons.Run
	local inDungeon = inNativeDungeon(tracker)
	local key = inDungeon and run and run.IsDefeated and run.Key()
	if (inDungeon or activeTracker) and C.InCombat() then
		if activeKey and key == activeKey then paintDefeats(run) end
		deferred = true
		return
	end
	deferred = false
	local roster = key and Dungeons.Bosses(key)
	if activeTracker and tracker == activeTracker and key == activeKey and roster == activeRoster then
		paintDefeats(run)
		return
	end
	local dungeon = key and Dungeons.Get(key)
	if not dungeon then deactivate(); return end

	local bosses = {}
	for _, boss in ipairs(roster) do
		if not boss.role and type(boss.order) == "number" then bosses[#bosses + 1] = boss end
	end
	if #bosses == 0 then deactivate(); return end
	if not panel then
		if not (C_XMLUtil and C_XMLUtil.GetTemplateInfo and C_XMLUtil.GetTemplateInfo(TEMPLATE)) then return end
		panel = buildPanel()
	end

	if activeKey ~= key then
		if loot then loot:Hide() end
		scrollTo(panel.list, 0)
		activeKey = key
	end
	activeRoster = roster
	panel:SetHeader(dungeon.name)
	for index, boss in ipairs(bosses) do
		local row = panel.rows[index] or makeBossRow(index)
		row.boss = boss
		row.text:SetText(boss.name or L["Boss"])
		row:Show()
	end
	for index = #bosses + 1, #panel.rows do panel.rows[index]:Hide() end
	panel.bossCount = #bosses
	panel.list.body:SetHeight(#bosses * ROW)
	paintDefeats(run)

	if not activeTracker then activate(tracker) end
	panel:MarkDirty()
end

ns.On("DUNGEON_RUN_CHANGED", refresh)
ns.On("POLESTAR_HIDDEN", refresh)
ns.On("SETTING_CHANGED", function(path)
	if path == "" or path == "dungeons" or path == "dungeons.enabled" or path == "trackers" or path == "trackers.dungeon"
		or path == "trackers.dungeon.enabled" or path == "trackers.dungeon.nativeObjectives" then refresh() end
end)
ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
	local run = Dungeons.Run
	if run and run.Check and not run.Key() and inNativeDungeon(ObjectiveTrackerFrame) and not C.InCombat() then
		run.Check()
	end
	if deferred then refresh() end
end)
ns.RegisterEvent("GET_ITEM_INFO_RECEIVED", function(_, id)
	if not (loot and loot:IsShown()) then return end
	for _, row in ipairs(loot.rows) do
		if row.item == id and row:IsShown() then setLootName(row) end
	end
end)
