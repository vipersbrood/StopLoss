local addonName, StopLoss = ...

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("MAIL_INBOX_UPDATE")
frame:RegisterEvent("AUCTION_HOUSE_SHOW")
frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")

local pendingItemNames = {}

-- Helper to safely cache real item names (ignoring nil or "Item: <id>" placeholders)
local function CacheItemName(itemID, rawName)
	if not itemID or not StopLossDB or not StopLossDB.itemNames then
		return nil
	end
	local name = rawName or C_Item.GetItemNameByID(itemID)
	if name and name ~= "" and not name:match("^Item:%s*%d+$") then
		StopLossDB.itemNames[name] = itemID
		pendingItemNames[itemID] = nil
		return name
	end
	pendingItemNames[itemID] = true
	if C_Item.RequestLoadItemDataByID then
		C_Item.RequestLoadItemDataByID(itemID)
	end
	return nil
end

local bypassWarning = false
local pendingPostButton = nil
-- Track count of identical mail signatures currently sitting unlooted in the inbox
local processedCounts = {}

-- Helper to detect whether we are interacting with a Neutral or Faction Auctioneer
local function GetAuctionHouseType()
	local faction = UnitFactionGroup("npc")
	if not faction or faction == "Neutral" then
		return "neutral"
	end
	return "faction"
end

-- Helper to get the active AH keep rate (85% for Neutral AH, 95% for Faction AH)
local function GetAuctionHouseKeepRate()
	if GetAuctionHouseType() == "neutral" then
		return 0.85 -- 15% Neutral AH cut (Booty Bay, Gadgetzan, Everlook)
	end
	return 0.95 -- 5% Faction AH cut
end

-- 1. Define the Center-Screen Confirmation Pop-Up
StaticPopupDialogs["STOPLOSS_CONFIRM_POST"] = {
	text = "%s",
	button1 = "Post Anyway",
	button2 = "Cancel",
	OnAccept = function()
		if pendingPostButton then
			bypassWarning = true
			pendingPostButton:Click()
			bypassWarning = false
			pendingPostButton = nil
		end
	end,
	OnCancel = function()
		pendingPostButton = nil
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}
-- Helper to append a timestamped event to the rolling log (capped by Settings, default 250)
local function AddStopLossLog(entry)
	StopLossDB.log = StopLossDB.log or {}
	local maxEntries = (StopLossDB.settings and StopLossDB.settings.maxLogEntries) or 250
	local timestamp = date("%m/%d %H:%M:%S")
	table.insert(StopLossDB.log, string.format("[%s] %s", timestamp, entry))
	while #StopLossDB.log > maxEntries do
		table.remove(StopLossDB.log, 1)
	end
end

-- Helper to print routine chat notifications only when enabled in Settings
local function StopLossPrint(msg)
	if not StopLossDB or not StopLossDB.settings or StopLossDB.settings.chatNotifications ~= false then
		print(msg)
	end
end

-- Helper to check if an itemID is currently on the ignore list
local function IsItemIgnored(itemID)
	return itemID and StopLossDB.ignoredItems and StopLossDB.ignoredItems[itemID] ~= nil
end

-- Helper to add or remove an item from the ignore list (and clear tracked data when ignoring)
local function ToggleStopLossIgnore(itemID, itemLabel)
	if not itemID then
		return
	end
	StopLossDB.ignoredItems = StopLossDB.ignoredItems or {}
	if StopLossDB.ignoredItems[itemID] then
		local savedLabel = StopLossDB.ignoredItems[itemID]
		StopLossDB.ignoredItems[itemID] = nil
		AddStopLossLog(string.format("Un-ignored %s", itemLabel or savedLabel))
		StopLossPrint(
			string.format("|cff00ff00[Stop Loss]|r Removed %s from the ignore list.", itemLabel or savedLabel)
		)
	else
		local itemName = itemLabel or C_Item.GetItemNameByID(itemID) or tostring(itemID)
		StopLossDB.ignoredItems[itemID] = itemName
		StopLossDB.activeDeposits[itemID] = nil
		StopLossDB.lostDeposits[itemID] = nil
		StopLossDB.lostUnits[itemID] = nil
		AddStopLossLog(string.format("Ignored %s", itemName))
		StopLossPrint(string.format("|cffffcc00[Stop Loss]|r Added %s to the ignore list.", itemName))
	end
	if StopLoss.RefreshLedger then
		StopLoss.RefreshLedger()
	end
end

-- Helper to execute the actual database wipe once confirmed
local function PerformStopLossReset(itemID, itemLabel, resetBtn)
	if itemID then
		StopLossDB.activeDeposits[itemID] = nil
		StopLossDB.lostDeposits[itemID] = nil
		StopLossDB.lostUnits[itemID] = nil
		AddStopLossLog(string.format("Reset %s", itemLabel or tostring(itemID)))
		StopLossPrint(string.format("|cff00ff00[Stop Loss]|r Reset tracked deposits for %s.", itemLabel or tostring(itemID)))
		if resetBtn then
			resetBtn:Hide()
		end
	else
		StopLossDB.activeDeposits = {}
		StopLossDB.lostDeposits = {}
		StopLossDB.itemNames = {}
		StopLossDB.lostUnits = {}
		StopLossDB.processedMails = {}
		processedCounts = StopLossDB.processedMails
		AddStopLossLog("Reset ALL tracked data")
		StopLossPrint("|cff00ff00[Stop Loss]|r All tracked deposits cleared.")
	end

	if StopLoss.RefreshLedger and StopLoss.LedgerFrame and StopLoss.LedgerFrame:IsShown() then
		StopLoss.RefreshLedger()
	end
end


-- Confirmation Pop-Up for Resetting Single Items or All Data
StaticPopupDialogs["STOPLOSS_CONFIRM_RESET"] = {
	text = "%s",
	button1 = "Reset",
	button2 = "Cancel",
	OnAccept = function(self, data)
		if data then
			PerformStopLossReset(data.itemID, data.label, data.button)
		end
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	preferredIndex = 3,
}

-- Helper to trigger the Reset Confirmation Pop-Up
local function PromptStopLossReset(itemID, itemLabel, resetBtn)
	local promptText
	if itemID then
		local lost = StopLossDB.lostDeposits[itemID] or 0
		promptText = string.format(
			"|cffffcc00Reset Stop Loss?|r\n\nClear tracked deposits for %s?\n(Currently %s in lost deposits)",
			itemLabel or tostring(itemID),
			C_CurrencyInfo.GetCoinTextureString(lost)
		)
	else
		promptText =
			"|cffff5555Reset ALL Stop Loss Data?|r\n\nThis will permanently wipe tracked active and lost deposits for EVERY item."
	end

	StaticPopup_Show("STOPLOSS_CONFIRM_RESET", promptText, nil, {
		itemID = itemID,
		label = itemLabel,
		button = resetBtn,
	})
end

-- Helper to ensure an item's active deposit entry has separate faction & neutral queues
local function EnsureItemQueues(itemID)
	local entry = StopLossDB.activeDeposits[itemID]
	if type(entry) ~= "table" or not entry.faction or not entry.neutral then
		StopLossDB.activeDeposits[itemID] = { faction = {}, neutral = {} }
	end
	return StopLossDB.activeDeposits[itemID]
end

-- Initialize SavedVariables & Events
frame:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" and arg1 == addonName then
		_G["StopLossDB"] = _G["StopLossDB"] or {}
		StopLossDB.activeDeposits = StopLossDB.activeDeposits or {}
		StopLossDB.lostDeposits = StopLossDB.lostDeposits or {}
		StopLossDB.lostUnits = StopLossDB.lostUnits or {}
		StopLossDB.itemNames = StopLossDB.itemNames or {}
		StopLossDB.log = StopLossDB.log or {}
		StopLossDB.ignoredItems = StopLossDB.ignoredItems or {}
		StopLossDB.processedMails = StopLossDB.processedMails or {}
		processedCounts = StopLossDB.processedMails
		StopLossDB.settings = StopLossDB.settings or {}
		local defaults = {
			showMinimapButton = true,
			chatNotifications = true,
			showVendorAlert = true,
			tooltipPerUnitDefault = true,
			maxLogEntries = 250,
			minimapAngle = 220,
		}
		for k, v in pairs(defaults) do
			if StopLossDB.settings[k] == nil then
				StopLossDB.settings[k] = v
			end
		end
				for id in pairs(StopLossDB.activeDeposits) do
			CacheItemName(id)
		end
		for id in pairs(StopLossDB.lostDeposits) do
			CacheItemName(id)
		end
		self:SetupAuctionHooks()
		self:SetupTooltipHook()
		self:CreateMinimapButton()
		self:CreateLedgerWindow()
		print("|cff00ff00[Stop Loss]|r Loaded. Type |cffffff00/stoploss|r to open the ledger.")
	elseif event == "MAIL_INBOX_UPDATE" then
		self:ScanMailboxForAuctions()
	elseif event == "AUCTION_HOUSE_SHOW" then
		self:HookSellFrames()
	elseif event == "GET_ITEM_INFO_RECEIVED" and arg1 then
		if pendingItemNames[arg1] then
			CacheItemName(arg1)
			if StopLoss.RefreshLedger and StopLoss.LedgerFrame and StopLoss.LedgerFrame:IsShown() then
				StopLoss.RefreshLedger()
			end
		end
	end
end)

-- Helper to record an active deposit + quantity into the matching AH FIFO queue
local function RecordActiveDeposit(itemLocation, deposit, quantity)
	local itemID = C_Item.GetItemID(itemLocation)
	if IsItemIgnored(itemID) then
		return
	end
	local rawName = C_Item.GetItemName(itemLocation)
	local cachedName = CacheItemName(itemID, rawName)
	local qty = (quantity and quantity > 0) and quantity or 1
	if itemID and deposit and deposit > 0 then
		local ahType = GetAuctionHouseType()
		local queues = EnsureItemQueues(itemID)
		table.insert(queues[ahType], { deposit = deposit, qty = qty })
		local label = (ahType == "neutral") and "Neutral AH" or "Faction AH"
		local coinStr = C_CurrencyInfo.GetCoinTextureString(deposit)
		local displayName = cachedName or tostring(itemID)
		local qtyLabel = (qty > 1) and string.format("%s x%d", displayName, qty) or displayName
		AddStopLossLog(string.format("Posted %s (%s) — %s deposit", qtyLabel, label, coinStr))
		StopLossPrint(string.format("|cff00ccff[Stop Loss]|r Tracked %s active deposit (%s) for %s.", coinStr, label, qtyLabel))
	end
end

-- 2. Hook into Modern Auction House Posting APIs
function frame:SetupAuctionHooks()
	hooksecurefunc(C_AuctionHouse, "PostItem", function(itemLocation, duration, quantity, bid, buyout)
		local deposit = C_AuctionHouse.CalculateItemDeposit(itemLocation, duration, quantity)
		RecordActiveDeposit(itemLocation, deposit, quantity)
	end)

	hooksecurefunc(C_AuctionHouse, "PostCommodity", function(itemLocation, duration, quantity, unitPrice)
		local itemID = C_Item.GetItemID(itemLocation)
		local deposit = itemID and C_AuctionHouse.CalculateCommodityDeposit(itemID, duration, quantity)
		RecordActiveDeposit(itemLocation, deposit, quantity)
	end)
end
-- Helper to compute how much of an item's cumulative lost deposits applies to a given stack quantity
local function GetAllocatedLostDeposit(itemID, stackQty)
	local totalLost = (StopLossDB.lostDeposits and StopLossDB.lostDeposits[itemID]) or 0
	if totalLost <= 0 then
		return 0
	end
	local lostUnits = (StopLossDB.lostUnits and StopLossDB.lostUnits[itemID]) or 0
	local qty = (stackQty and stackQty > 0) and stackQty or 1
	if lostUnits > qty then
		return math.max(1, math.ceil(totalLost * (qty / lostUnits)))
	end
	return totalLost
end

-- 3. Intercept the Auction House "Create Auction" Buttons & Attach Reset Buttons
function frame:HookSellFrames()
	if self.sellFramesHooked or not AuctionHouseFrame then
		return
	end
	-- Shared helper to evaluate break-even and trigger the confirmation pop-up if underpriced
	local function ShouldBlockListing(btn, itemID, itemLink, quantity, proposedTotal)
		if not itemID or IsItemIgnored(itemID) or not proposedTotal or proposedTotal <= 0 then
			return false
		end

		local vendorPrice = select(11, C_Item.GetItemInfo(itemID)) or 0
		local totalVendor = vendorPrice * quantity
		local totalLost = GetAllocatedLostDeposit(itemID, quantity)
		local keepRate = GetAuctionHouseKeepRate()
		local cutPercent = math.floor((1 - keepRate) * 100 + 0.5)
		local minBreakEven = math.ceil((totalVendor + totalLost) / keepRate)

		if proposedTotal < minBreakEven then
			pendingPostButton = btn
			local warningText = string.format(
				"|cffff5555Stop Loss Warning!|r\n\nYou are listing %s for %s,\nwhich is below your break-even floor of %s\n(%s vendor + %s lost deposits, incl. %d%% AH cut).\n\nPost anyway?",
				itemLink or "this item",
				C_CurrencyInfo.GetCoinTextureString(proposedTotal),
				C_CurrencyInfo.GetCoinTextureString(minBreakEven),
				C_CurrencyInfo.GetCoinTextureString(totalVendor),
				C_CurrencyInfo.GetCoinTextureString(totalLost),
				cutPercent
			)
			StaticPopup_Show("STOPLOSS_CONFIRM_POST", warningText)
			return true
		end

		return false
	end
	local function WrapPostButton(sellFrame, isCommodity)
		if not sellFrame or not sellFrame.PostButton then
			return
		end
		local origOnClick = sellFrame.PostButton:GetScript("OnClick")
		if not origOnClick then
			return
		end

		sellFrame.PostButton:SetScript("OnClick", function(btn, ...)
			if bypassWarning then
				return origOnClick(btn, ...)
			end

			local itemLocation = sellFrame:GetItem()
			if not itemLocation or not itemLocation:IsValid() then
				return origOnClick(btn, ...)
			end

			local itemID = C_Item.GetItemID(itemLocation)
			local itemLink = C_Item.GetItemLink(itemLocation) or C_Item.GetItemName(itemLocation) or "this item"
			local quantity = sellFrame.GetQuantity and sellFrame:GetQuantity() or 1
			local proposedTotal = 0

			if isCommodity then
				local unitPrice = sellFrame.GetUnitPrice and sellFrame:GetUnitPrice() or 0
				proposedTotal = unitPrice * quantity
			else
				local buyout = sellFrame.GetBuyoutAmount and sellFrame:GetBuyoutAmount() or 0
				local bid = sellFrame.GetBidAmount and sellFrame:GetBidAmount() or 0
				proposedTotal = (buyout > 0) and buyout or bid
			end

			if ShouldBlockListing(btn, itemID, itemLink, quantity, proposedTotal) then
				return
			end

			return origOnClick(btn, ...)
		end)
	end

	WrapPostButton(AuctionHouseFrame.ItemSellFrame, false)
	WrapPostButton(AuctionHouseFrame.CommoditiesSellFrame, true)

	-- Shared helper to check if an itemID has tracked data
	local function HasTrackedData(itemID)
		if not itemID or IsItemIgnored(itemID) then
			return false
		end
		local hasLost = (StopLossDB.lostDeposits[itemID] or 0) > 0
		local entry = StopLossDB.activeDeposits[itemID]
		local hasActive = type(entry) == "table"
			and ((entry.faction and #entry.faction > 0) or (entry.neutral and #entry.neutral > 0))
		return hasLost or hasActive
	end

	-- 3a. Attach Reset Button to Blizzard Default Sell Frames
	local function AttachResetButton(sellFrame)
		if not sellFrame or sellFrame.StopLossResetBtn then
			return
		end

		local btn = CreateFrame("Button", nil, sellFrame, "UIPanelButtonTemplate")
		btn:SetSize(120, 22)
		btn:SetText("Reset Stop Loss")
		btn:SetFrameLevel(sellFrame:GetFrameLevel() + 10)
		btn:EnableMouse(true)
		if sellFrame.PostButton then
			btn:SetPoint("TOP", sellFrame.PostButton, "BOTTOM", 0, -6)
		else
			btn:SetPoint("BOTTOMLEFT", sellFrame, "BOTTOMLEFT", 12, 8)
		end
		btn:Hide()

		btn:SetScript("OnClick", function()
			local itemLocation = sellFrame:GetItem()
			if itemLocation and itemLocation:IsValid() then
				local itemID = C_Item.GetItemID(itemLocation)
				local itemLink = C_Item.GetItemLink(itemLocation)
					or C_Item.GetItemName(itemLocation)
					or tostring(itemID)
				if itemID then
					PromptStopLossReset(itemID, itemLink, btn)
				end
			end
		end)

		hooksecurefunc(sellFrame, "SetItem", function(_, itemLocation)
			if itemLocation and itemLocation:IsValid() and HasTrackedData(C_Item.GetItemID(itemLocation)) then
				btn:Show()
			else
				btn:Hide()
			end
		end)

		sellFrame.StopLossResetBtn = btn
	end

	AttachResetButton(AuctionHouseFrame.ItemSellFrame)
	AttachResetButton(AuctionHouseFrame.CommoditiesSellFrame)

	-- 3b. Attach Reset Button & Post Interception to Auctionator's Selling Tab (if installed)
	local function AttachAuctionatorResetButton()
		local sellingFrame = _G["AuctionatorSellingFrame"]
		local saleFrame = sellingFrame and sellingFrame.SaleItemFrame
		if not saleFrame then
			return
		end

		local function GetAuctionatorItemID()
			local info = saleFrame.itemInfo
			if info then
				if info.itemID then
					return info.itemID, info.itemLink or info.itemName
				end
				if info.location and C_Item.DoesItemExist(info.location) then
					return C_Item.GetItemID(info.location), C_Item.GetItemLink(info.location)
				end
			end
			local link = saleFrame.Icon and saleFrame.Icon.itemLink
			if link then
				return C_Item.GetItemInfoInstant(link), link
			end
			local titleText = saleFrame.TitleArea and saleFrame.TitleArea.Text and saleFrame.TitleArea.Text:GetText()
			if titleText and titleText ~= "" then
				local cleanName = titleText:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
				local id = StopLossDB.itemNames[cleanName] or C_Item.GetItemInfoInstant(cleanName)
				if id then
					return id, cleanName
				end
			end
			return nil, nil
		end

		-- Intercept Auctionator's PostItem (covers PostButton click, Enter key, and keybinds)
		if saleFrame.PostItem and not saleFrame.StopLossPostHooked then
			local origPostItem = saleFrame.PostItem
			saleFrame.PostItem = function(selfFrame, confirmed, ...)
				if bypassWarning then
					return origPostItem(selfFrame, confirmed, ...)
				end

				local itemID, itemLabel = GetAuctionatorItemID()
				if itemID then
					local quantity = (
						selfFrame.Quantity
						and selfFrame.Quantity.GetNumber
						and selfFrame.Quantity:GetNumber()
					) or 1
					if quantity < 1 then
						quantity = 1
					end

					local unitPrice = (selfFrame.Price and selfFrame.Price.GetAmount and selfFrame.Price:GetAmount())
						or 0
					local bidPrice = (
						selfFrame.BidPrice
						and selfFrame.BidPrice.GetAmount
						and selfFrame.BidPrice:GetAmount()
					) or 0
					local activeUnitPrice = (unitPrice > 0) and unitPrice or bidPrice
					local proposedTotal = activeUnitPrice * quantity

					if ShouldBlockListing(selfFrame.PostButton, itemID, itemLabel, quantity, proposedTotal) then
						return
					end
				end

				return origPostItem(selfFrame, confirmed, ...)
			end
			saleFrame.StopLossPostHooked = true
		end

		if saleFrame.StopLossResetBtn then
			return
		end

		local btn = CreateFrame("Button", nil, saleFrame, "UIPanelButtonTemplate")
		btn:SetSize(120, 22)
		btn:SetText("Reset Stop Loss")
		btn:SetFrameLevel(saleFrame:GetFrameLevel() + 10)
		btn:EnableMouse(true)
		if saleFrame.Duration then
			btn:SetPoint("BOTTOMLEFT", saleFrame.Duration, "TOPLEFT", 0, 16)
		elseif saleFrame.PostButton then
			btn:SetPoint("BOTTOMLEFT", saleFrame.PostButton, "TOPLEFT", 0, 38)
		else
			btn:SetPoint("TOP", saleFrame, "TOP", 45, -18)
		end

		btn:SetScript("OnClick", function()
			local itemID, itemLabel = GetAuctionatorItemID()
			if itemID then
				PromptStopLossReset(itemID, itemLabel, btn)
			end
		end)

		-- Sync visibility whenever Auctionator's SaleItemFrame updates
		saleFrame:HookScript("OnUpdate", function()
			local itemID = GetAuctionatorItemID()
			if itemID and HasTrackedData(itemID) then
				if not btn:IsShown() then
					btn:Show()
				end
			else
				if btn:IsShown() then
					btn:Hide()
				end
			end
		end)

		saleFrame.StopLossResetBtn = btn
	end

	-- Defer by 1 frame so Auctionator finishes constructing its Selling UI first
	C_Timer.After(0, AttachAuctionatorResetButton)
	local sellingTab = _G["AuctionatorSellingTab"]
	if sellingTab then
		sellingTab:HookScript("OnClick", function()
			C_Timer.After(0, AttachAuctionatorResetButton)
		end)
	end

	self.sellFramesHooked = true
end

local function BuildAuctionMailKey(index, sender, subject, itemID, itemName, money)
	local stackCount = select(3, GetInboxItem(index, 1)) or 1
	local cleanSubject = subject and subject:gsub("%s*%(%d+%)%s*$", "") or ""
	local cleanItem = itemName and itemName:gsub("%s*%(%d+%)%s*$", "") or ""
	return string.format(
		"%s|%s|%s|%d|%s",
		sender,
		cleanSubject,
		tostring(itemID or cleanItem),
		stackCount,
		tostring(money or 0)
	)
end

-- Decrement processedCounts immediately when a player loots/takes an auction mail
local function OnInboxMailTaken(index)
	if not index then
		return
	end
	local _, _, sender, subject, money, _ = GetInboxHeaderInfo(index)
	if sender and sender:find("Auction House") then
		local _, itemName = GetInboxInvoiceInfo(index)
		local itemLink = GetInboxItemLink(index, 1)
		local itemID = itemLink and C_Item.GetItemInfoInstant(itemLink)
		local mailKey = BuildAuctionMailKey(index, sender, subject, itemID, itemName, money)
		if processedCounts[mailKey] and processedCounts[mailKey] > 0 then
			processedCounts[mailKey] = processedCounts[mailKey] - 1
			if processedCounts[mailKey] == 0 then
				processedCounts[mailKey] = nil
			end
		end
	end
end

hooksecurefunc("TakeInboxItem", OnInboxMailTaken)
hooksecurefunc("TakeInboxMoney", OnInboxMailTaken)
hooksecurefunc("AutoLootMailItem", OnInboxMailTaken)

-- Helper to normalize legacy numeric queue entries into { deposit, qty } tables
local function NormalizeQueueEntry(queue, index)
	local raw = queue[index]
	if type(raw) == "number" then
		local normalized = { deposit = raw, qty = 1 }
		queue[index] = normalized
		return normalized
	end
	return raw
end

-- 4. Scan Mailbox for Expired vs. Sold Auctions
function frame:ScanMailboxForAuctions()
	local numItems = GetInboxNumItems()
	if numItems == 0 then
		wipe(processedCounts)
		return
	end

	local seenThisScan = {}

	for i = 1, numItems do
		local _, _, sender, subject, money = GetInboxHeaderInfo(i)
		local invoiceType, itemName = GetInboxInvoiceInfo(i)
		local itemLink = GetInboxItemLink(i, 1)
		local itemID = itemLink and C_Item.GetItemInfoInstant(itemLink)

		if sender and sender:find("Auction House") then
			local ahType = sender:find("Blackwater") and "neutral" or "faction"
			local isReady = (invoiceType == "seller" and itemName and itemName ~= "")
				or (not invoiceType and itemID ~= nil)

			if isReady then
				local mailKey = BuildAuctionMailKey(i, sender, subject, itemID, itemName, money)
				seenThisScan[mailKey] = (seenThisScan[mailKey] or 0) + 1
				local alreadyProcessed = processedCounts[mailKey] or 0

				if seenThisScan[mailKey] > alreadyProcessed then
					-- Guard 1: Expired/Canceled auction (skip ignored items)
					if itemID and not invoiceType and not IsItemIgnored(itemID) then
						CacheItemName(itemID)
						local queues = EnsureItemQueues(itemID)
						local queue = queues[ahType]
						if queue and #queue > 0 then
							processedCounts[mailKey] = alreadyProcessed + 1
							local entry = NormalizeQueueEntry(queue, 1)
							table.remove(queue, 1)
							local lost = entry and entry.deposit or 0
							local expiredQty = (entry and entry.qty and entry.qty > 0) and entry.qty or 1
							if lost > 0 then
								StopLossDB.lostDeposits[itemID] = (StopLossDB.lostDeposits[itemID] or 0) + lost
								StopLossDB.lostUnits[itemID] = (StopLossDB.lostUnits[itemID] or 0) + expiredQty
								local label = (ahType == "neutral") and "Neutral AH" or "Faction AH"
								local coinStr = C_CurrencyInfo.GetCoinTextureString(lost)
								local qtyLabel = (expiredQty > 1) and string.format("%s x%d", itemLink, expiredQty)
									or itemLink
								AddStopLossLog(string.format("Expired %s (%s) — +%s lost", qtyLabel, label, coinStr))
								StopLossPrint(
									string.format(
										"|cffff5555[Stop Loss]|r Logged %s lost deposit (%s) for %s.",
										coinStr,
										label,
										qtyLabel
									)
								)
							end
						end
					end

					-- Guard 2: Sold auction invoice (skip ignored items)
					if invoiceType == "seller" and itemName and itemName ~= "" then
						local baseName, qtyStr = itemName:match("^(.-)%s*%((%d+)%)$")
						local cleanName = baseName or itemName
						if not qtyStr and subject then
							qtyStr = subject:match("%((%d+)%)%s*$")
						end
						local soldQty = tonumber(qtyStr) or 1

						local soldID = StopLossDB.itemNames[cleanName]
						if not soldID then
							local _, soldLink = C_Item.GetItemInfo(cleanName)
							soldID = soldLink and C_Item.GetItemInfoInstant(soldLink)
						end

						if soldID and not IsItemIgnored(soldID) then
							CacheItemName(soldID, cleanName)
							processedCounts[mailKey] = alreadyProcessed + 1
							local queues = EnsureItemQueues(soldID)
							local queue = queues[ahType]
							local hadActive = false
							local remainingToConsume = soldQty

							while queue and #queue > 0 and remainingToConsume > 0 do
								local entry = NormalizeQueueEntry(queue, 1)
								hadActive = true
								if entry.qty > remainingToConsume then
									local origDeposit = entry.deposit
									local deducted = math.floor(origDeposit * (remainingToConsume / entry.qty))
									entry.deposit = math.max(0, origDeposit - deducted)
									if origDeposit > 0 and entry.deposit == 0 then
										entry.deposit = 1
									end
									entry.qty = entry.qty - remainingToConsume
									remainingToConsume = 0
								else
									remainingToConsume = remainingToConsume - entry.qty
									table.remove(queue, 1)
								end
							end

							local label = (ahType == "neutral") and "Neutral AH" or "Faction AH"
							local displaySale = (soldQty > 1) and string.format("%s x%d", cleanName, soldQty)
								or cleanName

							if (StopLossDB.lostDeposits[soldID] or 0) > 0 then
								local recovered = GetAllocatedLostDeposit(soldID, soldQty)
								StopLossDB.lostDeposits[soldID] =
									math.max(0, StopLossDB.lostDeposits[soldID] - recovered)
								StopLossDB.lostUnits[soldID] =
									math.max(0, (StopLossDB.lostUnits[soldID] or 0) - soldQty)
								if StopLossDB.lostDeposits[soldID] == 0 then
									StopLossDB.lostUnits[soldID] = 0
								end

								local remLost = StopLossDB.lostDeposits[soldID]
								if remLost > 0 then
									local remCoin = C_CurrencyInfo.GetCoinTextureString(remLost)
									AddStopLossLog(
										string.format(
											"Sold %s (%s) — %s lost deposits remaining",
											displaySale,
											label,
											remCoin
										)
									)
									StopLossPrint(
										string.format(
											"|cff00ff00[Stop Loss]|r Sold %s — recovered share of lost deposits (%s remaining).",
											displaySale,
											remCoin
										)
									)
								else
									AddStopLossLog(
										string.format("Sold %s (%s) — cleared lost deposits", displaySale, label)
									)
									StopLossPrint(
										string.format(
											"|cff00ff00[Stop Loss]|r Sold %s — cleared tracked lost deposits.",
											displaySale
										)
									)
								end
							elseif hadActive then
								if queue and #queue > 0 and queue[1].qty > 0 then
									local remCoin = C_CurrencyInfo.GetCoinTextureString(queue[1].deposit)
									AddStopLossLog(
										string.format(
											"Sold %s (%s) — %d remaining (%s deposit)",
											displaySale,
											label,
											queue[1].qty,
											remCoin
										)
									)
									StopLossPrint(
										string.format(
											"|cff00ff00[Stop Loss]|r Sold %s (%s) — %d remaining in active listing (%s deposit).",
											displaySale,
											label,
											queue[1].qty,
											remCoin
										)
									)
								else
									AddStopLossLog(
										string.format("Sold %s (%s) — cleared active listing", displaySale, label)
									)
									StopLossPrint(
										string.format(
											"|cff00ff00[Stop Loss]|r Sold %s (%s) — cleared active listing.",
											displaySale,
											label
										)
									)
								end
							end
						end
					end
				end
			end
		end
	end

	-- Sync processedCounts down if mails were looted/deleted so future identical arrivals still count
	for key, count in pairs(processedCounts) do
		local current = seenThisScan[key] or 0
		if current == 0 then
			processedCounts[key] = nil
		elseif current < count then
			processedCounts[key] = current
		end
	end
end

-- Helper to detect hovered bag stack count
local function GetHoveredStackCount(tooltip)
	local owner = tooltip:GetOwner()
	if owner and owner.GetBagID and owner.GetID then
		local bagID = owner:GetBagID()
		local slotID = owner:GetID()
		if bagID and slotID and C_Container and C_Container.GetContainerItemInfo then
			local info = C_Container.GetContainerItemInfo(bagID, slotID)
			if info and info.stackCount and info.stackCount > 0 then
				return info.stackCount
			end
		end
	end
	return 1
end

-- 5. Add Break-Even Floor, Per-Unit Toggle & [VENDOR IT] Alert to Item Tooltips
function frame:SetupTooltipHook()
	if TooltipDataProcessor and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			if SpellIsTargeting() or CursorHasItem() then
				return
			end
			local itemID = data and data.id
			if not itemID or IsItemIgnored(itemID) then
				return
			end

			local lost = StopLossDB.lostDeposits[itemID] or 0
			local entry = StopLossDB.activeDeposits[itemID]
			local factionCount = (type(entry) == "table" and entry.faction) and #entry.faction or 0
			local neutralCount = (type(entry) == "table" and entry.neutral) and #entry.neutral or 0
			local totalActive = factionCount + neutralCount

			if lost > 0 or totalActive > 0 then
				local stackCount = GetHoveredStackCount(tooltip)
				local perUnitDefault = StopLossDB.settings and StopLossDB.settings.tooltipPerUnitDefault ~= false
				local showPerUnit = (stackCount > 1) and (perUnitDefault ~= IsShiftKeyDown())
				local displayQty = showPerUnit and 1 or stackCount
				local allocatedLost = GetAllocatedLostDeposit(itemID, displayQty)
				local vendorPrice = select(11, C_Item.GetItemInfo(itemID)) or 0
				local totalVendor = vendorPrice * displayQty
				local factionBreakEven = math.ceil((totalVendor + allocatedLost) / 0.95)
				local neutralBreakEven = math.ceil((totalVendor + allocatedLost) / 0.85)

				tooltip:AddLine(" ")
				if stackCount > 1 then
					if showPerUnit then
						tooltip:AddLine(
							string.format("|cff00ccffStop Loss Tracker (Per Unit, %d in stack):|r", stackCount)
						)
					else
						tooltip:AddLine(string.format("|cff00ccffStop Loss Tracker (Stack of %d):|r", stackCount))
					end
				else
					tooltip:AddLine("|cff00ccffStop Loss Tracker:|r")
				end

				if factionCount > 0 then
					tooltip:AddDoubleLine("Active Faction Listings:", tostring(factionCount), 0.8, 0.8, 0.8, 1, 1, 1)
				end
				if neutralCount > 0 then
					tooltip:AddDoubleLine("Active Neutral Listings:", tostring(neutralCount), 0.8, 0.8, 0.8, 1, 1, 1)
				end

				if lost > 0 then
					tooltip:AddDoubleLine(
						"Lost Deposits:",
						C_CurrencyInfo.GetCoinTextureString(allocatedLost),
						0.8,
						0.8,
						0.8,
						1,
						0.35,
						0.35
					)
					tooltip:AddDoubleLine(
						"Faction AH Floor (5%):",
						C_CurrencyInfo.GetCoinTextureString(factionBreakEven),
						0.8,
						0.8,
						0.8,
						1,
						0.82,
						0
					)
					tooltip:AddDoubleLine(
						"Neutral AH Floor (15%):",
						C_CurrencyInfo.GetCoinTextureString(neutralBreakEven),
						0.8,
						0.8,
						0.8,
						1,
						0.65,
						0
					)

					-- Optional [VENDOR IT] alert when enabled in Settings
					local showVendorAlert = not StopLossDB.settings or StopLossDB.settings.showVendorAlert ~= false
					if showVendorAlert and vendorPrice > 0 then
						local unitFloor = math.ceil((vendorPrice + GetAllocatedLostDeposit(itemID, 1)) / 0.95)
						local marketUnitPrice = nil
						local auctionator = _G["Auctionator"]
						if auctionator and auctionator.API and auctionator.API.v1 then
							local itemLink = (tooltip.GetItem and select(2, tooltip:GetItem()))
								or (data and data.guid and C_Item.GetItemLinkByGUID(data.guid))
							if itemLink and auctionator.API.v1.GetAuctionPriceByItemLink then
								marketUnitPrice = auctionator.API.v1.GetAuctionPriceByItemLink(addonName, itemLink)
							end
							if not marketUnitPrice and auctionator.API.v1.GetAuctionPriceByItemID then
								marketUnitPrice = auctionator.API.v1.GetAuctionPriceByItemID(addonName, itemID)
							end
						end

						if marketUnitPrice and marketUnitPrice > 0 and marketUnitPrice < unitFloor then
							tooltip:AddLine(
								string.format(
									"|cffff3333[VENDOR IT]|r Market (%s) < Floor (%s)",
									C_CurrencyInfo.GetCoinTextureString(marketUnitPrice),
									C_CurrencyInfo.GetCoinTextureString(unitFloor)
								)
							)
						elseif not marketUnitPrice and GetAllocatedLostDeposit(itemID, 1) >= (vendorPrice * 2) then
							tooltip:AddLine("|cffff3333[VENDOR IT]|r Lost deposits exceed 2x vendor value")
						end
					end
				end

				if stackCount > 1 then
					local hint = showPerUnit and "|cff888888(Hold Shift for Stack Floor)|r"
						or "|cff888888(Hold Shift for Per-Unit Floor)|r"
					tooltip:AddLine(hint)
				end
			end
		end)
	end
end

-- 5b. Minimap Button & 4-Tab Graphical Ledger Window
function frame:CreateMinimapButton()
	if self.minimapBtn then
		return
	end

	-- Named LibDBIcon10_StopLoss so minimap button collectors auto-detect it
	local btn = CreateFrame("Button", "LibDBIcon10_StopLoss", Minimap)
	btn:SetSize(31, 31)
	btn:SetFrameStrata("MEDIUM")
	btn:SetFrameLevel(8)
	btn:EnableMouse(true)
	btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	btn:RegisterForDrag("LeftButton")

	local overlay = btn:CreateTexture(nil, "OVERLAY")
	overlay:SetSize(53, 53)
	overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	overlay:SetPoint("TOPLEFT")

	local bg = btn:CreateTexture(nil, "BACKGROUND")
	bg:SetSize(20, 20)
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	bg:SetPoint("TOPLEFT", 7, -5)

	local icon = btn:CreateTexture(nil, "ARTWORK")
	icon:SetSize(18, 18)
	icon:SetTexture("Interface\\AddOns\\StopLoss\\StopLoss")
	icon:SetPoint("TOPLEFT", 7, -6)

	btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local function UpdatePosition()
		local angle = math.rad(StopLossDB.settings.minimapAngle or 220)
		local x = math.cos(angle) * 80
		local y = math.sin(angle) * 80
		btn:ClearAllPoints()
		btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
	end

	btn:SetScript("OnDragStart", function(selfBtn)
		selfBtn:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local cx, cy = GetCursorPosition()
			local scale = Minimap:GetEffectiveScale()
			cx, cy = cx / scale, cy / scale
			StopLossDB.settings.minimapAngle = math.deg(math.atan2(cy - my, cx - mx))
			UpdatePosition()
		end)
	end)

	btn:SetScript("OnDragStop", function(selfBtn)
		selfBtn:SetScript("OnUpdate", nil)
	end)

	btn:SetScript("OnClick", function()
		if StopLoss.LedgerFrame then
			if StopLoss.LedgerFrame:IsShown() then
				StopLoss.LedgerFrame:Hide()
			else
				if StopLoss.RefreshLedger then
					StopLoss.RefreshLedger()
				end
				StopLoss.LedgerFrame:Show()
			end
		end
	end)

	btn:SetScript("OnEnter", function(selfBtn)
		GameTooltip:SetOwner(selfBtn, "ANCHOR_LEFT")
		GameTooltip:AddLine("|cff00ccffStop Loss|r")
		GameTooltip:AddLine("|cffffffffClick:|r Toggle Ledger Window", 0.8, 0.8, 0.8)
		GameTooltip:AddLine("|cffffffffDrag:|r Move Minimap Button", 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)

	UpdatePosition()
	if StopLossDB.settings.showMinimapButton == false then
		btn:Hide()
	end
	self.minimapBtn = btn
end

function frame:CreateLedgerWindow()
	if StopLoss.LedgerFrame then
		return
	end

	local f = CreateFrame("Frame", "StopLossLedgerFrame", UIParent, "BackdropTemplate")
	f:SetSize(700, 440)
	f:SetPoint("CENTER")
	f:SetFrameStrata("DIALOG")
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:SetClampedToScreen(true)
	f:Hide()
	tinsert(UISpecialFrames, "StopLossLedgerFrame")

	f:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true,
		tileSize = 32,
		edgeSize = 32,
		insets = { left = 8, right = 8, top = 8, bottom = 8 },
	})
	f:SetBackdropColor(0.05, 0.05, 0.08, 0.95)

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOP", f, "TOP", 0, -14)
	title:SetText("|cff00ccffStop Loss|r — Deposit & Break-Even Ledger")

	local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

	-- 4 Tab Buttons (safe across all client builds)
	local tabNames = { "Tracked Items", "Ignored Items", "Event Log", "Settings" }
	local tabs = {}
	local panels = {}

	local function SelectTab(id)
		for i = 1, #tabs do
			if i == id then
				tabs[i]:Disable()
				tabs[i]:GetFontString():SetTextColor(1, 0.82, 0)
				panels[i]:Show()
			else
				tabs[i]:Enable()
				tabs[i]:GetFontString():SetTextColor(1, 1, 1)
				panels[i]:Hide()
			end
		end
		if StopLoss.RefreshLedger then
			StopLoss.RefreshLedger()
		end
	end

	for i, name in ipairs(tabNames) do
		local tab = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		tab:SetSize(120, 24)
		tab:SetText(name)
		if i == 1 then
			tab:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -38)
		else
			tab:SetPoint("LEFT", tabs[i - 1], "RIGHT", 6, 0)
		end
		tab:SetScript("OnClick", function()
			SelectTab(i)
		end)
		tabs[i] = tab

		local panel = CreateFrame("Frame", nil, f, "BackdropTemplate")
		panel:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -66)
		panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 16)
		panel:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true,
			tileSize = 16,
			edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		panel:SetBackdropColor(0.08, 0.08, 0.12, 0.85)
		panel:Hide()
		panels[i] = panel
	end

	-- Shared helper to build a scrollable content frame inside a panel
	local function CreateScrollArea(parent, topOffset, bottomOffset)
		local sf = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
		sf:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, -(topOffset or 6))
		sf:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -28, bottomOffset or 6)
		local content = CreateFrame("Frame", nil, sf)
		content:SetSize(680, 1)
		sf:SetScrollChild(content)
		return sf, content
	end

	-- TAB 1: Tracked Items
	local resetAllBtn = CreateFrame("Button", nil, panels[1], "UIPanelButtonTemplate")
	resetAllBtn:SetSize(100, 22)
	resetAllBtn:SetPoint("TOPRIGHT", panels[1], "TOPRIGHT", -8, -6)
	resetAllBtn:SetText("Reset All")
	resetAllBtn:SetScript("OnClick", function()
		PromptStopLossReset(nil, nil, nil)
	end)

	local trackedHeader = panels[1]:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	trackedHeader:SetPoint("TOPLEFT", panels[1], "TOPLEFT", 10, -10)
	trackedHeader:SetText("Item  |  Active  |  Lost Deposits  |  Faction Floor (5%)")

	local _, trackedContent = CreateScrollArea(panels[1], 32, 6)
	local trackedRows = {}

	-- TAB 2: Ignored Items (with Drag-and-Drop Slot)
	local dropSlot = CreateFrame("Button", nil, panels[2], "BackdropTemplate")
	dropSlot:SetSize(360, 32)
	dropSlot:SetPoint("TOPLEFT", panels[2], "TOPLEFT", 10, -6)
	dropSlot:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true,
		tileSize = 16,
		edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	dropSlot:SetBackdropColor(0.1, 0.1, 0.15, 0.9)
	dropSlot:SetBackdropBorderColor(0.4, 0.7, 1, 0.8)

	local dropText = dropSlot:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	dropText:SetPoint("CENTER")
	dropText:SetText("|cff00ccffDrop an Item Here to Ignore|r")

	local function HandleDropItem()
		local infoType, itemID, itemLink = GetCursorInfo()
		if infoType == "item" and itemID then
			ClearCursor()
			if not IsItemIgnored(itemID) then
				ToggleStopLossIgnore(itemID, itemLink)
			end
		end
	end
	dropSlot:SetScript("OnReceiveDrag", HandleDropItem)
	dropSlot:SetScript("OnClick", HandleDropItem)

	local _, ignoredContent = CreateScrollArea(panels[2], 44, 6)
	local ignoredRows = {}

	-- TAB 3: Event Log
	local clearLogBtn = CreateFrame("Button", nil, panels[3], "UIPanelButtonTemplate")
	clearLogBtn:SetSize(100, 22)
	clearLogBtn:SetPoint("TOPRIGHT", panels[3], "TOPRIGHT", -8, -6)
	clearLogBtn:SetText("Clear Log")
	clearLogBtn:SetScript("OnClick", function()
		StopLossDB.log = {}
		if StopLoss.RefreshLedger then
			StopLoss.RefreshLedger()
		end
	end)

	local logHeader = panels[3]:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	logHeader:SetPoint("TOPLEFT", panels[3], "TOPLEFT", 10, -10)
	logHeader:SetText("Timestamped Event History (Newest First)")

	local _, logContent = CreateScrollArea(panels[3], 32, 6)
	local logText = logContent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	logText:SetPoint("TOPLEFT", logContent, "TOPLEFT", 4, -4)
	logText:SetWidth(550)
	logText:SetJustifyH("LEFT")
	logText:SetSpacing(4)

	-- TAB 4: Settings
	local function CreateCheckbox(parent, yOffset, label, settingKey, onChange)
		local cb = CreateFrame("CheckButton", nil, parent, "InterfaceOptionsCheckButtonTemplate")
		cb:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, yOffset)
		local labelText = cb.Text or (cb:GetName() and _G[cb:GetName() .. "Text"])
		if labelText then
			labelText:SetText(label)
		else
			local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			fs:SetPoint("LEFT", cb, "RIGHT", 4, 0)
			fs:SetText(label)
		end
		cb:SetChecked(StopLossDB.settings[settingKey] ~= false)
		cb:SetScript("OnClick", function(selfBtn)
			local val = selfBtn:GetChecked() and true or false
			StopLossDB.settings[settingKey] = val
			if onChange then
				onChange(val)
			end
		end)
		return cb
	end

	CreateCheckbox(panels[4], -16, "Show Minimap Button", "showMinimapButton", function(val)
		if frame.minimapBtn then
			frame.minimapBtn:SetShown(val)
		end
	end)
	CreateCheckbox(panels[4], -48, "Enable Routine Chat Notifications", "chatNotifications")
	CreateCheckbox(panels[4], -80, "Show [VENDOR IT] Tooltip Alert", "showVendorAlert")
	CreateCheckbox(panels[4], -112, "Show Per-Unit Floors by Default (Hold Shift to Flip)", "tooltipPerUnitDefault")

	-- Rolling Event Log Cap Slider (safe manual labels across all client builds)
	local slider = CreateFrame("Slider", "StopLossLogCapSlider", panels[4], "BackdropTemplate")
	slider:SetPoint("TOPLEFT", panels[4], "TOPLEFT", 20, -170)
	slider:SetSize(240, 16)
	slider:SetOrientation("HORIZONTAL")
	slider:SetMinMaxValues(50, 500)
	slider:SetValueStep(25)
	slider:SetObeyStepOnDrag(true)
	slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
	slider:SetBackdrop({
		bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
		edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
		tile = true,
		tileSize = 8,
		edgeSize = 8,
		insets = { left = 3, right = 3, top = 6, bottom = 6 },
	})

	local sliderTitle = panels[4]:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	sliderTitle:SetPoint("BOTTOMLEFT", slider, "TOPLEFT", 0, 4)
	sliderTitle:SetText(string.format("Max Event Log Entries: %d", StopLossDB.settings.maxLogEntries or 250))

	local sliderLow = panels[4]:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sliderLow:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -2)
	sliderLow:SetText("50")

	local sliderHigh = panels[4]:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sliderHigh:SetPoint("TOPRIGHT", slider, "BOTTOMRIGHT", 0, -2)
	sliderHigh:SetText("500")

	slider:SetValue(StopLossDB.settings.maxLogEntries or 250)
	slider:SetScript("OnValueChanged", function(_, value)
		local val = math.floor(value + 0.5)
		StopLossDB.settings.maxLogEntries = val
		sliderTitle:SetText(string.format("Max Event Log Entries: %d", val))
		while StopLossDB.log and #StopLossDB.log > val do
			table.remove(StopLossDB.log, 1)
		end
	end)

	-- Refresh Function for All Dynamic Tabs
	function StopLoss.RefreshLedger()
		-- 1. Refresh Tracked Items
		for _, r in ipairs(trackedRows) do
			r:Hide()
		end
		local seenIDs = {}
		for id in pairs(StopLossDB.lostDeposits) do
			if (StopLossDB.lostDeposits[id] or 0) > 0 then
				seenIDs[id] = true
			end
		end
		for id, entry in pairs(StopLossDB.activeDeposits) do
			if
				type(entry) == "table"
				and ((entry.faction and #entry.faction > 0) or (entry.neutral and #entry.neutral > 0))
			then
				seenIDs[id] = true
			end
		end

		local sortedIDs = {}
		for id in pairs(seenIDs) do
			table.insert(sortedIDs, id)
		end
		table.sort(sortedIDs)

		for idx, itemID in ipairs(sortedIDs) do
			local row = trackedRows[idx]
			if not row then
				row = CreateFrame("Frame", nil, trackedContent)
				row:SetSize(555, 24)
				row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				row.text:SetPoint("LEFT", row, "LEFT", 4, 0)
				row.text:SetWidth(415)
				row.text:SetJustifyH("LEFT")

				row.ignoreBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
				row.ignoreBtn:SetSize(60, 20)
				row.ignoreBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
				row.ignoreBtn:SetText("Ignore")

				row.resetBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
				row.resetBtn:SetSize(55, 20)
				row.resetBtn:SetPoint("RIGHT", row.ignoreBtn, "LEFT", -4, 0)
				row.resetBtn:SetText("Reset")

				trackedRows[idx] = row
			end

			row:SetPoint("TOPLEFT", trackedContent, "TOPLEFT", 0, -((idx - 1) * 26))
			local itemName, itemLink, _, _, _, _, _, _, _, _, vendorPrice = C_Item.GetItemInfo(itemID)
			local label = itemLink or itemName or ("Item #" .. itemID)
			local lost = StopLossDB.lostDeposits[itemID] or 0
			local entry = StopLossDB.activeDeposits[itemID]
			local activeCount = ((entry and entry.faction) and #entry.faction or 0)
				+ ((entry and entry.neutral) and #entry.neutral or 0)
			local allocLost = GetAllocatedLostDeposit(itemID, 1)
			local floor = math.ceil(((vendorPrice or 0) + allocLost) / 0.95)

			row.text:SetText(
				string.format(
					"%s  |  Active: %d  |  Lost: %s  |  Floor: %s",
					label,
					activeCount,
					C_CurrencyInfo.GetCoinTextureString(lost),
					C_CurrencyInfo.GetCoinTextureString(floor)
				)
			)
			row.resetBtn:SetScript("OnClick", function()
				PromptStopLossReset(itemID, label, nil)
			end)
			row.ignoreBtn:SetScript("OnClick", function()
				ToggleStopLossIgnore(itemID, label)
			end)
			row:Show()
		end
		trackedContent:SetHeight(math.max(1, #sortedIDs * 26))

		-- 2. Refresh Ignored Items
		for _, r in ipairs(ignoredRows) do
			r:Hide()
		end
		local ignoredIDs = {}
		for id in pairs(StopLossDB.ignoredItems or {}) do
			table.insert(ignoredIDs, id)
		end
		table.sort(ignoredIDs)

		for idx, itemID in ipairs(ignoredIDs) do
			local row = ignoredRows[idx]
			if not row then
				row = CreateFrame("Frame", nil, ignoredContent)
				row:SetSize(555, 24)
				row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				row.text:SetPoint("LEFT", row, "LEFT", 4, 0)
				row.text:SetWidth(460)
				row.text:SetJustifyH("LEFT")

				row.unignoreBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
				row.unignoreBtn:SetSize(75, 20)
				row.unignoreBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
				row.unignoreBtn:SetText("Unignore")

				ignoredRows[idx] = row
			end

			row:SetPoint("TOPLEFT", ignoredContent, "TOPLEFT", 0, -((idx - 1) * 26))
			local label = select(2, C_Item.GetItemInfo(itemID)) or StopLossDB.ignoredItems[itemID] or tostring(itemID)
			row.text:SetText(label)
			row.unignoreBtn:SetScript("OnClick", function()
				ToggleStopLossIgnore(itemID, label)
			end)
			row:Show()
		end
		ignoredContent:SetHeight(math.max(1, #ignoredIDs * 26))

		-- 3. Refresh Event Log (Newest first)
		local lines = {}
		if StopLossDB.log and #StopLossDB.log > 0 then
			for i = #StopLossDB.log, 1, -1 do
				table.insert(lines, StopLossDB.log[i])
			end
			logText:SetText(table.concat(lines, "\n"))
		else
			logText:SetText("|cff888888No events logged yet.|r")
		end
		logContent:SetHeight(math.max(1, logText:GetStringHeight() + 12))
	end

	SelectTab(1)
	StopLoss.LedgerFrame = f
end

-- 6. Slash Commands for Easy Testing, Status & Item Reset (/stoploss)
SLASH_STOPLOSS1 = "/stoploss"
SlashCmdList["STOPLOSS"] = function(msg)
	local cmd, arg = msg:match("^(%S*)%s*(.-)$")
	cmd = cmd:lower()

	if cmd == "reset" then
		if arg and arg ~= "" then
			local itemID = C_Item.GetItemInfoInstant(arg)
			if itemID then
				PromptStopLossReset(itemID, arg, nil)
			else
				print(
					"|cffff5555[Stop Loss]|r Could not identify that item. Shift-click an item link after |cffffff00/stoploss reset|r."
				)
			end
		else
			PromptStopLossReset(nil, nil, nil)
		end
	elseif cmd == "test" then
		StopLossDB.lostDeposits[6948] = (StopLossDB.lostDeposits[6948] or 0) + 5000
		print(
			"|cff00ff00[Stop Loss]|r Added 50s test lost deposit to Hearthstone. Hover over your Hearthstone to check the tooltip!"
		)
	elseif cmd == "status" then
		local version = C_AddOns.GetAddOnMetadata(addonName, "Version") or "unknown"
		local trackedItems = 0
		for _, lost in pairs(StopLossDB.lostDeposits) do
			if lost > 0 then
				trackedItems = trackedItems + 1
			end
		end
		local auctionatorLoaded = C_AddOns.IsAddOnLoaded("Auctionator")
		print(
			string.format(
				"|cff00ccff[Stop Loss v%s]|r Tracked items: %d | Auctionator loaded: %s",
				version,
				trackedItems,
				tostring(auctionatorLoaded)
			)
		)
	elseif cmd == "log" then
		if arg and arg:lower() == "clear" then
			StopLossDB.log = {}
			print("|cff00ff00[Stop Loss]|r Event log cleared.")
		elseif not StopLossDB.log or #StopLossDB.log == 0 then
			print("|cff00ccff[Stop Loss]|r No events logged yet.")
		else
			print(string.format("|cff00ccff[Stop Loss Log — Last %d Events]|r", #StopLossDB.log))
			for _, line in ipairs(StopLossDB.log) do
				print("  " .. line)
			end
		end
	elseif cmd == "" or cmd == "ui" or cmd == "ledger" then
		if StopLoss.LedgerFrame then
			if StopLoss.LedgerFrame:IsShown() then
				StopLoss.LedgerFrame:Hide()
			else
				StopLoss.RefreshLedger()
				StopLoss.LedgerFrame:Show()
			end
		end
	else
		print("|cff00ccff[Stop Loss Commands]|r")
		print("  |cffffff00/stoploss|r - Opens or closes the Stop Loss Ledger window.")
		print("  |cffffff00/stoploss status|r - Shows addon version, tracked item count, and Auctionator status.")
		print("  |cffffff00/stoploss test|r - Adds a 50s test deposit loss to your Hearthstone.")
		print("  |cffffff00/stoploss reset [Item Link]|r - Clears tracked deposits for a specific item.")
		print("  |cffffff00/stoploss reset|r - Clears ALL saved deposit data.")
		print("  |cffffff00/stoploss log|r - Shows the tracked deposit event log.")
		print("  |cffffff00/stoploss log clear|r - Clears the tracked deposit event log.")
	end
end
