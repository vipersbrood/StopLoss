local addonName, StopLoss = ...

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("MAIL_INBOX_UPDATE")
frame:RegisterEvent("AUCTION_HOUSE_SHOW")

local bypassWarning = false
local pendingPostButton = nil

-- Helper to get the active AH keep rate (85% for Neutral AH, 95% for Faction AH)
local function GetAuctionHouseKeepRate()
    local faction = UnitFactionGroup("npc")
    if not faction or faction == "Neutral" then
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
-- Initialize SavedVariables & Events
frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        StopLossDB = StopLossDB or {}
        StopLossDB.activeDeposits = StopLossDB.activeDeposits or {}
        StopLossDB.lostDeposits = StopLossDB.lostDeposits or {}
        StopLossDB.itemNames = StopLossDB.itemNames or {}
        self:SetupAuctionHooks()
        self:SetupTooltipHook()
        print("|cff00ff00[Stop Loss]|r Loaded. Type |cffffff00/stoploss|r for test commands.")
    elseif event == "MAIL_INBOX_UPDATE" then
        self:ScanMailboxForAuctions()
    elseif event == "AUCTION_HOUSE_SHOW" then
        self:HookSellFrames()
    end
end)

-- Helper to record an active deposit into a FIFO queue
local function RecordActiveDeposit(itemLocation, deposit)
    local itemID = C_Item.GetItemID(itemLocation)
    local itemName = C_Item.GetItemName(itemLocation)
    if itemID and deposit and deposit > 0 then
        StopLossDB.activeDeposits[itemID] = StopLossDB.activeDeposits[itemID] or {}
        table.insert(StopLossDB.activeDeposits[itemID], deposit)
        if itemName then
            StopLossDB.itemNames[itemName] = itemID
        end
        print(string.format("|cff00ccff[Stop Loss]|r Tracked %s active deposit for %s.", C_CurrencyInfo.GetCoinTextureString(deposit), itemName or itemID))
    end
end
-- 2. Hook into Modern Auction House Posting APIs
function frame:SetupAuctionHooks()
    hooksecurefunc(C_AuctionHouse, "PostItem", function(itemLocation, duration, quantity, bid, buyout)
        local deposit = C_AuctionHouse.CalculateItemDeposit(itemLocation, duration, quantity)
        RecordActiveDeposit(itemLocation, deposit)
    end)

    hooksecurefunc(C_AuctionHouse, "PostCommodity", function(itemLocation, duration, quantity, unitPrice)
        local itemID = C_Item.GetItemID(itemLocation)
        local deposit = itemID and C_AuctionHouse.CalculateCommodityDeposit(itemID, duration, quantity)
        RecordActiveDeposit(itemLocation, deposit)
    end)
end

-- 3. Intercept the Auction House "Create Auction" Buttons
function frame:HookSellFrames()
    if self.sellFramesHooked or not AuctionHouseFrame then return end

    local function WrapPostButton(sellFrame, isCommodity)
        if not sellFrame or not sellFrame.PostButton then return end
        local origOnClick = sellFrame.PostButton:GetScript("OnClick")
        if not origOnClick then return end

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

            -- Check when either a buyout or starting bid is set
            if itemID and proposedTotal > 0 then
                local vendorPrice = select(11, C_Item.GetItemInfo(itemID)) or 0
                local totalVendor = vendorPrice * quantity
                local totalLost = StopLossDB.lostDeposits[itemID] or 0
                local keepRate = GetAuctionHouseKeepRate()
                local cutPercent = math.floor((1 - keepRate) * 100 + 0.5)
                local minBreakEven = math.ceil((totalVendor + totalLost) / keepRate)

                if proposedTotal < minBreakEven then
                    pendingPostButton = btn
                    local warningText = string.format(
                        "|cffff5555Stop Loss Warning!|r\n\nYou are listing %s for %s,\nwhich is below your break-even floor of %s\n(%s vendor + %s lost deposits, incl. %d%% AH cut).\n\nPost anyway?",
                        itemLink,
                        C_CurrencyInfo.GetCoinTextureString(proposedTotal),
                        C_CurrencyInfo.GetCoinTextureString(minBreakEven),
                        C_CurrencyInfo.GetCoinTextureString(totalVendor),
                        C_CurrencyInfo.GetCoinTextureString(totalLost),
                        cutPercent
                    )
                    StaticPopup_Show("STOPLOSS_CONFIRM_POST", warningText)
                    return
                end
            end

            return origOnClick(btn, ...)
        end)
    end

    WrapPostButton(AuctionHouseFrame.ItemSellFrame, false)
    WrapPostButton(AuctionHouseFrame.CommoditiesSellFrame, true)
    self.sellFramesHooked = true
end

-- 4. Scan Mailbox for Expired vs. Sold Auctions
function frame:ScanMailboxForAuctions()
    local numItems = GetInboxNumItems()
    for i = 1, numItems do
        local _, _, sender, subject = GetInboxHeaderInfo(i)
        local invoiceType, itemName = GetInboxInvoiceInfo(i)
        local itemLink = GetInboxItemLink(i, 1)
        local itemID = itemLink and C_Item.GetItemInfoInstant(itemLink)

        -- Expired/Canceled auction: sender is Auction House and invoiceType is nil (not sold/won)
        if itemID and not invoiceType and sender and sender:find("Auction House") then
            local queue = StopLossDB.activeDeposits[itemID]
            if queue and #queue > 0 then
                local lost = table.remove(queue, 1)
                StopLossDB.lostDeposits[itemID] = (StopLossDB.lostDeposits[itemID] or 0) + lost
                print(string.format("|cffff5555[Stop Loss]|r Logged %s lost deposit for %s.", C_CurrencyInfo.GetCoinTextureString(lost), itemLink))
            end
        end

        -- Sold auction invoice
        if invoiceType == "seller" and itemName then
            local soldID = StopLossDB.itemNames[itemName]
            if not soldID then
                local _, soldLink = C_Item.GetItemInfo(itemName)
                soldID = soldLink and C_Item.GetItemInfoInstant(soldLink)
            end
            if soldID then
                if StopLossDB.activeDeposits[soldID] and #StopLossDB.activeDeposits[soldID] > 0 then
                    table.remove(StopLossDB.activeDeposits[soldID], 1)
                end
                if (StopLossDB.lostDeposits[soldID] or 0) > 0 then
                    StopLossDB.lostDeposits[soldID] = 0
                end
            end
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
            if not itemID then return end

            local lost = StopLossDB.lostDeposits[itemID] or 0
            local activeQueue = StopLossDB.activeDeposits[itemID]
            local activeCount = activeQueue and #activeQueue or 0

            if lost > 0 or activeCount > 0 then
                local stackCount = GetHoveredStackCount(tooltip)
                local vendorPrice = select(11, C_Item.GetItemInfo(itemID)) or 0
                local totalVendor = vendorPrice * stackCount
                local factionBreakEven = math.ceil((totalVendor + lost) / 0.95)
                local neutralBreakEven = math.ceil((totalVendor + lost) / 0.85)

                tooltip:AddLine(" ")
                if stackCount > 1 then
                    tooltip:AddLine(string.format("|cff00ccffStop Loss Tracker (Stack of %d):|r", stackCount))
                else
                    tooltip:AddLine("|cff00ccffStop Loss Tracker:|r")
                end
                if activeCount > 0 then
                    tooltip:AddDoubleLine("Active Listings Tracked:", tostring(activeCount), 0.8, 0.8, 0.8, 1, 1, 1)
                end
                if lost > 0 then
                    tooltip:AddDoubleLine("Lost Deposits:", C_CurrencyInfo.GetCoinTextureString(lost), 0.8, 0.8, 0.8, 1, 0.35, 0.35)
                    tooltip:AddDoubleLine("Faction AH Floor (5%):", C_CurrencyInfo.GetCoinTextureString(factionBreakEven), 0.8, 0.8, 0.8, 1, 0.82, 0)
                    tooltip:AddDoubleLine("Neutral AH Floor (15%):", C_CurrencyInfo.GetCoinTextureString(neutralBreakEven), 0.8, 0.8, 0.8, 1, 0.65, 0)
                end
            end
        end)
    end
end
-- 6. Slash Commands for Easy Testing (/stoploss)
SLASH_STOPLOSS1 = "/stoploss"
SlashCmdList["STOPLOSS"] = function(msg)
    local cmd = msg:match("^(%S*)"):lower()

    if cmd == "reset" then
        StopLossDB.activeDeposits = {}
        StopLossDB.lostDeposits = {}
        StopLossDB.itemNames = {}
        print("|cff00ff00[Stop Loss]|r All tracked deposits cleared.")
    elseif cmd == "test" then
        StopLossDB.lostDeposits[6948] = (StopLossDB.lostDeposits[6948] or 0) + 5000
        print("|cff00ff00[Stop Loss]|r Added 50s test lost deposit to Hearthstone. Hover over your Hearthstone to check the tooltip!")
    else
        print("|cff00ccff[Stop Loss Commands]|r")
        print("  |cffffff00/stoploss test|r - Adds a 50s test deposit loss to your Hearthstone to verify tooltips.")
        print("  |cffffff00/stoploss reset|r - Clears all saved active and lost deposit data.")
    end
end
