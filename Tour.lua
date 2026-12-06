local _, L = ...
local API = L.API()
if not API or not API.RegisterTour then
	return
end

-- Worth Preparing's tour engine: tab, target (registered in RunsTab.lua), page/box for Options.
-- The graph and drops targets switch the tab to Timeline or Drops, so each step shows what it's about.

local RUNS = {
	tab = "runs", target = "runs.list", side = "right",
	title = "Runs",
	text = "Every dungeon run you do, recorded as you play: the time, every kill, XP, gold, deaths and drops. "
		.. "Newest first, kept per character.\n\nRight-click a run to delete it.",
}

local SEARCH = {
	tab = "runs", target = "runs.search", side = "right",
	title = "Find a run",
	text = "Search by dungeon, character, boss, item or player. Every word has to match, and short names work: "
		.. "\"wc\" finds Wailing Caverns.\n\nPick a character or a dungeon to narrow it down.",
}

local TIMELINE = {
	tab = "runs", target = "runs.graph", side = "below",
	title = "The timeline",
	text = "XP, kills or gold over the whole run (pick one at the top). Bosses, rares, level-ups and deaths sit on "
		.. "the line: hover one for what dropped and who got it, or hover anywhere for the numbers at that moment.",
}

local NUMBERS = {
	tab = "runs", target = "runs.stats", side = "above",
	title = "The numbers",
	text = "The run's time against your best, XP, gold, kills and deaths. When each boss died and how long since the "
		.. "one before. And your group's damage, healing and more, from the game's damage meter.",
}

local DROPS = {
	tab = "runs", target = "runs.drops", side = "right",
	title = "Who got what",
	text = "Every uncommon or better drop, boss by boss: who got it, their need or greed, the roll, what it's worth "
		.. "and when. Click a column to sort by it. View turns off the grouping and picks the columns.\n\n"
		.. "Hover an item for its tooltip.",
}

local MOMENTS = {
	tab = "runs", target = "runs.sidebar", side = "left",
	title = "The run's best moments",
	text = "Everyone's drops, needs, greeds and passes, then the fun bits: closest call, critical rolls, biggest haul, "
		.. "who's luckiest and unluckiest, and more. Hover any of them for everyone's numbers.\n\n"
		.. "With Worth Preparing: Loot, what you wanted and got is here too.",
}

local STRIP = "Inside a dungeon, Runs adds a strip to the Mini Panel: the time, bosses down, your pace against your "
	.. "best, XP, kills, gold and time to your next level."

local function hasStrip()
	return L.panelPiece == true
end

-- in Worth Preparing's tour, after its own Mini Panel step (arranging, Start over)
local INSIDE = {
	tab = "options", box = "Mini Panel", side = "below", also = "runs.strip", alsoSide = "left", when = hasStrip,
	title = "Runs in the Mini Panel",
	text = STRIP .. " Click it here to pick what it shows, or make it one compact line.",
}

-- Runs' own tour has no Mini Panel step before it
local INSIDE_INTRO = {
	tab = "options", box = "Mini Panel", side = "below", also = "runs.strip", alsoSide = "left", when = hasStrip,
	title = "While you run",
	text = STRIP .. " Here, drag it where you like among the other pieces and click it to pick what it shows, or "
		.. "make it one compact line."
		.. (API.startOver and "\n\nThe arrow at the panel's top left starts a new run, for a reset nothing noticed." or ""),
}

local FINISH = {
	tab = "options", page = "runs", box = "When you finish a dungeon", side = "below",
	title = "When you finish",
	text = "A \"Dungeon complete\" banner with your time, and \"New best\" when you beat your fastest. "
		.. "Make it bigger, move it, or turn it off here. How many old runs to keep is here too.",
}

-- inside Worth Preparing's own tour, for newcomers
local BASICS = { RUNS, TIMELINE, DROPS, INSIDE }

-- offered once to people who had Worth Preparing before Runs, and the button in About
local INTRO = {
	{
		title = "Worth Preparing: Runs",
		text = "A quick look at what Runs adds to Worth Preparing: every dungeon run on the record, and how it went.\n\n"
			.. "Leave any time with the X or Escape.",
	},
	RUNS, SEARCH, TIMELINE, NUMBERS, DROPS, MOMENTS, INSIDE_INTRO, FINISH,
	{
		tab = "runs",
		title = "That's Runs",
		text = "Its patch notes sit with Worth Preparing's on the About tab, and this tour is there too.\n\nGood runs!",
	},
}

API.AddTourSteps("basics", BASICS, "about.tours")
API.RegisterTour("runs:intro", INTRO, true)
API.RegisterTour("runs:v" .. (L.CHANGELOG and L.CHANGELOG[1] and L.CHANGELOG[1].version or "0.1-beta"), INTRO)
