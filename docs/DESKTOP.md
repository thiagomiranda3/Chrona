# Desktop delivery queue

The current scope is macOS. Keep the [Personal roadmap](PLAN.md#personal-after-240) and [implementation ledger](STATUS.md) in sync. Skip work requiring iPhone, iPad, Watch, TV or Vision Pro. Desktop widgets, Siri, Spotlight, Shortcuts and optional Mac integrations are in scope. Work through remaining items, then revisit measured reliability, accessibility, resource use and new workflow improvements.

## Competition

Use [Zapier’s desktop time tracking comparison](https://zapier.com/blog/best-time-tracking-apps/) as a starting point. Recheck product documentation as each workflow is implemented. Build original Mac interactions and tests. The rows below describe work to finish or verify beyond Chrona 2.4.0. Revisit each row after implementation.

| Product | Chrona already has | Remaining desktop workflows |
| --- | --- | --- |
| [Toggl Track](https://toggl.com/track/) | App history, task timers, focus rounds, idle handling, reports | One-click untitled timer, resume recent work, post-idle keep or discard, browser and calendar controls, project-linked focus, team and tag filters, automation connectors |
| [TrackingTime](https://trackingtime.co/) | Planner, subtasks, recurrence, priorities and recorded work | Drag to arrange planned work on a calendar, month and day comparison, recurring calendar blocks, task details and browser actions |
| [Harvest](https://www.getharvest.com/) | Expenses, billable work, budgets and invoices | Fast timesheet entry, unbilled work queue, client statement, payment ledger and partial payments, opt-in client portal and accounting integrations |
| [DoneThat](https://donethat.ai/) | Local activity, exclusions, review, pause, local questions | Day-end drafts with task and tag suggestions, optional check-ins on mood and energy, coaching, precise pause intervals, review before sharing |
| [Rize](https://rize.io/) | App and optional domain summaries, dashboards and file-based timesheet review | Reviewable project attribution, draft timesheets, capacity, utilization and staffing forecasts, role-based approvals and client-level reporting |

## Delivery rules

- Preserve independent histories. User corrections outrank automatic labels. Never add task timers or offline reports to foreground time.
- New integrations default to off. Preview shared fields, require explicit authorization for external actions and support revocation. Keep a usable offline workflow.
- Test changes with temporary stores. Include migration, empty states, PT-BR and English, and a narrow window. Document gaps and keep working through independent features if a service or credential is unavailable.
