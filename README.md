# Stop Loss (WoW: Forever)

Ever keep relisting an item on the Auction House only to realize you've spent more on deposit fees than the item is even worth? **Stop Loss** saves you from that trap.

It quietly keeps track of every deposit you lose when auctions expire or get canceled, adds them to the item's vendor value and Auction House cut, and shows you the exact **minimum price you need to break even** before you list it again.

## What It Does
* **Tracks Lost Deposits Automatically:** Every time an auction expires or you cancel it, Stop Loss adds that lost deposit to the item's running tab while keeping Faction (5% cut) and Neutral/Blackwater (15% cut) listings separate.
* **Handles Stacks & Partial Sales:** Whether you post single gear pieces or stacks of crafting mats, it adjusts your running tab accurately as stacks sell bit by bit, even across `/reload` or multi-day breaks.
* **Shows Your Break-Even Floor on Tooltips:** Hover over any item in your bags to see the minimum per-unit price you need just to break even (hold `Shift` to see the price for the full stack). If Auctionator's current market price drops below your break-even floor, you'll see a **`[VENDOR IT]`** tag letting you know it's smarter to vendor the item than keep relisting it.
* **Warns You Before You Lose Gold:** If you try to post an item below your break-even floor, whether through Blizzard's default Sell tab or **Auctionator's Selling tab**, a confirmation pop-up gives you a heads-up before the gold leaves your bags.
* **Clean Ledger Window & Minimap Button:** Click the minimap icon (or type `/stoploss`) to check your **Tracked Items**, drag-and-drop items into your **Ignored Items** list, browse your recent **Event Log**, or tweak your **Settings**.
* **Easy Resets Anytime:** Clear the tab on a single item or wipe your entire history with one click in the Ledger, the **Reset Stop Loss** button on the Auction House Sell tab, or via chat command.

## Slash Commands
* `/stoploss` — Open or close the Stop Loss window.
* `/stoploss status` — Check your addon version, tracked item count, and Auctionator connection.
* `/stoploss log` — Print your recent deposit history to chat.
* `/stoploss log clear` — Clear your saved event log.
* `/stoploss reset [Item Link]` — Reset lost deposits for one specific item.
* `/stoploss reset` — Reset all tracked deposit data.
* `/stoploss test` — Add a 50s test deposit loss to your Hearthstone so you can preview how tooltips look.

## What's Coming Next
* **v0.2.2:** Tooltip price comparisons showing how far above or below your break-even floor the current market is, Ledger search/sorting/filters, in-session stats, and fallback price support for **TSM** and **CraftProfit Forever** alongside **Auctionator**.
* **v0.3.0:** Account-wide vs. per-character tracking profiles (with selective profile import/export for sharing ignore lists across alts) and lifetime stats tracking how much gold you've saved by vendoring `[VENDOR IT]` items.
* **v0.4.0 (Exploratory):** One-click auto-marking for vendor items and potential **WoW Retail** support.

## Found a Bug?

If you run into any issues or odd behavior, please report it on [StopLoss GitHub Issues](https://github.com/vipersbrood/StopLoss/issues) and include any Lua errors you caught with **BugSack** or `/console scriptErrors 1`.

