local addonName, StopLoss = ...

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("MAIL_INBOX_UPDATE")

-- Initialize SavedVariables safely across updates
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

        -- Expired/Canceled auction
        if itemID and wasReturned and not invoiceType and sender and sender:find("Auction House") then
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

-- 3. Add Break-Even Floor & Lost Deposits to Item Tooltips
function frame:SetupTooltipHook()
    if TooltipDataProcessor and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            local itemID = data and data.id
            if not itemID then return end

            local lost = StopLossDB.lostDeposits[itemID] or 0
            local activeQueue = StopLossDB.activeDeposits[itemID]
            local activeCount = activeQueue and #activeQueue or 0

            if lost > 0 or activeCount > 0 then
                local vendorPrice = select(11, C_Item.GetItemInfo(itemID)) or 0
                local breakEven = math.ceil((vendorPrice + lost) / 0.95) -- Accounts for 5% AH cut

                tooltip:AddLine(" ")
                tooltip:AddLine("|cff00ccffStop Loss Tracker:|r")
                if activeCount > 0 then
                    tooltip:AddDoubleLine("Active Listings Tracked:", tostring(activeCount), 0.8, 0.8, 0.8, 1, 1, 1)
                end
                if lost > 0 then
                    tooltip:AddDoubleLine("Lost Deposits:", C_CurrencyInfo.GetCoinTextureString(lost), 0.8, 0.8, 0.8, 1, 0.35, 0.35)
                    tooltip:AddDoubleLine("Break-Even (incl. 5% cut):", C_CurrencyInfo.GetCoinTextureString(breakEven), 0.8, 0.8, 0.8, 1, 0.82, 0)
                end
            end
        end)
    end
end

-- 4. Slash Commands for Easy Testing (/stoploss)
SLASH_STOPLOSS1 = "/stoploss"
SlashCmdList["STOPLOSS"] = function(msg)
    local cmd, arg = msg:match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()

    if cmd == "reset" then
        StopLossDB.activeDeposits = {}
        StopLossDB.lostDeposits = {}
        StopLossDB.itemNames = {}
        print("|cff00ff00[Stop Loss]|r All tracked deposits cleared.")
    elseif cmd == "test" then
        -- Adds 50 silver fake lost deposit to Hearthstone (itemID 6948) so you can hover it in your bag
        StopLossDB.lostDeposits[6948] = (StopLossDB.lostDeposits[6948] or 0) + 5000
        print("|cff00ff00[Stop Loss]|r Added 50s test lost deposit to Hearthstone. Hover over your Hearthstone to check the tooltip!")
    else
        print("|cff00ccff[Stop Loss Commands]|r")
        print("  |cffffff00/stoploss test|r - Adds a 50s test deposit loss to your Hearthstone to verify tooltips.")
        print("  |cffffff00/stoploss reset|r - Clears all saved active and lost deposit data.")
    end
end
