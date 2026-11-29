# QuestTree

QuestTree builds quest trees directly from Questie data and displays them per
zone.

- `/qt` opens or closes the panel.
- `/qt mini` opens the compact Quest Pulse mini-panel.
- `/qt next` focuses the next recommended quest in the current filtered view.
- `/qt find <id or name>` finds and focuses the best quest match in the current tree.
- `/qt log` prints QuestTree's diagnostic log for the current UI load.
- `/qt debug` prints the latest recorded runtime error and stack (if available).
- The panel defaults to your current zone (when Questie has quest data for it).
- Use the zone dropdown to switch to any other available zone.
- Use the **Locked** and **Under level** checkboxes to filter those quest states
  out before the tree is rendered.
- The header shows a live count: `Showing <visible> / <total> quests`.
- The top panel also shows:
  - chain progress summaries for the top long chains
  - recommended next quests in the current filtered view
- The top strip separates controls and status text: zone + **Jump** on the left,
  stacked action/filter controls on the right, and status text in the center.
- The **Under level** and **Locked** filters are placed directly below the
  **Jump** search controls to keep them clear of the canvas edge.
- The status area includes a compact in-panel legend for quest-state colors and
  `#1-#3` recommendation badges.
- Use the **Jump** input (under zone selection) to search by quest ID or name
  in the visible tree.
- Long status lines auto-truncate with `...` as the panel narrows.
- **Refresh** rebuilds the zone data and tree from Questie.
- **Mini** (under Hide) collapses into **Quest Pulse**, a draggable compact
  panel that shows zone + top recommendation with quick **Open** and **Next**
  actions.

## Tree behavior

- Each node is a quest and includes:
  - quest name
  - quest ID
  - chain step indicator (`n/n`)
  - top recommendation badge (`#1`, `#2`, `#3`) for best next quests
  - minimum level
  - prerequisite summary (`Req any`, `Req all`, or `Req: none`)
  - current state and short blocker/actionability text
- Colors:
  - Green: completed
  - Pulsing orange: active
  - Yellow: available
  - Pulsing dashed amber: under-level
  - Dim grey: locked
  - Grey unknown: unavailable/incomplete API data
- Click a node for a detailed chat summary and diagnostics.
- Clicking an **active** quest also asks Questie to focus/supertrack that quest
  when the Questie tracker API is available.
- **Shift+click** on an active quest also asks Questie to open/focus it on the
  world map when Questie map-navigation data is available.
- Click selection now persists visually with a cyan focus highlight while the
  quest remains in the visible tree.
- Hover a node to view detailed prerequisite tooltips (ANY vs ALL prereqs).
- Tooltips also include available reward summaries (XP / reputation when present
  in Questie data).
- The status header adds a compact **Rewards** shortlist for high-value
  upcoming quests in the current filtered tree.

The tree structure is generated from Questie prerequisites (`preQuestSingle`
and `preQuestGroup`) plus in-zone `nextQuestInChain` links. Column placement
uses in-zone dependency depth so each chain starts in the first rendered
column, then advances left-to-right by sequence/dependency steps. Vertical
placement uses parent-aware row matching so follow-up quests render near their
predecessors like a flowchart while still avoiding node overlap. A lightweight
crossing-minimization sweep reorders each column to reduce line crossings.
Root chains are ranked by length so longer chains appear higher in the view.
QuestTree emphasizes a critical path (active-path if present, otherwise longest
path) and dims optional side branches.

The panel uses a dedicated control strip at the top for zone/filter/refresh
controls to avoid overlap with tree content. Use the control-strip **Hide/Show**
button to collapse it and free additional canvas space.

## Requirements

- Questie must be enabled and compatible with your client.
- QuestTree reads quest and zone data from Questie at runtime.

## Module layout

- `QuestTreeServices.lua`: shared config, logging/debug snapshot, Questie access,
  and quest-state helpers.
- `QuestTreePanel.lua`: panel UI, filters, zone catalog, layout/render logic,
  and slash-command behavior.
  - Internally, tree building is split into cached graph construction,
    state-aware extraction, and pure layout passes.
- `QuestTree.lua`: addon bootstrap (`ADDON_LOADED`) and slash command wiring.

## Diagnostics and SavedVariables

QuestTree keeps the most recent 100 log entries and preserves them across
`/reload` in `QuestTreeLog`.

WoW addons cannot create/delete files directly. WoW writes `QuestTreeLog` to
SavedVariables on logout, exit, or `/reload`, typically:

`WTF\Account\<account>\SavedVariables\QuestTree.lua`

QuestTree also stores the latest structured runtime error snapshot in
`QuestTreeDebugSnapshot` in that same SavedVariables file.

## Tests

From this addon folder, run:

`lua tests\QuestTreeTest.lua`

This test is a mocked smoke test for addon initialization and zone-based tree
rendering logic. It does not replace in-game validation.
