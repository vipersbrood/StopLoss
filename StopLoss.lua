local addonName, StopLoss = ...

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("MAIL_INBOX_UPDATE")
frame:RegisterEvent("AUCTION_HOUSE_SHOW")

local bypassWarning = false
local pendingPostButton = nil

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
-- Helper to append a timestamped event to the rolling log (capped at 30 entries)
local function AddStopLossLog(entry)
	StopLossDB.log = StopLossDB.log or {}
	local timestamp = date("%m/%d %H:%M:%S")
	table.insert(StopLossDB.log, string.format("[%s] %s", timestamp, entry))
	while #StopLossDB.log > 30 do
		table.remove(StopLossDB.log, 1)
	end
end

-- Helper to execute the actual database wipe once confirmed
local function PerformStopLossReset(itemID, itemLabel, resetBtn)
	if itemID then
		StopLossDB.activeDeposits[itemID] = nil
		StopLossDB.lostDeposits[itemID] = nil
		StopLossDB.lostUnits[itemID] = nil
		AddStopLossLog(string.format("Reset %s", itemLabel or tostring(itemID)))
		print(string.format("|cff00ff00[Stop Loss]|r Reset tracked deposits for %s.", itemLabel or tostring(itemID)))
		if resetBtn then
			resetBtn:Hide()
		end
	else
		StopLossDB.activeDeposits = {}
		StopLossDB.lostDeposits = {}
		StopLossDB.itemNames = {}
		StopLossDB.lostUnits = {}
		AddStopLossLog("Reset ALL tracked data")
		print("|cff00ff00[Stop Loss]|r All tracked deposits cleared.")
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
		StopLossDB = StopLossDB or {}
		StopLossDB.activeDeposits = StopLossDB.activeDeposits or {}
		StopLossDB.lostDeposits = StopLossDB.lostDeposits or {}
		StopLossDB.lostUnits = StopLossDB.lostUnits or {}
		StopLossDB.itemNames = StopLossDB.itemNames or {}
		StopLossDB.log = StopLossDB.log or {}
		self:SetupAuctionHooks()
		self:SetupTooltipHook()
		print("|cff00ff00[Stop Loss]|r Loaded. Type |cffffff00/stoploss|r for test commands.")
	elseif event == "MAIL_INBOX_UPDATE" then
		self:ScanMailboxForAuctions()
	elseif event == "AUCTION_HOUSE_SHOW" then
		self:HookSellFrames()
	end
end)

-- Helper to record an active deposit + quantity into the matching AH FIFO queue
local function RecordActiveDeposit(itemLocation, deposit, quantity)
	local itemID = C_Item.GetItemID(itemLocation)
	local itemName = C_Item.GetItemName(itemLocation)
	local qty = (quantity and quantity > 0) and quantity or 1
	if itemID and deposit and deposit > 0 then
		local ahType = GetAuctionHouseType()
		local queues = EnsureItemQueues(itemID)
		table.insert(queues[ahType], { deposit = deposit, qty = qty })
		if itemName then
			StopLossDB.itemNames[itemName] = itemID
		end
		local label = (ahType == "neutral") and "Neutral AH" or "Faction AH"
		local coinStr = C_CurrencyInfo.GetCoinTextureString(deposit)
		local qtyLabel = (qty > 1) and string.format("%s x%d", itemName or tostring(itemID), qty)
			or (itemName or tostring(itemID))
		AddStopLossLog(string.format("Posted %s (%s) — %s deposit", qtyLabel, label, coinStr))
		print(string.format("|cff00ccff[Stop Loss]|r Tracked %s active deposit (%s) for %s.", coinStr, label, qtyLabel))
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
		return math.ceil(totalLost * (qty / lostUnits))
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
		if not itemID or not proposedTotal or proposedTotal <= 0 then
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
		if not itemID then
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

-- Track count of identical mail signatures currently sitting unlooted in the inbox
local processedCounts = {}

local function BuildAuctionMailKey(index, sender, subject, itemID, itemName, daysLeft, money)
	local stackCount = select(3, GetInboxItem(index, 1)) or 1
	return string.format(
		"%s|%s|%s|%d|%.3f|%s",
		sender,
		tostring(subject),
		tostring(itemID or itemName),
		stackCount,
		daysLeft or 0,
		tostring(money or 0)
	)
end

-- Decrement processedCounts immediately when a player loots/takes an auction mail
local function OnInboxMailTaken(index)
	if not index then
		return
	end
	local _, _, sender, subject, money, _, daysLeft = GetInboxHeaderInfo(index)
	if sender and sender:find("Auction House") then
		local _, itemName = GetInboxInvoiceInfo(index)
		local itemLink = GetInboxItemLink(index, 1)
		local itemID = itemLink and C_Item.GetItemInfoInstant(itemLink)
		local mailKey = BuildAuctionMailKey(index, sender, subject, itemID, itemName, daysLeft, money)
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
		local _, _, sender, subject, money, _, daysLeft = GetInboxHeaderInfo(i)
		local invoiceType, itemName = GetInboxInvoiceInfo(i)
		local itemLink = GetInboxItemLink(i, 1)
		local itemID = itemLink and C_Item.GetItemInfoInstant(itemLink)

		if sender and sender:find("Auction House") then
			local ahType = sender:find("Blackwater") and "neutral" or "faction"
			local mailKey = BuildAuctionMailKey(i, sender, subject, itemID, itemName, daysLeft, money)

			seenThisScan[mailKey] = (seenThisScan[mailKey] or 0) + 1
			local alreadyProcessed = processedCounts[mailKey] or 0

			if seenThisScan[mailKey] > alreadyProcessed then
				-- Expired/Canceled auction
				if itemID and not invoiceType then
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
							print(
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

				-- Sold auction invoice
				if invoiceType == "seller" and itemName then
					-- Parse optional "(qty)" suffix on commodity invoices (e.g., "Copper Modulator (20)")
					local baseName, qtyStr = itemName:match("^(.-)%s*%((%d+)%)$")
					local cleanName = baseName or itemName
					local soldQty = tonumber(qtyStr) or 1

					local soldID = StopLossDB.itemNames[cleanName]
					if not soldID then
						local _, soldLink = C_Item.GetItemInfo(cleanName)
						soldID = soldLink and C_Item.GetItemInfoInstant(soldLink)
					end

					if soldID then
						processedCounts[mailKey] = alreadyProcessed + 1
						local queues = EnsureItemQueues(soldID)
						local queue = queues[ahType]
						local hadActive = false
						local remainingToConsume = soldQty

						while queue and #queue > 0 and remainingToConsume > 0 do
							local entry = NormalizeQueueEntry(queue, 1)
							hadActive = true
							if entry.qty > remainingToConsume then
								-- Partial commodity sale: reduce quantity & deposit proportionally
								local deducted = math.floor(entry.deposit * (remainingToConsume / entry.qty))
								entry.deposit = math.max(0, entry.deposit - deducted)
								entry.qty = entry.qty - remainingToConsume
								remainingToConsume = 0
							else
								-- Full batch (or remainder) sold: pop this queue entry
								remainingToConsume = remainingToConsume - entry.qty
								table.remove(queue, 1)
							end
						end

						local label = (ahType == "neutral") and "Neutral AH" or "Faction AH"
						local displaySale = (soldQty > 1) and string.format("%s x%d", cleanName, soldQty) or cleanName

						if (StopLossDB.lostDeposits[soldID] or 0) > 0 then
							local recovered = GetAllocatedLostDeposit(soldID, soldQty)
							StopLossDB.lostDeposits[soldID] = math.max(0, StopLossDB.lostDeposits[soldID] - recovered)
							StopLossDB.lostUnits[soldID] = math.max(0, (StopLossDB.lostUnits[soldID] or 0) - soldQty)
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
								print(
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
								print(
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
								print(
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
								print(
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

-- 5. Add Break-Even Floor & Lost Deposits to Item Tooltips
function frame:SetupTooltipHook()
	if TooltipDataProcessor and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			local itemID = data and data.id
			if not itemID then
				return
			end

			local lost = StopLossDB.lostDeposits[itemID] or 0
			local entry = StopLossDB.activeDeposits[itemID]
			local factionCount = (type(entry) == "table" and entry.faction) and #entry.faction or 0
			local neutralCount = (type(entry) == "table" and entry.neutral) and #entry.neutral or 0
			local totalActive = factionCount + neutralCount

			if lost > 0 or totalActive > 0 then
				local stackCount = GetHoveredStackCount(tooltip)
				local allocatedLost = GetAllocatedLostDeposit(itemID, stackCount)
				local vendorPrice = select(11, C_Item.GetItemInfo(itemID)) or 0
				local totalVendor = vendorPrice * stackCount
				local factionBreakEven = math.ceil((totalVendor + allocatedLost) / 0.95)
				local neutralBreakEven = math.ceil((totalVendor + allocatedLost) / 0.85)

				tooltip:AddLine(" ")
				if stackCount > 1 then
					tooltip:AddLine(string.format("|cff00ccffStop Loss Tracker (Stack of %d):|r", stackCount))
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
				end
			end
		end)
	end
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
	else
		print("|cff00ccff[Stop Loss Commands]|r")
		print("  |cffffff00/stoploss status|r - Shows addon version, tracked item count, and Auctionator status.")
		print("  |cffffff00/stoploss test|r - Adds a 50s test deposit loss to your Hearthstone.")
		print("  |cffffff00/stoploss reset [Item Link]|r - Clears tracked deposits for a specific item.")
		print("  |cffffff00/stoploss reset|r - Clears ALL saved deposit data.")
		print("  |cffffff00/stoploss log|r - Shows the last 30 tracked deposit events.")
		print("  |cffffff00/stoploss log clear|r - Clears the last tracked deposit event log.")
	end
end
