# Quest Assistant

For World of Warcraft Forever.

## Install these too

- **[Questie](https://www.curseforge.com/wow/addons/questie)** and
  **[QuestieDB](https://www.curseforge.com/wow/addons/questiedb/files/all?page=1&pageSize=20&gameVersionTypeId=88568&showAlphaFiles=hide)**
  (the top file, marked Forever): Quest Assistant reads the quests, their givers, chains,
  rewards and mobs from Questie's data. Without Questie most of what is
  below is not there.

Quest Assistant still loads without it; it needs no other addon.

## What it's for

Questie shows you where quests are. It doesn't tell you which zone to go to
at your level, what a quest is about before you walk there, how much XP is
sitting in your log, or that the quest you just took is step one of six
that ends in a dungeon. Quest Assistant answers those questions on the
screens you already look at: the minimap, the world map, the XP bar, the
quest tracker and mob tooltips.

## How it helps

### Where to quest next

**The problem:** you ding, your zone runs dry, and you don't know where to
go. You fly somewhere and find you've already done most of it, or that the
quests there are for a group.

**How it's solved:** the scroll button by the minimap opens *Quests for
you*: every zone and dungeon with quests for your level, lowest first. Each
row shows the level range, how many quests there are, how many you have
taken (and, in green, how many are ready to hand in), the XP they give and how much of
the zone you've already done. Click a column head to sort by it.

- **A zone's quest list.** Click a zone to see its quests. Steps of one
  chain stay together and in order, with their number ("2 / 4"). A search
  box finds a quest by name.
- **"Missing Requirement" and "High level".** Quests you can't take yet are
  folded into two groups of their own: something to do first, or above your
  levels. Hover one to see what it's waiting for: a pre-quest, a level,
  reputation. You stop wondering why a quest Questie knows about isn't
  offered to you.
- **Elite and dungeon signs.** The golden elite dragon marks a group quest;
  a dungeon sign marks a dungeon quest, or a chain that leads to one. You
  know you'll need a group before you start, not at the last step.
- **Quest chains.** Hover a quest and its whole chain opens beside the
  list, step by step, with the ones you've done in green and the dungeon it
  leads to on top.
- **Level range.** The cogwheel sets how far below and above your level the
  window looks; quests in your log show at any level. Questie's own level
  settings are left alone.
- **On the world map.** The Quests button in the map's right corner opens the
  zone's quest list, with a bar of how much of the zone you've done. On a
  continent, rest the mouse on a zone first. With the quest log open beside the
  map, a tab opens the list in its place.

### What a quest is, before you take it

**The problem:** a "!" on the map tells you a quest is there, not what it
asks, what it pays or whether it's worth the walk.

**How it's solved:** click a quest in any of the lists, or Ctrl-click a
Questie icon on the world map or minimap, and its page opens, laid out like
the game's quest log:

- what the giver says, the objectives and the rewards;
- a status line: in your log, ready to hand in, available, or what it still
  needs;
- **Where:** who gives it and who takes it, their zone and coordinates, and
  the other quests to pick up or hand in at the same spot. Click a line to
  put a mark there and get an arrow to it;
- a Wowhead link at the bottom, already selected: Ctrl+C and paste it in
  your browser (the game doesn't let addons open one). The quest log gets a
  Wowhead button next to the title too.

In a zone's quest list, Shift-click a quest to put its link in the chat
line, or right-click it to share it with your group.

### How much XP is waiting

**The problem:** you can't tell how close your next level is once the
quests in your log are handed in, or which of them are worth finishing.

- **XP bar.** The game's own, with dashed lines and numbers on it: the part
  from kills, the quests ready to hand in, the tracked quests not done yet,
  and rested XP, each in its own colour. Always there.
  Right-click it for XP by level, by zone and all time; left-click for the
  Experience window.
- **Quest tracker.** Each quest's XP stands beside it (1.4k XP for 1,350), with totals at the
  bottom; an option shows them only under the mouse. Unfinished quests come
  first, by section as in the quest log (zones, dungeons, your class,
  professions), lowest level on top; ready ones go below a green line,
  dimmed.
- **Mob tooltips.** Hover a mob your quest needs: how many you've killed
  and how many are left, with the XP of each. Other mobs show your
  all-time kills, the XP, and drop rates from your own kills. In a group
  only the mobs you or your pet fought count, not the party's.

### Getting to a spot

**The problem:** a guide or a player in chat says "the cave is at 57, 55",
and the game has no way to mark that.

**How it's solved:** type `/way 57 55`. A star appears on the map and the
minimap, and an arrow points you there with the distance. Right-click a
star to remove it; `/way clear` removes them all. The arrow also follows
the pin you set on the game's own map.

The XP on the tracker can be switched off in Esc > Options > AddOns > Quest
Assistant. The tick by the name there turns the whole addon off and on again,
with a reload of the interface. A short tour shows every part on your first
login.

## Thanks

**[Questie](https://www.curseforge.com/wow/addons/questie)** and **[QuestieDB](https://www.curseforge.com/wow/addons/questiedb)** by Aero, Logon, Muehe, TheCrux (BreakBB),
Drejjmit, Dyaxler, Cheeq, TechnoHunter, Yttrium and everyone else in the
Questie team (GPL-3): the quest data all of this is built on. The minimap
button uses LibDBIcon-1.0 when Questie brings it. Thank you!

**[Zone Info: Forever](https://www.curseforge.com/wow/addons/zone-info-forever)** by Vaniron: how the quest log's levels are coloured. Thank you!

**Wowhead**: the quest pages link to its WoW Forever section. Thank you!
