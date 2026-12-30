# Changelog

## 0.6.0

- A quest with no objectives ("Find someone at Powderfuse Port ...") counts as ready to turn in from the moment it is taken, as its "?" in the quest log says: on the tracker, in both sums, on the XP bar and on its page. It stood in progress until handed in.
- At level 60 there is no more error at login and after a reload: the addon looked for an XP bar the game no longer shows, through all its frames, and stumbled on one whose visibility is secret.
- The world map: its side tabs and the chain window beside the quest log lie in the map's own layer: a window over the map (Dungeon Journal) covers them too.
- The tracker no longer lies over the coordinates under the minimap: it stops right below them.
- The tracker: a click on a section (Zones, Dungeons, Class, Professions) folds its quests, those below move up; another click opens it. Kept for each character. The sums still count the folded quests.
- Mob tooltips: the drop rate on a quest item's line is always from your own kills and loot, "[56% 5/9]", also for items Questie has no rate for, with "Left:" under it; Questie's own rate is never shown there. "[0/0]" until your first kill.
- Options: a new look: a round icon by the name, a deep blue ground, bronze frames, a thin line under the name, white words on the buttons and small square ticks.
- The windows let a little of the world through, as Damage Assistant's.
- All windows: the same new look: a deep blue ground in a double frame of bronze and gold, gold names, thin lines of one quiet colour inside, small square ticks and close buttons. Zones and Dungeons are buttons over the table now, not tabs under it, and the window keeps one width on both and however it is sorted.
- The map's side panel: the quest log stands on the same ground in the same frame as the zone's quests on the next tab, its names in the same sizes and colours. The game's own picture behind the list shows through it, in blue, and behind the zone's quests too.
- The map's side panel is solid, nothing of the world shows through it, its tables in thin quiet lines; the zone's quests have a round icon, the zone's name large, a thin progress line with its numbers over it, side columns named once, in gold, one size of letters with the quest log's and quieter ticks.
- The world map: the zone's quest list no longer opens by itself; a Quests button in the map's right corner opens and closes it.
- A quest under the mouse in a zone's list shows who gives it and in which zone, also one with no chain; on the open map a beating "!" stands where to take it.
- A zone's quests: "Not yet" is two groups now, both red: "Missing Requirement" (a pre-quest, a reputation, a profession) and "High level" (above your levels). "Low level" is grey. The quests in them are no longer dimmed.
- What a quest of a zone's list waits for stands in the panel beside the list, under who gives it, not in a tooltip over that panel.
- Quest page: what is required is called "Missing Requirement", as in the list, and is all in red, who gives it too.
- The quest log no longer fades with the map while you walk.
- A zone's quests, on the map and in the zones window: one group open at a time (Quests, Missing Requirement, High level, Low level, Hidden), a click on another opens that one instead. A zone always comes with its Quests open.
- Hover a zone in the zones window: the same list a click opens, with "Missing Requirement", "High level" and "Low level" too, not a table of its own with the available quests alone.
- The zones' and the quests' rows in the tables are taller, with twice the room over and under the text; the heads stay as they were.
- The tracker in the same look: a thin gold frame as the windows', gold names on dark blue bands with thin quiet lines, on a darker, still see-through ground.
- The Experience window: the zones and the levels show ten rows each, with a scroll bar of their own, so both are in sight. The zone you are in stands on top, then those with the most XP.
- The quest log's headers stand in sections: zones, dungeons, your class, professions, each with its number of tracked quests, and a narrow column with the elite dragon and the dungeon eye in place of "(Elite)" and "(Dungeon)", with thin lines around quests and columns, through the zones' own rows too. A section's number of tracked quests stands in a circle right of its plus. The panel is as much wider as these columns need. Click a section to fold it; the choice is kept.
- The quest log: the levels of your quests in each zone, dungeon, class and profession, lowest to highest, stand after its name, over the quests' dragon and eye, in brackets and coloured by how hard they are at your level, as on the map; each section is sorted by them, the lowest first.
- The quest log: a small tick right of each zone's and dungeon's plus puts all its quests on the tracker or takes them off, without unfolding it. Grey: only some are on it, a click adds the rest. Not in combat.
- The tracker is as long as its quests need, down to the bottom of the screen: a height set earlier with the grip in its corner is forgotten once. Dragging the grip still sets one, until a tick on a zone brings more quests than fit it.
- The tracker's "In progress" row no longer lies over the quests during a fight: the ready quests move down for it in combat too.
- The XP on the tracker is always there by default; "Only under the mouse" in the options is off until you tick it.
- The tracker's order is set again when all quests were taken off it and the same ones put back.
- Quest page: the quests under "Required" open on a click, with who gives each and where under it (the star: the map and the arrow, as in "Where"); on top the way back to the quest you came from.
- The tracker: the quests in progress stand in the quest log's sections, zones, dungeons, your class, professions, each under a row with its sign and name, lowest level first; those ready to turn in stay below.
- The tracker: no header row ("XP", "Quests") over the list any more; the minus stands at the end of the first section's row. Folded, the header is there, on a see-through plate with the list's edge. The list stands higher, in the empty place over it, so more quests fit below.
- The tracker's resize grip is hidden while the list is folded, it lay over the plus: a click there left one quest of the list. A click alone, with no drag, sets no height any more.
- The tracker: the XP numbers and their sums stand along the right edge of their column, without the skulls and eyes before them.
- The tracker: a quest handed in no longer leaves an empty place until a reload when the game's own tracker gets stuck; it is started again by itself, out of combat.
- The quest lists' columns have names: "Chain step" over "3 / 5" and "Status" over the quests you have, now marked "Active" (was "taken"), in a zone's quest list, the zone hover and the chain panel. The zone table's "Taken" column is "Active" too.
- The quest chain window lies over the world map's side tabs, not under them.
- The game's own XP bar stays as it is, its colour, height and marks; ours are only the dashed lines and the numbers on it, always there, not just under the mouse.
- The XP bar's table (right-click) stays open until a click elsewhere, not just while the mouse is on the bar; its "all zones and levels" line opens the Experience window.
- XP bar: the level-up sign at its right end is twice as big, and the numbers no longer run under it.
- XP bar: rested XP is a blue dashed line along the top edge, with its number; the green of ready quests used to hide it.
- The Experience window has a Total column, mobs and quests together: the zones are sorted by it.
- The Experience window and the XP bar's tooltip no longer list the bar's colours.
- The zone and dungeon list, and the map's: a quest in your log counts at any level, so its zone stays listed outside your level range too.
- The damage table is now its own addon, Damage Assistant. It copies your damage so far on the first login; "Reset position" went with it.
- The kill XP bar, the mob tooltips, the quest order and the tracker's resize grip are always on, no longer in the options.
- Options: a tick by the addon's name turns all of it off and on again, with a reload of the interface; for this character only.

- Less work in the background, nothing running while nothing changes:
  - The tracker's XP column has no timer: it is redrawn only when the game's tracker or Questie's changes, on UI scale and Edit Mode changes, and when the mouse comes over the tracker or leaves it. The check for the mouse over the tracker does nothing while the mouse is still.
  - A quest's XP from Questie is worked out once per level.
  - The /way arrow is redrawn only when you move, turn or the mark changes.
  - The world map's zone list does nothing while the mouse, the map and the side panels stay as they are.
  - Own kills in a group: watched only in a group and only during a fight; solo nothing runs.
  - The once-a-second check for raised action bars is gone: raising them was turned off earlier.

- A zone's "Not yet" group is folded every time: opened, it stays open only for that zone, until another zone shows or a /reload (it was kept open for good).
- Quest page rewards: the numbers are right-aligned in one column, in the page's ink (no blue), and reputation has no "+" sign.
- A zone's quest list keeps a chain's quests of one level together and in step order ("Sunken Treasure" 2, 3, 4, 5, 6; "Undamaged Venom Sac" before "Consult Master Gadrin"), and the order no longer shifts between refreshes.
- In a group, the kill counts (a mob's tooltip "Killed", "All time", the drop rates) take only the mobs you or your pet fought, not the party's kills. Solo nothing changes.
- A mob's tooltip no longer lists the quests already handed in that it counted for, only its all-time kills and XP, in one line without a label.
- A quest is done when a later quest of its chain that needs it is done (a skipped breadcrumb, a step the server never marked): it leaves the zone's quest lists and counts in "Done".

- Quests for you lists only your faction's quests again: the other faction's zones (Darkshore, Westfall... for the Horde) no longer show up.
- The tables have their thin cell lines back.
- Quest page: a status line under the title (in your log, ready to turn in, available, or what it still needs), a "Where" section with who gives and takes the quest, their zone and coordinates (click: a /way mark there), the other quests to take or hand in at the same place, and reputation in the rewards.
- A "Where" line with a star: click it for the map of that zone with a star on the place, and the arrow with the distance to it. One star at a time; the same line again removes it. The quest page opens again when the map closes.
- The arrow shows long distances in km.
- Click a column's head in the zone table to sort by it (again: the other way round); the choice is kept. The "Zone" head sorts by name and no longer folds the table.
- Elite quests are marked with the game's small golden elite dragon (the nameplate one) instead of the skull; a quest's only sign stands next to its name.
- "In log" says "1 ready" / "3, 1 ready" for the quests done and waiting to be turned in (was "(1✓)").
- The quest lists, the zone hover and the chain panel keep one sign column when no quest has both signs, none when no quest has any.
- The chain panel shows only for a quest in a chain (not for a dungeon quest on its own).
- "Not yet" quests no longer show their reason in a column: hover one for what it waits for (pre-quests, level, reputation...), left of the list.
- The zone's quest list: a chain quest shows its step ("2 / 4"); a chain's later steps are left out of "Not yet" while one of its quests is listed or in the log; a long note on one line no longer cuts the other names.
- The world map: the zone the mouse rests on (or the one the map shows, or yours on the continent) gets its quest list beside the map: a bar of the zone's quests done with the XP inside, "Not yet" folded, holding every quest of the zone still to do at any level (hover: why, or "outside your levels"); hover a quest for its chain, click for its page.
- A search box in the zone's quest list (in place of the hint): the list narrows to the quests whose name has the text.
- The zone table's numbers are all one colour (white); green stays for "ready to turn in" and "all done".
- The windows beside the table sit closer to it, and short ones no longer show the frame's edges sticking out above and below.
- With the table, the quest list and the chain panel open, the quest page no longer runs off the screen: the windows step left to make room.
- No more "A frame is lacking the GetIconScale function" errors from Questie about our stars.
- A zone's quest list has a "Not yet" group (folded at first): quests you can do once something is done, with the reason on the right.
- The zone table has two new columns: XP (from the quests listed) and Done (the zone's quests done / all for you, any level). "In log" shows how many can be handed in now.
- The chain panel shows the quest's step in its title bar, "Step 5 / 6".
- The windows have one plain background colour, and the main window a round portrait with the addon's icon, as Questie's Journey.

## 0.5.0

- Quest Assistant is now its own addon, split out of John Dezzer's Adventurer Assistant.
- While the old addon is on, this one stays off and copies its settings. Turn the old one off and /reload.
- Quest details from a zone's quest list open under the list when the list is at most half as tall as the Quests for you table.
