# Chrona local API v1

Use Settings → Integrations → Local API & extensions in the desired mode. Choose a unique name, permissions, how many recent days the client can read and an expiration period. Create a separate grant per extension. Reveal the key and store it in a credential manager before leaving the screen. Only its digest is retained by Chrona. Never put the key in a script, argument, project file or log.

## Contract

Each extension runs as its own process and invokes the signed helper once per request. It writes the issued key followed by a newline to standard input. A successful invocation writes the requested dataset to standard output and exits with status 0. Errors go to standard error with status 1 and no dataset. Interactive terminal input is rejected for requests that require a key. Help is available without a grant. No service listens on a network port.

```sh
helper="/Applications/Chrona.app/Contents/Helpers/chrona-mcp"
"$helper" --cli --help
```

For a Python client that receives the key from its own credential manager, the integration can be as small as this function.

```python
import json
import subprocess

def last_week(key):
    helper = "/Applications/Chrona.app/Contents/Helpers/chrona-mcp"
    result = subprocess.run(
        [helper, "--cli", "day", "--days", "7", "--offset", "1"],
        input=key + "\n", capture_output=True, text=True, check=True, timeout=30,
    )
    return json.loads(result.stdout)
```

Add `--professional` for Professional grants. The default is Personal. A key applies only to one mode. Authorizing MCP does not grant API access. The API reads recorded visits, omitting ignored apps and anonymous activity. No project, title, notes, domains or prices are returned. A previously identified visit remains identified when a rule masks only future activity.

| Argument after --cli | Result grouping | Required permissions |
| --- | --- | --- |
| total | One total for the interval, including zero | totals |
| day or week | Start of local day or calendar week as a UTC instant | totals, calendar |
| hour | Local hour, 00 through 23 across dates | totals, calendar |
| weekday | Local weekday, Sunday 1 through Saturday 7 | totals, calendar |
| app | App ID and display name | totals, applications |
| category | Current category name | totals, categories |

- `--days N` includes today by default. Choose 1 through 3650 calendar days. `--offset N` moves the last day back by N days. Their sum must fit the grant. Totals access alone allows arbitrary whole-day windows within this limit.
- `--app ID`, `--category NAME` and `--weekday N` are exact filters and require the matching applications, categories or calendar permission even when requesting a single total. Combine them to intersect conditions.
- `--minimum N` omits groups with fewer than N seconds after aggregation. Empty groups are omitted except for an unfiltered zero threshold on total.
- `--format json` is the default. Choose `csv` for a header and one row per group or `text` for display. CSV quotes text and prefixes spreadsheet formula markers with an apostrophe. Prefer JSON for exact text.

## Dataset fields

JSON returns version (1), mode (personal or professional), group (argument above), start (inclusive), end (exclusive), timeZone (Mac calendar time zone identifier) and rows. Each row has key (string), label (display text) and seconds (number). Timestamps use ISO 8601 in UTC at second resolution. The current day ends at query time. Rows are sorted by key. Partial visits are clipped before grouping. On a clock change the same local hour can contribute twice. CSV repeats the six metadata fields on each row followed by key, label and seconds.

## Review and revoke

Every successful request records its time, grant name, grouping and permissions in the same transaction. The newest 100 entries are visible under Access log. Filters, keys and query results stay out. The helper only writes the access log. Revoke one or all keys under Integrations. Disabling the mode revokes its keys. Clearing or replacing history also clears the API log and grants. Personal backups do not contain them.

Keys work while the dashboard is locked and while Chrona is closed. They authorize whoever holds them. Removing a grant stops new requests and cannot recall information already delivered. Extensions are external applications. Inspect them before authorizing access. This API enforces permissions on requests through the helper. macOS filesystem permissions govern direct access to local files.
