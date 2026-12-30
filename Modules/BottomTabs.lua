local _, addon = ...
local L = addon.L

local FRIENDS_TAB, WHO_TAB, GUILD_TAB, RAID_TAB = 1, 2, 3, 4
local TAB_INDEXES = { friends = FRIENDS_TAB, who = WHO_TAB, raid = RAID_TAB }

local tabContainer
local selectedTab = FRIENDS_TAB

local TAB_DEFINITIONS = {
	{ label = FRIENDS, keyBinding = "TOGGLEFRIENDSTAB" },
	{ label = WHO, keyBinding = "TOGGLEWHOTAB", view = addon.whoTab },
	{ label = GUILD, keyBinding = "TOGGLEGUILDTAB" },
	{ label = RAID, keyBinding = "TOGGLERAIDTAB", view = addon.raidTab },
}

local function IsTabAvailable(tabIndex)
	if tabIndex == WHO_TAB then
		return not C_GameRules.IsGameRuleActive(Enum.GameRule.IngameWhoListDisabled)
	elseif tabIndex == GUILD_TAB then
		return IsInGuild()
	elseif tabIndex == RAID_TAB then
		return UnitFactionGroup("player") ~= "Neutral"
			and not C_GameRules.IsGameRuleActive(Enum.GameRule.DisableRaidGroups)
	end
	return true
end

function addon.AreBottomTabsActive()
	return addon.IsEnabled() and addon.settings.bottomTabs and C_SocialUI.IsSystemEnabled()
end

-- Tab views ---------------------------------------------------------------------------------

local function ApplySelectedView()
	local selectedView = TAB_DEFINITIONS[selectedTab].view
	for _, tabDefinition in ipairs(TAB_DEFINITIONS) do
		local view = tabDefinition.view
		if view and view.frame and view ~= selectedView then
			view.frame:Hide()
		end
	end
	addon.SetSettingsButtonShown(selectedView == nil)
	if not selectedView then
		return
	end
	FriendsTabHeader:Hide()
	FriendsListFrame:Hide()
	RecentAlliesFrame:Hide()
	FriendsFrame.IgnoreListWindow:Hide()
	FriendsFrameInset:SetPoint("TOPLEFT", 4, selectedView.insetTop)
	FriendsFrameIcon:SetTexture(selectedView.icon)
	FriendsFrame:SetTitle(selectedView.title)
	selectedView.frame = selectedView.frame or selectedView.Create()
	selectedView.frame:Show()
	selectedView.Update()
end

local function SelectTab(tabIndex)
	PanelTemplates_SetTab(tabContainer, tabIndex)
	if tabIndex == selectedTab then
		return
	end
	selectedTab = tabIndex
	if not FriendsFrame:IsShown() then
		ApplySelectedView()
		return
	end
	FriendsFrame_Update()
	if tabIndex == FRIENDS_TAB then
		FriendsList_Update(true)
	end
end

local function UpdateBottomTabs()
	local showTabs = addon.IsEnabled() and addon.settings.bottomTabs and not FriendsFrameTab1:IsShown()
	tabContainer:SetShown(showTabs)
	for tabIndex, tab in ipairs(tabContainer.Tabs) do
		tab.isDisabled = not IsTabAvailable(tabIndex) or nil
	end
	local canStayOnTab = showTabs and IsTabAvailable(selectedTab)
	SelectTab(canStayOnTab and selectedTab or FRIENDS_TAB)
end

function addon.ShowTab(tabName)
	local tabIndex = TAB_INDEXES[tabName]
	if not IsTabAvailable(tabIndex) then
		return
	end
	addon.ShowClassicWindow()
	if FriendsFrame:IsShown() then
		SelectTab(tabIndex)
	end
end

function addon.ToggleTab(tabName)
	if FriendsFrame:IsShown() and selectedTab == TAB_INDEXES[tabName] then
		addon.HideClassicWindow()
	else
		addon.ShowTab(tabName)
	end
end

local function BottomTab_OnClick(tab)
	local tabIndex = tab:GetID()
	if tabIndex == selectedTab then
		return
	end
	if tabIndex ~= GUILD_TAB then
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
		SelectTab(tabIndex)
		return
	end
	if InCombatLockdown() then
		UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT, RED_FONT_COLOR:GetRGB())
		return
	end
	PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
	addon.HideClassicWindow()
	ToggleGuildFrame()
end

local function BottomTab_OnEnter(tab)
	local tabDefinition = TAB_DEFINITIONS[tab:GetID()]
	GameTooltip:SetOwner(tab, "ANCHOR_RIGHT")
	GameTooltip:SetText(MicroButtonTooltipText(tabDefinition.label, tabDefinition.keyBinding), 1, 1, 1)
	if tab:GetID() == GUILD_TAB and not IsInGuild() then
		GameTooltip:AddLine(L.NOT_IN_GUILD, RED_FONT_COLOR:GetRGB())
	end
	GameTooltip:Show()
end

function addon.CreateBottomTabs()
	tabContainer = CreateFrame("Frame", "ClassicFriendsTabContainer", FriendsFrame)
	tabContainer:SetAllPoints()
	tabContainer.tabPadding = 20

	for tabIndex, tabDefinition in ipairs(TAB_DEFINITIONS) do
		local tab = CreateFrame("Button", "ClassicFriendsTab" .. tabIndex, tabContainer, "PanelTabButtonTemplate")
		tab:SetID(tabIndex)
		tab:SetText(tabDefinition.label)
		tab:SetScript("OnClick", BottomTab_OnClick)
		tab:SetScript("OnEnter", BottomTab_OnEnter)
		tab:SetScript("OnLeave", GameTooltip_Hide)
		addon.SkinBottomTab(tab)
	end
	PanelTemplates_SetNumTabs(tabContainer, #TAB_DEFINITIONS)

	local tabs = tabContainer.Tabs
	tabs[1]:SetPoint("TOPLEFT", FriendsFrame, "BOTTOMLEFT", 0, 2)
	for tabIndex = 2, #tabs do
		tabs[tabIndex]:ClearAllPoints()
		tabs[tabIndex]:SetPoint("LEFT", tabs[tabIndex - 1], "RIGHT", -14, 0)
	end

	FriendsFrame:HookScript("OnShow", UpdateBottomTabs)
	FriendsFrame:HookScript("OnHide", function()
		SelectTab(FRIENDS_TAB)
	end)
	hooksecurefunc("FriendsFrame_Update", ApplySelectedView)
	addon.OnOptionChanged("enabled", UpdateBottomTabs)
	addon.OnOptionChanged("bottomTabs", UpdateBottomTabs)

	local eventFrame = CreateFrame("Frame")
	eventFrame:RegisterEvent("PLAYER_GUILD_UPDATE")
	eventFrame:SetScript("OnEvent", function()
		if FriendsFrame:IsShown() then
			UpdateBottomTabs()
		end
	end)

	UpdateBottomTabs()
end
