local addonName, StopLoss = ...

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("MAIL_INBOX_UPDATE")

-- Initialize SavedVariables safely across updates
frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        StopLossDB = StopLossDB or {}
        StopLossDB.activeDeposits = StopLossDB.activeDeposits or {} -- Queue of active deposits per itemID
        StopLossDB.lostDeposits = StopLossDB.lostDeposits or {}     -- Cumulative lost copper per itemID
        StopLossDB.itemNames = StopLossDB.itemNames or {}           -- Maps itemName -> itemID for instant sold lookup
        self:SetupAuctionHooks()
    elseif event == "MAIL_INBOX_UPDATE" then
        self:ScanMailboxForAuctions()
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
    end
end

-- 1. Hook into Modern Auction House Posting APIs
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

-- 2. Scan Mailbox for Expired vs. Sold Auctions
function frame:ScanMailboxForAuctions()
    local numItems = GetInboxNumItems()
    for i = 1, numItems do
        local _, _, sender, _, _, _, _, _, _, wasReturned = GetInboxHeaderInfo(i)
        local invoiceType, itemName = GetInboxInvoiceInfo(i)
        local itemLink = GetInboxItemLink(i, 1)
        local itemID = itemLink and C_Item.GetItemInfoInstant(itemLink)

        -- Expired/Canceled auction: wasReturned is true, invoiceType is nil, sender is Auction House
        if itemID and wasReturned and not invoiceType and sender and sender:find("Auction House") then
            local queue = StopLossDB.activeDeposits[itemID]
            if queue and #queue > 0 then
                local lost = table.remove(queue, 1) -- Pop oldest active deposit
                StopLossDB.lostDeposits[itemID] = (StopLossDB.lostDeposits[itemID] or 0) + lost
                print(string.format("|cffff5555[Stop Loss]|r Logged %s lost deposit for %s.", C_CurrencyInfo.GetCoinTextureString(lost), itemLink))
            end
        end

        -- Sold auction invoice -> Clear lost deposits for that item since you cashed out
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

-- 3. Namespace Function to Check Break-Even Floor (expects total buyout for the stack)
function StopLoss:CheckFloor(itemID, totalProposedBuyout, quantity)
    quantity = quantity or 1
    local vendorPrice = select(11, C_Item.GetItemInfo(itemID)) or 0
    local totalVendor = vendorPrice * quantity
    local totalLost = StopLossDB.lostDeposits[itemID] or 0
    local minBreakEven = totalVendor + totalLost

    if totalProposedBuyout < minBreakEven then
        print(string.format(
            "|cffff0000[Stop Loss WARNING]|r Listing (%s) is below break-even (%s = %s vendor + %s lost deposits)!",
            C_CurrencyInfo.GetCoinTextureString(totalProposedBuyout),
            C_CurrencyInfo.GetCoinTextureString(minBreakEven),
            C_CurrencyInfo.GetCoinTextureString(totalVendor),
            C_CurrencyInfo.GetCoinTextureString(totalLost)
        ))
        return false
    end
    return true
end
