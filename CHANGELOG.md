# Changelog

All notable changes to **Stop Loss** will be documented in this file.

## v0.2.1 - 2027-01-01

### Fixed
* **Random-Suffix Auctionator Price Lookups:** Updated tooltip market price checks to query `GetAuctionPriceByItemLink` using the hovered item's full `itemLink` first (falling back to `GetAuctionPriceByItemID` only if no link-specific price exists), preventing false `[VENDOR IT]` warnings on high-value random-enchantment suffixes.
* **Uncached Item Name Resolution (`Item: <id>`):** Added `CacheItemName()` with `C_Item.RequestLoadItemDataByID()` pre-fetching and a `GET_ITEM_INFO_RECEIVED` listener to filter out uncached `"Item: <id>"` placeholders, preload tracked item names on login, and backfill `StopLossDB.itemNames` during mailbox scans so sold invoices reconcile reliably on fresh sessions.
* **SavedVariables Global Initialization:** Initialized `_G["StopLossDB"]` explicitly in `ADDON_LOADED` to eliminate implicit global linter warnings.

---

## v0.2.0 - 2026-12-28

### Added
* **4-Tab Graphical Ledger Window (`/stoploss`):** Added a draggable, `Escape`-closable UI window (`StopLossLedgerFrame`) with tooltip-sized fonts (`GameFontNormal` / `GameFontHighlight`):
  * **Tracked Items:** Displays active listings, cumulative lost deposits, 5% Faction AH break-even floor, per-item **Reset** / **Ignore** buttons (with live row refresh), and **Reset All**.
  * **Ignored Items:** Features a drag-and-drop item slot (`GetCursorInfo`) and **Unignore** controls.
  * **Event Log:** Displays newest-first timestamped deposit, sale, expiration, and reset history with a **Clear Log** button.
  * **Settings:** Includes toggles for the minimap button, routine chat notifications, `[VENDOR IT]` alert, default per-unit tooltip mode, and a rolling event log cap slider (50–500 entries, default 250).
* **Minimap Button (`LibDBIcon10_StopLoss`):** Added a draggable minimap button (compatible with minimap button collectors) to toggle the Ledger window.
* **Ignore List & Tracking Guards:** Added `StopLossDB.ignoredItems` and wired `IsItemIgnored(itemID)` checks across AH posting, sell frame warnings/reset buttons, mailbox scanning, and item tooltips.
* **`[VENDOR IT]` Tooltip Alert:** Displays a red `[VENDOR IT]` warning line on tracked item tooltips when enabled in Settings and Auctionator's market price falls below your break-even floor (or when lost deposits exceed `2x` vendor value).
* **`Shift` Per-Unit Tooltip Toggle:** Added dynamic `Shift`-key toggling (`tooltipPerUnitDefault` + `IsShiftKeyDown()`) on item tooltips to flip between **Stack Floor** and **Per-Unit Floor** on the fly.

### Fixed
* **Proportional Stack & Commodity Deposit Tracking:** Upgraded FIFO active deposit queues to `{ deposit, qty }` pairs, deducting partial commodity sales proportionally and allocating lost deposits per unit (`GetAllocatedLostDeposit`) across stacks.
* **1c Low-Deposit Rounding Protection:** Prevented partial commodity/ammo sales and per-unit deposit allocations from rounding positive deposits down to `0c` before the final unit sells or expires.
* **Taint Prevention & Cursor Safety:** Added `SpellIsTargeting() or CursorHasItem()` guards to `SetupTooltipHook()` to prevent `ADDON_ACTION_BLOCKED` errors when unlocking lockboxes or interacting with bag items.
* **Persistent Mailbox Invoice Deduplication:** Stored mail signatures in `StopLossDB.processedMails` (normalized without `daysLeft` or trailing `(qty)` mutations), parsed `(qty)` from invoice subjects, and hooked `TakeInboxItem`, `TakeInboxMoney`, and `AutoLootMailItem` to prevent duplicate scans across mailbox reopenings, `/reload`, and multi-day logouts.

---

## v0.1.2

### Added
* **Auctionator Selling Tab Listing Interception:** Hooked `AuctionatorSellingFrame.SaleItemFrame.PostItem` so underpriced listings trigger the **Stop Loss Warning** confirmation dialog whether submitted via mouse click, `Enter` key, or keybind.

### Fixed
* **Auctionator Item Detection:** Updated `GetAuctionatorItemID()` to read `itemInfo.itemID` and validate locations with `C_Item.DoesItemExist()`, fixing cases where the **Reset Stop Loss** button or price check failed to detect the selected item.
* **Shared Listing Validation:** Consolidated Blizzard and Auctionator break-even checks into `ShouldBlockListing()`.

---

## v0.1.1

### Added
* **Rolling 30-Event Transaction Log:** Added `StopLossDB.log` (`AddStopLossLog`) to record timestamped postings, expirations, sales, and resets, viewable via `/stoploss log` and clearable via `/stoploss log clear`.
* **Active Listing Sale Feedback:** Mailbox scanning now logs and prints confirmation when a tracked active listing sells even if no prior lost deposits were accumulated.
