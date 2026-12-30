local _, addon = ...

-- Blizzard's RaidFrame isn't reused here: its member buttons are secure, and putting them inside
-- FriendsFrame would make the whole friends window protected, so it couldn't open in combat.

local ROW_WIDTH, ROW_HEIGHT = 156, 14
local GROUP_WIDTH, GROUP_HEIGHT = 162, 80
local GROUPS_TOP_OFFSET = -58
local GROUP_COLUMN_OFFSET = 8
local GROUP_ROW_SPACING = 94
local CLASS_TAB_SPACING = 30
local CLASS_TABS_WIDTH = 34
local READY_CHECK_FADE_TIME = 1.5

local GROUP_BUTTON_ART = "Interface\\RaidFrame\\UI-RaidFrame-GroupButton"
local RANK_ICONS = {
	[1] = "Interface\\GroupFrame\\UI-Group-AssistantIcon",
	[2] = "Interface\\GroupFrame\\UI-Group-LeaderIcon",
}
local ROLE_ICONS = {
	MAINTANK = "Interface\\GroupFrame\\UI-Group-MainTankIcon",
	MAINASSIST = "Interface\\GroupFrame\\UI-Group-MainAssistIcon",
}

local RAID_EVENTS = {
	"GROUP_ROSTER_UPDATE",
	"PARTY_LEADER_CHANGED",
	"PARTY_LFG_RESTRICTED",
	"PLAYER_ROLES_ASSIGNED",
	"UNIT_CONNECTION",
	"UNIT_LEVEL",
	"UPDATE_INSTANCE_INFO",
	"READY_CHECK",
	"READY_CHECK_CONFIRM",
	"READY_CHECK_FINISHED",
}

local raidView, description
local convertButton, raidInfoButton, readyCheckButton, allAssistCheck
local groups, rows, classTabs = {}, {}, {}
local draggedRow, targetSlot

local function CanManageRaid()
	return UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
end

-- Moving members ----------------------------------------------------------------------------

local function PlaceRow(row)
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", row.slot, "TOPLEFT")
end

local function SetTargetSlot(slot)
	if targetSlot == slot then
		return
	end
	if targetSlot then
		targetSlot:UnlockHighlight()
	end
	targetSlot = slot
	if targetSlot then
		targetSlot:LockHighlight()
	end
end

local function FindSlotUnderMouse()
	for _, group in ipairs(groups) do
		for _, slot in ipairs(group.slots) do
			if slot:IsMouseOver() then
				return slot
			end
		end
	end
end

local function StopDragging()
	local row = draggedRow
	draggedRow = nil
	raidView:SetScript("OnUpdate", nil)
	SetTargetSlot(nil)
	row:StopMovingOrSizing()
	row:SetFrameStrata(raidView:GetFrameStrata())
	PlaceRow(row)
	return row
end

local function Row_OnDragStart(row)
	if not CanManageRaid() or InCombatLockdown() then
		return
	end
	GameTooltip:Hide()
	draggedRow = row
	row:SetFrameStrata("HIGH")
	row:StartMoving()
	raidView:SetScript("OnUpdate", function()
		SetTargetSlot(FindSlotUnderMouse())
	end)
end

local function Row_OnDragStop(row)
	if draggedRow ~= row then
		return
	end
	local slot = FindSlotUnderMouse()
	StopDragging()
	if not slot or slot.group.index == row.subgroup or not CanManageRaid() or InCombatLockdown() then
		return
	end
	if slot.row then
		SwapRaidSubgroup(row.raidIndex, slot.row.raidIndex)
	else
		SetRaidSubgroup(row.raidIndex, slot.group.index)
	end
end

-- Member menu -------------------------------------------------------------------------------

local function GetMemberActions(row)
	local actions = {}
	local isLeader, isAssistant = UnitIsGroupLeader("player"), UnitIsGroupAssistant("player")
	local isSelf = UnitIsUnit(row.unit, "player")
	local name = row.name
	if isLeader and not isSelf then
		table.insert(actions, { text = SET_RAID_LEADER, run = function() C_PartyInfo.PromoteToLeader(name, true) end })
		if not IsEveryoneAssistant() then
			if row.rank == 1 then
				table.insert(actions, { text = DEMOTE, run = function() C_PartyInfo.DemoteAssistant(name, true) end })
			else
				table.insert(actions, { text = SET_RAID_ASSISTANT, run = function() C_PartyInfo.PromoteToAssistant(name, true) end })
			end
		end
	end
	local canRemove = not isSelf and (isLeader or (isAssistant and row.rank == 0))
	if canRemove and not UnitPopupSharedUtil.HasLFGRestrictions() then
		table.insert(actions, { text = REMOVE, run = function() C_PartyInfo.UninviteUnit(name, nil, true) end })
	end
	return actions
end

local function Row_OnClick(row)
	if not row.name then
		return
	end
	local actions = GetMemberActions(row)
	if #actions == 0 then
		return
	end
	MenuUtil.CreateContextMenu(row, function(_, menu)
		menu:CreateTitle(row.name)
		for _, action in ipairs(actions) do
			menu:CreateButton(action.text, action.run)
		end
	end)
end

local function Row_OnEnter(row)
	if draggedRow then
		return
	end
	GameTooltip_SetDefaultAnchor(GameTooltip, row)
	GameTooltip:SetUnit(row.unit)
	GameTooltip:Show()
end

-- Groups ------------------------------------------------------------------------------------

local function SetGroupButtonHighlight(button)
	button:SetHighlightTexture(GROUP_BUTTON_ART, "ADD")
	button:GetHighlightTexture():SetTexCoord(0, 0.640625, 0.5, 0.9375)
end

local function CreateGroup(groupIndex)
	local group = CreateFrame("Frame", nil, raidView)
	group.index = groupIndex
	group:SetSize(GROUP_WIDTH, GROUP_HEIGHT)
	local offsetY = GROUPS_TOP_OFFSET - math.floor((groupIndex - 1) / 2) * GROUP_ROW_SPACING
	if groupIndex % 2 == 1 then
		group:SetPoint("TOPRIGHT", raidView, "TOP", -GROUP_COLUMN_OFFSET, offsetY)
	else
		group:SetPoint("TOPLEFT", raidView, "TOP", GROUP_COLUMN_OFFSET, offsetY)
	end

	local outline = group:CreateTexture(nil, "BACKGROUND")
	outline:SetTexture("Interface\\RaidFrame\\UI-RaidFrame-GroupOutline")
	outline:SetTexCoord(0, 0.6640625, 0, 0.625)
	outline:SetAllPoints()

	local label = group:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	label:SetPoint("BOTTOM", group, "TOP", 0, 1)
	label:SetText(GROUP .. " " .. groupIndex)

	group.slots = {}
	for slotIndex = 1, MEMBERS_PER_RAID_GROUP do
		local slot = CreateFrame("Button", nil, group)
		slot.group = group
		slot:SetSize(ROW_WIDTH, ROW_HEIGHT)
		slot:SetPoint("TOPLEFT", 3, -3 - (slotIndex - 1) * (ROW_HEIGHT + 1))
		SetGroupButtonHighlight(slot)
		local emptyText = slot:CreateFontString(nil, "BACKGROUND", "GameFontDarkGraySmall")
		emptyText:SetPoint("CENTER")
		emptyText:SetText(EMPTY)
		group.slots[slotIndex] = slot
	end
	return group
end

local function CreateRow(raidIndex)
	local row = CreateFrame("Button", nil, raidView)
	row.raidIndex = raidIndex
	row.unit = "raid" .. raidIndex
	row:SetSize(ROW_WIDTH, ROW_HEIGHT)
	row:SetFrameLevel(raidView:GetFrameLevel() + 5)
	row:SetMovable(true)
	row:SetClampedToScreen(true)
	row:RegisterForDrag("LeftButton")
	row:RegisterForClicks("RightButtonUp")
	row:SetNormalTexture(GROUP_BUTTON_ART)
	row:GetNormalTexture():SetTexCoord(0, 0.640625, 0, 0.4375)
	SetGroupButtonHighlight(row)

	row.nameText = addon.CreateRowText(row, "GameFontNormalSmall", 29, 50, "LEFT")
	row.levelText = addon.CreateRowText(row, "GameFontNormalSmall", 81, 23, "CENTER")
	row.classText = addon.CreateRowText(row, "GameFontNormalSmall", 106, 50, "CENTER")

	row.rankIcon = row:CreateTexture(nil, "OVERLAY")
	row.rankIcon:SetSize(11, 11)
	row.rankIcon:SetPoint("LEFT", 2, 0)
	row.roleIcon = row:CreateTexture(nil, "OVERLAY")
	row.roleIcon:SetSize(11, 11)

	row.readyCheck = CreateFrame("Frame", nil, row, "ReadyCheckStatusTemplate")
	row.readyCheck.useRaidIcons = true
	row.readyCheck:SetSize(14, 14)
	row.readyCheck:SetPoint("LEFT", 13, 0)
	row.readyCheck:Hide()

	row:SetScript("OnDragStart", Row_OnDragStart)
	row:SetScript("OnDragStop", Row_OnDragStop)
	row:SetScript("OnClick", Row_OnClick)
	row:SetScript("OnEnter", Row_OnEnter)
	row:SetScript("OnLeave", GameTooltip_Hide)
	row:Hide()
	return row
end

local function UpdateReadyCheck(row)
	local status = GetReadyCheckStatus(row.unit)
	if status == "ready" then
		ReadyCheck_Confirm(row.readyCheck, 1)
	elseif status == "notready" then
		ReadyCheck_Confirm(row.readyCheck, 0)
	elseif status then
		ReadyCheck_Start(row.readyCheck)
	else
		row.readyCheck:Hide()
	end
	local isSlotTaken = status and row.rank > 0
	row.roleIcon:SetShown(row.role ~= nil and not isSlotTaken)
end

local function FinishReadyChecks()
	for _, row in ipairs(rows) do
		if row:IsShown() and row.readyCheck:IsShown() then
			ReadyCheck_Finish(row.readyCheck, DEFAULT_READY_CHECK_STAY_TIME, READY_CHECK_FADE_TIME, UpdateReadyCheck, row)
		end
	end
end

local function GetMemberColor(classFile, isOnline, isDead)
	if not isOnline then
		return GRAY_FONT_COLOR
	elseif isDead then
		return RED_FONT_COLOR
	end
	return classFile and RAID_CLASS_COLORS[classFile] or NORMAL_FONT_COLOR
end

local function UpdateRow(row, membersByClass)
	local name, rank, subgroup, level, className, classFile, _, isOnline, isDead, role = GetRaidRosterInfo(row.raidIndex)
	local group = groups[subgroup]
	local slot = group and group.slots[group.memberCount + 1]
	if not slot then
		row:Hide()
		return
	end
	group.memberCount = group.memberCount + 1
	slot.row = row
	row.slot = slot
	row.name, row.rank, row.subgroup, row.role = name, rank, subgroup, role

	row.nameText:SetText(name or UNKNOWN)
	row.levelText:SetText(level and level > 0 and level or "")
	row.classText:SetText(className or "")
	local color = GetMemberColor(classFile, isOnline, isDead)
	row.nameText:SetTextColor(color.r, color.g, color.b)
	row.levelText:SetTextColor(color.r, color.g, color.b)
	row.classText:SetTextColor(color.r, color.g, color.b)

	row.rankIcon:SetTexture(RANK_ICONS[rank])
	row.rankIcon:SetShown(rank > 0)
	row.roleIcon:SetTexture(ROLE_ICONS[role])
	row.roleIcon:SetPoint("LEFT", rank > 0 and 12 or 2, 0)
	UpdateReadyCheck(row)

	if classFile and membersByClass[classFile] then
		table.insert(membersByClass[classFile], name or UNKNOWN)
	end
	if row ~= draggedRow then
		PlaceRow(row)
	end
	row:Show()
end

-- Class tabs --------------------------------------------------------------------------------

local function ClassTab_OnEnter(tab)
	GameTooltip:SetOwner(tab, "ANCHOR_RIGHT")
	local className = LOCALIZED_CLASS_NAMES_MALE[tab.classFile] or tab.classFile
	GameTooltip:SetText(("%s (%d)"):format(className, #tab.members), 1, 1, 1)
	if #tab.members > 0 then
		GameTooltip:AddLine(table.concat(tab.members, ", "), NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true)
	end
	GameTooltip:Show()
end

local function CreateClassTab(tabIndex, classFile)
	local tab = CreateFrame("Frame", nil, raidView)
	tab.classFile = classFile
	tab.members = {}
	tab:SetSize(24, 26)
	tab:SetPoint("BOTTOMLEFT", raidView, "BOTTOMRIGHT", 0, 16 + (#CLASS_SORT_ORDER - tabIndex) * CLASS_TAB_SPACING)
	tab:EnableMouse(true)

	local background = tab:CreateTexture(nil, "BACKGROUND")
	background:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
	background:SetSize(40, 40)
	background:SetPoint("TOPLEFT")

	tab.icon = tab:CreateTexture(nil, "BORDER")
	tab.icon:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
	tab.icon:SetTexCoord(unpack(CLASS_ICON_TCOORDS[classFile]))
	tab.icon:SetSize(18, 18)
	tab.icon:SetPoint("LEFT", 2, -4)

	tab.count = tab:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	tab.count:SetPoint("BOTTOMRIGHT", tab.icon, "BOTTOMRIGHT", 2, 0)

	tab:SetScript("OnEnter", ClassTab_OnEnter)
	tab:SetScript("OnLeave", GameTooltip_Hide)
	return tab
end

local function UpdateClassTabs(isInRaid, membersByClass)
	for _, tab in ipairs(classTabs) do
		tab.members = membersByClass[tab.classFile]
		local hasMembers = #tab.members > 0
		tab.icon:SetDesaturated(not hasMembers)
		tab.icon:SetAlpha(hasMembers and 1 or 0.5)
		tab.count:SetText(hasMembers and #tab.members or "")
		tab:SetShown(isInRaid)
	end
end

-- Buttons -----------------------------------------------------------------------------------

local function AllAssistCheck_OnClick(check)
	PlaySound(check:GetChecked() and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
	C_PartyInfo.SetEveryoneIsAssistant(check:GetChecked())
end

local function AllAssistCheck_OnEnter(check)
	GameTooltip:SetOwner(check, "ANCHOR_RIGHT")
	GameTooltip:SetText(ALL_ASSIST_DESCRIPTION, nil, nil, nil, nil, true)
	if not check:IsEnabled() then
		GameTooltip:AddLine(ALL_ASSIST_NOT_LEADER_ERROR, RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b, true)
	end
	GameTooltip:Show()
end

local function CreateButtons()
	raidInfoButton = addon.CreatePanelButton(raidView, RAID_INFO, 90, function()
		RaidInfoFrame:SetShown(not RaidInfoFrame:IsShown())
	end)
	raidInfoButton:SetPoint("TOPRIGHT", -7, -24)

	readyCheckButton = addon.CreatePanelButton(raidView, READY_CHECK, 90, function()
		C_PartyInfo.DoReadyCheck()
	end)
	readyCheckButton:SetPoint("RIGHT", raidInfoButton, "LEFT", -2, 0)

	convertButton = addon.CreatePanelButton(raidView, CONVERT_TO_RAID, 115, function()
		C_PartyInfo.ConvertToRaid()
	end)
	convertButton:SetPoint("BOTTOMRIGHT", -7, 5)

	allAssistCheck = CreateFrame("CheckButton", nil, raidView, "UICheckButtonTemplate")
	allAssistCheck:SetSize(24, 24)
	allAssistCheck:SetPoint("TOPLEFT", 58, -23)
	allAssistCheck:SetHitRectInsets(0, -30, 0, 0)
	allAssistCheck:SetMotionScriptsWhileDisabled(true)
	allAssistCheck.Text:SetText(ALL_ASSIST_LABEL)
	allAssistCheck:SetScript("OnClick", AllAssistCheck_OnClick)
	allAssistCheck:SetScript("OnEnter", AllAssistCheck_OnEnter)
	allAssistCheck:SetScript("OnLeave", GameTooltip_Hide)
end

local function UpdateButtons(isInRaid)
	local isLeader = UnitIsGroupLeader("player")
	raidInfoButton:SetEnabled(GetNumSavedInstances() + GetNumSavedWorldBosses() > 0)
	readyCheckButton:SetShown(IsInGroup() and CanManageRaid())
	convertButton:SetShown(not isInRaid)
	convertButton:SetEnabled(C_PartyInfo.AllowedToDoPartyConversion(true))
	allAssistCheck:SetShown(isInRaid)
	allAssistCheck:SetChecked(IsEveryoneAssistant())
	allAssistCheck:SetEnabled(isLeader)
	allAssistCheck.Text:SetFontObject(isLeader and GameFontNormalSmall or GameFontDisableSmall)
end

-- Raid view ---------------------------------------------------------------------------------

local function UpdateRaidView()
	local isInRaid = IsInRaid()
	local memberCount = isInRaid and GetNumGroupMembers() or 0
	if draggedRow and draggedRow.raidIndex > memberCount then
		StopDragging()
	end

	for _, group in ipairs(groups) do
		group.memberCount = 0
		for _, slot in ipairs(group.slots) do
			slot.row = nil
		end
		group:SetShown(isInRaid)
	end
	local membersByClass = {}
	for _, classFile in ipairs(CLASS_SORT_ORDER) do
		membersByClass[classFile] = {}
	end
	for raidIndex, row in ipairs(rows) do
		if raidIndex <= memberCount then
			UpdateRow(row, membersByClass)
		else
			row:Hide()
		end
	end
	UpdateClassTabs(isInRaid, membersByClass)
	UpdateButtons(isInRaid)

	description:SetShown(not isInRaid)
	FriendsFrameInset:SetShown(not isInRaid)
	RaidInfoFrame:ClearAllPoints()
	RaidInfoFrame:SetPoint("TOPLEFT", raidView, "TOPRIGHT", isInRaid and CLASS_TABS_WIDTH or 0, -28)
end

local function RaidView_OnEvent(_, event, unit)
	if event == "READY_CHECK_FINISHED" then
		FinishReadyChecks()
	elseif event == "UPDATE_INSTANCE_INFO" then
		UpdateButtons(IsInRaid())
	elseif (event == "UNIT_CONNECTION" or event == "UNIT_LEVEL") and not (IsInRaid() and unit and unit:find("^raid%d")) then
		return
	else
		UpdateRaidView()
	end
end

local function CreateRaidView()
	raidView = CreateFrame("Frame", "ClassicFriendsRaidFrame", FriendsFrame)
	raidView:SetAllPoints()
	raidView:Hide()

	description = raidView:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	description:SetPoint("TOPLEFT", 20, -73)
	description:SetPoint("BOTTOMRIGHT", -20, 34)
	description:SetJustifyH("LEFT")
	description:SetJustifyV("TOP")
	description:SetText(RAID_DESCRIPTION)

	for groupIndex = 1, NUM_RAID_GROUPS do
		groups[groupIndex] = CreateGroup(groupIndex)
	end
	for raidIndex = 1, MAX_RAID_MEMBERS do
		rows[raidIndex] = CreateRow(raidIndex)
	end
	for tabIndex, classFile in ipairs(CLASS_SORT_ORDER) do
		classTabs[tabIndex] = CreateClassTab(tabIndex, classFile)
	end
	CreateButtons()

	-- The lockouts window has no secure buttons. Its Blizzard parent never shows on Forever.
	RaidInfoFrame:SetParent(raidView)

	raidView:SetScript("OnEvent", RaidView_OnEvent)
	raidView:SetScript("OnShow", function()
		FrameUtil.RegisterFrameForEvents(raidView, RAID_EVENTS)
		RequestRaidInfo()
	end)
	raidView:SetScript("OnHide", function()
		FrameUtil.UnregisterFrameForEvents(raidView, RAID_EVENTS)
		if draggedRow then
			StopDragging()
		end
		RaidInfoFrame:Hide()
	end)
	return raidView
end

addon.raidTab = {
	title = RAID,
	icon = "Interface\\LFGFrame\\UI-LFR-PORTRAIT",
	insetTop = -60,
	Create = CreateRaidView,
	Update = UpdateRaidView,
}
