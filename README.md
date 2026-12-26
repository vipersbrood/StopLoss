# Stop Loss (WoW: Forever)

**Stop Loss** prevents you from falling into the Auction House "sunk cost" trap. It tracks deposits lost from expired or canceled auctions per item and warns you before relisting an item below its true break-even floor (**Vendor Price + Cumulative Lost Deposits + AH Cut**).

## Features
* **Automatic Deposit Tracking:** Logs active deposits when posting single items or stackable commodities, separating **Faction AH (5% cut)** and **Neutral/Blackwater AH (15% cut)** listings.
* **Mailbox Sync:** Automatically converts active deposits into cumulative lost deposits when an auction expires or is canceled, and clears lost deposits once an item sells.
* **Pre-Post Confirmation Pop-Up:** Intercepts listings on the default Auction House Sell tab when your proposed buyout (or starting bid) falls below your break-even floor.
* **Stack-Aware Item Tooltips:** Displays active listings, cumulative lost deposits, and both Faction (5%) and Neutral (15%) break-even floors when hovering over items in your bags.
* **One-Click & Slash Resets:** Includes a **Reset Stop Loss** button on both the default Sell tab and **Auctionator's** Selling tab, plus `/stoploss reset [Item Link]`.

## Slash Commands
* `/stoploss` — List available commands.
* `/stoploss status` — Show addon version, tracked item count, and Auctionator status.
* `/stoploss reset [Item Link]` — Reset tracked deposits for a specific item.
* `/stoploss reset` — Reset all tracked deposit data.
* `/stoploss test` — Add a 50s test deposit loss to your Hearthstone to preview tooltips.

## Known Limitations (v0.1.0)
* The pre-post warning pop-up currently intercepts Blizzard's default Auction House Sell tab (Auctionator users still get full deposit tracking, tooltips, and the **Reset Stop Loss** button on Auctionator's Selling tab).

## Bug Reports
Please report bugs or edge cases on [StopLoss GitHub Issues](https://github.com/vipersbrood/StopLoss/issues) along with any Lua errors captured via **BugSack** or `/console scriptErrors 1`.
