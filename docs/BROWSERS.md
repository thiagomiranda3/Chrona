# Chrona Domains

The optional WebExtension sends the hostname of a focused, active, explicitly non-private HTTP(S) tab. It requires tabs, local storage and native messaging. Keep private browsing access off. No content script, listening port or remote service is used. Other browser modes and unknown privacy flags yield an empty host. The browser app itself is timed independently. Exclude that app in Chrona to avoid timing it entirely.

1. Install Chrona 2.0 or newer. Open Settings → Integrations → Safari · Firefox and enable the bridge.
2. In Safari, enable Chrona Domains under Settings → Extensions if available. The extension ships inside the app. Ad hoc builds may be unavailable with standard Safari signing settings. Use a signed build for normal distribution.
3. For Firefox development, run `scripts/firefox-host.sh` from this source tree. It registers the bundled native helper for this extension under your user account. Load Browser/manifest.json as a temporary add-on from about:debugging. A permanent Firefox build requires Mozilla signing. Remove the host registration with `scripts/firefox-host.sh remove`.
4. Show the pairing key in Chrona, paste it in the extension popup and click Pair. Switch to an ordinary web page. To disconnect, disable the bridge in Chrona and choose Forget key in the popup.

On Chrona 2.2 and later, pair the extension with the dashboard that should receive domains. Each mode has its own key. An extension profile holds one key at a time. Changing the pairing redirects future messages to the newly paired mode.

The key stays in the local preferences of Chrona and the extension. Treat it as private. Native messages carry AES-GCM ciphertext. The recipient checks the foreground app, timestamp and exclusions. Heartbeats renew the host every ten seconds while the extension background is running. Signals expire after fourteen seconds, checked at the next sample. Browser suspension can leave gaps. A missed tab transition can briefly retain the previous public domain. Firefox native relay mode never opens the MCP database. The helper accepts one bounded frame and exits.

Run `scripts/smoke.sh` with Node 20+ for synthetic tab, message and helper checks. Normal browser installation, delivery in the Safari sandbox and private-window transitions still require device testing with explicit consent.

## Professional timer

In Professional → Settings → Integrations → Browser extensions, enable browser timer control and reveal its timer key. Use Pair work timer in the popup. This key is independent from the domain key. Leave domain pairing off to use the buttons alone. Use a normal, focused HTTP or HTTPS tab, enter a task and optionally the exact name of an existing project. No project list is returned to the extension.

Suggest task from this tab checks the active HTTPS path on demand. It adds a service label and optional task code to the editable field, leaving the existing text in place. Review the draft, add a project to distinguish identical issue numbers and press Start to send it. Query parameters, fragments, page titles and descriptions stay out. The popup neither contacts the project service nor saves the draft.

Recognized examples include GitHub issues and pull requests, GitLab issues and merge requests, Bitbucket issues and pull requests, Jira Cloud browse links, Linear issues, Trello cards, ClickUp and Asana tasks, Azure DevOps work items, YouTrack Cloud issues, Zendesk tickets, Shortcut stories, monday.com board items, Help Scout conversations, Basecamp to-dos, Freshdesk tickets and Sentry issues. Google Docs, Sheets, Slides, Forms, Drawings, [Drive files](https://developers.google.com/workspace/drive/picker/guides/web-component), Notion, Airtable, [Figma and FigJam](https://developers.figma.com/docs/embeds/resources/), [Miro](https://developers.miro.com/docs/miro-nodejs-quickstart), [Canva](https://www.canva.dev/docs/apps/rest-apis/webhooks/design-approval-requested-notification/) and [Confluence](https://developer.atlassian.com/cloud/guard-detect/developer/enriching-csv-with-urls/) links suggest only the service name. Document identifiers and slugs stay private.

For communication and scheduling, use Suggest task on a [Slack message](https://docs.slack.dev/reference/methods/chat.getPermalink/), a [Teams message](https://learn.microsoft.com/en-us/microsoftteams/platform/concepts/build-and-test/deep-link-teams), Gmail, Google Chat, [Google Calendar](https://developers.google.com/workspace/calendar/api/concepts/inviting-attendees-to-events), Outlook mail or Outlook Calendar. Only supported web paths are recognized. These fill the service name alone. The suggestion omits message and channel identifiers, mailbox names, participants, calendar contents, search parameters and URL fragments. No new permission or account connection is required.

A [Google Meet call](https://developers.google.com/workspace/meet/api/guides/overview), [Zoom join link](https://developers.zoom.us/docs/api/meetings/) or [Teams meeting](https://learn.microsoft.com/azure/communication-services/quickstarts/chat/meeting-interop) can also suggest the service name. The extension never copies meeting codes, organizers, invitation links or passcodes from the URL. It cannot tell if anyone has joined. Review the draft and start or stop the timer yourself. Use the task field directly for other paths, custom domains and self-hosted instances.

Start requests a non-billable timer in the running Professional mode. Stop and save only affects a timer started with this grant from the same browser app. The popup confirms relay delivery. Check the timer in Chrona for the actual result. A busy timer, unknown project, pause, screen lock, locked protected dashboard, out-of-schedule or private time can prevent a request. Controls never switch modes or change another running timer.

The encrypted packet contains the command, browser app ID, timestamp, reviewed task and project. The popup skips private, unknown and internal pages. No tab title, URL, page text or domain is included in a timer command. The integration log contains the timer permission and time. Turn the switch off in Chrona or revoke browser timer access under Settings → Privacy, then use Forget key in the popup. Revocation leaves the active timer under manual control.

### Stop on quit

Enable Stop new browser timers when the browser quits in Professional → Settings → Integrations. Only new extension starts bind to the originating browser process. Closing a tab or quitting another browser leaves the timer alone. Turning this option off removes the current binding. You can still stop the task manually.

### Start a session on launch

Under Timers by app, create a rule for Safari, Chrome, Firefox, Edge or Brave and select Start a work session on launch. This uses macOS app events and needs no extension, pairing or site access. A fresh launch must reach the foreground within ten seconds. The non-billable task can continue across other tracked apps until the original browser quits or an interruption ends the session. A manual stop holds until a new launch. Private browsing windows cannot be distinguished by an app rule. Exclude the browser or pause collection for private time.

## Favorite tasks

In the paired Professional popup, type a task and optional project and save up to eight favorites. Selecting a favorite and filling the fields only updates the draft. Review it before starting a timer. Saving or filling a favorite needs no page read. No favorites are collected automatically.

For a site without a built-in suggestion, enter its exact hostname (for example, `studio.example.com`) in Favorites before saving a task. Enter the ASCII hostname only, without a URL, wildcard, port or path. A hostname can have one favorite. On a matching HTTPS tab with both draft fields empty, choose Suggest task or use the optional review menu. Chrona fills the saved task and project for review. A subdomain does not match. Built-in suggestions take priority, and filling a site favorite never starts a timer.

The hostname is stored with the favorite. It is not added to the timer request. To stop a site match, remove that favorite. No visited sites are collected to create these entries.

Favorites contain plain text in the local browser profile alongside the pairing. In the Firefox inline package they use session storage and disappear when the browser closes. You can remove individual entries. Forgetting or replacing the timer pairing in the extension clears the list, as does withdrawing Firefox website activity consent. Revoking access from the Mac alone cannot erase browser data. Forget the pairing in each browser profile too.

## Firefox consent and timer-only build

The Firefox development add-on requests [data permissions](https://extensionworkshop.com/documentation/develop/firefox-builtin-data-consent/) on demand for native messaging to Chrona. Use Firefox 140 or newer for the combined extension. Pairing a timer requests website activity. Pairing domains or using Suggest task requests browsing activity. Allowing a suggestion alone leaves host sharing off. Only a new explicit domain pairing enables it. After upgrading, pair domains again if desired. A pre-update domain key stays inactive. If you revoke access under Firefox → Add-ons → Permissions and data, the affected actions stop. Forget keys and revoke the grants inside Chrona to clear both ends.

For a timer without a domain bridge, use Firefox 149 or newer on the Mac.

1. Follow the Firefox helper registration instructions above. The installer leaves a different or symbolic-link registration untouched.
2. Run `python3 scripts/firefox.py "$HOME/Applications/Chrona-Firefox"` to create a new extension directory. Add `--menu` for an optional [HTTPS page menu](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/API/menus/onClicked).
3. In a separate test profile, load the generated manifest temporarily in about:debugging. Use one variant per profile. The variants use the same Firefox add-on ID.
4. Pair the Professional timer, then use Suggest task in the toolbar to allow task references. With the optional menu, choose Review task in Chrona on a supported page. Review the draft in the [popup](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/API/action/openPopup) and choose Start. The popup ignores drafts older than five seconds and checks the active tab and window.
5. Forget the key, remove the temporary add-on and revoke timer access in Chrona when finished.

The timer-only package uses activeTab, storage and native messaging. The menu variant adds contextMenus. Neither has a content script or a permanent website grant. The default timer-only package has no background script.

### Optional Firefox inline review

For a button in the current tab, add `--inline` to the Firefox build command. This includes the page menu and [scripting](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/API/scripting/executeScript). The timer key uses [session storage](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/API/storage/session) in this variant. Pair again after restarting Firefox. Forget any stored key before switching variants.

Open a supported task, choose Pin button to this tab and allow the requested browsing activity permission. Select Review in Chrona to open the popup. Edit the suggestion there before starting. The page control receives only a language choice and can ask to open the popup. Reload or select × to remove it. Use the toolbar if the popup cannot open. No permanent host permission is added.

## Chrome, Edge and Brave timer

The timer-only Chromium popup is available from source for builds with the new relay. It uses [temporary active-tab access](https://developer.chrome.com/docs/extensions/develop/concepts/activeTab) on a toolbar click. The default package has no background script, domain pairing or persistent website grant. Leave private browsing access off.

1. Install a matching Chrona build in Applications. From the source tree, run `python3 scripts/chromium.py build chrome "$HOME/Applications/Chrona-Chrome"`. Keep this new folder in place.
2. Open the browser's extensions manager, enable developer mode and load that folder as an unpacked extension. Copy the displayed extension ID.
3. Run `python3 scripts/chromium.py register chrome EXTENSION_ID` with that ID. The per-user [native host](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging) accepts this extension origin. Existing registrations are left intact.
4. Under Professional → Settings → Integrations → Browser extensions, enable timer control and pair the new popup as described above. Use the toolbar from a regular web page.
5. To disconnect, forget the key, run `python3 scripts/chromium.py remove chrome EXTENSION_ID` with the same ID and remove the extension in the browser. Revoke the timer grant in Chrona to disconnect all paired browsers.

For [Edge](https://learn.microsoft.com/en-us/microsoft-edge/extensions/developer-guide/native-messaging) or Brave, substitute `edge` or `brave` in every command and choose a different extension folder per browser. The package declares its intended foreground browser. Browser profiles of one app share the same app ID. Keep the timer key private. A store listing and live end-to-end relay verification are pending.


### Optional Chromium page menu

For Chromium 127 or later, append `--menu` when building a new extension directory. This variant adds a [page context menu](https://developer.chrome.com/docs/extensions/reference/api/contextMenus) and a small extension service worker. Follow the registration steps for its actual ID. Right-click the page background on an HTTPS task and choose Review task in Chrona. The [popup](https://developer.chrome.com/docs/extensions/reference/api/action#method-openPopup) suggests a label for recognized paths. Edit the draft and click Start. Use the toolbar if the browser does not offer the menu.

The menu does not inject page scripts or request permanent website permissions. Only the tab number and timestamp are held under a window-specific session key, consumed once by the popup and ignored after five seconds. Switching to another tab prevents reuse there. To remove this feature, remove the extension and its relay registration and use the default package.

### Optional inline review button

Build with `--inline` to include the page menu and a removable button. This variant requests [scripting](https://developer.chrome.com/docs/extensions/reference/api/scripting) alongside temporary activeTab access. Pair the timer, open a supported task and select Pin button to this tab. Click Review in Chrona on the page to open an editable draft in the extension popup. The button cannot start or stop a timer. Close it with × or reload the page. No automatic injection or permanent site access is requested.

The isolated page control receives a language choice. It does not read page content. The extension keeps local pairing storage restricted to trusted contexts before adding the button. A site may hide or imitate the visible button. Enter timer details only in the browser extension popup.

### Developer check

After installing Playwright and its Chromium build in a test environment, run `node scripts/check-browser.cjs`. The [headless extension check](https://playwright.dev/docs/chrome-extensions) uses temporary browser profiles, synthetic pairing data and a mocked website. It checks the actual popup and service worker. A second disposable copy receives access to one intercepted test origin to simulate the toolbar grant, pin the control and review a synthetic issue and verify that a document draft contains only the service label. Generated variants are checked separately for the absence of permanent website grants. `scripts/smoke.sh` simulates menu gestures and checks native message framing separately. Test real page-menu clicks, foreground checks and revocation end to end on each target browser before claiming full compatibility.

After installing Playwright and its Firefox build in a test environment, run `node scripts/check-firefox.cjs`. This checks the page control with mouse and keyboard on an intercepted page in a disposable browser. Extension messaging is simulated. Verify real toolbar grants and the popup in Firefox separately.
