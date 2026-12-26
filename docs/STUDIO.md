# Studio and Personal tools in Chrona 2.3

## Start with a question

| What do you want to know? | Where to look |
| --- | --- |
| Which apps do I switch between? | Atlas → App network or Transition flow |
| When did I lose my train of thought? | Intelligence → Attention and Atlas → Day replay |
| What has changed over time? | Memories, Atlas → Time river, Compare periods or Year in pixels |
| Which tools cost me the most for the time I use them? | Personal lab → Software costs |
| Would a morning app limit help? | Personal lab → Experiments |
| Where did my development time go? | Mac & code and Records |
| What would a 20% reduction mean? | Intelligence → Simulations |
| How can I share a result? | Reports → Build a share card or Save mobile summary |

Choose a mode first. Studio uses the current mode. Memories, challenges, experiments and license tracking live in Personal. They do not query Professional. Live tracking never adds timer duration to foreground time.

## Atlas

![App galaxy with fictional data](atlas.png)

The galaxy places the most used app in the center. Select a planet to change the center. Sizes follow usage. Links use direct switches, distance reflects switching frequency with the selected app, and angular positions keep nodes apart. The network draws links across all displayed apps. Transition flow uses a two-column Sankey diagram. Read from left to right. The first three views show up to ten apps.

![Flow of direct transitions in a synthetic week](transitions.png)

Activity calendar colors days by total usage. Year in pixels uses the leading category. Choose a square to see the date and time. Day replay steps through sessions in order including brief ones. Drag the playhead or pause to inspect individual visits. Gaps in the 24-hour clock stay empty. Day length follows the local calendar. Time river aggregates up to eight leading categories by active day, switching to months for long ranges. The app race samples cumulative totals at 181 positions and displays the top eight at each position. Compare periods sets a second end date and matches the selected number of calendar days. Partial periods can have different coverage.

Atlas exports the current view as a 2,880-pixel-wide PNG. App name masking defaults to on. Dates, categories, colors and timing can still be identifying. Check the preview and choose what to share. Reports can also generate custom PNG cards with a heading, hourly distribution, focus, rankings and a row limit. Masking keeps your custom heading visible.

## Attention and memory

Focus uses the configured duration and app groups. The profile shows short visits, sustained time and context changes per hour. A return measures the interval from leaving an app to its first reappearance in the same uninterrupted sequence, grouped by the first app opened on departure. A → B → C → A is a return via B. Missing time breaks the chain. Returns for different apps can overlap. Do not add them together as lost time.

Rate apps in Applications. Distraction analysis counts transitions into a distracting app from a different rating, and continuous runs of distracting apps of at least ten minutes. Long stretches without gaps, overnight use and unusual daily totals are prompts for reflection. Chrona cannot measure intent, concentration, fatigue or health directly.

Simulations use observed days in the selected period. A missing app contributes zero on a day recorded for other apps. Change the app, number of future active days, reduction and lifetime goal. The band uses one sample standard deviation scaled by the square root of projected days assuming independent days. It is an illustration with no guarantee of coverage. The six-month reference uses a window of the indicated duration ending six months ago. The year scenario adds every remaining full calendar day to recorded year-to-date usage.

Memories reads all retained Personal sessions. On this day matches prior years by local month and day. Digital eras join adjacent months with the same leading category. Look for first uses, day 100, category milestones, the day with most distinct apps, longest focus, busiest day, returns after 30 days and apps dormant for at least 30 days. The optional weekly challenge awards medals for staying within both daily limits over the last seven complete days. Empty days earn no credit. Save a card without identifying apps.

## Personal lab

Add a price, billing cycle and start date. Amounts use the Mac’s local currency. Each app has one license. Saving a second entry updates it. Monthly and annual costs per hour use the full fee and recorded usage so far this cycle. Lifetime uses time since purchase. Renewals retain the original day when possible across short months. Compare a lifetime price to hypothetical completed monthly payments. The comparison list uses other known apps in the same category. It cannot confirm that each is still installed. Potential savings assume every flagged recurring plan is canceled. Partial history and background playback can make an app look underused. Chrona never reads payment information or cancels subscriptions.

Low-use and upcoming renewal alerts require general notifications and their own switches. Checks occur while tracking runs. Experiment windows begin at local midnight. Define a hypothesis, start day, duration, app, cutoff and limit. The comparison uses the same elapsed portion of the preceding window. Only recorded days reaching the cutoff count for adherence. The app limit can be measured automatically. You implement other changes such as listening to music yourself. Results describe associations.

## Mac and developer context

All collection options below start off. Enable only the ones you want.

- Record power source and display count at sampling time. Chrona stores no display identifiers. Changes can lag until the next sample.
- Set a Focus label manually or with Set Chrona Focus label in Shortcuts. Select the matching mode. Clear the label when the Focus ends. The app does not read private Focus mode names.
- Developer insights uses Accessibility to inspect the focused editor document in Xcode, VS Code, Cursor and JetBrains. It derives a language from recognized extensions. An explicitly selected repository folder associates a local alias and the branch recorded in a regular .git/HEAD. Detached heads, linked worktrees and editors without a document URL may show no branch. Folder paths stay in local preferences. No source, terminal commands or file names are logged.
- Compare commits runs a local Git log on demand. It compares up to 5,000 timestamps on HEAD, including all authors, against the recorded workspace intervals. A commit outside the editor may not coincide with a session. Choose an activity label for debugging, research, implementation or maintenance and clear it when done.
- The opt-in Today’s time shortcut returns the selected mode’s saved total and honors dashboard authentication. Shortcut visibility in Spotlight depends on system indexing and settings.

Records supports search, paging, context inspection and opening an original session for edits. Context is part of active SQLite history, backups and sealed sessions. It is omitted from ordinary CSV, JSON, MCP responses and shared-folder sync. Standard backups can include license prices and hypotheses. Use the password field for encrypted backups.

## Timers, layouts and privacy

Focus provides configurable rounds, breaks and optional automatic breaks. The Mac timer pauses on lock or paused tracking. It is a live process timer. Closing the dashboard keeps it running. Quitting ends it. The menu has quick controls, a floating panel button and an optional six-hour sparkline. The interactive widget independently counts completed 25-minute rounds in its sandbox. It has no read access to your history.

Customize Overview with the sliders button. Drag the handles or use arrows. Save multiple named layouts with component order, row count, height, density and an accent color. Presets include Aqua, Monterey, Sonoma and Sequoia. Appearance remains system, light or dark. Choose individual app colors in Applications. The expand button enters a full-screen presentation without the sidebar.

Use Incognito in the pause menu or schedule private hours in Settings → Privacy. Private app rules replace the session identity for future visits only. Original app definitions and the local rule remain. For no collection at all, ignore the app. The privacy audit lists enabled options. Lock all dashboards with Shift-Command-L inside Chrona. This enables the macOS authentication prompt for active modes, closes their panels and hides menu details. It leaves collection and MCP authorization unchanged. Storage can seal completed sessions from one app or all apps with a password. Keep the password and vault file safe. No file erasure guarantee is possible on SSDs or existing snapshots.

See [Companions](../Companions/README.md) for mobile setup and verification limits.
