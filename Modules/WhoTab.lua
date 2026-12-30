local _, addon = ...

local GROUP_FINDER_ADDON = "Blizzard_GroupFinder_VanillaStyle"
local MAX_RESULTS = 50
local ROW_HEIGHT = 16
local HEADER_ART = "Interface\\FriendsFrame\\WhoFrame-ColumnTabs"

local VARIABLE_COLUMNS = {
	{ label = ZONE, sortType = "zone", field = "area" },
	{ label = GUILD, sortType = "guild", field = "fullGuildName" },
	{ label = RACE, sortType = "race", field = "raceStr" },
}

local whoView, scrollBox, searchBox, totalsText
local inviteButton, addFriendButton
local variableColumn = VARIABLE_COLUMNS[1]
local selectedName
local searchText = ""

local function IsBlizzardListVisible()
	return LFGWhoListFrame ~= nil and LFGWhoListFrame:IsVisible()
end

-- Actions -----------------------------------------------------------------------------------

local function SendSearch()
	searchBox:ClearFocus()
	C_FriendList.SetWhoToUi(true)
	C_FriendList.SendWho(searchBox:GetText(), Enum.SocialWhoOrigin.Social)
end

local function InvitePlayer(name)
	C_PartyInfo.InviteUnit(name)
end

local function AddFriend(name)
	C_FriendList.AddFriend(name)
end

local function UpdateButtons()
	inviteButton:SetEnabled(selectedName ~= nil)
	addFriendButton:SetEnabled(selectedName ~= nil and C_FriendList.IsLegacyFriendSystemEnabled())
end

-- No whisper here: a whisper started by addon code taints the chat box and breaks it in combat.
local function OpenPlayerMenu(row)
	local name = row.info.fullName
	MenuUtil.CreateContextMenu(row, function(_, menu)
		menu:CreateTitle(name)
		menu:CreateButton(GROUP_INVITE, function() InvitePlayer(name) end)
		if C_FriendList.IsLegacyFriendSystemEnabled() then
			menu:CreateButton(ADD_FRIEND, function() AddFriend(name) end)
		end
	end)
end

-- Rows --------------------------------------------------------------------------------------

local function UpdateRowSelection(row)
	if row.info.fullName == selectedName then
		row:LockHighlight()
	else
		row:UnlockHighlight()
	end
end

local function Row_OnClick(row, mouseButton)
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	selectedName = row.info.fullName
	scrollBox:ForEachFrame(UpdateRowSelection)
	UpdateButtons()
	if mouseButton == "RightButton" then
		OpenPlayerMenu(row)
	end
end

local function Row_OnEnter(row)
	if row.nameText:IsTruncated() or row.variableText:IsTruncated() then
		GameTooltip:SetOwner(row, "ANCHOR_LEFT")
		GameTooltip:SetText(row.info.fullName)
		GameTooltip:AddLine(row.info[variableColumn.field], 1, 1, 1)
		GameTooltip:Show()
	end
end

local function SetUpRow(row)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	row.nameText = addon.CreateRowText(row, "GameFontNormalSmall", 6, 100, "LEFT")
	row.variableText = addon.CreateRowText(row, "GameFontHighlightSmall", 114, 108, "LEFT")
	row.levelText = addon.CreateRowText(row, "GameFontHighlightSmall", 224, 36, "CENTER")
	row.classText = addon.CreateRowText(row, "GameFontHighlightSmall", 268, 82, "LEFT")
	row:SetScript("OnClick", Row_OnClick)
	row:SetScript("OnEnter", Row_OnEnter)
	row:SetScript("OnLeave", GameTooltip_Hide)
end

local function InitializeRow(row, info)
	if not row.nameText then
		SetUpRow(row)
	end
	row.info = info
	row.nameText:SetText(info.fullName)
	row.variableText:SetText(info[variableColumn.field])
	row.levelText:SetText(info.level)
	row.classText:SetText(info.classStr)
	local color = info.filename and RAID_CLASS_COLORS[info.filename] or HIGHLIGHT_FONT_COLOR
	row.classText:SetTextColor(color.r, color.g, color.b)
	UpdateRowSelection(row)
end

local function UpdateResults()
	local resultCount, totalCount = C_FriendList.GetNumWhoResults()
	local totals = WHO_FRAME_TOTAL_TEMPLATE:format(totalCount)
	if totalCount > MAX_RESULTS then
		totals = totals .. "  " .. WHO_FRAME_SHOWN_TEMPLATE:format(MAX_RESULTS)
	end
	totalsText:SetText(totals)

	local results = CreateDataProvider()
	local isSelectionListed = false
	for index = 1, resultCount do
		local info = C_FriendList.GetWhoInfo(index)
		if info then
			results:Insert(info)
			isSelectionListed = isSelectionListed or info.fullName == selectedName
		end
	end
	if not isSelectionListed then
		selectedName = nil
	end
	scrollBox:SetDataProvider(results, ScrollBoxConstants.RetainScrollPosition)
	UpdateButtons()
end

-- Column headers ----------------------------------------------------------------------------

local function CreateHeaderPiece(header, texCoordLeft, texCoordRight)
	local piece = header:CreateTexture(nil, "BACKGROUND")
	piece:SetTexture(HEADER_ART)
	piece:SetTexCoord(texCoordLeft, texCoordRight, 0, 0.75)
	return piece
end

local function CreateHeader(offsetX, width, text, sortType)
	local header = CreateFrame("Button", nil, whoView)
	header:SetSize(width, 24)
	header:SetPoint("TOPLEFT", offsetX, -57)

	local left = CreateHeaderPiece(header, 0, 0.078125)
	left:SetSize(5, 24)
	left:SetPoint("LEFT")
	local right = CreateHeaderPiece(header, 0.90625, 0.96875)
	right:SetSize(4, 24)
	right:SetPoint("RIGHT")
	local middle = CreateHeaderPiece(header, 0.078125, 0.90625)
	middle:SetPoint("TOPLEFT", left, "TOPRIGHT")
	middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")

	if sortType then
		local label = header:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		label:SetPoint("LEFT", 8, 0)
		label:SetText(text)
		header:SetHighlightTexture("Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight", "ADD")
		header:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			C_FriendList.SortWho(sortType)
			UpdateResults()
		end)
	end
	return header
end

local function CreateVariableColumnDropdown(header)
	local dropdown = CreateFrame("DropdownButton", nil, header, "WowStyle1DropdownTemplate")
	dropdown:SetPoint("LEFT", 2, 0)
	dropdown:SetWidth(header:GetWidth() - 5)

	local function IsSelected(column)
		return column == variableColumn
	end
	local function SetSelected(column)
		variableColumn = column
		C_FriendList.SortWho(column.sortType)
		UpdateResults()
	end
	dropdown:SetupMenu(function(_, menu)
		for _, column in ipairs(VARIABLE_COLUMNS) do
			menu:CreateRadio(column.label, IsSelected, SetSelected, column)
		end
	end)
end

-- Who view ----------------------------------------------------------------------------------

local function CreateSearchBox()
	searchBox = CreateFrame("EditBox", "ClassicFriendsWhoBox", whoView, "SearchBoxTemplate")
	searchBox:SetPoint("BOTTOMLEFT", 18, 30)
	searchBox:SetPoint("BOTTOMRIGHT", -13, 30)
	searchBox:SetHeight(20)
	searchBox:SetAutoFocus(false)
	searchBox:SetMaxBytes(256)
	searchBox.instructionText = WHO_LIST_SEARCH_INSTRUCTIONS
	searchBox.Instructions:SetText(WHO_LIST_SEARCH_INSTRUCTIONS)
	searchBox.Instructions:SetMaxLines(1)
	searchBox:SetText(searchText)
	searchBox:SetScript("OnEnterPressed", SendSearch)
end

local function CreateList()
	scrollBox = CreateFrame("Frame", nil, whoView, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", 8, -86)
	scrollBox:SetPoint("BOTTOMRIGHT", -27, 70)
	local scrollBar = CreateFrame("EventFrame", nil, whoView, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 5, -4)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 5, 2)
	addon.SkinScrollBar(scrollBar)

	local listView = CreateScrollBoxListLinearView()
	listView:SetElementExtent(ROW_HEIGHT)
	listView:SetElementInitializer("Button", InitializeRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, listView)

	totalsText = whoView:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	totalsText:SetPoint("BOTTOM", 0, 53)
end

local function CreateWhoView()
	whoView = CreateFrame("Frame", "ClassicFriendsWhoFrame", FriendsFrame)
	whoView:SetAllPoints()
	whoView:Hide()

	CreateHeader(7, 110, NAME, "name")
	CreateVariableColumnDropdown(CreateHeader(115, 118))
	CreateHeader(231, 40, LEVEL_ABBR, "level")
	CreateHeader(269, 92, CLASS, "class")
	CreateList()
	CreateSearchBox()

	inviteButton = addon.CreatePanelButton(whoView, GROUP_INVITE, 120, function() InvitePlayer(selectedName) end)
	inviteButton:SetPoint("BOTTOMRIGHT", -6, 4)
	addFriendButton = addon.CreatePanelButton(whoView, ADD_FRIEND, 120, function() AddFriend(selectedName) end)
	addFriendButton:SetPoint("RIGHT", inviteButton, "LEFT")
	local refreshButton = addon.CreatePanelButton(whoView, REFRESH, 85, function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		SendSearch()
	end)
	refreshButton:SetPoint("RIGHT", addFriendButton, "LEFT")

	whoView:SetScript("OnShow", function()
		C_FriendList.SetWhoToUi(true)
	end)
	whoView:SetScript("OnHide", function()
		C_FriendList.SetWhoToUi(IsBlizzardListVisible())
		searchBox:ClearFocus()
	end)
	return whoView
end

addon.whoTab = {
	title = WHO_LIST or WHO,
	icon = "Interface\\FriendsFrame\\Battlenet-Portrait",
	insetTop = -80,
	Create = CreateWhoView,
	Update = UpdateResults,
}

-- /who and Blizzard's who list --------------------------------------------------------------

-- Blizzard's list opens the group finder on every result, so it only listens while it's open.
local function UpdateBlizzardList()
	if not LFGWhoListFrame then
		return
	end
	if addon.AreBottomTabsActive() and not IsBlizzardListVisible() then
		LFGWhoListFrame:UnregisterEvent("WHO_LIST_UPDATE")
	else
		LFGWhoListFrame:RegisterEvent("WHO_LIST_UPDATE")
	end
end

local function OnWhoResults()
	local isViewShown = whoView ~= nil and whoView:IsVisible()
	if not addon.AreBottomTabsActive() or (IsBlizzardListVisible() and not isViewShown) then
		return
	end
	if isViewShown then
		UpdateResults()
	else
		addon.ShowTab("who")
	end
end

local function HookBlizzardList()
	if not LFGWhoListFrame then
		return
	end
	LFGWhoListFrame:HookScript("OnShow", UpdateBlizzardList)
	LFGWhoListFrame:HookScript("OnHide", UpdateBlizzardList)
	UpdateBlizzardList()
	-- /who writes its search in Blizzard's box
	hooksecurefunc(WhoFrameEditBox, "SetText", function(_, text)
		searchText = text
		if searchBox then
			searchBox:SetText(text)
		end
	end)
end

local function HookWhoCommand()
	local blizzardShowWhoPanel = ShowWhoPanel
	ShowWhoPanel = function(...)
		if not addon.AreBottomTabsActive() then
			return blizzardShowWhoPanel(...)
		end
		if not WhoFrameEditBox then
			C_AddOns.LoadAddOn(GROUP_FINDER_ADDON)
		end
		addon.ShowTab("who")
	end
end

function addon.SetUpWhoTab()
	HookWhoCommand()
	EventUtil.ContinueOnAddOnLoaded(GROUP_FINDER_ADDON, HookBlizzardList)

	local eventFrame = CreateFrame("Frame")
	eventFrame:RegisterEvent("WHO_LIST_UPDATE")
	eventFrame:SetScript("OnEvent", OnWhoResults)

	addon.OnOptionChanged("enabled", UpdateBlizzardList)
	addon.OnOptionChanged("bottomTabs", UpdateBlizzardList)
end
