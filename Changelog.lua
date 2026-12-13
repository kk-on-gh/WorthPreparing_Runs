local _, L = ...

-- mirrors CHANGELOG.md, newest first. the game can't read that file
L.CHANGELOG = {
	{
		version = "0.1-beta4", date = "2026-12-12", shipped = true,
		sections = {
			{ heading = "Fixed", items = {
				"Scarlet Monastery counted as one dungeon: the Mini Panel said \"1 of 8 bosses\" in the Library, best times mixed all four wings, and a second wing straight after the first carried on the same run. Each wing is its own dungeon now, and runs already saved are sorted into theirs by the bosses killed.",
				"The Summary said \"1 rares\" and the Mini Panel \"1 of 1 bosses\".",
				"With EllesmereUI, the timeline's line kept the old accent color after you changed it, until you picked another run.",
			}},
		},
	},
	{
		version = "0.1-beta3", date = "2026-12-06", shipped = true,
		sections = {
			{ heading = "Changed", items = {
				"Your luck shows a decimal when you and everyone else would round to the same number, so it's clear who rolled better.",
			}},
			{ heading = "Fixed", items = {
				"The Group view could list a boss among your group, cut to his first word (\"Death\" for Death Speaker Jargba), when the game's damage meter counted him, for instance after a mind control. Runs already saved are fixed too.",
			}},
		},
	},
	{
		version = "0.1-beta2", date = "2026-12-06", shipped = true,
		sections = {
			{ heading = "Added", items = {
				"Luckiest, in the Drops view's \"This run\": the best average roll.",
				"Lowest roll and Highest roll that lost, after Highest roll.",
				"The Drops list has columns: item, winner, roll, value (with Auctionator, auction prices count) and time. Click a column to sort by it, and hover a roll for everyone's rolls on that drop. The new View menu turns off grouping by boss (adding a Boss column) and picks which columns show. On a narrow window the least useful columns step aside so the item stays readable.",
			}},
			{ heading = "Changed", items = {
				"The run list shows each run's character and level on a line of its own, like the header.",
				"Unluckiest goes by the lowest average roll, not the most rolls lost, which mostly counted who rolled on the most.",
				"Perfect win and Perfect loss are now Critical success and Critical failure. Hover them.",
			}},
			{ heading = "Fixed", items = {
				"You could show twice in the Drops view, once by your first name and once by your full name, which split your rolls and kept \"Your luck\" from showing. Runs already saved are fixed when you open them.",
				"Biggest haul's gold, silver and copper stay together on one line instead of leaving a coin on the next.",
			}},
		},
	},
	{
		version = "0.1-beta", date = "2026-12-05", shipped = true,
		intro = {
			"The first beta. Thanks for testing! Tell me what breaks, what's confusing, and what you'd like to see.",
		},
		sections = {
			{ heading = "Added", items = {
				"A Runs tab in Worth Preparing's window: every dungeon run you do, recorded as you play, newest first.",
				"Timeline: XP, kills or gold over the run, with each boss, rare, level-up and death marked on it. Hover a marker for what dropped and who got it, or anywhere on the graph for the numbers at that moment.",
				"Summary of each run: who ran it and at what level, time, best time, XP (and per hour), gold looted, kills and deaths. A Bosses table with when each one died and the time since the one before.",
				"Group: your group's damage, healing, absorbs, damage taken, interrupts and dispels for the run, from the game's damage meter.",
				"Drops: every uncommon or better drop, boss by boss, with who got it, their need or greed, the roll and the time. A rarity filter, everyone's drops, needs, greeds and passes, and the run's best moments: best drop, closest call, perfect rolls, biggest haul, most generous, neediest, greediest, unluckiest and your luck. Hover any of them for everyone's numbers.",
				"With Worth Preparing: Loot, the Drops view lists what you wanted and got, and what you wanted that went to someone else.",
				"Search runs by dungeon (short names like \"wc\" work), character, boss, item or player, and filter by character and dungeon. Right-click a run to delete it.",
				"Best times for each dungeon, per character. A \"Dungeon complete\" banner when you finish, with \"New best\" or \"First time finished\". Its size, height and the comparison are in Options, Runs.",
				"A Mini Panel strip inside dungeons: the run's time, bosses down, pace against your best, XP, kills, gold and time to next level, each one a switch. A compact one-line version too.",
				"Worth Preparing's \"Start over\" (the arrow at the top left of the Mini Panel) starts a new run when a reset went unnoticed.",
				"Hide Dungeon Journal's own dungeon tracker from Options, Runs. It's Dungeon Journal's \"Never track dungeons\" setting, so it stays in step with Dungeon Journal's options.",
				"A short tour of what Runs adds, offered once, and a few of its steps in Worth Preparing's own tour for newcomers. It's on the About tab too.",
				"Loot can be valued at vendor or, with Auctionator, auction prices. Old runs are pruned to the newest 10 per dungeon per character (your best time is always kept); change it, or keep everything, in Options, Runs.",
			}},
		},
	},
}
