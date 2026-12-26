# Chrona Domains

The optional WebExtension sends the hostname of a focused, active, explicitly non-private HTTP(S) tab. It requires tabs, local storage and native messaging. Keep private browsing access off. No content script, listening port or remote service is used. Other browser modes and unknown privacy flags yield an empty host. The browser app itself is timed independently. Exclude that app in Chrona to avoid timing it entirely.

1. Install Chrona 2.0 or newer. Open Settings → Integrations → Safari · Firefox and enable the bridge.
2. In Safari, enable Chrona Domains under Settings → Extensions if available. The extension ships inside the app. Ad hoc builds may be unavailable with standard Safari signing settings. Use a signed build for normal distribution.
3. For Firefox development, run `scripts/firefox-host.sh` from this source tree. It registers the bundled native helper for this extension under your user account. Load Browser/manifest.json as a temporary add-on from about:debugging. A permanent Firefox build requires Mozilla signing. Remove the host registration with `scripts/firefox-host.sh remove`.
4. Show the pairing key in Chrona, paste it in the extension popup and click Pair. Switch to an ordinary web page. To disconnect, disable the bridge in Chrona and choose Forget key in the popup.

On Chrona 2.2 and later, pair the extension with the dashboard that should receive domains. Each mode has its own key. An extension profile holds one key at a time. Changing the pairing redirects future messages to the newly paired mode.

The key stays in the local preferences of Chrona and the extension. Treat it as private. Native messages carry AES-GCM ciphertext. The recipient checks the foreground app, timestamp and exclusions. Heartbeats renew the host every ten seconds while the extension background is running. Signals expire after fourteen seconds, checked at the next sample. Browser suspension can leave gaps. A missed tab transition can briefly retain the previous public domain. Firefox native relay mode never opens the MCP database. The helper accepts one bounded frame and exits.

Run `scripts/smoke.sh` with Node 20+ for synthetic tab, message and helper checks. Normal browser installation, delivery in the Safari sandbox and private-window transitions still require device testing with explicit consent.
