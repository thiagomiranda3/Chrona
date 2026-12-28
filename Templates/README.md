# Community templates

Choose a dashboard under Overview → Customize → Presets → Community. Undo restores your previous layout until you close Presets. Choose a report under Reports → Templates. Review its selected fields before applying it. Your masking choice still applies.

| Set | Dashboard | Report |
| --- | --- | --- |
| Concentration | [Focus trend, sessions and timer](concentration-dashboard.json) | [Total and focus](concentration-card.json) |
| App balance | [Apps, categories and period comparison](balance-dashboard.json) | [Rankings and focus](balance-card.json) |
| Daily rhythm | [Rhythm, short visits and hours](rhythm-dashboard.json) | [Hourly distribution](rhythm-card.json) |

To try a community file, download the JSON, then import it in the matching menu. Exports contain presentation choices only. The dashboard format supports chart options, section order, colors and tile coordinates. The card format allows four visibility flags and a row count from 1 to 15, with schema version 1. An imported card never enters a heading or changes identity masking. Check the final preview before saving an image.

## Contribute

1. Design your layout in Chrona and use Export or Export template. Use a descriptive generic filename.
2. Review the JSON and leave out names, identifiers, screenshots, history, notes and credentials.
3. Add the JSON and a short description to this directory in a pull request under the project’s MIT license. Include a matching CommunityBoard preset for a bundled pair and run `swift test` to verify that its JSON matches the published files.

The Mac app includes reviewed presets offline. It never downloads or executes community code.
