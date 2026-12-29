# Stop Loss (WoW: Forever)

**Stop Loss** prevents you from falling into the Auction House "sunk cost" trap. It tracks cumulative deposits lost from expired or canceled auctions per item and warns you before relisting an item below its true break-even floor (**Vendor Price + Cumulative Lost Deposits + AH Cut**).

## Features
* **Automatic Deposit Tracking:** Logs active `{ deposit, qty }` entries when posting single items or stackable commodities, separating **Faction AH (5% cut)** and **Neutral/Blackwater AH (15% cut)** FIFO queues.
* **Proportional Mailbox Reconciliation:** Automatically converts expired/canceled active deposits into cumulative lost deposits, deducts partial stack/commodity sales proportionally, and deduplicates unlooted mail across `/reload` and multi-day logouts.
* **4-Tab Graphical Ledger Window & Minimap Button:** Click the draggable minimap button (or type `/stoploss`) to inspect **Tracked Items**, manage your drag-and-drop **Ignored Items** list, browse your newest-first **Event Log**, and customize **Settings**.
* **Per-Unit & Stack-Aware Item Tooltips:** Displays single-unit break-even floors by default (hold `Shift` while hovering over a stack to flip to the full stack floor, configurable in Settings), plus a **`[VENDOR IT]`** warning when Auctionator's market price falls below your break-even floor.
* **Pre-Post Confirmation Pop-Up:** Intercepts listings on both Blizzard's default Sell tab and **Auctionator's Selling tab** (including button clicks, `Enter` key, and keybinds) when your proposed price falls below your break-even floor.
* **One-Click & Slash Resets:** Reset individual items or all tracked data directly from the Ledger window, the Sell tab **Reset Stop Loss** button, or `/stoploss reset`.

## Slash Commands
* `/stoploss` — Open or close the Stop Loss Ledger window.
* `/stoploss status` — Show addon version, tracked item count, and Auctionator status.
* `/stoploss log` — Print the saved timestamped event log to chat.
* `/stoploss log clear` — Clear the saved event log.
* `/stoploss reset [Item Link]` — Reset tracked deposits for a specific item.
* `/stoploss reset` — Reset all tracked deposit data.
* `/stoploss test` — Add a 50s test deposit loss to your Hearthstone to preview tooltips.

## Roadmap (v0.3.0)
* **Auto-Mark for Vendor Toggle (Default Off):** Optional setting to flag bag items whose market price sits below your Stop Loss break-even floor.
* **Account-Wide vs. Per-Character Tracking Toggle:** Share lost-deposit ledgers across alts on the same realm/faction or keep per-character ledgers separate.
* **Auctionator Price Source & Floor Comparison:** Display Auctionator's market price directly alongside your break-even floor inside the Ledger's **Tracked Items** tab.
* **Ledger Search, Sort & Summary Stats:** Add search/sort controls and lifetime gold recovered vs. deposits lost metrics.

## Bug Reports
Please report bugs or edge cases on [StopLoss GitHub Issues](https://github.com/vipersbrood/StopLoss/issues) along with any Lua errors captured via **BugSack** or `/console scriptErrors 1`.
