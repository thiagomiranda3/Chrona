# Local MCP server

In Chrona open Settings, enable local MCP queries, then add the following server to the client you trust. Change the path if you installed elsewhere. The client launches its own child process via standard input/output. There is no network listener or background service.

```json
{
  "mcpServers": {
    "chrona": {
      "command": "/Applications/Chrona.app/Contents/Helpers/chrona-mcp"
    }
  }
}
```

For Codex use the following TOML.

```toml
[mcp_servers.chrona]
command = "/Applications/Chrona.app/Contents/Helpers/chrona-mcp"
```

All tools accept optional `days` (1–3650 local calendar days including today, default 30) and an exact `bundleID`. Durations are seconds. Results reflect committed history, including the latest checkpoint.

| Tool | Example request |
| --- | --- |
| usage_summary | Which apps did I use most in the last 7 days? |
| application_journey | When did I return to Xcode after time away? |
| weekend_analysis | Compare time per active workday and day off over 90 days. |
| focus_summary | How much time went into uninterrupted blocks yesterday and today? |

The `focus_summary` result includes `switches`, `contextChanges`, `returns`, `quickReturns`, `quickReturnSeconds` and `shortSessions`. Returns count a direct A → B → A sequence. Quick returns are the subset with less than ten seconds away from A, including across consecutive project or domain changes within B. Short sessions count all recorded intervals under ten seconds after clipping to the range. A single-app filter removes other apps from the sequence, so omit it for switch analysis.

No raw session export, SQL interface, domain list or modification tools are exposed. Journey includes use timestamps. Access is off by default and checked for every data query. Turning it on allows any local client running as your user to launch the helper. This is a consent switch, not per-client authentication. A remote model provider may receive what your client shares. Revoking access cannot recall previously shared data.

## Mode selection in 2.2 and later

The default command reads Personal only. To use Professional, enable MCP in its own dashboard and add `"args": ["--professional"]` to a separate client server entry. For TOML use `args = ["--professional"]`. Tool calls cannot switch databases. Disabling a mode revokes that mode's authorization. If you give an external client both servers, that client can combine their answers.

## Local access review

After a successful read, the helper rechecks consent and records the tool name, time and scope names in the mode’s access log. Queries cannot edit the tracked data. The audit is the helper’s only database write and requires a writable store. Client identities are unavailable over this MCP transport. See Settings → Privacy → Permission center to review or revoke access. The log omits filter values and response contents.
