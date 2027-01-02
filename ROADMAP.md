Stop Loss — Development Roadmap


v0.2.1 — Bug Fixes & Pricing Accuracy (Completed)

• [x] README & Storefront Tone Pass: Rewrite README.md (and matching CurseForge description) to sound natural, conversational, and player-friendly with plain-English examples.
• [x] Random-Suffix Pricing Accuracy: Query Auctionator.API.v1.GetAuctionPriceByItemLink before falling back to GetAuctionPriceByItemID so random-enchanted items evaluate against their exact suffix rather than the cheapest base ID listing.
• [x] Uncached Item Name Resolution: Add CacheItemName helper and GET_ITEM_INFO_RECEIVED listener to resolve "Item: <id>" placeholders cleanly across deposit logs, mailbox scans, and the Ledger UI.
• [x] SavedVariables Global Access Cleanup: Reference _G["StopLossDB"] during ADDON_LOADED initialization to eliminate Lua linter warnings.

v0.2.2 — Multi-Addon Price Fallbacks, Filtering & Polish (Planned)

• [ ] Auto-Ignore 1c Deposits Toggle (Default Off): Add a Settings checkbox to automatically ignore 1c deposits (common on low-vendor-value crafting mats and trade goods) so trivial 1c expirations don't clutter your Tracked Items or Event Log.
• [ ] Multi-Addon Price Source Fallback Chain: Expand [VENDOR IT] market price detection to check Auctionator, TradeSkillMaster (TSM), and CraftProfit Forever in sequence using exact itemLink lookups first (with safe pcall/table guards and scan-age safeguards).
• [ ] Tooltip Market Delta Comparison: Display how much the current market price sits above or below your Stop Loss break-even floor directly inside the item tooltip (e.g., ▲ +43c above floor or ▼ -15c underwater).
• [ ] Search, Sort & Quick Filter Controls in Ledger: Add a search bar, quick filters (e.g., hide zero lost deposits, underwater items only), and clickable column sorting (Item Name, Active Listings, Lost Deposits, Break-Even Floor, Market Price) to the Tracked Items and Event Log tabs.
• [ ] Current-Session Summary Bar: Display in-memory session metrics (deposits lost, gold recovered, and net session efficiency since login/reload) in the Ledger header without altering SavedVariables.

v0.3.0 — Data Tracking, Multi-Character Sync & Telemetry (Scope Locked)

• [ ] Rolling Median Market Baseline (Outlier Protection): Store a rolling history of recent scan prices per suffix-aware itemKey in StopLossDB and compute the median value so single low-ball dumps or inflated troll listings do not skew [VENDOR IT] alerts or floor comparisons.
• [ ] Market Price & Baseline Comparison in Ledger: Surface the last-seen market price and rolling median baseline directly inside the Ledger's Tracked Items tab alongside the Stop Loss break-even floor to highlight underwater inventory at a glance.
• [ ] Account-Wide vs. Per-Character Profiles (with Selective Import / Export): Allow players to share ledgers and ignore lists across alts on the same realm/faction or keep per-character profiles separate (with safe migration from v0.2.x data). Pair per-character tracking with lightweight string Import / Export (supporting selective export of Ignore List, Settings, and/or Ledger Data) so players can copy base ignore lists across alts while customizing character-specific exceptions.
• [ ] Lifetime Summary Stats, Cumulative [VENDOR IT] Earnings & Relist Telemetry: Expand the Ledger summary bar with persistent lifetime totals—including total auction gold recovered, cumulative gold earned from vendoring [VENDOR IT] tagged items, total deposits lost, per-item recovery vs. sink ratios, and net efficiency—backed by the unified account/character schema.
• [ ] [VENDOR IT] Deposit Clearing & Cross-Vendor Buyback Undo: Clear an item's tracked lost deposits when vendoring [VENDOR IT] items (proportionally for partial stacks), while maintaining a 12-slot in-memory session buyback queue (BuybackItem) so buying an item back from any merchant before logout restores its exact lost deposit and reverts the vendor earnings stat.
• [ ] Custom Minimum Deposit Threshold (Expanding 1c Auto-Ignore): Expand the v0.2.2 1c deposit toggle into a configurable copper/silver threshold input in Settings so players can automatically skip tracking trivial deposits below their chosen cutoff.

v0.4.0 — Vendor Automation & Potential WoW Retail Support (Exploratory)

Subject to technical feasibility—WoW Retail support will only be pursued if the C_AuctionHouse compatibility layer can be kept clean and lightweight without overcomplicating the core codebase.
• [ ] Auto-Mark for Vendor Toggle (Default Off): Add a Settings toggle to automatically mark or flag underwater bag items whose market price falls below your Stop Loss break-even floor (with optional Scrap / Baganator integration) so they can be vendored safely in one click.
• [ ] Feasibility Spike — Retail C_AuctionHouse & Tooltip Adapter: Evaluate building a thin client-compatibility layer for Retail's Auction House API (C_AuctionHouse posting/canceling/expiration events, commodity vs. item deposit rules, and TooltipDataProcessor hooks) alongside the existing client codebase.
• [ ] Multi-TOC / CurseForge Retail Packaging: If Retail support moves forward, configure .toc interface metadata and .pkgmeta packaging so CurseForge publishes and updates both versions cleanly under one project page.