'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { runAddon } = require('./helpers/lua');

test('native dungeon objectives reuse the run, keep quest controls, and defer tracker changes in combat', () => {
	const { emitted } = runAddon({
		addons: [{ name: 'Polestar', files: ['Core/Init.lua', 'Core/Compat.lua', 'Theme/Theme.xml', 'Dungeons/Dungeons.lua', 'UI/UI.lua', 'UI/DungeonObjectives.lua'] }],
		before: `
			local create, module = CreateFrame
			local templateAvailable = false
			C_XMLUtil = C_XMLUtil or {}
			C_XMLUtil.GetTemplateInfo = function() return templateAvailable and {} end
			function CreateFrame(kind, name, parent, template)
				local f = create(kind, name, parent, template)
				if template ~= "ObjectiveTrackerModuleTemplate" then return f end
				module = f
				f.Header = stub.NewObject("Frame", nil, f)
				f.Header.Text = f.Header:CreateFontString()
				f.Header.MinimizeButton = stub.NewObject("Button", nil, f.Header)
				f.ContentsFrame = stub.NewObject("Frame", nil, f)
				f.fromHeaderOffsetY = -10
				function f:SetContainer(container) self.parentContainer = container; self:SetParent(container) end
				function f:SetHeader(text) self.Header.Text:SetText(text) end
				function f:IsCollapsed() return false end
				function f:LayoutBlock(block) block:SetHeight(block.height); block:Show(); return true end
				function f:MarkDirty()
					assert(not stub.inCombat, "native layout changed in combat")
					self.layouts = (self.layouts or 0) + 1
					self.availableHeight, self.contentsHeight = 260, 25
					self:LayoutContents()
					self:SetShown(not self.parentContainer:IsCollapsed())
				end
				return f
			end
			local function collapsible(closed)
				return {
					closed = closed,
					IsCollapsed = function(self) return self.closed end,
					SetCollapsed = function(self, value)
						assert(not stub.inCombat, "native tracker modified in combat")
						self.closed = value
					end,
				}
			end
			ObjectiveTrackerFrame = collapsible(true)
			function ObjectiveTrackerFrame:AddModule(m)
				assert(not stub.inCombat and not self.module and m.uiOrder == 0)
				self.module = m
				m:SetContainer(self)
			end
			function ObjectiveTrackerFrame:RemoveModule(m)
				assert(not stub.inCombat and self.module == m)
				self.module = nil
			end
			QuestObjectiveTracker = collapsible(false)
			CampaignQuestObjectiveTracker = collapsible(true)
		`,
		script: `
			local ns = Polestar
			local native = ns.UI.DungeonObjectives
			local enabled, optIn, gamepad, kind, key = true, false, false, "party", "sample"
			local restoredKey, checks = "sample", 0
			local dead = {}
			ns.GamepadUI = function() return gamepad end
			ns.UI.Trackers = { Get = function(_, prop)
				if prop == "enabled" then return enabled end
				if prop == "nativeObjectives" then return optIn end
			end }
			ns.Compat.IsInInstance = function() return kind ~= "none", kind end
			ns.Compat.GetItemName = function() return "Sample sword" end
			C_Item = C_Item or {}
			C_Item.GetItemIconByID = function() return 134400 end
			GameTooltip.SetHyperlink = function(self, link) self.link = link end
			local bosses = { { order = 2, name = "First boss", loot = { 19 } }, { order = 4, name = "Optional", role = "rare" } }
			ns.Dungeons.Bosses = function() return bosses end
			ns.Dungeons.Get = function(k) if k == "sample" then return { name = "Sample dungeon" } end end
			ns.Dungeons.Run = {
				Key = function() return key end,
				IsDefeated = function(order) return dead[order] end,
				Check = function()
					checks = checks + 1
					key = restoredKey
					ns.Fire("DUNGEON_RUN_CHANGED")
				end,
			}
			local changes = {}
			ns.On("DUNGEON_OBJECTIVES_CHANGED", function(value) changes[#changes + 1] = value end)
			local function update() ns.Fire("DUNGEON_RUN_CHANGED") end

			update()
			assert(not native.IsActive() and not module, "opt-in only")
			optIn, gamepad, templateAvailable = true, true, true
			update()
			assert(not native.IsActive() and not module, "avoid the gamepad tracker")
			gamepad, templateAvailable = false, false
			update()
			assert(not native.IsActive() and not module, "missing template")
			templateAvailable, key, stub.inCombat = true, nil, true
			update()
			assert(not native.IsActive(), "defer entering in combat")
			stub.inCombat = false
			stub.fire("PLAYER_REGEN_ENABLED")
			assert(checks == 1 and native.IsActive() and ObjectiveTrackerFrame.module == module, "retry the dungeon run")
			assert(not ObjectiveTrackerFrame:IsCollapsed() and QuestObjectiveTracker:IsCollapsed()
				and CampaignQuestObjectiveTracker:IsCollapsed(), "open the tracker and collapse quest sections")
			assert(module.Header.Text:GetText() == "Sample dungeon" and module.count:GetText() == "0/1"
				and #module.rows == 1, "native header and its regular encounters")
			local layouts = module.layouts
			update()
			assert(module.layouts == layouts, "unchanged roster does not relayout")

			stub.inCombat, dead[2] = true, true
			update()
			assert(module.count:GetText() == "1/1" and module.rows[1].mark:IsShown(), "kill repaint in combat")
			stub.inCombat = false
			stub.fire("PLAYER_REGEN_ENABLED")
			QuestObjectiveTracker:SetCollapsed(false)
			update()
			assert(not QuestObjectiveTracker:IsCollapsed(), "preserve a manual quest expansion")

			stub.RunScript(module.rows[1], "OnClick")
			local item
			for _, frame in ipairs(stub.frames) do if frame.item == 19 then item = frame end end
			assert(item and item:IsShown() and item.text:GetText() == "Sample sword", "show the curated item")
			stub.RunScript(item, "OnEnter")
			assert(GameTooltip.link == "item:19", "use the native item tooltip")

			kind, key, stub.inCombat = "none", nil, true
			update()
			assert(native.IsActive() and module:IsShown(), "defer leaving in combat")
			stub.inCombat = false
			stub.fire("PLAYER_REGEN_ENABLED")
			assert(not native.IsActive() and not module:IsShown() and ObjectiveTrackerFrame:IsCollapsed(),
				"release the tracker and restore its old state")
			assert(not QuestObjectiveTracker:IsCollapsed() and CampaignQuestObjectiveTracker:IsCollapsed(),
				"restore only the changed quest sections")

			kind, key = "raid", "sample"
			update()
			assert(not native.IsActive(), "parties only")
			kind = "party"
			update()
			assert(native.IsActive() and QuestObjectiveTracker:IsCollapsed(), "re-enter")
			enabled = false
			ns.Fire("SETTING_CHANGED", "trackers.dungeon.enabled")
			assert(not native.IsActive() and not QuestObjectiveTracker:IsCollapsed(), "restore when disabled")

			enabled = true
			update()
			assert(native.IsActive(), "reactivate with the tracker setting")
			ns.Set("dungeons.enabled", false)
			assert(not native.IsActive() and not QuestObjectiveTracker:IsCollapsed(), "turn off with the dungeon journal")
			emit(changes)
			emit(#stub.underGameFrames)
		`,
	});
	assert.deepEqual(emitted, [[true, false, true, false, true, false], 0]);
});
