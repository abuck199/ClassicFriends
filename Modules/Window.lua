local _, addon = ...

local FRIENDS_KEY_BINDINGS = { "TOGGLESOCIAL", "TOGGLEFRIENDSTAB" }
local TAB_KEY_BINDINGS = { who = "TOGGLEWHOTAB", raid = "TOGGLERAIDTAB" }

local bindingButton, escapeFrame
local bindingsNeedUpdate = false

local function IsFriendsListBlocked()
	return Kiosk.IsEnabled() or C_GameRules.IsGameRuleActive(Enum.GameRule.IngameFriendsListDisabled)
end

local function HideNewSocialWindow()
	if not (SocialUIFrame and SocialUIFrame:IsShown()) then
		return
	end
	if InCombatLockdown() then
		SocialUIFrame:Hide()
	else
		HideUIPanel(SocialUIFrame)
	end
end

function addon.ShowClassicWindow()
	if FriendsFrame:IsShown() or IsFriendsListBlocked() then
		return
	end
	PanelTemplates_SetTab(FriendsFrame, FRIEND_TAB_FRIENDS)
	HideNewSocialWindow()
	if InCombatLockdown() then
		if FriendsFrame:GetNumPoints() == 0 then
			local scale = FriendsFrame:GetScale()
			FriendsFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16 / scale, -116 / scale)
		end
		FriendsFrame:Show()
		escapeFrame:Show()
	else
		ShowUIPanel(FriendsFrame)
	end
end

function addon.HideClassicWindow()
	if not FriendsFrame:IsShown() then
		return
	end
	if InCombatLockdown() then
		FriendsFrame:Hide()
	else
		HideUIPanel(FriendsFrame)
	end
end

function addon.ToggleClassicWindow()
	if FriendsFrame:IsShown() then
		addon.HideClassicWindow()
	else
		addon.ShowClassicWindow()
	end
end

function addon.ToggleFriendsList()
	if addon.IsEnabled() then
		addon.ToggleClassicWindow()
	else
		ToggleFriendsFrame()
	end
end

local function CreateEscapeFrame()
	escapeFrame = CreateFrame("Frame", "ClassicFriendsEscapeFrame", UIParent)
	escapeFrame:Hide()
	escapeFrame:SetScript("OnHide", function()
		if FriendsFrame:IsShown() then
			FriendsFrame:Hide()
		end
	end)
	table.insert(UISpecialFrames, escapeFrame:GetName())
	FriendsFrame:HookScript("OnHide", function()
		escapeFrame:Hide()
	end)
end

-- Friends keys ------------------------------------------------------------------------------

local function ApplyKeyBindings()
	if InCombatLockdown() then
		bindingsNeedUpdate = true
		return
	end
	bindingsNeedUpdate = false
	ClearOverrideBindings(bindingButton)
	if not addon.IsEnabled() then
		return
	end
	for _, bindingName in ipairs(FRIENDS_KEY_BINDINGS) do
		for _, key in ipairs({ GetBindingKey(bindingName) }) do
			SetOverrideBindingClick(bindingButton, false, key, bindingButton:GetName())
		end
	end
	if addon.AreBottomTabsActive() then
		for tabName, bindingName in pairs(TAB_KEY_BINDINGS) do
			for _, key in ipairs({ GetBindingKey(bindingName) }) do
				SetOverrideBindingClick(bindingButton, false, key, bindingButton:GetName(), tabName)
			end
		end
	end
end

local function CreateBindingButton()
	bindingButton = CreateFrame("Button", "ClassicFriendsBindingButton", UIParent)
	bindingButton:SetSize(1, 1)
	bindingButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -100, 100)
	bindingButton:EnableMouse(false)
	bindingButton:RegisterForClicks("AnyUp")
	bindingButton:SetScript("OnClick", function(_, mouseButton)
		if TAB_KEY_BINDINGS[mouseButton] then
			addon.ToggleTab(mouseButton)
		else
			addon.ToggleFriendsList()
		end
	end)
end

-- Chat button, /friends and /ignore ---------------------------------------------------------

local function HookChatFriendsButton()
	local chatFriendsButton = QuickJoinToastButton
	local blizzardOnClick = chatFriendsButton:GetScript("OnClick")
	chatFriendsButton:SetScript("OnClick", function(self, mouseButton, isDown)
		local isShowingRecruitTip = C_RecruitAFriend.IsSystemEnabled() and HelpTip:IsShowing(self, RAF_REWARD_TUTORIAL_TEXT)
		if addon.IsEnabled() and addon.settings.chatButton and not self.displayedToast and not isShowingRecruitTip
			and not KeybindFrames_InQuickKeybindMode() then
			addon.ToggleClassicWindow()
		else
			blizzardOnClick(self, mouseButton, isDown)
		end
	end)
end

local function HookSlashCommands()
	local blizzardToggleFriendsPanel = ToggleFriendsPanel
	ToggleFriendsPanel = function(...)
		if not addon.IsEnabled() then
			return blizzardToggleFriendsPanel(...)
		end
		addon.ToggleClassicWindow()
	end

	local blizzardToggleIgnorePanel = ToggleIgnorePanel
	ToggleIgnorePanel = function(...)
		if not addon.IsEnabled() then
			return blizzardToggleIgnorePanel(...)
		end
		local ignoreList = FriendsFrame.IgnoreListWindow
		if not FriendsFrame:IsShown() then
			addon.ShowClassicWindow()
			if FriendsFrame:IsShown() then
				ignoreList:Show()
			end
		elseif ignoreList:IsShown() then
			addon.HideClassicWindow()
		else
			ignoreList:Show()
		end
	end
end

-- New social window tabs --------------------------------------------------------------------

local newWindowRequested = false

function addon.OpenNewSocialWindow()
	newWindowRequested = true
	addon.HideClassicWindow()
	ToggleFriendsFrame()
end

local function SocialTab_OnSelected(_, tabType)
	if newWindowRequested or not addon.IsEnabled() then
		return
	end
	local opensRecentAllies = tabType == SocialUITabType.RecentAllies
	if tabType ~= SocialUITabType.Friends and tabType ~= SocialUITabType.FriendRequests and not opensRecentAllies then
		return
	end
	RunNextFrame(function()
		HideNewSocialWindow()
		addon.ShowTab("friends")
		if opensRecentAllies then
			FriendsTabHeader:SelectTab(FriendsTabHeader.recentAlliesTabID)
		end
	end)
end

local function RedirectSocialTabs()
	hooksecurefunc(SocialUIFrame, "SelectTab", SocialTab_OnSelected)
	SocialUIFrame:HookScript("OnHide", function()
		newWindowRequested = false
	end)
end

-- Window size -------------------------------------------------------------------------------

local defaultWindowHeight

local function ApplyWindowHeight()
	local heightScale = addon.IsEnabled() and addon.settings.windowHeight or 1
	FriendsFrame:SetHeight(defaultWindowHeight * heightScale)
end

local function ApplyWindowScale()
	local oldScale = FriendsFrame:GetScale()
	local newScale = addon.IsEnabled() and addon.settings.windowScale or 1
	local point, relativeTo, relativePoint, x, y = FriendsFrame:GetPoint(1)
	FriendsFrame:SetScale(newScale)
	if point then
		FriendsFrame:SetPoint(point, relativeTo, relativePoint, x * oldScale / newScale, y * oldScale / newScale)
	end
end

-- Recent Allies -----------------------------------------------------------------------------

local function IsFriendsFrameRestricted()
	return addon.IsEnabled() and C_SocialUI.IsSystemEnabled()
end

local function HideRecruitAFriendTab(tabHeader)
	if IsFriendsFrameRestricted() then
		tabHeader.TabSystem:SetTabShown(tabHeader.recruitAFriendTabID, false)
	end
end

local function UpdateRecentAlliesList()
	if not IsFriendsFrameRestricted() then
		return
	end
	local tabHeader = FriendsTabHeader
	local isRecentAlliesTabSelected = PanelTemplates_GetSelectedTab(FriendsFrame) == FRIEND_TAB_FRIENDS
		and tabHeader:GetTab() == tabHeader.recentAlliesTabID
	RecentAlliesFrame:SetShown(isRecentAlliesTabSelected)
end

local function SetUpRecentAllies()
	hooksecurefunc(FriendsTabHeader, "RefreshTabVisibility", HideRecruitAFriendTab)
	hooksecurefunc("FriendsFrame_Update", UpdateRecentAlliesList)
	FriendsFrame:HookScript("OnHide", function()
		if IsFriendsFrameRestricted() then
			RecentAlliesFrame:Hide()
		end
	end)
end

function addon.SetUpWindow()
	CreateBindingButton()
	CreateEscapeFrame()
	HookChatFriendsButton()
	HookSlashCommands()
	SetUpRecentAllies()
	ApplyKeyBindings()
	defaultWindowHeight = FriendsFrame:GetHeight()
	ApplyWindowHeight()
	ApplyWindowScale()
	EventUtil.ContinueOnAddOnLoaded("Blizzard_SocialUI", RedirectSocialTabs)

	local eventFrame = CreateFrame("Frame")
	eventFrame:RegisterEvent("UPDATE_BINDINGS")
	eventFrame:RegisterEvent("SOCIAL_UI_SYSTEM_STATUS_UPDATED")
	eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	eventFrame:SetScript("OnEvent", function(_, event)
		if event ~= "PLAYER_REGEN_ENABLED" or bindingsNeedUpdate then
			ApplyKeyBindings()
		end
	end)

	addon.OnOptionChanged("enabled", function()
		addon.HideClassicWindow()
		HideNewSocialWindow()
		ApplyKeyBindings()
	end)
	addon.OnOptionChanged("bottomTabs", ApplyKeyBindings)
	addon.OnOptionChanged("windowScale", ApplyWindowScale)
	addon.OnOptionChanged("windowHeight", ApplyWindowHeight)
end
