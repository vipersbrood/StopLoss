# Stop Loss — Development Roadmap

## v0.2.0 — Graphical Ledger, Ignore List & Commodity Precision (In Progress)

### Completed
- [x] **Taint Prevention & Cursor Safety:** Added `SpellIsTargeting() or CursorHasItem()` guards to `SetupTooltipHook()` and eliminated secure `StaticPopup` hooks to prevent `ADDON_ACTION_BLOCKED` errors when unlocking lockboxes or interacting with bag items.
- [x] **Proportional Stack & Commodity Tracking (`{ deposit, qty }`):** Upgraded FIFO active deposit queues to track unit quantities alongside deposits, deduct partial commodity sales proportionally, and allocate lost deposits per unit across stacks.
- [x] **Persistent Mailbox Invoice Deduplication:** Stored mail signatures in `StopLossDB.processedMails` (normalized without `daysLeft` or trailing `(qty)` mutations) and parsed `(qty)` from invoice subjects to prevent duplicate log entries across mailbox reopenings, `/reload`, and multi-day logouts.
- [x] **Minimap Button & `/stoploss` UI Toggle:** Added a `LibDBIcon`-compatible draggable minimap button (`LibDBIcon10_StopLoss`) and `/stoploss` slash command to toggle the Ledger window.
- [x] **4-Tab Graphical Ledger Window:** Built the main UI frame with tooltip-sized fonts (`GameFontNormal` / `GameFontHighlight`) and live row refresh on reset:
  - **Tracked Items:** Displays active listings, cumulative lost deposits, 5% Faction AH break-even floor, per-item **Reset** / **Ignore** buttons, and **Reset All**.
  - **Ignored Items:** Features a drag-and-drop item slot and **Unignore** controls.
  - **Event Log:** Displays newest-first timestamped deposit/sale/expiration history with a **Clear Log** button.
  - **Settings:** Includes toggles for the minimap button, routine chat notifications, `[VENDOR IT]` alert, default per-unit tooltip mode, and a rolling event log cap slider (50–500 entries).
- [x] **Ignore List Tracking Guards:** Wired `IsItemIgnored(itemID)` checks across AH posting, sell frame warnings/reset buttons, mailbox scanning, and item tooltips.

### Remaining for v0.2.0
- [x] **1c Low-Deposit Ammo Rounding Fix:** Prevent partial commodity/ammo sales (e.g., `1c` deposits on stacks of 1,000 bullets/arrows) and per-unit deposit allocations from rounding positive deposits down to `0c` before the final unit sells or expires.
- [x] **Custom Minimap Button Artwork:** Replace the temporary `INV_Misc_Coin_01` texture with the custom **Stop Loss** icon asset (`.tga` / `.blp`).
- [ ] **`[VENDOR IT]` Tooltip Alert:** Display a `[VENDOR IT]` warning line on item tooltips when `showVendorAlert` is enabled (default on) and vendoring yields more gold than the net AH return after lost deposits and fees.
- [ ] **`Shift` Per-Unit Tooltip Toggle:** Wire `tooltipPerUnitDefault` and `IsShiftKeyDown()` into `SetupTooltipHook()` so hovering over a stack dynamically flips between **Stack Floor** and **Per-Unit Floor**.
- [ ] **Final `v0.2.0` Release Prep:** Bump `Version: 0.2.0` in `StopLoss.toc`, update `README.md`, and run a full end-to-end test pass before tagging the release.

---

## v0.3.0 — Automation, Multi-Character Sync & Auctionator Deep Integration (Planned)
- [ ] **Auto-Mark for Vendor Toggle (Default Off):** Add a Settings toggle to automatically mark or flag underwater bag items whose market price falls below your Stop Loss break-even floor so they can be vendored safely in one click.
- [ ] **Account-Wide vs. Per-Character Tracking Toggle:** Allow players to share lost-deposit ledgers across alts on the same realm/faction or keep per-character ledgers separate.
- [ ] **Auctionator Price Source & Floor Comparison:** Surface Auctionator's last-seen market price directly inside the Ledger's **Tracked Items** tab alongside the Stop Loss break-even floor to highlight underwater inventory at a glance.
- [ ] **Search, Sort & Filter Controls in Ledger:** Add search bar filtering and column sorting (by Item Name, Active Listings, Lost Deposits, or Break-Even Floor) to the **Tracked Items** and **Event Log** tabs.
- [ ] **Session & Lifetime Summary Stats:** Display total gold recovered, total deposits lost, and net auction efficiency metrics in the Ledger header or summary bar.
- [ ] **Import / Export & Backup Profiles:** Add lightweight string export/import for SavedVariables so players can back up or transfer their ledger and ignore list.
