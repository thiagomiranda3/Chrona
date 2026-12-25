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

No raw session export, SQL interface, domain list or modification tools are exposed. Journey includes use timestamps. Access is off by default and checked for every data query. Turning it on allows any local client running as your user to launch the helper. This is a consent switch, not per-client authentication. A remote model provider may receive what your client shares. Revoking access cannot recall previously shared data.
