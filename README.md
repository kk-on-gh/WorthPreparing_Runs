# Worth Preparing: Runs

Every dungeon run on the record, and how it went.

![image](https://cdn.jsdelivr.net/gh/kk-on-gh/WorthPreparing_Runs-Media@master/Showcase/01-hero.png)

**Worth Preparing: Runs** adds a Runs tab to Worth Preparing: a timeline of every dungeon run, who got which drop and how they rolled, your best time for each dungeon, and your pace against it, live, while you run.

Worth Preparing gets you ready to go in, and Loot tells you what's in there. What I wanted afterwards was the story of the run: how long it took, when each boss went down, who walked off with what, and whether that was my fastest Deadmines yet. So this plugin keeps it all, run by run, and puts the important bits in the Mini Panel while you play.

_**<span style="color:#E67E23;">[Worth Preparing](https://www.curseforge.com/wow/addons/worth-preparing) and [Dungeon Journal](https://www.curseforge.com/wow/addons/dungeonjournal) are both required.</span>**_

**This is a beta.** It works, but it's new, so expect rough edges and please tell me about them.

## Installation

Drop the `WorthPreparing_Runs` folder into your `Interface/AddOns` directory, or install it with CurseForge or any CurseForge-compatible addon manager. You'll need Worth Preparing and DungeonJournal installed too (see "What you need" below).

See [CHANGELOG.md](CHANGELOG.md) for release notes.

## License

GPL-3.0. See [LICENSE](LICENSE).

## The short version

* **Every run, recorded:** the time, every kill, XP, gold, deaths, level-ups and drops, kept per character.
* **The timeline:** a graph of the run with each boss, rare, level-up and death on it.
* **Who got what:** every uncommon or better drop, who got it, their need or greed and the roll, plus the run's best moments.
* **Best times:** your fastest run of each dungeon, a "New best" banner when you beat it, and your pace against it in the Mini Panel.

## What it does

**The Runs tab**

![image](https://cdn.jsdelivr.net/gh/kk-on-gh/WorthPreparing_Runs-Media@master/Screenshots/timeline.png)

* A new tab in Worth Preparing's window, so there's no extra window to keep track of.
* Your runs on the left, newest first. Search by dungeon (short names like "wc" or "dm" work), character, boss, item or player, and filter by character and dungeon. Right-click a run to delete it.
* **Timeline:** XP, kills or gold over the whole run. Bosses, rares, level-ups and deaths are marked on the line; hover one for what dropped and who got it, or hover anywhere for the numbers at that moment.
* **Summary:** time, your best time, XP (and per hour), gold looted, kills and deaths.
* **Bosses:** when each boss and rare died, and how long since the one before.
* **Group:** damage, healing, absorbs, damage taken, interrupts and dispels for everyone in your group, read from the game's own damage meter between fights.

**Drops**

![image](https://cdn.jsdelivr.net/gh/kk-on-gh/WorthPreparing_Runs-Media@master/Showcase/02-drops.png)

* Every uncommon or better drop, boss by boss, then everything else: who got it, their need or greed, the roll, and when. Hover an item for its tooltip.
* A rarity filter, and a tally of everyone's drops, needs, greeds and passes.
* **The run's best moments:** best drop, closest call, critical successes and failures (a 100, or a 1), biggest haul, most generous, neediest, greediest, luckiest, unluckiest, and your luck against everyone else's. Hover any of them for everyone's numbers.
* With **Worth Preparing: Loot**, what you wanted and got, and what you wanted that went to someone else.
* With **Auctionator**, loot can be valued at auction prices instead of vendor prices.

**Inside a dungeon**

* A strip in Worth Preparing's Mini Panel: the run's time, bosses down ("4 of 8 bosses"), your pace against your best ("Mr. Smite: 0:40 ahead of your best"), XP, kills, gold, and how long until you level at this pace. Each one has its own switch, and there's a compact one-line version.
* Finish a dungeon and a "Dungeon complete" banner shows your time, with "New best" or "First time finished" when it applies. Its size and where it sits on screen are up to you, or turn it off.
* A run starts with your first pull and finishes with the last boss. Leave and come back within 30 minutes and it's the same run. A reset starts a new one, and so does Worth Preparing's "Start over" arrow (top left corner of the Mini  Panel) if a reset went unnoticed.

**Everything else**

* Old runs are tidied away for you: the newest 10 of each dungeon per character are kept, and your best time always stays. Change the number, or keep everything, in Options, Runs.
* Dungeon Journal's own dungeon tracker shows much of the same as the Mini Panel strip. Hide it from Options, Runs (it's Dungeon Journal's own setting, so the two stay in step).
* Its patch notes sit with Worth Preparing's on the About tab, along with its own short tour.
* `/wpruns` opens the tab, and `/wpruns banner` shows a sample banner.

## What you need

* **Required:** Worth Preparing 0.4.1 or newer, and DungeonJournal by Exehn (for each dungeon's bosses).
* **Optional:** Worth Preparing: Loot (for what you wanted), Auctionator (for auction prices).

## A few words

Runs is in beta, so some things will be off: a boss not counted, a roll in the wrong place, a number that looks wrong. If you see one, or have an idea, please tell me. Bug reports, suggestions and pull requests are all welcome.

A few things the game won't let any add-on see on Forever, so they're missing on purpose: which enemy died in the middle of a fight, and the combat log itself. Damage and healing come from the game's damage meter, so they're as accurate as that is.

Thanks again to Exehn: every dungeon's boss list comes from DungeonJournal.
