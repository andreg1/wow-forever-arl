# ARL Extensions

Associação Rei Leão's Extensions for WoW Forever: small extensions for the addons you already use, in one window (`/arl`) where each one can be turned on, off and configured. Only members of the guild **Associação Rei Leão** can use them.

## Install

Copy every folder of this repo (`ARLExtensions` and the `ARLE_*` packs) into `World of Warcraft\_forever_\Interface\AddOns\`, then restart the game. Type `/arl` to open the window, `/arl help` for commands.

`ARLExtensions` is the host. The `ARLE_*` packs load on demand, only when a feature in them is turned on.

**Themes** (Settings, or `/arl theme`): ARL (the default: Forever Leveling BiS's Modern look; its UI look, widgets and art are used with the permission of its author, Thunder) or Blizzard's own windows.

**Minimap button** (Settings, or `/arl minimap`): ARL's icon on the minimap. Left-click opens `/arl`, right-click the report window; hold any mouse button on it to move it round the minimap; Shift+click hides it until Settings brings it back.

**Docking** (Settings, or `/arl dock` / `/arl undock`): ARL's on-screen widgets (Layer Bridge, GPH Tracker, Dungeon Helper, the reminders, Tier 0.5 ...) dock into one column that looks like one window. Drop a widget's title near another's edge to dock it, drag a docked title to take it out, Shift+drag to move the whole column; drawers and detail boxes open beside it.

## Features

| Pack | Feature | Command | Needs |
|---|---|---|---|
| Quality of Life | Sleeping Bag: reminder to use the Cozy Sleeping Bag for Well-Rested, with a stack timeline while you lie in it | `/arl bag` | Nothing |
| Quality of Life | XP Food: reminds you to eat your experience food when its buff is missing, weaker or ending, and when you run low; click the icon to eat | `/arl food` (`forget` re-reads the XP buffs) | Nothing |
| Quality of Life | Fishing Pole Alert: warns when you fight with a fishing pole, with a key to put your weapons back on | `/arl fish` | Nothing |
| Quality of Life | Spec Gear Swap: equips a spec's gear set on a spec switch, keeps the set saved, restores emptied action bars | `/arl gear` | Nothing |
| Quality of Life | LFG Role Filter: filters the Group Browser by role, class, level 60 or for a class run (every class once), shows where each player is, with Whisper / Invite and optional auto-invite; messages every tank, healer or group it shows (one at a time, each sent with your Enter) and sorts their replies into positive, neutral and negative, with an optional goodbye to the negative ones | `/arl lfg`, `/arl lfg replies`, `/arl lfg stop` | Nothing |
| Quality of Life | Leveling BiS Spec: sets Forever Leveling BiS's Talent spec to the spec you play, and follows dual spec switches | `/arl spec` | Forever Leveling BiS |
| Quality of Life | Auto Uprank: swaps lower spell ranks on your action bars and Click Casting binds for a new rank when you (or your pet) learn it | `/arl uprank` | Nothing |
| Quality of Life | Quick Loot: loots everything at once (Shift opens the window normally); leaves rolls, bind-on-pickup confirms and items that don't fit | `/arl loot` | Nothing |
| Quality of Life | Loot Sparkles: keeps the sparkle on lootable quest items, even after a graphics preset turns it off | `/arl sparkle` | Nothing |
| Quality of Life | Buff Back: one key buffs back whoever buffed you, whoever asks in chat, and your group, and reminds you when your own buffs run out; you choose which buffs each class gets | `/arl buff` | Nothing |
| Quality of Life | Layer Bridge: one Swap button for every layer network on Forever (LayerSwap, Bulo Layer Forever, Forever Simple Layer, AutoLayer, VoidNet, Forever Layer Hop), with or without their addons; accepts the right invite, declines same-layer ones, leaves after the move and learns the game's hourly limit; works while dead or in combat (safe mode skips the LayerSwap hosts then, who bar such players for a day); keeps out of your chat channels (one AutoLayer channel, never near the game's limit, the game's channels always first); Host lets you move their users too; Networks, History (go back to a layer) and Options drawers; click the title to fold it to a slim bar | `/arl layer` | Nothing (pauses while Layer Anarchy is loaded) |
| Quality of Life | Share Location: guildmates who use OpenMap see you live as a dot where you stand on their map (guild only, never from dungeons, raids or battlegrounds); on unless you turn it off | `/arl share` | Nothing (you don't need OpenMap yourself) |
| Quality of Life | PallyPower Auto-Hide: hides PallyPower's buttons while nobody needs a blessing and none ends within 5 minutes (you choose the minutes); they come back by themselves, out of combat | `/arl pally` | PallyPower |
| Quality of Life | Soulstone Reminder: for warlocks in dungeons and raids, a card showing who wears your soulstone (hidden while it's on cooldown); when none is up, one click or key puts it on the healer (or your target), or makes one first | `/arl soulstone` | Nothing |
| Quality of Life | Auto Mail: pick one of your characters from a list, then click an item into the slot (or type rules like "* Cloth = Bank Alt"); at a mailbox the matching bag items are mailed to those characters at once (Shift skips), or with Send in a small window beside the mailbox listing what goes to whom. Rules are shared by all your characters, and nothing is mailed to the character you're on. Soulbound and locked items stay. With Ready Warnings on, your characters whose craft is ready get exactly one craft's materials first, from what you carry or take out of the mailbox. With EllesmereUI's bags, Shift+Right-click a bag item to pick who gets it, and an envelope marks items that get mailed | `/arl mail` | Nothing (EllesmereUI Bags for the bag menu, Ready Warnings for craft materials) |
| Quality of Life | Ready Warnings: a warning on screen (and in chat, with an optional sound and raid warning) when a spell or item you pick is off cooldown again, such as a Legacy talent like Dedicated Study or Transmute: Arcanite. Drag a spell or item onto the slot in /arl, type its name, or pick from Suggest; Dismiss or Snooze the reminder. The list is shared by all your characters, and you're warned when something is ready on another of your characters too. At the auction house, the reminder says which materials your ready crafts (Arcanite, Mooncloth, Salt Shaker) are missing, and buys them for all those characters with one button and Buy next; Auto Mail then sends each one its share | `/arl ready` (`needs`, `buy`, `forget`) | Nothing (Auction House and ItemTree to buy materials, Auto Mail to send them) |
| Quality of Life | Bag Value: a line under your bags and your bank with what they hold is worth, sold to a vendor and at the auction house's last known prices (Auctionator's). Works with EllesmereUI's, ElvUI's and the game's own bags. Hover it for the bank and warband bank (as last seen), the total, and the most valuable items; bound items count at vendor price only | `/arl worth` | Auctionator |
| Quality of Life | Tier 0.5 Guide: a small window that walks you through the whole Tier 0.5 (Dungeon Set 2) quest chain on Forever, step by step: what to bring (with what you already have ticked off), where to go (map pins), which dungeons, bosses and group size, what to buy or craft, and Forever's changes (Executor Asharell, spec choices). It opens on the quest you have, or the next one to pick up; before level 58 it lists what to get ready, and tells you at 55 and 58 | `/arl t05` | QuestieDB |
| Quality of Life | GPH Tracker: a small widget with your session time, profit and gold per hour, with start / pause, stop and reset. It counts the coin you loot and every item you loot at the higher of its auction price (Auctionator's) and its vendor price, minus the potions, food, ammo and reagents you use and your repairs; selling an item later isn't counted twice. Click its title for everything looted and used (Log, Loot, Used); stopped sessions are kept, and each can be looked at again or deleted. Starts by itself in dungeons (and raids if you like) at the first kill or loot, in a full group (or any group, or solo, as you set), saves the run once you've left, and pauses while you're away | `/arl gph` (`start`, `pause`, `stop`, `reset`, `history`, `share`) | Auctionator |
| Quality of Life | Pet Helper (hunters): your pet's abilities at its level, which ranks to teach it now, which ones you still have to learn at the pet trainer or by taming a beast, and the nearest beasts that teach them (with a map pin; ones above your level are left out). Beasts that teach a rank you don't know say so on their tooltip. Also every ability's ranks and teachers, and what each family is good at, learns and eats. Ability and beast data from Petopia (wow-petopia.com/forever) | `/arl pet` (`where <ability> [rank]`, `dump`, `forget`) | QuestieDB |
| Questie | New in Forever: star on quests that are new in WoW Forever | `/arl new` | Questie and QuestieDB |
| Questie | Sub-Quest Filter: hides sub-quests until you can pick them up | `/arl subq` | Questie and QuestieDB |
| Questie | Rare Objectives: alerts and a scan key for rare quest mobs you still need | `/arl rare` | QuestieDB |
| Questie | Quest Search: search quests by text, by zone they lead into, by faction | `/arl qs` | QuestieDB |
| Questie | Quest Chain Tooltips: hover a quest giver to see whether each quest is part of a chain (and which step), what it needs first and what it unlocks | `/arl chain` | QuestieDB |
| EllesmereUI | Quest Tracker: clickable quest item buttons, missing-item warnings, zone focus, and "only the quests for where I am", including quests from other zones whose objectives or turn-in are here | `/arl qt` | EllesmereUI Quest Tracker and QuestieDB |
| EllesmereUI | Item Lock: Alt+Right-click locks a bag item so it can't be sold or destroyed | `/arl lock` | EllesmereUI Bags |
| EllesmereUI | BoE Category: bind-on-equip items that aren't bound yet get their own "BoE" category in the bags (optionally only uncommon and better, or with bind-on-use items) | `/arl boe` | EllesmereUI Bags |
| Auctionator | Auction House: the ARL tab on the auction house. **Currencies**: the cheapest Prize Tickets and Merchant's Favor, and what they buy is worth. **Deals**: auctions under the vendor price (a sure profit) or well under their usual price (worth reselling), each checked live before you buy, with every scanned item's price history as a chart (Trends) and in item tooltips. **Professions**: what your crafts earn, recipes worth buying, what your gathering is worth. **Reputations**: the cheapest Darkmoon Faire (where and when, with a map pin) and supply camp reputation, with a plan and its hand-in order. **Upgrades** (replaces CheapUpgrades): the cheapest gear upgrades for you or any of your characters, slot by slot with a +% badge, scored with Forever Leveling BiS's stat weights (change them there); max price, smallest upgrade, per gold or biggest, gear for levels ahead, and a budget plan: the most upgrade for one total budget. Scans are Auctionator's (the Scan button runs its Full Scan; Upgrades needs its fast scan), and anything that buys asks for a new scan once prices are over an hour old. Buy plan opens a buy plan window beside the auction house with every item on it, and Buy next (or its key) buys them one press at a time, searched live first, never over the plan's price plus a margin, never your own or your other characters' auctions. Its settings are in `/arl` | `/arl ah` (`scan`; `/arl dmf`, `/arl upgrades`) | Auctionator, ItemTree and QuestieDB (Forever Leveling BiS for Upgrades) |
| DungeonJournal | Dungeon Helper: one compact window for the dungeon you're in (details open beside it; a full two-pane size too); a Home page to pick any dungeon or objective (raid attunements, Tier 0.5, class quests, battlegrounds) with your progress, and your dungeon quests in progress. Quests (DungeonJournal's plus QuestieDB's class quests and others, with the whole tree of quests that unlock them, lead-ins and follow-ups, party progress), Bosses & Loot (BiS and upgrades from Forever Leveling BiS, shared by ARL partymates even with it off, and GearQuest's picks for you), Clear Times (splits, records, guild leaderboard, a Report line for party or guild chat). Opens once per visit, stays closed when you close it, hides in combat; click its title to fold it, the cog opens its settings | `/arl dh` (`/arl bis`, `/arl quests`, `/arl timers`) | DungeonJournal, QuestieDB and Forever Leveling BiS (GearQuest Forever optional) |
| OpenMap | Sharer Markers: guildmates and friends who share where they are show as class-coloured diamonds with their names, so your party (round dots with a gold ring) stands apart | `/arl markers` | OpenMap |
| OneMoreQuest | Dungeon Lead-ins: a dungeon mark in OneMoreQuest's quest list, on the quest's page and on its quest givers (!) on the world map and minimap for dungeon quests and for quests whose chain leads to a dungeon quest you can still do, so you know what to pick up; hover a mark or the quest giver for where it leads | `/arl leads` | OneMoreQuest and QuestieDB |

Officers and the Guild Master also get **Officer Tools**: who in the guild runs the addon, and which version.

## Something went wrong?

When a feature hits an error, ARL says so once in chat. A feature that keeps failing turns itself off, so it can't slow the game down.
- `/arl errors` lists what was caught on this character.
- `/arl report` opens a window with everything needed to fix it: versions, each feature's state, the errors and the trace. Click **Select all**, press Ctrl+C, and paste it to us.
- `/arl debug <feature>` (or `/arl debug <feature> on` / `off`): for "it didn't do what I expected" without an error. It shows what the feature decides, in chat and in the report. Run it again (or add `off`) to turn it off.

## Coming from the standalone addons

Several features started as standalone addons (ForeverSleepingBag, FishingPoleAlert, SpecGearSwap, LFGRoleFilter, Questie_NewInForever, Questie_SubQuestFilter, Questie_RareObjectives, QuestieDB_Search, EllesmereUIQuestTracker_QuestItems, EllesmereUIBags_ItemLock, Auctionator_DarkmoonTickets, ForeverLevelingBiS_AutoSpec), and XP Food, Loot Sparkles and Buff Back take over from Forever SnackTrack, Forever Loot Sparkles and Manners. Buff Back uses Manners' spell data (MIT, © 2026 Sacha); see `ARLE_QoL/BuffBackData.lua`. While one of those is still turned on, its feature here stays paused, so the two don't run twice, and copies the old addon's saved data (locks, gear set links, macros, settings). Turn the old addon off in the AddOns list and `/reload` to switch over.

## Development

From a clone:

- `make setup`: asks for your `...\_forever_\Interface\AddOns` folder (kept in `local.mk`, not committed).
- `make package`: builds `dist/ARLExtensions-<version>.zip` to share; it's extracted into the AddOns folder. The version comes from `## Version` in `ARLExtensions.toc`.
- `make publish-local`: copies the working tree into your AddOns folder, replacing only ARL's own folders. Then `/reload` in game (restart the client after a `.toc` change).
- `make`: package and publish-local, to rebuild while working on a change.
- `make patch` / `make minor` / `make major`: sets a new version in every `.toc`, then packages and publishes. Finish every change with one of these: patch for settings changes and fixes, minor for a new or overhauled feature, major for a rework of the extension manager or an explicitly bigger release.

Works on Linux (sh + bsdtar) and Windows 10+ (PowerShell + built-in tar; get make with `winget install ezwinports.make`).

## License

[MIT](LICENSE)
