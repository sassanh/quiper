# Changelog

## [Unreleased]

### Added

- **Shortcuts Follow Your Settings Between Mac and iPad**: Engine, action, and navigation shortcuts now survive a move between Mac and iPad with every assigned key intact.
- **iPad Shortcuts Are Configurable in Settings**: A new Keyboard Shortcuts screen always shows what a hardware keyboard can do and lets you record navigation and direct-selection shortcuts, with each engine's activation shortcut beside its settings and each action's shortcut beside its action.
- **Configure Ghostty Globally**: A new **Terminal** section in General Settings edits a global `ghostty.conf` in Quiper's data folder, with a bundled latest-default template and live reload for open terminals.
- **Choose Which Engines Restore Terminal Sessions**: Each engine's new **Sandbox** tab lets you turn restoring open terminal sessions after relaunch on or off for that engine.
- **Control Each Engine's Sandbox Network Access**: Each engine's **Sandbox** tab now sets whether its terminal processes accept incoming connections and whether they reach any address, only this Mac, or no IP addresses at all, while Unix sockets stay available. Changes apply to newly opened terminal sessions.
- **Configure Each Engine's Sandbox File Access**: Each engine's **Sandbox** tab now gives every filesystem and execution operation its own editable allow/disallow path tree, lets operations follow another tab's read-only tree, and starts with editable baseline rules for reading system files, writing inside the sandbox, and using temporary files. Changes apply to newly opened terminal sessions.

### Fixed

- **Typing in a New Terminal Starts Immediately**: Opening a session terminal now puts the keyboard in the shell right away, so the first characters you type go there instead of vanishing until you click the window, use Find, or hide and show Quiper.
- **Gemini Temporary Chat Actions Use the Current Toggle**: Starting a temporary chat and switching back to a normal chat now target Gemini's dedicated temporary-chat button, matching its current on/off labels instead of stale sidebar selectors.
- **Back Leaves a Failed Page for the Page It Came From**: A page that fails to load now sits in history at the address that failed, so Back returns to the page you were on instead of skipping past it, Forward goes to the failed address, and the address bar shows it.
- **Refresh Retries a Failed Page**: Refreshing a failed page — the toolbar button, ⌘R, or the Retry button on the page — re-requests the address that failed instead of reloading the page hidden behind it, and a retry that fails again updates that one history entry instead of stacking another.
- **Typed Addresses Stay in the Tab**: An address typed into the location bar now opens in the current tab even when it is written without a trailing slash or with upper-case letters in the host, instead of being sent to the default browser.
- **⌥-Click Overrides the Page's New Window**: Holding ⌥ on a link that the page itself opens in a new window now opens it in the current tab, like the link menu's Open Link Here, instead of a popup.

## [8.0.1] - 2026-11-16

This release makes the disk image run natively on Intel Macs as well as Apple silicon, and stops unhandled keys from beeping in the overlay.

### Fixed

- **Quiper Runs Natively on Intel Macs**: The released app is now built for both Apple silicon and Intel, so the disk image runs natively on either Mac instead of only Apple silicon.
- **Keys a Page Doesn't Use Stop Beeping**: Pressing a key a page doesn't act on no longer triggers the system alert in the overlay or a popup, including keys the page has already inserted into an editor. Quiper's own error sounds still play.

## [8.0.0] - 2026-10-19

This release blocks ads and trackers before every page loads, routes links from other apps, the default browser, and modifier- or menu-driven clicks to the destination you meant, and lets popups minimize to a toolbar strip while private browsing runs in its own window.

### Added

- **Built-In Ad & Tracker Blocking**: Quiper now filters ads and trackers out of every page before they load, in both session tabs and popups, using the community-maintained EasyList and EasyPrivacy filter lists compiled into native WebKit rules — plus two injected AdGuard userscripts for what rules can't reach: AdGuard Extra for adblock-circumvention cases, and AdGuard's YouTube script, which strips ad metadata from the player and auto-skips video ads so YouTube plays clean. A new **Privacy** section in the General tab (macOS) and Settings (iOS) switches blocking on or off, on by default; changes take effect on open tabs at their next page load. Marker-free ("private") pages are deliberately left untouched so their content cannot betray them. Everything ships with the app and updates with each release; nothing is downloaded in the background.
- **Open Links in Quiper from Any App**: Right-click a link in Safari, Mail, Finder, or anywhere else and choose **Open Link With ➔ Quiper** to hand it to an engine of yours. Each engine's URL pane claims the domains it should handle — a claimed domain covers all of its subdomains — and decides where the link lands: a new session, the last session you visited in that engine, or one fixed slot (1–9/0). When all 10 sessions of an engine are open, Quiper asks which one the link should take over, defaulting to the least recently visited. Links claiming nothing, and everything opened normally, keep going to your default browser — Quiper does not take that role over. An encrypted engine keeps its claimed domains inside its encrypted storage: while the engine is locked, a link claiming them opens in your default browser like any unclaimed link — nothing about the engine except its name is reachable — and unlocking it restores its claims.
- **Quiper as the Default Browser**: The General tab can make Quiper the system's default web browser, with a small background helper installed alongside it that receives the links — it never appears in the Dock or the app switcher, and it shuts down when Quiper does, so quitting really leaves nothing running. Your engines' claimed domains open in them as usual, and every other link opens directly in a fallback browser you pick — preselected to whatever was default before Quiper took the role (Safari as the last resort) — without bringing Quiper forward, so an unclaimed link never shuffles your app switcher order.
- **Click a Link With a Modifier to Choose Where It Goes**: Holding a modifier at the moment of the click picks the destination directly — ⌘ opens it in a new Quiper window, ⌥ opens it right in the current tab, ⌘⌥ sends it to the system browser, ⌘⇧ opens it in a private window — wherever a plain click would have gone. Downloads still download. While the link menu is open, the bold follows the modifiers you hold so the highlighted item is exactly what your click will perform, and every item carries its shortcut right-aligned like a native menu.
- **Bold on What a Click Would Do**: Right-click a link and the context menu renders in bold the item a plain click on that link would perform — a link that stays gets **Open Link Here**, one that routing sends outward gets **Open Link in System Browser**, a `target="_blank"` link gets **Open Link in New Window** — so you can see where the click goes before you choose. When a click does none of the menu's actions, like downloading a file or following a link inside an embedded frame, no item is emphasized.
- **Minimize Popups to a Toolbar Strip**: `⌘M` — or the −/+ toggle in a popup's toolbar, which offers + while minimized — shrinks the window to a bare title strip pinned under its original top edge. Every minimized strip shares one width, so widening one widens them all, a strip's height never changes, and strips still drag sideways. A click anywhere on a strip expands it back to the exact rectangle it came from — even the first click, before the strip has ever held focus — and hovering it shows a pointing hand with a "Click to expand" tooltip. Minimized popups stay fully lit through the focus-loss dim and come back from relaunch as strips; a long-press on the toggle offers **Collapse All Children** / **Expand All Children**, covering the window together with every popup nested under it.

### Changed

- **Sub-Windows Open Landscape**: New popup and private windows open at 900×600 — a 3:2 landscape proportion that suits web content — instead of 600×700 portrait, clamped to fit the screen they open on. Windows you resize keep your size, and relaunched windows restore their saved frames as before.
- **Private Browsing Moves to Its Own Window**: `⌘P`, ⌘⇧-clicking a link, the context menu's **Open Private**, and a script returning `{ ephemeral: true }` now open a private sub-window instead of converting the current tab in place. Every press opens a new window; the tab you were on is never touched or closed. A private window runs on an isolated store that never persists, carries no Quiper scripts or handlers so websites can't detect Quiper through it, and wears a dashed, spinning border so it can't be mistaken for a normal window. It belongs to the tab that opened it: switching tabs or engines hides it and coming back brings it back, like any other sub-window. Engine shortcuts and actions now always run on the main window's active tab — the main window is focused first — so they work normally even while a private window holds focus, replacing the old "Engine shortcuts are disabled in ephemeral tabs" notice.
- **⌥-Click Is the Menu's Open Link Here**: Holding ⌥ on a link now performs exactly what the menu's **Open Link Here** does — in every engine and every frame, Pinned Tabs included: the link loads in the current tab instead of opening the one-off ask, popping up, or replacing only the frame it was clicked in. However the action is triggered, it is the same instruction, so it can never mean two different things. A plain click follows the rules exactly as before.
- **Pinned Prompts Offer Open Here**: The **Security & Routing** prompt in a Pinned Tabs engine now offers **Open Here** — the link shows in the tab right away, and the pinned address steps aside for it (the drift is transient). Remembering the choice stores a popup rule, since a pinned tab never stays by rule.
- **Focus Checks Fail Instead of Skipping**: When the test host withholds focus, activation, or a shortcut registration, the tests that depend on it now fail and report which window holds focus — instead of quietly skipping, which let a focus regression pass as a green build.
- **CI Rejects Skipped and Empty Test Runs**: Every test job now verifies its result bundle and fails when a test skipped outside a short checked-in allowlist, or when the run executed far fewer tests than expected — an unverified scenario can no longer ship behind a passing check.
- **Popup Toolbars Dim With Their Pages**: The focus-loss dim now fades a popup's toolbar together with the page beneath it, with the title held at full strength so it stays readable — instead of leaving a bright toolbar over faded content.

### Fixed

- **One Quiper in the Default Web Browser Menu**: Only the helper bundled inside the app claims web links now, so the menu shows a single **Quiper** entry instead of one per build lying around — the stray "QuiperLinkHelper" entries are gone. A development build installs its helper as **QuiperDev** and reads as an entry of its own. Two installed copies of the same name still show their versions to tell them apart.
- **Right-Clicking Text Can't Leave the Overlay Dimmed**: On macOS 27 the context menu's system-provided items ("Ask Siri") take key status when the menu opens and may never give it back on dismiss — the overlay stayed dimmed afterwards, and clicking the window couldn't lift it because no window of Quiper's ever re-took focus. Quiper now restores the interrupted window itself once the menu session ends, and the focus-loss dim no longer shades a window that genuinely holds focus behind a stale key record.
- **A Blank Session Reloads Back to Life**: A session that comes up on a blank page — usually its first load failing on a bad network — now recovers with plain ⌘R, Reload from Origin, or the toolbar's refresh, which load the session's own address instead of re-reading the blank page. Before, those keys reloaded the blank page and left it stuck; only the lesser-known ⇧⌘R force reload would get it back.
- **Previous-Tab Shortcuts Reach Popups**: ⌘\` and ⇧⌘\` now switch tabs while a popup holds focus, instead of going dead the moment focus moved from the overlay to a popup.
- **Settings Stops Burning CPU Once It's Closed**: The animated recording-indicator previews in the General tab now animate only while Settings is actually on screen. Before, they started the first time the tab was visited and kept running forever — through tab switches, after the window was closed, and with Quiper hidden — leaving a CPU core spinning for the rest of the session. Closing Settings now really returns the app to idle.
- **Closing Settings With Its Close Button Restores the Overlay**: Closing the window with ✕ now behaves exactly like the toggle shortcut: the overlay's header state and the lock button's tooltip are restored right away instead of waiting for the next interaction.
- **A Redirect Lands Where Its Navigation Was Going**: Once Quiper lets a navigation continue — a link loaded in place, a form submit, a popup's own first page — its redirects now continue with it, landing where that navigation was headed instead of being routed again. A Pinned Tabs page that redirects no longer bounces the tab into a popup or Safari, and a popup's own sign-in redirect can no longer open another popup.
- **Redirect Landing Pages Finish Inside Their Popup**: Clicking a link that goes through a redirect stub page — an app-open link, a short link — no longer leaves an empty popup behind: the stub's own redirect now completes in the popup opened for it, landing on the real destination in a single window. Pinned Tabs engines keep their tab's address fixed as always; the rule just no longer reaches the popups those engines open.
- **Open Link Here Follows Through in Pinned Tabs**: Sending a link to the current tab — Open Link Here, ⌥-click, or the routing prompt's Open Here — no longer stops at a redirect landing page in a Pinned Tabs engine: the landing page's own redirect finishes in the tab that was told to show it, instead of leaving the tab on the stub while the destination opens in a popup.

## [7.0.0] - 2026-10-06

This release turns popups into first-class windows with the shared toolbar and their own address bar, gives every download a chosen destination — the save dialog, silent saves, or an engine's Secure Storage — and keeps keyboard focus, the Dock icon, and fullscreen content where you expect them.

### Added

- **An Address Bar for Popups**: `⌘⇧L` or a click on a popup's title opens the location bar over that popup — prefilled with, and navigating, the popup's own page — instead of the main window's bar.
- **Pick How Every Download Saves**: A new General setting switches between two behaviors — off (the default) saves files silently to their folder, on opens the macOS save dialog so each download can be renamed or redirected before it lands.
- **Secure Storage Keeps Its Own Downloads**: Engines with Secure Storage save downloads into a Downloads folder inside their own storage — the save dialog opens there and offers a Secure Storage shortcut — and a download started while the storage is locked stops with a clear message instead of falling back to the general Downloads folder.
- **Replacing a File Can't Lose It**: Confirming Replace in the save dialog keeps the original file in place and working until the new content lands — a download that fails never costs you the original.
- **Hide the Overlay With the Mouse**: The main window's header gains a ✕ hide button at its trailing edge. It dismisses Quiper exactly like the hide shortcut and keeps every tab open, so the overlay can be put away without the keyboard.
- **Open an Engine's Downloads Folder**: Right-click a page title and pick **Open Downloads Folder** — or use the new button in that engine's **Secure Storage** settings — to open exactly where the engine's downloads land: inside its Secure Storage for secured engines, your Downloads folder otherwise. While a secured engine is locked, the item shows a lock and how to unlock it instead of opening nothing.
- **Optional Overlay Always-On-Top**: Appearance settings now let the overlay use normal window stacking instead of staying above other apps. The change applies live to its backdrop, selector HUDs, and session popups. With it off, the overlay shortcut first brings the overlay forward, then hides Quiper on the next press while any of its windows is focused — the overlay, a session popup, a HUD, Settings, or the update prompt. The default, Spaces, fullscreen, and focus-loss behavior stay unchanged; the preference persists through configuration import/export, including iOS round-trips.

### Changed

- **Add Engines From a Selectable Picker**: `Add Engine` now opens a sheet instead of a menu — a Blank tile first, then bundled templates as icons grouped into Cloud and Local — on macOS and iOS alike. A click picks a single engine and Cmd- or Shift-click extends the selection on the Mac (tap toggles on iOS); engines you already have stay selectable behind an **Added** chip, and **Select All Not Added** picks everything you don't have yet. One confirmation adds them, warning first when your selection includes engines you already have — a duplicate never claims a launch shortcut another engine already owns. This replaces the ever-growing add menu and its Add All Templates item.
- **One Word for the Same Thing**: Everywhere you could still read "service" for an engine — macOS buttons, alerts, empty states, onboarding tips, and the docs — now says "engine", matching the Engines tab, iOS, and this changelog.
- **Popups No Longer Freeze the Window Behind Them**: with a popup open, the parent window takes clicks and typing normally while the popup stays pinned on top, instead of the parent blocking all interaction until the popup closes.
- **Popups Get the Main Window's Chrome**: Popup windows drop the macOS window shape for the overlay's borderless look — rounded corners, themed outline, shadow — and gain their own toolbar: back/forward with long-press history, refresh/stop, the page title, the animated loading border, drag-to-move, and a close button (`⌘W` still works). Session selectors, prompt history, and session actions stay out of popups, where they mean nothing.
- **Close and Stop Side by Side, Never Confused**: The popup's close button and refresh/stop share the toolbar's trailing end, drawn as different glyphs — close ✕, stop ■ — so the two can never read as one control while a page loads.
- **Stop Loading Reads as Stop**: The stop-loading control now draws the standard filled square instead of another ✕ — in the popup toolbar, the main header, and the iOS control bar alike.
- **One Icon Size Across the Overlay**: Every header and toolbar button — history, trash, actions, lock, close, refresh/stop, back/forward — now draws its glyph from a single shared size and weight, so no control looks off-grid beside its neighbors.
- **Secure Storage Drops the Beta Warning**: The Secure Storage tab no longer opens with a warning that local encryption is a beta feature.
- **The Focused Line Reads as the Foreground**: The focus-loss dim now judges every window by its relationship to the focused one — the focused window stays clear, windows on its parent/child line take the standard dim, and windows outside that line fade harder and more transparent, so they read as background to where you're working.

### Fixed

- **The Dock Icon Stays Through a Page's Fullscreen**: Changing Dock Icon Visibility while a web page is fullscreen inside Quiper now counts Quiper as visible — the Dock icon stays with the fullscreen video instead of vanishing and staying gone after leaving fullscreen with the overlay back on screen.
- **Dock Icon Visibility Picks Always Apply the Right State**: Changing the Dock Icon Visibility picker now follows the overlay's actual visibility — picking When Visible while the overlay is hidden no longer leaves the Dock icon showing just because the Settings window is open.
- **The Dock Icon Follows Its Setting Over Fullscreen Spaces**: The Dock icon no longer disappears when a native fullscreen Space (e.g., a fullscreen video) is active — Dock Icon Visibility now behaves the same over fullscreen Spaces as anywhere else, in both Always and When Visible modes.
- **A Quick Hide and Show Keeps the Dock Icon**: Hiding the overlay and showing it again within a fraction of a second no longer removes the Dock icon under **When Visible** — the delayed hide no longer runs once the overlay is already back on screen.
- **Popup Titles Offer the Full Page Menu**: Right-clicking a popup's title now shows the same Copy URL, Copy Title, Open in Default Browser, Find, and Suggest Selector items as the main window's title, each acting on the popup's own page.
- **Shortcuts Reach the Focused Popup**: `⌘W`, `⌘R`, and `⌘F` now act on the popup you're working in — closing it, reloading or finding in its page — instead of the main window's tab while the popup or its address bar holds focus.
- **Context Menu Downloads Actually Save**: Choosing Download Linked File or Download Image from a link's right-click menu now downloads the file through Quiper's destination rules — secure engines into their storage, the save dialog when enabled — instead of silently doing nothing.
- **Link Actions Work Inside Iframes**: Right-clicking a link inside an embedded frame and choosing Open Link Here, Open Link in New Window, Open Link in System Browser, or Open Private now opens that link, instead of the item silently doing nothing.
- **Closing a Popup No Longer Silently Breaks the Opening Tab**: The tab that opened a popup keeps its custom styles, input tracking, prompt history, and notification support after the popup closes, instead of losing them on the tab's next reload.
- **Popups Record Prompt Input to Their Tab**: Prompt input typed inside a popup now records to the owning tab's prompt history, just as if it had been typed in the tab itself.
- **Right-Click Menus Reach Popup Windows**: Popup pages now offer the same link actions and Suggest Selector in the right-click menu as the main window, instead of WebKit's plain defaults.
- **Load Errors Show in Popup Windows**: A failed page load in a popup now shows the same error panel with a retry action as the main window, instead of leaving a blank window with no way forward.
- **Popup Windows Stay in Sync With Their Tab**: Zoom changes, prompt-recording indicator updates, and focus-loss dimming now reach popup windows, so popups match their owning tab at all times.
- **Popup Windows Keep Their Order When Switching Tabs**: Switching sessions no longer lets the main window render in front of its popups — popups keep their stacking so the newest stays on top.
- **Only the Active Window Stays Clear**: The focus-loss dim judges each window on its own: whichever Quiper window holds focus — the main window or a popup — renders clear while every other window stays dimmed. Clicking a popup lifts the dim from that popup alone instead of dimming the whole overlay behind it, and leaving the app still dims everything.
- **Use Password Follows the Lock Shortcut**: On a locked engine, the Lock current engine shortcut now opens the password fallback and the button on the lock screen shows that exact key — instead of `⌘P`, which turned the shielded tab into a private one.
- **Fullscreen Video Stays Edge to Edge Across Spaces**: Using Quiper in another Space while a video is fullscreen no longer shrinks the fullscreen content to the Quiper window's size in the bottom-left corner — the video keeps filling its Space, both in Mission Control and when you return to it.
- **Fullscreen Content Stays Put While You Switch Tabs**: Switching sessions or engines from the overlay while content is fullscreen no longer blanks the fullscreen Space or pulls the fullscreen content into the Quiper window — and when fullscreen ends, the overlay shows the tab you switched to, not the old fullscreen tab stacked on top of it.
- **Prompt History Hover Follows the Pointer**: Scrolling the prompt history with the arrow keys no longer leaves a hover glow on rows that slid away or moves the highlight your keyboard navigation selected — only the row under the pointer shows hover, its tooltip rides along with it, and the tooltip disappears when the list is cleared.
- **Reopening the Overlay Returns Focus Where You Left It**: Showing the overlay again restores the exact window you had focused before hiding it — the popup you were working in, a HUD, or the overlay itself — instead of handing keyboard focus to the most recently opened popup.
- **Popup Focus Follows the Popup You Were Using**: Switching back to a session now refocuses the popup you were working in there — the same window, not whichever popup opened last — and a popup appearing on its own never claims keyboard focus from the window you are using.
- **Reopening Quiper Restores the Window You Quit On**: Quiper now remembers which of its windows held focus when you quit and reopens on it — the popup you were working in even when another popup sits in front, or the overlay itself if that's what you had focused, with the popups ahead of it staying dimmed. Only when nothing could be remembered does launch focus go to the popup in front.
- **Closing Settings Returns You Exactly Where You Were**: Closing or dismissing Settings hands keyboard focus back to the exact window it interrupted — the popup you were working in, or the overlay — and opening Settings over a popup no longer overwrites that popup's place as the window you quit on.
- **A Closing HUD Never Steals Focus Back**: Dismissing a HUD no longer hands keyboard focus to the HUD that is already fading out.
- **The First Click on a Dimmed Popup Brings It Forward**: Clicking an inactive popup activates it first instead of passing the click through to the page beneath it.
- **Tooltips Don't Outlive Their Window**: A hover tooltip now disappears when the window it points at closes, instead of hanging over empty space until an unrelated hover replaces it.
- **Popups Reopen Under the Popup That Opened Them**: Relaunch rebuilds the saved opener relationships, so each restored popup stays nested above the popup that opened it instead of an invented stacking.
- **A Saved Popup That Won't Load Can't Lose Your Focus**: A popup whose address fails to load no longer erases the window remembered at quit or drops out of the saved popup list — relaunch still reopens on the window you quit on.

## [6.2.0] - 2026-09-23

This release adds ephemeral private tabs with `Cmd+P`, pinned-tab engines with a fixed URL per tab, and modifier-hold selector rings for sessions and engines.

### Added

- **Modifier-Hold Selector Rings**: Holding the Go to session or Go to engine modifier can now open a preview-card ring instead of expanding the bar — sessions list the engine's open tabs, engines list all engines with icons. Each modifier gets its own Off, Expand, or HUD choice in Appearance settings. Hover, click, arrow keys, Enter, and digits all work in the ring, and releasing the modifier confirms the highlighted card.
- **Unsaved-Changes Confirmation Before Closing Sessions**: Pages that report unsaved work now ask before the session closes — whether closing a tab, locking an engine, deleting it, resetting its data, or quitting. Staying keeps the session exactly as it was.
- **Ephemeral Tabs for Private Browsing**: `Cmd+P` now converts the current tab into an isolated tab in place — and back again — loading the session's address either way. Nothing private ever saves anything — no history, input, or titles reach disk. Engine shortcuts stay disabled inside it to protect your privacy, and a dashed window outline plus a title badge mark the mode.
- **On Focus Loss Choice**: The new Focus settings offer Hide, Dim, or Unchanged when Quiper loses focus. Hide stays off unless chosen and only hides the overlay when no other Quiper window is open. Dim (the default) fades the window and its content so an inactive overlay is unmistakable, and the first click only refocuses instead of reaching the page. Loading and recording animations stop while unfocused regardless of the choice.
- **Reorganized General Settings**: The Behavior section is now Tabs and Focus sections, and engine number shortcuts moved to the Shortcuts tab.
- **Temporary Fallback Without Sign-In**: Starting a website temporary chat while logged out now opens an ephemeral tab in place instead of failing, and engines without temporary support do the same.
- **Popup Windows Reopen After Relaunch**: Popup windows now reopen where you left them — same session, address, size, and stacking — when you quit and relaunch, including for protected engines.
- **Page Title Right-Click Menu**: Right-clicking the page title now offers Copy URL, Copy Title, Open in Default Browser, and Find. Left-click still opens the location editor, and dragging the title still moves the window.
- **Suggest Selector**: Right-clicking the page title or any page element now offers Suggest Selector, sitting right after Inspect. Hovering highlights elements, and picking one opens a dialog with a robust CSS selector, a Root-to-Leaf specificity slider with a live preview and match count, Copy, and Hide — which adds a `display: none` rule to that engine's stylesheet. Ephemeral tabs stay excluded from every menu.
- **Link Right-Click Menu**: Right-clicking a link now offers Open Link Here, Open Link in New Window, Open Link in System Browser, and Open Private instead of the system defaults. Open Private converts the current tab into a private tab and opens the link in it.
- **Pinned-Tab Engines**: Engines can now pin a fixed URL to each tab. Every tab always opens its pinned address — closing a tab never loses it — and links never navigate a pinned tab in place; they open in a popup or the system browser instead. Switch an engine's type in its settings to convert it, and manage all ten tab URLs (with reorder) in the new Pinned Tabs pane. Tabs without a URL stay out of the session selector. In the Tab URLs list, defined tabs are highlighted, empty slots are muted, and reordering animates.

### Fixed

- **Summoned Overlay Always Opens Ready**: Showing Quiper with its shortcut now always lands focused and interactive instead of occasionally appearing faded and swallowing the first click.
- **Hidden Overlays No Longer Swallow Clicks**: An invisible interaction shield (for example from a restored popup window) no longer blocks clicks on the main window behind it.
- **No Flash When Entering Element Fullscreen**: Fullscreening page content now switches cleanly to the fullscreen Space without flashing the Quiper window at its original size, and the overlay returns to its origin Space on exit.
- **Routing Rules Apply Inside Popup Windows**: Links clicked inside a popup window now follow the engine's routing rules — Internal stays in the popup, Popup opens a new window, Safari opens externally, and Prompt asks — instead of always loading in the same popup.
- **Find Bar Responds to Mouse Clicks**: The find bar's search field, Previous/Next buttons, and Done button now receive clicks again instead of passing them to the page underneath.
- **Find in Popup Windows**: Pressing Find in a popup window now searches that popup instead of opening the main window's find bar.
- **Open in New Window Always Stays in Quiper**: Right-clicking a link and choosing Open in New Window now always opens a Quiper popup instead of sometimes sending the link to the system browser.
- **New-Window Links Stay in Quiper on iOS**: Links that request a new window now always load in Quiper on iOS instead of sometimes opening the system browser, matching the Mac behavior.
- **Custom Styles Apply Without Flashing**: Engine stylesheets now take effect before the page first paints, and editing a stylesheet or prompt selector no longer flashes the old look on the next reload.
- **Pinned-Tab URL Edits No Longer Crash the App**: Pasting a URL into a pinned-tab engine's tab list in Settings no longer crashes Quiper when the tab layout changes underneath the open window.
- **Expanded Tab Bar Shows Every Tab After Switching Engines**: Holding the session shortcut with the tab bar expanded now shows the new engine's full tab list right away instead of sticking to the previous engine's tab count.
- **Video Picture-in-Picture Works**: The native picture-in-picture control in videos is now enabled, so a playing video can float in a system PiP window while Quiper hides.
- **Downloads No Longer Show a Load Error**: Opening a direct file link that Quiper hands to the download manager no longer shows a "Page failed to load" panel for a download that started normally.
- **Typed Addresses Always Load in Place**: Typing an address into the location bar now always loads it in the current tab instead of opening a popup, asking where to open it, or sending it elsewhere.
- **In-Page Anchor Links Stay in Place**: Clicking a link that jumps to a section of the same page now scrolls there instead of opening the system browser.
- **Actions Survive Download Starts on iOS**: Starting a download no longer makes the current or next automation command fail.

## [6.1.1] - 2026-09-11

This release gives every bundled engine a global Option+letter shortcut out of the box, adds a shortcuts and privacy review step to first-run setup, and makes ChatGPT's History shortcut toggle the sidebar.

### Added

- **Default Engine Shortcuts**: Every bundled engine now has a global Option+letter shortcut out of the box, so fresh installs can jump straight to any engine.
- **Setup Shortcuts and Privacy Step**: After picking engines, the first-run setup now shows each engine's shortcut for review and keeps the secure-storage switch alongside it.

### Fixed

- **ChatGPT History Toggles the Sidebar**: The History shortcut now hides and shows ChatGPT's left sidebar instead of opening its search panel without a way back.

## [6.1.0] - 2026-09-10

This release adds OpenCode as a bundled local engine with native sign-in for password-protected servers, and lets fresh installs pick their engines on a single setup page.

### Added

- **OpenCode Engine Template**: Quiper now ships a bundled OpenCode template for driving local coding sessions in the overlay. Start the server with `opencode2 serve --port 4096` (v2) or `opencode web --port 4096` (v1), add the engine, and use the default shortcuts to start a new session, toggle the session history rail, share conversations, and open OpenCode's settings.
- **Server Sign-In for Protected Engines**: Password-protected local engines now show a native sign-in sheet instead of a failing page. One sign-in unlocks every session on that server, and remembered passwords are reused automatically.
- **First-Run Engine Picker**: Fresh installs now choose which bundled engines to add — each with its own secure-storage switch — on a single alphabetical setup page.
- **Engine Icons in Notifications**: System notifications now carry the engine's icon so the source is visible at a glance.

### Fixed

- **Notification Clicks Stay Open**: Clicking an engine notification now opens the overlay on the right engine and session and keeps it open instead of flashing it shut.

## [6.0.2] - 2026-09-05

This release makes shortcuts work on any keyboard layout, restores page layout and all-Spaces behavior after element fullscreen, and removes the one-time engine Settings shortcut prompt.

### Fixed

- **Shortcuts Work with Any Keyboard Layout**: All local shortcuts (find, reload, location bar, prompt history, window toggle, zoom, lock-screen fallback, etc.) now trigger by physical key position, so `Cmd+R`, `Cmd+F`, `Cmd+Shift+,` and similar bindings work while typing in French, German, Persian, Russian or any other layout. iOS hardware-keyboard recording and the shortcut label formatter were also made layout-independent.
- **Engine Settings Shortcut Prompt Removed**: The one-time "Add the Cmd+, engine Settings shortcut?" dialog is gone. New installs already include that shortcut, and you can still add or change it in Shortcuts settings.
- **Viewport Restores After Element Fullscreen**: Exiting fullscreen web content now restores the page to the overlay size instead of leaving it stretched at screen width with broken layout.
- **Show on All Spaces Survives Element Fullscreen**: The "Show on all Spaces" setting now stays active after element fullscreen ends instead of sticking Quiper to a single Space until toggled.

## [6.0.1] - 2026-08-30

This release makes local-network sync resilient when the firewall blocks incoming connections and shows the older-storage prompt only when unlocking actually fails.

### Fixed

- **Legacy Prompt Only on Failure**: The older-format message now appears only when a protected engine actually fails to mount, not at launch.
- **Local Sync Handles Firewall Blocks**: Sharing now detects when macOS Firewall blocks incoming connections, surfaces an actionable error with a button to open Firewall Settings, and keeps large transfers alive longer; connection-reset and empty-state copy now refer to any device.

## [6.0.0] - 2026-08-30

This release hardens settings persistence against corruption, refines the locked-engine experience with clearer layout and recovery, and polishes Config and dialog interactions.

### Added

- **Location Bar**: `Cmd+Shift+L` opens a slim address bar spanning the width of the Quiper window with a little margin to spare on each side, sitting right beside the toolbar on whichever edge it lives. It comes prefilled with the current page's address—edit it and press Enter or click the arrow button to navigate the active session there.
- **Click-Away HUD Dismissal**: Clicking anywhere outside an open floating panel—the location bar, prompt history, Control Center, or the recent-tabs ring—now closes it.
- **Temporary Settings Sync over Local Network**: Share your settings to another Mac or iPhone/iPad on the same Wi-Fi without writing a file. Pick Decrypt for Migration or Exclude Protected, see per-engine unlock progress, and discover sharers automatically; nothing is written to disk on the sender and the share stops when you close the window.
- **Import/Export and Bulk Delete for Settings**: Import or export your full configuration as a `.quiper` file and erase all engines or actions from the Danger Zone, with proper handling for protected engines on both Mac and iOS.
- **Automatic Re-securing on Import**: Engines that were exported decrypted for migration automatically get a new secure store on the importing device and have their tabs and metadata moved back into it.
- **Locked-Engine Recovery**: Unlock failures from a missing Keychain key or an unsupported legacy format now show the full error with an always-visible native scrollbar and an inline Remove Engine action after confirmation.

### Changed

- **Return to Previous App from Element Fullscreen**: Pressing the global Show/Hide Quiper shortcut while an HTML element is fullscreen in its dedicated Space now returns focus to the app that was active before Quiper, leaving the element fullscreen in its Space. If there is no previous app to return to, Quiper shows its fullscreen banner instead.
- **Quiper Stays Out of Element Fullscreen Spaces**: The overlay no longer appears in Spaces owned by fullscreen web content; shortcuts return focus to the fullscreen window and the overlay restores when fullscreen ends, with a clear banner while active.
- **Server Error Pages Render Natively**: When a site responds with its own 404, 500, rate-limit, or challenge page, Quiper now shows that page instead of replacing it with a generic error panel. Quiper's error view remains for failures where the site returns nothing at all—connection failures, DNS errors, timeouts.
- **Refined Routing Rules Editor**: Each routing rule sits in its own card tinted with its action's guide color—Internal green, Popup blue, Prompt orange, Safari red—so rules are identifiable at a glance. Rows animate when moved, added, or removed, the focused text field travels with its rule, and clicking anywhere on a row edits its pattern. The action picker shows full action names, and pattern fields use a monospaced font.
- **Taller Sharing Window with Pinned Help Text**: The Sharing Settings window is 20% taller. The list of successful transfers scrolls on its own while the header and help text stay pinned, so messages are never pushed offscreen.
- **Preparation Shows the One Particular Job**: Long-running share and export now show exactly what they are busy with right now — reading engines, unlocking a named engine, loading a specific script, encoding — instead of a generic spinner, with progressive disclosure after 5 seconds.
- **Locked-Engine Settings Layout**: Name and shortcut remain editable when locked, the icon dims, URL lives below Name to the right of the icon and hides when locked, and the lock card uses a 16pt composition with a taller error scroll (hidden fingerprint when an error is present).
- **Secure Storage Scope**: Auto-lock policies now live inside the encrypted bundle and migrate on next unlock; legacy `hdiutil` sparsebundles are no longer mounted and require a one-time open with 5.0.0 to migrate.
- **Config Actions**: Export, Import, Share and Receive are now side-by-side graphical cards.

### Fixed

- **No Ghost Background After Locking Fullscreen Engine**: Locking an encrypted engine (by timeout, manual lock, or switching away) while its content is fullscreen no longer leaves its webView visible as a ghost background behind transparent UI. The fullscreen window is now closed and the webView is properly detached before teardown, and the wrapper is correctly removed even when the webView is hosted in the fullscreen window.
- **Recent-Tabs Ring Sticking After Quick Taps**: A quick `Cmd+\`` tap no longer leaves the tab-ring HUD stuck on screen. The ring now closes and commits the switch even when ⌘ is released before the hotkey event finishes processing, when a system input popup holds key status, or when the window loses focus mid-gesture.
- **Shortcuts Surviving System Popups**: The tiny Siri-related popup that appears spontaneously on recent macOS betas no longer disables Quiper's keyboard shortcuts while it is on screen.
- **No More False "Page Failed to Load" on Redirects**: Navigations that WebKit interrupts for policy reasons—such as Google rerouting a search to its CAPTCHA page—no longer show the generic "unexpected error" panel with a useless Retry button.
- **Instant Sharing Preparation**: Sharing no longer hangs for minutes on Packaging snapshot; the snapshot now prepares instantly with live per-step status.
- **No Config Loss During Share**: Unlocking for share or export no longer clears the sender's own engine URLs and sync switches.
- **Honest Preparing State**: Preparing no longer shows a spinner alongside a timed-out message or spins silently for minutes; after 5 seconds it explains the particular job, and on timeout it shows a closeable error without a spinner.
- **No Silent Settings Reset**: An unreadable `settings.json` is now backed up to `settings.json.corrupted.<timestamp>` and the app prompts to Quit, Reveal in Finder, Restore Backup or Reset to Defaults instead of overwriting.
- **Orphaned Stores Kept**: An empty engine list no longer wipes encrypted stores or Keychain keys; orphans are moved to `OrphanedEncryptedStores`.
- **Microphone and Local Network Preserved**: Release builds preserve generated entitlements and re-sign with hardened runtime and timestamp only for distribution identity; ad-hoc builds keep the Xcode signature.
- **URL Alignment**: The engine URL field now sits below Name to the right of the icon.
- **Escape to Dismiss**: Dismissible alerts and sheets now close with Escape; the corrupted-settings prompt remains blocking and is not dismissible.

## [5.0.0] - 2026-08-25

### Added

- **iOS First-Run Onboarding**: Quiper on iPhone and iPad now opens with a short welcome—how sessions and the recent-tabs ring work, and where Settings lives—and offers to protect sensitive engines with device authentication right away, using the same protection as the Mac app.
- **iOS Update Default Action Scripts Prompt**: Existing installs that predate template script syncing now get the same one-time choice as the Mac: reconnect template-matching actions to Quiper's bundled scripts and keep them synced automatically, or keep them custom and editable.
- **iOS File-Backed Engine Customizations**: Custom stylesheets and action scripts on iPhone and iPad are now stored as per-engine files exactly like on the Mac, with matching template-sync resolution. Protecting or deleting an engine cleans the files up, and protected engines keep their data sealed in the encrypted profile.
- **iOS Load Error View**: When a page fails to load on iPhone or iPad—a connection error, timeout, HTTP 4xx or 5xx response, or a crashed page process—Quiper now shows its own themed error panel with the reason and a Retry button, matching the Mac app, instead of the system's generic error page. Responses the page cannot display now route into Quiper's download storage as on the Mac.
- **iOS Prompt Selector Editor**: Each engine's settings on iOS now edits the focus selector in the same code editor as the Mac app, with a Use Latest Default toggle that keeps bundled-template engines following Quiper's defaults automatically. Engines added from templates track their template from the start, and engines carried over from the Mac resolve their template selectors correctly on iPhone and iPad.

- **iOS App Shortcuts and Hardware Keyboard Support**: Quiper now exposes engine opening, new sessions, actions, and protected-engine locking to Siri, Spotlight, Shortcuts, and the Action button. Attached keyboards gain native, configurable shortcuts for sessions, engines, actions, history, recent tabs, reload, find, Settings, and zoom—even while typing in a website. Keyboard settings stay out of the way until a physical keyboard has been connected once.
- **Quiper for iOS**: Quiper is now a native iPhone and iPad app sharing the same engine library, custom actions, prompt history, session tabs, and engine icons as the Mac app. Each engine's tabs reopen at their last-visited URLs exactly as they were when the app was closed, matching the Mac app's session persistence.
- **iOS Liquid Glass Interface**: On iOS 26 the bottom bar appears as floating glass control capsules over the page, with a translucent material fallback on earlier systems. The bar collapses into a compact island while the keyboard is open or the page scrolls down, and a loading ring traces the stop control while content loads.
- **iOS Link Routing**: Links on iOS now follow each engine's routing rules the same way they do on the Mac app—opening internally, in a new window, or externally—and an "always" choice for a domain can be remembered so it applies to future visits.
- **iOS Custom CSS Styling**: Each engine's custom CSS now applies to its pages on iOS, matching the Mac app, including the bundled engine templates' default styles.
- **iOS Camera and Microphone Permissions**: When a website requests camera or microphone access on iOS, Quiper asks for the matching system permission and only grants the page if the user allows it, matching the Mac app.
- **iOS Find in Page**: The Actions menu on iOS now offers Find in Page, which opens a find bar in place of the bottom bar. It highlights matches as you type, steps between them with the previous/next buttons, and clears with the in-field clear button—the same matching logic as the Mac app.
- **OpenClaw Engine Template**: Quiper now ships a bundled OpenClaw template for running local agent sessions in the overlay, with default shortcuts to start a new session, toggle the session history rail, share conversations as markdown, and open OpenClaw's settings.
- **Supported Engines Overview**: The README now lists every out-of-the-box engine with a per-engine description of the native macOS experience Quiper provides, so people searching for a desktop client for their engine can find Quiper.
- **Element Fullscreen Support**: Web content can now use the browser Fullscreen API in regular and popup sessions, so embedded videos and slides play truly fullscreen instead of expanding only within Quiper's window.
- **Engine Settings Shortcut**: `Cmd+,` now opens the active engine's own settings page, matching how the engine's other default shortcuts behave. Existing installs get a one-time prompt to enable it; new installs include it by default.
- **One-Time `Cmd+,` Notice**: The first time `Cmd+,` is pressed after this update, a dialog explains that it now opens the active engine's settings rather than Quiper's, with a "Don't show this again" checkbox for users who expect Quiper's Settings there.
- **iOS Draft and Cursor Persistence**: On iOS, the text you're typing in an engine's input box is now saved whenever you switch sessions or close the app, along with your cursor position, and restored when you come back—the same behavior as the Mac app. Session history and per-session prompt history are also preserved on iOS, and tabs opened in past sessions stay listed in the tab switcher's back-history just as they do on the Mac.
- **iOS Routing Rules Editor**: Each engine's settings on iOS now include a Routing Rules editor, so link handling can be tuned without visiting a page. Rules are evaluated top to bottom and the first match wins, exactly like the Mac app; you can add, delete, and reorder rules and pick between open internally, open in a popup, ask each time, and open in Safari.
- **iOS Settings Parity**: The iOS Settings app now exposes the same behavior controls as the Mac. You can choose whether tabs survive relaunch (with Never Restore booting clean), set how many recently active tabs stay in the switcher's back-history, auto-switch to the nearest engine when an engine's last session closes, auto-create a session when opening an empty engine, and purge a deleted engine's website data. Prompt-history recording now honors the same per-trigger rules as the Mac—on submit, on clearing a draft, and on selection clear.
- **iOS Tab Switcher**: Double-tapping a page on iOS opens the recently active tabs ring—the same MRU switcher as the Mac's Tab History view. A quick double-tap jumps straight to the most recent tab; holding your finger down keeps the ring open so you can move to any recent tab, releasing over a card to switch with an expanding selection animation, or releasing outside to cancel. The second tap is intercepted before it reaches the page, so opening the ring never selects text or clicks a link. When the ring has more entries than fit on screen, holding your finger near the top or bottom edge scrolls through them. When the ring is set to two entries, a quick double-tap switches tabs directly with no ring shown.
- **iOS JavaScript Alert Cancel**: Website `alert()` dialogs on iOS now include a Cancel button alongside OK, so they can be dismissed the same way as other confirmations instead of requiring a tap on OK.
- **iOS Code Editor**: The action script editor on iOS now uses the same CodeMirror code editor as the Mac app, with JavaScript syntax highlighting, line numbers, code folding, and Quiper helper autocompletion, so custom action scripts are as easy to write on iPhone and iPad as they are on the Mac.
- **iOS Use Latest Default**: Action scripts and custom stylesheets on iOS can now follow Quiper's bundled engine templates. Turning on Use Latest Default keeps the script or stylesheet in sync with Quiper's version and locks the editor; turning it off hands control back, seeding your editable copy from the template.
- **iOS Add Engine from Templates**: The Add Engine button on iOS now offers a blank engine, Quiper's bundled engine templates—cloud and local-run engines grouped separately—or adding every remaining template at once, matching the Mac app's Add Service menu.

### Changed

- **Dock Icon Toggles Visibility**: Clicking Quiper's Dock icon while it is already active and on screen now hides the window, and clicking it again brings Quiper back. Clicking the Dock icon from another app still brings Quiper forward as before.
- **Settings Shortcut Moved**: Quiper's own Settings moved from `Cmd+,` to `Cmd+Shift+,` so `Cmd+,` can drive the engine Settings action. The status menu, in-app menu, Shortcuts settings reservation, and all documentation now reflect the new binding.
- **Fullscreen-aware Shortcuts**: While an element is fullscreen in its own space, global shortcuts only reveal Quiper in the current space; they no longer switch engines, sessions, or toggle the overlay, and Quiper stays hidden during fullscreen playback.
- **Release-aware Nightly Builds ([integration_delivery.yml](.github/workflows/integration_delivery.yml))**: Scheduled nightly builds now compare against the most recent release of any kind—nightly, beta, or stable—instead of only the previous nightly. A recent beta or stable release that already covers the latest code skips an unnecessary rebuild, and periodic rebuilds still run when the last release is older than 72 hours.

### Fixed

- **Engine Shortcuts After Setting Global Shortcut**: Setting the Show/Hide Quiper shortcut in Settings no longer makes every engine's dedicated shortcut behave as a plain Show/Hide toggle until relaunch. Engine shortcuts keep opening their own engine—and hiding Quiper only when it is showing that engine—no matter when the global shortcut is set.
- **Adaptive Load Error Panel**: The load error panel now follows light and dark mode as the system appearance changes, instead of keeping the background color it was created with—which previously left white error text on a light panel in dark mode.
- **Stable Expanded Selectors**: Changing the selected session or engine while a selector is expanded no longer shifts the open panel mid-interaction. Expanded panels still follow the window when it moves or resizes near screen edges and re-anchor to the current selection each time they reopen.
- **iOS Appearance Backgrounds**: Web pages, sessions, and the action-script editor on iPhone and iPad now keep the correct light or dark background in every state, so dark mode no longer shows white or mismatched areas behind content while loading or after switching appearance.
- **iOS Adaptive Toolbar**: The floating control bar now sits on a single row whenever it fits—such as on wider screens in landscape or on iPad—and stacks into rows only when there isn't room, instead of deciding by orientation alone.
- **iOS Full-Page Settings**: Opening Settings now presents it as a full page instead of a floating form sheet, most visible on iPad.
- **Gemini Transparent Background**: The bundled Gemini template now makes all of Gemini's background layers transparent, so Quiper's theme colors show through instead of Gemini's opaque backdrop.
- **Microphone and Camera Permission Prompts**: When a website requests microphone or camera access, Quiper now asks macOS for the matching system permission and only grants the page if the user allows it. Hardened-runtime camera and audio-input entitlements are restored so notarized builds can complete capture after approval.
- **iOS Delete Confirmations Show Cancel**: The delete and discard-changes confirmations on iOS now present a proper Cancel option alongside the destructive action. On iOS 26 the system hides Cancel buttons in action sheets, so these confirmations use alerts instead, where both buttons are always visible.
- **iOS Bottom Bar During Tab Switch**: The bottom bar now appears the moment an engine is selected in the tab switcher, before the zoom transition begins, instead of only after it finishes. Its engine name and active session slot reflect the selected tab immediately, so the bar shows the tab that is coming into view rather than the one being left.

## [4.6.2] - 2026-08-02

### Changed

- **Clockwise Loading Border**: The top-bar loading border now advances clockwise around the active session.
- **Contextual Loading Indicators**: Loading uses the titlebar spinner when the top bar is always visible and the maximum-weight outer border spinner when the top bar auto-hides.

### Fixed

- **Documentation and Blog Browser Icons**: Documentation and blog pages now declare the Quiper logo as their browser favicon and Apple touch icon.
- **Categorized Web Load Errors**: Failed top-level navigations now show a session-persistent native error page with a friendly explanation and Retry action for network, DNS, timeout, security, redirect, HTTP, file, and WebKit process failures. The error page and web content use an exclusive session surface so they cannot render together.
- **Secure Engine Unlock Injection**: Fixed the first session opened immediately after unlocking a secured engine missing custom CSS and Quiper's prompt/input scripts until it was reopened. Newly unlocked webviews now use refreshed encrypted engine metadata and report metadata read failures clearly.
- **Expanded Selector Placement**: Expanded engine and session selectors now follow the window when its position or size changes and remain fully within the active screen's visible area.

## [4.6.1] - 2026-07-28

### Fixed

- **Interactive Session Find Bars**: Find-bar fields and buttons now receive clicks correctly, while clicks on the bar background are consumed instead of passing through to the underlying webpage.

## [4.6.0] - 2026-07-28

### Added

- **About Command in Embedded Help Menu**: Added “About Quiper” to the Help submenu available from the in-window ellipsis menu when Quiper is configured to stay out of the Dock.
- **Kimi Engine Template**: Added Kimi with synced prompt focusing, transparent page and content layers, authentication routing, and default shortcuts for starting chats, sharing conversations, and toggling history.
- **Qwen Engine Template**: Added Qwen Studio with synced prompt focusing, transparent styling, authentication routing, and default shortcuts for starting new or temporary chats, sharing conversations, and toggling history.
- **Engineering Blog**: Added an extensible VitePress blog at `/blog/` with automatic post listings, page-specific social metadata, and the first article, “Why I Built Spotlight for AI.”
- **Global Engine Number Shortcuts**: The primary modifier configured for Go to engine 1–10 can now be enabled system-wide from General settings. Derived shortcuts appear read-only beside each eligible engine's launch shortcut, and recording an engine's matching number shortcut offers to enable the global behavior.
- **Engine Launch Hotkey in Engines Settings**: Each engine's global launch shortcut can now be set from the engine header (alongside icon, name, and URL), in addition to the Shortcuts tab.
- **Engine Shortcuts as Toggle**: New Shortcuts setting so each engine's global shortcut toggles Quiper—show and select the engine, or hide when that engine is already active and focused. Defaults on for new installs; existing installs get a one-time opt-in prompt.
- **Prompt Recording Feedback**: Choose between a blue glowing spinner and a moving gray dashed outline around the prompt composer while history recording is active. Saving a prompt produces a matching ripple or acknowledgment bounce. The indicator can also be hidden and responds immediately to global and per-session recording changes.
- **Independent Selector Display Modes**: Engine and session selectors can now be configured separately as Expanded, Compact, or Auto. On upgrade, the previous shared choice is migrated once into both settings, and subsequent saves contain only the new per-selector fields.
- **Secure Engine Metadata Storage**: Encrypted engine metadata (URL, icon, scripts, CSS, routing rules, shortcuts, and prompt preservation) is now stored in the secure bundle, leaving only the name and lock behavior in unencrypted settings. Legacy engines display a settings-list indicator and can be migrated through a launch wizard or automatically the next time they unlock.
- **Settings Lock Overlay**: Locked engines now display a lock icon in the sidebar list and icon picker. Selecting a locked engine in settings reveals the same embedded biometric console used in the main window—Touch ID authenticates inline, then retrieves the secure key and mounts the volume before the settings detail appears.
- **Complete UUID-based Engine Identification**: Migrated all engine identification from URL strings to UUIDs throughout the codebase for consistent and secure service selection.

### Changed

- **Engine Template Ordering**: Built-in engine templates now list remote services first and local services second, with both groups alphabetized.

### Fixed

- **Session-scoped Find Bars**: Find bars now belong to their individual web sessions, preserving each session's search visibility and focus across tab switches without appearing over or searching another session.
- **Lock Overlay Engine Name & Password Fallback ([LockOverlayView.swift](Quiper/Components/LockOverlayView.swift))**: Lock overlay now names the engine being unlocked and releases the active biometric context before falling back to password authentication, so the "Use Password... ⌘P" button works reliably.
- **Qwen Template Transparency**: Made Qwen's full-window application layers transparent so the engine matches Quiper's overlay appearance.
- **Digit Modifier Conflict Detection**: Recording a session or engine number modifier now detects existing modifier-plus-digit shortcuts, including global, engine-launch, app, custom-action, primary, and alternate bindings.
- **Unified Version Ordering**: Software updates and version-aware settings migrations now share one comparison contract, with suffixed builds ordered after their stable base and numeric build numbers breaking ties consistently.
- **Consistent Migration Eligibility**: Prompted and automatic settings migrations now share one conservative version policy, defer data written by newer or unrecognized app versions, and preserve the source version during unrelated saves.

## [4.5.0] - 2026-07-21

### Added

- **First-Class Settings Code Editor**: Replaced the basic script and stylesheet fields with a full-featured editor providing line numbers, parsed JavaScript and CSS highlighting, indentation, bracket matching, folding, search, multiple selections, and contextual completions. Files opened in an external editor now update live in Settings, with an explicit choice when internal and external edits conflict.
- **Secure Storage Format Migration ([SparseBundleMigrationManager.swift](Quiper/Components/SparseBundleMigrationManager.swift), [App.swift](Quiper/App.swift), [WebViewManager.swift](Quiper/Components/WebViewManager.swift))**: Added a one-time upgrade path from legacy `hdiutil` sparse bundles to modern `diskutil` storage. Users with legacy secured engines see a launch prompt to upgrade all of them; unlocking a legacy engine also offers a per-engine upgrade. Migration backs up session data, recreates the encrypted volume with the same Keychain passphrase, restores data, verifies the result, and rolls back on failure.
- **Prompt Input and Custom CSS Template Sync ([Settings.swift](Quiper/Settings.swift), [SettingsView.swift](Quiper/SettingsView.swift), [WebViewManager.swift](Quiper/Components/WebViewManager.swift))**: Added a per-engine **Use Latest Default** switch for template-backed prompt input selectors and custom stylesheets. Synced resources automatically follow the latest values bundled with Quiper and remain read-only; disabling sync creates an editable local copy of the current default. New bundled engines start in sync, while existing saved engines keep their current custom values until sync is enabled.
- **Spotlight Privacy for Secured Engines ([SpotlightExclusion.swift](Quiper/Components/SpotlightExclusion.swift), [EncryptedVolumeManager.swift](Quiper/Components/EncryptedVolumeManager.swift))**: Secured engine storage is now excluded from Spotlight indexing when volumes are created or mounted, with existing secured engines refreshed automatically at launch.

### Changed

- **Reproducible Settings Editor Builds**: Xcode and CI now rebuild the bundled settings editor from locked dependencies, and CI rejects stale generated assets.
- **Encrypted Volume Management ([EncryptedVolumeManager.swift](Quiper/Components/EncryptedVolumeManager.swift))**: New secure volumes are created with `diskutil image create`. Mount operations route by bundle format: legacy bundles use `hdiutil attach` until migrated; modern bundles use `diskutil image attach`. Volume eject continues to use `diskutil eject`.
- **Prompt Input Naming ([SettingsView.swift](Quiper/SettingsView.swift), [engines.md](docs/engines.md))**: Renamed the former **Prompt Element** settings section to **Prompt Input** and clarified its selector guidance to better describe the editable field Quiper targets and focuses.
- **Nightly Release Delivery ([integration_delivery.yml](.github/workflows/integration_delivery.yml), [build-app.sh](build-app.sh))**: Nightly releases now publish immediately when `main` changes, periodically rebuild after 72 hours, skip unnecessary scheduled builds, derive versions from the latest stable release, and remove superseded nightly releases.

### Fixed

- **Unified HUD List Selection ([PromptHistoryHUDView.swift](Quiper/Components/PromptHistoryHUDView.swift), [ModifierHUDView.swift](Quiper/Components/ModifierHUDView.swift))**: Hovering a Prompt History or Control Center list item now moves the actual keyboard selection to that item, so Enter, `Cmd+C`, and other selection actions consistently target the visibly highlighted row.
- **Compact Selector Expansion Reliability ([CollapsibleSelector.swift](Quiper/CollapsibleSelector.swift))**: Prevented session and engine selector panels from becoming permanently stuck open during rapid collapse and re-expansion. Expansion state now comes directly from the selector-owned panel attached to the main window, while collapsing detaches that ownership before the fade animation so later expansions cannot be cleared by stale animation completion work.
- **HUD Overlay Behavior ([PromptHistoryHUDView.swift](Quiper/Components/PromptHistoryHUDView.swift), [MainWindowController+Actions.swift](Quiper/MainWindowController+Actions.swift), [MainWindowController+InputHandling.swift](Quiper/MainWindowController+InputHandling.swift), [MainWindowController.swift](Quiper/MainWindowController.swift))**: Fixed long prompt history entries widening the Prompt History HUD instead of truncating, and kept Prompt History, Control Center, and Tab History HUDs ordered above the main window when it is clicked.
- **Control Center Focus Restoration ([ModifierHUDView.swift](Quiper/Components/ModifierHUDView.swift), [MainWindowController+Actions.swift](Quiper/MainWindowController+Actions.swift), [MainWindowController+InputHandling.swift](Quiper/MainWindowController+InputHandling.swift))**: Fixed keyboard focus becoming unreliable after repeatedly opening and closing Control Center, including when it is dismissed with Escape or used to switch sessions.
- **Consistent Toolbar and Selector Tooltips ([QuickTooltip.swift](Quiper/QuickTooltip.swift), [MainWindowController.swift](Quiper/MainWindowController.swift), [CollapsibleSelector.swift](Quiper/CollapsibleSelector.swift))**: Standardized toolbar and selector tooltips, added readable shortcut hints, eliminated flicker during adjacent hover transitions, and preserved session titles when lazily restored tabs are reopened.
- **ChatGPT Template Compatibility ([Settings.swift](Quiper/Settings.swift))**: Refreshed ChatGPT's prompt input selector and History action for current page layouts, including the logged-out search experience.
- **Uninterrupted Template Validation ([Constants.swift](Quiper/Constants.swift), [App.swift](Quiper/App.swift), [UpdateManager.swift](Quiper/UpdateManager.swift))**: Prevented onboarding, update, and migration prompts from interrupting template-validation sessions and restored the Control-Space overlay fallback used during validation.
- **Safe Volume Mounting and Unmounting ([EncryptedVolumeManager.swift](Quiper/Components/EncryptedVolumeManager.swift))**: Added tracking of active mount/unmount operations to prevent concurrent races, and implemented automatic cleanup/retry logic when a mount point reports "resource busy".
- **Lock Overlay Double-click Safeguards ([LockOverlayView.swift](Quiper/Components/LockOverlayView.swift))**: Added state checks to prevent spawning duplicate biometric or password fallback authentication prompts when clicking the unlock action multiple times.
- **Secure Storage Unlock Regression ([EncryptedVolumeManager.swift](Quiper/Components/EncryptedVolumeManager.swift), [LockOverlayView.swift](Quiper/Components/LockOverlayView.swift))**: Fixed false "Incorrect passphrase" errors after successful Touch ID authentication by routing legacy and modern sparse bundles to the correct mount tool. The lock overlay now clears the biometric success state when mount or migration fails.


## [4.4.1] - 2026-07-06

### Added

- **Tab History Switcher Documentation ([tab-history.md](docs/tab-history.md))**: Added a dedicated documentation page covering the MRU Tab History HUD switcher, and linked it from the daily workflow guide and docs sidebar.
- **Domain Routing Rules Documentation ([engines.md](docs/engines.md))**: Documented the unified, ordered Domain Routing Rules editor that replaced the legacy Friend Domains and Associated Domains lists, covering same-origin priority, top-to-bottom rule matching, the Internal/Popup/Prompt/Safari actions, and the "Remember my choice for this domain" prompt behavior.

### Fixed

- **Iframe Content Routing Prompts ([WebViewManager.swift](Quiper/Components/WebViewManager.swift))**: Fixed an issue where embedded subframes (like the Google Sign-In button iframe) would match routing patterns (e.g. `accounts.google.com`) and trigger a "Security & Routing" dialog. Added a check to enforce that routing rules only evaluate on main frame navigations, permitting standard cross-origin widgets inside iframes to render natively.

## [4.4.0] - 2026-07-05

### Added

- **MRU Tab History HUD Switcher**: Added the ``Cmd + ` `` (forward) and ``Cmd + Shift + ` `` (backward) MRU tab history navigation ring, with a configurable history ring size (2-10) in settings.
- **Child Window Overlay HUDs**: Transitioned the Tab History, Prompt History, and Control Center HUDs into borderless child overlay panels (`NSPanel`). The HUDs can now overflow parent window bounds without cropping, center dynamically, and automatically clamp to screen monitor boundaries.
- **Dynamic HUD Window Tracking**: Automatically reposition and realign visible HUD windows in real-time as the parent window is moved or resized.
- **Reciprocal HUD Dismissal**: Mutual dismissal logic between all three HUD panels to automatically close other active overlays when a new one is opened.
- **Repeating Cycling Safeguards**: Stop keyboard repeat cycles automatically at the oldest card (when forward cycling) and the first card (when backward cycling).
- **Unified HUD Styling**: Realigned Prompt History and Modifier HUD design hierarchies (shadows on base view, rounded crop/borders on visual effect view, transparent containers) to eliminate square bleeding background artifacts behind rounded corners.

## [4.3.1] - 2026-07-01

### Fixed

- **About Panel Rendering in Front of Overlay ([App.swift](Quiper/App.swift))**: Fixed the About panel appearing behind Quiper's floating overlay window. The "About Quiper" menu item now triggers a custom action that activates the app and raises the About panel's window level to `.modalPanel`, which is above the `.floating` level used by Quiper's overlay.
- **HUD Layout After Hidden Resize ([PromptHistoryHUDView.swift](Quiper/Components/PromptHistoryHUDView.swift), [ModifierHUDView.swift](Quiper/Components/ModifierHUDView.swift))**: Fixed the Prompt History and Control Center HUDs not adjusting their layout when the window was resized while they were hidden. Calling `layoutContainerCard` explicitly in `show()` ensures the container is correctly positioned against the updated bounds the moment either HUD reappears.
- **Window Drag Titlebar Auto-Hide ([DraggableView.swift](Quiper/DraggableView.swift), [EmptyStateView.swift](Quiper/Components/EmptyStateView.swift), [MainWindowController.swift](Quiper/MainWindowController.swift), [MainWindowController+HeaderVisibility.swift](Quiper/MainWindowController+HeaderVisibility.swift))**: Fixed the titlebar hiding mid-drag when in auto-hide mode. Added `isWindowBeingDragged` tracking via `onWindowDragBegan`/`onWindowDragEnded` callbacks on `DraggableView` and `EmptyStateView`, and included the flag in the `shouldShowHeaderIfHidden` condition so the header stays visible for the entire drag.
- **Window Drag Position Drift ([DraggableView.swift](Quiper/DraggableView.swift), [EmptyStateView.swift](Quiper/Components/EmptyStateView.swift))**: Fixed the window drifting away from its initial grab point during rapid mouse movement. Replaced `NSWindow.performDrag(with:)` with manual drag tracking: `mouseDown` records the initial screen-space cursor position and window origin; `mouseDragged` recomputes the window position from that fixed anchor on every event, so any mid-drag `setFrame` calls from layout code cannot accumulate into drift.
- **Stale Open-State in Expanded Session Selector After Close ([CollapsibleSelector.swift](Quiper/CollapsibleSelector.swift))**: Fixed the expanded session selector continuing to show a just-closed tab as open. `refreshInstantiationState()` now rebuilds `customInstantiatedStates` and `customLockedStates` on the expanded control before triggering redisplay, so the closed tab's indicator clears immediately without needing a collapse/expand cycle.
- **Sub-Window Shortcuts Intercepted by Main Window ([MainWindowController+InputHandling.swift](Quiper/MainWindowController+InputHandling.swift))**: Fixed Quiper swallowing keyboard shortcuts (e.g., `Cmd+W`) intended for an open sub-window (such as an image opened in a new window). The local event monitor's `handleCommandShortcut` path now respects the existing `hasModalWindow` / `skipModalCheck` guard — matching the behaviour already applied to `handleFlagsChanged` — so all interactions are passed through to the sub-window when it is key.

## [4.3.0] - 2026-06-27

### Added

- **Template Action Script Sync ([Settings.swift](Quiper/Settings.swift), [SettingsView.swift](Quiper/SettingsView.swift), [ShortcutsSettingsView.swift](Quiper/ShortcutsSettingsView.swift))**: Added a per-engine action script switch for template-backed actions that runs Quiper's latest bundled default script automatically while in sync, with a read-only editor state and one-time migration prompt for older settings.
- **Settings App Version Tracking ([SettingsModels.swift](Quiper/SettingsModels.swift))**: Persisted the writing Quiper version in settings JSON so future releases can apply version-aware migrations.
- **Prompt History Limit ([Settings.swift](Quiper/Settings.swift), [SettingsView.swift](Quiper/SettingsView.swift), [WebViewManager.swift](Quiper/Components/WebViewManager.swift))**: Added a Prompt History setting that keeps only the most recent prompts per session, defaults to 10, and supports user-selected limits from 1 to 50.
- **Default Engine Template Refresh ([Settings.swift](Quiper/Settings.swift), [default-template-validation.md](docs/default-template-validation.md))**: Updated built-in action scripts and focus selectors for current chatbot UIs, added Z.ai and DeepSeek templates, and documented the repeatable dev-only validation workflow.
- **Unlock Status Delay ([WebViewManager.swift](Quiper/Components/WebViewManager.swift))**: Added a 1-second loading step with the status message "Loading secure session..." after mounting the secure engine volume to provide a smooth transition.
- **Lazy Loading of Background Tabs ([WebViewManager.swift](Quiper/Components/WebViewManager.swift), [MainWindowController.swift](Quiper/MainWindowController.swift), [MainWindowController+Actions.swift](Quiper/MainWindowController+Actions.swift))**: Defer the `load()` operation of hidden background tabs on app launch or engine unlock. Background tabs are only loaded once the user switches to them, preventing concurrent process spawning and disk contention.
- **Session Trash Button ([MainWindowController.swift](Quiper/MainWindowController.swift), [MainWindowController+Selectors.swift](Quiper/MainWindowController+Selectors.swift), [MainWindowController+Actions.swift](Quiper/MainWindowController+Actions.swift), [MainWindowControllerTests.swift](QuiperTests/MainWindowControllerTests.swift))**: Added a premium hover-sensitive trash button positioned between the reload/stop button and the session segmented control. Clicking the trash button closes the active session (matching the behavior of `Cmd+W`). Included comprehensive unit tests to verify button initialization and action bindings.
- **Escape Key Stop Loading Shortcut ([MainWindowController+InputHandling.swift](Quiper/MainWindowController+InputHandling.swift), [MainWindowControllerTests.swift](QuiperTests/MainWindowControllerTests.swift))**: Configured the `Escape` key (`kVK_Escape`) to stop page loading when the active session's webview is loading. Swallows the keypress event only when active, allowing normal escape key operations in other states. Included unit tests to verify event-swallowing behavior under loading and idle webview states.
- **Toolbar Buttons Tooltips ([MainWindowController.swift](Quiper/MainWindowController.swift), [NavigationButtonGroup.swift](Quiper/NavigationButtonGroup.swift), [MainWindowControllerTests.swift](QuiperTests/MainWindowControllerTests.swift))**: Added descriptive, user-friendly tooltips to all non-selector toolbar buttons, including the Back/Forward navigation capsule buttons ("Go Back", "Go Forward"), the new trash button ("Close Current Session"), the session actions ellipsis button ("Session Actions"), and the manual engine lock button ("Lock Engine"). Added unit tests to assert correct tooltip values.
- **Persistent Prompt History ([Settings.swift](Quiper/Settings.swift), [SettingsView.swift](Quiper/SettingsView.swift), [SettingsModels.swift](Quiper/SettingsModels.swift), [MainWindowController.swift](Quiper/MainWindowController.swift), [MainWindowController+Selectors.swift](Quiper/MainWindowController+Selectors.swift), [MainWindowController+Actions.swift](Quiper/MainWindowController+Actions.swift))**: Added a configurable global setting to record prompt history per-session, along with a toolbar button (`clock.arrow.circlepath`) displaying a pop-up context menu to view and restore past prompts, toggle prompt history recording per-session, or clear history.
- **Headless macOS Code Signing & Apple Notarization ([.github/workflows/integration_delivery.yml](.github/workflows/integration_delivery.yml) & [build-app.sh](build-app.sh))**: Added robust support for cryptographically signing and notarizing builds natively via GitHub Actions.
  - **Dynamic Extraction**: Extracts signing identities and team IDs dynamically from your imported `.p12` certificate.
  - **Notarization & Stapling**: Automatically submits builds to Apple's Notarization Service (`xcrun notarytool`) and staples cryptographic tickets to the `.app` bundle, allowing users to run downloaded releases with a simple one-click confirmation.
  - **Hardened Runtime**: Integrates macOS Hardened Runtime (`--options runtime`) required for secure Apple distribution.
  - **Fallback Security**: Automatically and gracefully falls back to ad-hoc signing (`-`) and skips notarization with diagnostic logs on standard Pull Requests or local development builds.

### Changed

- **CI/CD Delivery Format ([.github/workflows/integration_delivery.yml](.github/workflows/integration_delivery.yml))**: Upgraded delivery artifacts for a premium distribution experience.
  - **DMG & ZIP Separation**: Separated the workflow output into independent, raw `.dmg` and `.zip` uploads, completely bypassing GitHub's default double-compression of release assets.
  - **Native Drag-to-Install**: Packages the application into a standard macOS DMG disk image (`.dmg`) using `hdiutil` in the delivery workflow, providing a native macOS drag-to-install experience.

### Fixed

- **Prompt History Backspace Recording ([WebViewManager.swift](Quiper/Components/WebViewManager.swift))**: Fixed prompt history recording after ordinary Backspace/Delete edits by making clear-type detection transaction-scoped instead of sticky across later submits. Also removed raw prompt text from diagnostic logs.
- **Compact HUD Sizing ([PromptHistoryHUDView.swift](Quiper/Components/PromptHistoryHUDView.swift), [ModifierHUDView.swift](Quiper/Components/ModifierHUDView.swift))**: Updated the Prompt History and Control Center HUDs to fit inside smaller Quiper windows without expanding the window or clipping off-screen.
- **Prompt Reset Overwrite Detection ([WebViewManager.swift](Quiper/Components/WebViewManager.swift), [MainWindowControllerTests.swift](QuiperTests/MainWindowControllerTests.swift))**: Refined WebKit selection tracking to use transaction-based state capture and whitespace-normalized comparison, ensuring that prompt overwrites following a select-all (`Cmd+A`) are correctly recorded and mapped to settings triggers. Added corresponding unit tests.
- **Unified HUD Item Layout and Shortcut ([PromptHistoryHUDView.swift](Quiper/Components/PromptHistoryHUDView.swift), [SettingsPickers.swift](Quiper/Components/SettingsPickers.swift), [MainWindowController+InputHandling.swift](Quiper/MainWindowController+InputHandling.swift))**: Redesigned prompt history list items to combine action icons and keyboard shortcuts into unified pill-shaped buttons (`[ 📄 ⌘C ]` and `[ 🗑️ ⌘⌫ ]`). Updated the settings option label to "Clear / Overwrite" for clarity. Added `Cmd+Y` keyboard shortcut to toggle the HUD overlay.
- **Case-Sensitivity Alignment ([EncryptedVolumeManager.swift](Quiper/Components/EncryptedVolumeManager.swift))**: Changed the SparseBundle mount point directory casing to match WebKit's uppercase UUID naming format, resolving mount issues and avoiding data leaks on case-sensitive APFS volumes.
- **Stale Prompt Resolution ([WebViewManager.swift](Quiper/Components/WebViewManager.swift))**: Fixed an issue where programmatically-cleared prompts would reappear in the input field when switching sessions. Transitioned the input tracker to a 100% event-driven architecture using a document start script (`.atDocumentStart`) to intercept prototype setters and dispatch a custom `'quiper-value-set'` event, completely eliminating the need for periodic interval polling.
- **Control Center HUD Readability ([ModifierHUDView.swift](Quiper/Components/ModifierHUDView.swift))**: Resolved a critical readability issue in the Control Center HUD when the system is in Light Mode. Forced the HUD view to render using `.vibrantDark` appearance and resolved all dynamic layer colors (such as card background and separators) against the dark appearance context. Replaced the translucent card background with a high-opacity dark charcoal color to ensure text is fully readable against all background colors (even pure white or high-contrast split backgrounds).

## [4.2.0] - 2026-06-21

### Added

- **Per-Engine 'Preserve Prompt' Configuration ([Settings.swift](Quiper/Settings.swift), [SettingsView.swift](Quiper/SettingsView.swift), [SettingsModels.swift](Quiper/SettingsModels.swift))**: Added a configurable per-engine setting named "Preserve Prompt" with a premium card design and SF Symbols schematic transition graphic under the newly relocated "Prompt Element" (formerly "Focus Selector") settings section.
- **Caret Selection & Input State Restoration ([WebViewManager.swift](Quiper/Components/WebViewManager.swift), [MainWindowController.swift](Quiper/MainWindowController.swift), [MainWindowController+Actions.swift](Quiper/MainWindowController+Actions.swift))**: Added support for preserving and restoring draft prompts and precise caret selection ranges when switching engines/sessions or relaunching Quiper. Implemented a robust user-interaction tracking window (`mousedown`, `keydown`, `touchstart`) to filter out programmatic page updates (e.g. React mounts/render cycles) and force-restore the correct selection range until the user starts editing.

- **Engine Locking Shortcuts ([MainWindowController+InputHandling.swift](Quiper/MainWindowController+InputHandling.swift), [MainWindowController+Actions.swift](Quiper/MainWindowController+Actions.swift), [SettingsModels.swift](Quiper/SettingsModels.swift), [ShortcutsSettingsView.swift](Quiper/ShortcutsSettingsView.swift))**: Added native keyboard shortcuts for "Lock Current Engine" (`Cmd+Opt+L` by default) and "Lock All Secure Engines" (`Cmd+Opt+Shift+L` by default). Triggering this on an unencrypted engine seamlessly prompts the user and deep-links directly to that engine's Security tab in Settings.
- **Lock Screen Password Fallback Shortcut ([LockOverlayView.swift](Quiper/Components/LockOverlayView.swift))**: Added a `Cmd+P` shortcut binding to the engine lock screen to quickly bypass the biometric prompt and fallback to password entry. Upgraded the visual styling of the button to use premium badge layouts consistent with the Control Center HUD.
- **Modifier HUD Search and Keyboard Navigation ([ModifierHUDView.swift](Quiper/Components/ModifierHUDView.swift), [MainWindowController+InputHandling.swift](Quiper/MainWindowController+InputHandling.swift))**: Added an auto-focused search bar on top of the Modifier HUD, allowing users to filter engines/tabs dynamically as they type. Implemented keyboard navigation (`Up`/`Down` arrows to navigate filtered lists, `Enter` to select) and focus trapping (`Tab`/`Shift-Tab` within the search bar). Added a custom `FlippedStackView` to align small lists to the top of the scroll view.
- **Unit Testing for HUD Search ([MainWindowControllerModifierTests.swift](QuiperTests/MainWindowControllerModifierTests.swift))**: Added the `testModifierHUDSearchAndFiltering` unit test to verify search bar focus, filtering behavior, and keyboard event routing.

- **Visual Enhancements for Selectors ([SegmentedControl.swift](Quiper/SegmentedControl.swift), [CollapsibleSelector.swift](Quiper/CollapsibleSelector.swift), [MainWindowController+Selectors.swift](Quiper/MainWindowController+Selectors.swift))**: Upgraded the `CollapsibleSelector` with a proper capsule shape and pixel-perfect internal margins. Fixed the "ghost text" shadow rendering artifact by clearing native labels during custom drawing. Designed a dark-theme adaptive lock icon that automatically inverses the segment's text color brightness to guarantee perfect contrast. Corrected the popup displacement math to accurately model capsule curvature padding and lock icon dimensions, ensuring the expanded panel aligns flawlessly over its anchor button.

- **Privacy-Aware Secure Tab Persistence ([MainWindowController.swift](Quiper/MainWindowController.swift), [MainWindowController+Actions.swift](Quiper/MainWindowController+Actions.swift), [WebViewManager.swift](Quiper/Components/WebViewManager.swift))**: Extended the Tab Preservation feature to fully support Secure Engines without leaking URLs or browsing state to unencrypted preference files. Automatically serializes active secure tabs into an isolated `quiper_tabs.json` file securely housed inside the engine's encrypted 256-bit AES APFS sparsebundle. Restores tabs automatically upon successful biometric Touch ID unlock of the engine.
- **Tab Preservation & Relaunch Recovery ([SettingsModels.swift](Quiper/SettingsModels.swift), [Settings.swift](Quiper/Settings.swift), [WebViewManager.swift](Quiper/Components/WebViewManager.swift), [MainWindowController.swift](Quiper/MainWindowController.swift), [App.swift](Quiper/App.swift), [SettingsPickers.swift](Quiper/Components/SettingsPickers.swift), [SettingsView.swift](Quiper/SettingsView.swift))**: Added support for persisting open session tabs across application restarts and crashes. Users can configure this behavior inside General Settings with three policies: **Always Restore** (automatic serialization), **Ask on Exit** (interactive modal prompt to save or close tabs), and **Never Restore** (fresh session on every launch). Includes comprehensive unit tests in [TabSurvivalTests.swift](QuiperTests/TabSurvivalTests.swift).
- **Graphical Session Switching Picker ([SettingsPickers.swift](Quiper/Components/SettingsPickers.swift), [SettingsView.swift](Quiper/SettingsView.swift))**: Replaced raw checkboxes under Behavior in General Settings with a custom graphical card picker (`SessionSwitchingPicker`). It presents side-by-side interactive card layouts for **Auto-Switch** (automatic switching when closing the last tab of an engine) and **Auto-Create** (automatic tab creation when switching to an empty engine) with custom schematic diagrams of engine transitions and tab layouts.

### Changed

- **Optimized Tab Switching and Visibility ([WebViewManager.swift](Quiper/Components/WebViewManager.swift))**: Updated the session show/hide logic to toggle the `isHidden` property of session wrapper views rather than detaching them from the view hierarchy via `removeFromSuperview()`. This prevents visual blinking, WKWebView load cancellations, and web content process terminations during rapid navigation and startup restoration.
- **Behavior Section Styling Realignment ([SettingsView.swift](Quiper/SettingsView.swift))**: Aligned Behavior section headers and row icons to resolve dynamically via `.settingsResolved`, satisfying standard #2 of the settings styling guidelines.
- **Isolated Debug and Production Environments ([Constants.swift](Quiper/Constants.swift), [Launcher.swift](Quiper/Launcher.swift), [SecureStorageManager.swift](Quiper/Components/SecureStorageManager.swift), [EncryptedVolumeManager.swift](Quiper/Components/EncryptedVolumeManager.swift), [App.swift](Quiper/App.swift), [OnboardingWizard.swift](Quiper/Components/OnboardingWizard.swift), [WebKitCacheCleaner.swift](Quiper/Components/WebKitCacheCleaner.swift), [Main.swift](Quiper/Main.swift), [NotificationDispatcher.swift](Quiper/NotificationDispatcher.swift))**: Fully isolated the LaunchAgent plist labels, Keychain keys, and OS volume names between development builds and production builds. Development builds now use `com.quiper-dev.enginekey.*` for Keychain lookup, `com.<username>.quiper.dev.plist` for the LaunchAgent, and `QuiperDevEngine-*` as the mounted volume name, preventing cross-build collisions when importing configurations. Centralized the bundle identifier lookup through a single `Constants.BUNDLE_ID` static property across the entire codebase to avoid duplicated local queries.

### Fixed

- **Inactivity Auto-Lock Reliability ([MainWindowController.swift](Quiper/MainWindowController.swift), [MainWindowController+Actions.swift](Quiper/MainWindowController+Actions.swift))**: Fixed a security vulnerability where encrypted engines could remain mounted in the background due to App Nap or system sleep suspending the auto-lock timer, briefly exposing decrypted web view contents upon application wake/show. Added synchronous inactivity lock checks immediately upon window display, application activation, and workspace wake, and expanded the event monitor to track scroll and drag gestures so the app doesn't lock during active use.
- **Selector Lock Icon Synchronization ([MainWindowController+Actions.swift](Quiper/MainWindowController+Actions.swift))**: Fixed a bug where service selectors (both static and collapsible capsule modes) would fail to update their cached lock states when a secure engine was successfully unlocked or locked, causing them to display a stale lock icon. Added calls to `refreshServiceSegments()` during all lock and unlock flow transitions.
- **Keychain Password Desync Prevention ([SecureStorageManager.swift](Quiper/Components/SecureStorageManager.swift), [SettingsView.swift](Quiper/SettingsView.swift), [OnboardingWizard.swift](Quiper/Components/OnboardingWizard.swift))**: Fixed a severe data-loss edge case where if the macOS Keychain refused to save a newly generated 256-bit AES engine key (e.g., due to missing entitlements, Ad-Hoc signing transitions, or `errSecDuplicateItem` conflicts), the failure was silently ignored. The application would then proceed to create the encrypted `.sparsebundle` using the new key, but subsequent unlock attempts would fetch the older, stale key from the Keychain, resulting in an unrecoverable `hdiutil attach failed - Authentication error`. `saveKeyToKeychain` now strictly throws an error upon failure, immediately aborting the volume creation process before any mismatch can occur.
- **Encrypted Volume Deletion Cleanup ([SettingsView.swift](Quiper/SettingsView.swift))**: Fixed a critical edge case where deleting an encrypted engine via the Settings sidebar would silently fail to remove the underlying `.sparsebundle` file if the volume was currently mounted, leaving the file orphaned on disk while deleting its Keychain password. Volume deletion is now explicitly wrapped in a concurrent Task that successfully unmounts the volume before safely obliterating the file and Keychain entry.
- **Lock Overlay Error Exposing ([WebViewManager.swift](Quiper/Components/WebViewManager.swift))**: Removed a generic `"failed"` keyword filter in the biometric authentication catch block that previously swallowed critical `hdiutil` authentication mismatch errors. Users will now correctly see an informative error message overlay if their sparse bundle fails to attach due to a corrupted Keychain state, rather than being stuck on an unresponsive lock screen.

## [4.1.0] - 2026-06-15

### Added

- **Extended Background Leftover Cleanup ([WebKitCacheCleaner.swift](Quiper/Components/WebKitCacheCleaner.swift), [WebKitCacheCleanerTests.swift](QuiperTests/WebKitCacheCleanerTests.swift))**: Expanded the startup cache cleaner to automatically find and purge orphaned custom CSS files, focus selector files, action script directories, APFS sparsebundles, and secure Keychain password keys when their corresponding engines/services are deleted.

- **Settings Style Selection ([AppearanceSettingsView.swift](Quiper/AppearanceSettingsView.swift), [Settings.swift](Quiper/Settings.swift), [SettingsModels.swift](Quiper/SettingsModels.swift))**: Introduced a customizable "Settings Color Style" preference supporting **Colorful** (vibrant defaults) and **Classic** (clean monochrome) modes.
- **Settings Style Picker ([SettingsPickers.swift](Quiper/Components/SettingsPickers.swift))**: Created a custom picker display featuring side-by-side graphical layout previews for both Colorful and Classic modes.
- **Custom Colored Checkbox Toggle Style ([SettingsComponents.swift](Quiper/Components/SettingsComponents.swift))**: Added a custom SF Symbol-based `ColoredCheckboxToggleStyle` to customize settings checkboxes dynamically based on active styling.
- **Settings Styling Guidelines ([settings-styling.md](docs/settings-styling.md))**: Documented development standards for settings rows, state observation, and color resolution, and linked it in [AGENTS.md](AGENTS.md).
- **Comprehensive Unit Testing Suite ([FaviconFetcherTests](QuiperTests/FaviconFetcherTests.swift), [WebKitCacheCleanerTests](QuiperTests/WebKitCacheCleanerTests.swift), [SecureStorageManagerTests](QuiperTests/SecureStorageManagerTests.swift), [SettingsDirectoryMigratorTests](QuiperTests/SettingsDirectoryMigratorTests.swift))**: Added 31 unit tests verifying URL normalization, localhost resolution, WebKit cache cleaning filters, random key generation, Keychain errors, and Application Support directory migration.
- **Settings Directory Migrator ([SettingsDirectoryMigrator.swift](Quiper/Components/SettingsDirectoryMigrator.swift))**: Introduced a dedicated helper component to manage legacy Application Support directory migration independently of the main application lifecycle.
- **Interactive Onboarding Tips**: Introduced a premium, step-by-step onboarding guide (`GhostOnboardingManager`) with glassy physical keycap tooltips (`GhostOnboardingHUDView`) to help new users learn service/session selectors, shortcuts, and triggers on first launch.
- **Auto-start Detection**: Configured the LaunchAgent startup wrapper to pass a `--autostart` flag so the app remains hidden in the status bar at boot, showing the window only on explicit user launches.
- **Comprehensive Documentation Site**: Migrated extensive setup guides, engine management instructions, and troubleshooting tables from the README into a dedicated VitePress documentation site hosted on GitHub Pages.
- **In-App Documentation Shortcuts ([App.swift](Quiper/App.swift), [StatusBar.swift](Quiper/StatusBar.swift), [SettingsView.swift](Quiper/SettingsView.swift))**: Added native "Documentation" link shortcuts inside the main `Help` menu, the session selector's "..." dropdown menu, the macOS Status Bar menu, and the General Settings pane.
- **Window on All Spaces Toggle ([AppearanceSettingsView.swift](Quiper/AppearanceSettingsView.swift), [MainWindowController.swift](Quiper/MainWindowController.swift), [App.swift](Quiper/App.swift))**: Added a new setting under Appearance -> Window allowing the user to configure the Quiper main window to stay visible across all macOS desktop spaces.

### Changed

- **Decomposed SettingsComponents ([SettingsComponents.swift](Quiper/Components/SettingsComponents.swift), [SettingsPickers.swift](Quiper/Components/SettingsPickers.swift))**: Split custom picker controls out of the primary components file into a dedicated pickers file to improve organization and build times.
- **Instant Settings Style Re-rendering ([SettingsComponents.swift](Quiper/Components/SettingsComponents.swift), [UpdatesSettingsView.swift](Quiper/UpdatesSettingsView.swift))**: Added `@ObservedObject` references to Settings inside custom components so changes apply immediately.
- **FaviconFetcher and WebKitCacheCleaner Refactoring ([FaviconFetcher.swift](Quiper/Components/FaviconFetcher.swift), [WebKitCacheCleaner.swift](Quiper/Components/WebKitCacheCleaner.swift))**: Refactored URL normalization, resolution checks, and orphaned-store filtering logic from private to internal static functions, enabling isolated logic validation without UI overhead.
- **App Directory Migration Delegation ([Main.swift](Quiper/Main.swift))**: Updated the application entry point to delegate legacy path migrations to the new `SettingsDirectoryMigrator` helper.
- **Streamlined Landing Page**: Completely rewrote the `README.md` to serve as a focused, compelling landing page highlighting core features, visual galleries, and security audits, while delegating deep-dive technical configuration guides to the official documentation site.
- **Custom CSS and Appearance Separation**: Cleaned up the documentation architecture by relocating Custom CSS injection guides out of the general "Appearance" page and correctly associating them with the "Managing Engines" guide where they are configured.

### Fixed

- **macOS Checkbox Rendering Bug**: Replaced native checkbox toggles in Settings with the custom symbol-based toggle style to prevent solid black background rendering.
- **Danger Zone and Button Readability**: Ensured warning sections (Danger Zone) remain bright red and primary buttons (e.g., Check for Updates) remain fully colored and legible under both color styles.
- **Native Fullscreen Space Jump**: Fixed an issue where activating Quiper via the global hotkey on top of a native macOS fullscreen space (e.g., a fullscreen video in Safari/Firefox) caused a space transition/jump back to the last active normal space. The overlay window now always maintains its collection behavior as `.canJoinAllSpaces` when hidden, transitioning to `.moveToActiveSpace` only while visible to properly align with space switching preferences without triggering space jumps.
- **Space-switching global hotkey behavior ([App.swift](Quiper/App.swift))**: Fixed an issue where switching to another desktop Space and hitting the global shortcut would close the window on the original Space rather than bringing it to the active Space. The shortcut now checks `isOnActiveSpace` to ensure the window is correctly shown on the active Space on the first press.
- **Nightly and Beta Tag Loop Resolution ([integration_delivery.yml](.github/workflows/integration_delivery.yml), [build-app.sh](build-app.sh))**: Fixed an issue where nightly and beta builds would pull previous nightly release tags as their version base, resulting in a feedback loop that prepended hyphens and appended run numbers (e.g., `nightly-----v4.0.0-660-666-667-668-669`). Restructured the `git describe` command to target only release tags starting with `v*`.
- **Auto-focus on window show ([MainWindowController.swift](Quiper/MainWindowController.swift))**: Fixed input auto-focus failing for certain engines (notably Gemini) when showing the window from the hidden state. The root cause was WebKit's web content process losing its native activation after the window was ordered out, causing JavaScript `.focus()` calls to be silently ignored. The fix traverses WKWebView's internal subviews to find the deepest responder-eligible view and makes it first responder directly, cleanly re-establishing the focus chain with no side effects.

## [4.0.0] - 2026-05-29

### Added

- **Premium External Code Editor with Finder & Clipboard Integration ([SettingsView](Quiper/SettingsView.swift))**: Completely replaced the basic, raw textboxes for Action Scripts, Custom CSS, and Focus Selectors inside Settings with a highly premium, read-only syntax-highlighted code container (`HighlightedCodeContainer`).
  - **Edit**: Launches the default text editor of your choice (VS Code, Zed, Sublime Text, Cursor, etc.), generating the file dynamically on disk.
  - **Reveal**: Directly launches Finder and highlights the specific config file on disk.
  - **Copy Path**: Copies the absolute file path to the macOS clipboard.
  - **Top-Left Pinning**: Enforced strict top-leading alignment using a `GeometryReader` container, ensuring short scripts are cleanly pinned to the top-left rather than being centered.
- **Dynamic Regex Syntax Highlighter ([SyntaxHighlighter](Quiper/SyntaxHighlighter.swift))**: Engineered a lightweight, zero-dependency tokenization engine inside pure Swift that uses a Monokai-inspired dark palette. Includes custom parsing rules for both JavaScript (control statements, keywords, type references, functions, variables, strings, comments) and CSS (selectors, properties, units, value keywords, comments, punctation).
- **Storage and Syntax Highlighting Unit Tests ([SyntaxHighlighterTests](QuiperTests/SyntaxHighlighterTests.swift))**: Added robust testing suites validating JavaScript/CSS parsing layers and temporary directory isolation.

- **WebKit Legacy Data Onboarding ([OnboardingWizard](Quiper/Components/OnboardingWizard.swift))**: Added a premium, glassmorphic welcome onboarding wizard shown on first run of Quiper 4.0.0. Enables users to selectively migrate legacy shared cookies, databases, and localStorage from pre-4.0 environments into isolated, per-engine workspace directories.
- **Biometric Enclave SparseBundle Provisioning**: Integrates automated Keychain creation and 256-bit AES APFS SparseBundle initialization within the onboarding sequence, allowing users to secure sensitive engines with TouchID directly from launch.
- **Engine Web Data Settings Management ([SettingsView](Quiper/SettingsView.swift))**: Added a premium, isolated Web Data management sidebar choice for each engine. It features database storage paths, copy-to-clipboard, "Show in Finder" action, and locked security cards for encrypted storage engines.
- **Dynamic Live Reload Pipeline ([WebViewManager](Quiper/Components/WebViewManager.swift))**: Implemented a unified `.webDataCleared` notification system that completely tears down the active WebViews, cleans up orphaned directory files on disk, and seamlessly re-instantiates active sessions back to a clean sign-in state dynamically.
- **Automatic WebKit Cache Purging on Delete ([SettingsView](Quiper/SettingsView.swift))**: Integrates the native `WKWebsiteDataStore.remove(forIdentifier:)` API in the service deletion workflow to immediately wipe all cookies, databases, and localStorage cache folders from your Mac when an engine is removed.
- **Test Suite Directory Isolation ([WebViewManager](Quiper/Components/WebViewManager.swift))**: Forces unit and UI tests running under the test harness (such as XCTest) to use in-memory `WKWebsiteDataStore.nonPersistent()` instances, completely preventing persistent directories from cluttering your global host cache folder.
- **Seamless Session Data Migration ([SecureDataMigrationManager](Quiper/Components/SecureDataMigrationManager.swift))**: Implemented a highly sophisticated and completely seamless migration manager that allows users to preserve their active login sessions, cookies, and local storage when transitioning an engine between standard and secured (encrypted) states. Presents an interactive, premium confirmation dialog to let the user choose whether to transfer data or start with a clean slate, fully protecting their session state.
- **Async Data Migration HUD Loader ([SettingsView](Quiper/SettingsView.swift))**: Added an extremely premium, hardware-accelerated glassmorphic progress HUD overlay with thin blur materials to block all settings interactions during long-running async migration stages. Displays step-by-step descriptive process logs (e.g., "Creating encrypted volume...", "Transferring session data...") to inform the user exactly what is happening in real-time.
- **Settings Window Interaction Shielding ([App.swift](Quiper/App.swift))**: Implemented NSWindowDelegate `windowShouldClose` delegate monitoring on the Settings window. Prevents closing the Settings pane (via CMD+W, menu actions, or the titlebar close button) while an asynchronous secure storage migration is active, playing a system alert beep to protect filesystem operations and database integrity during transfers.
- **Background WebKit Cache Cleaner ([WebKitCacheCleaner.swift](Quiper/Components/WebKitCacheCleaner.swift))**: Implemented a highly sophisticated, non-blocking background utility that identifies and purges orphaned persistent WebKit data store directories at application launch. Features strict UUID verification (preserving system/default folders) and active preservation of all configured engine profiles, resolving disk pollution gracefully without UI hangs.
- **Cache Purge Startup Toggle ([SettingsView](Quiper/SettingsView.swift))**: Added a user-facing preference under General ➔ Startup settings to let users safely enable or disable the background WebKit cache cleaner at startup.
- **Premium Switch Toggle Style ([SettingsComponents](Quiper/Components/SettingsComponents.swift))**: Replaced default macOS form checkboxes across all settings views with a high-fidelity, modern toggle switch style (`.toggleStyle(.switch)`), dramatically improving visual aesthetics.
- **Danger Zone Differentiation ([SettingsView](Quiper/SettingsView.swift))**: Renamed and clarified global "Clear Web Data" settings controls and confirmation alerts to "Clear All Web Data" to clearly differentiate global resets from individual engine storage resets.

- **Encrypted Storage Architecture ([SecureStorageManager](Quiper/Components/SecureStorageManager.swift) & [EncryptedVolumeManager](Quiper/Components/EncryptedVolumeManager.swift))**: Built a robust, highly secure volume manager that manages creating, mounting, and locking per-engine 256-bit AES encrypted Sparsebundles inside isolated directory structures.
- **Secure Biometric Keychain Integration**: Integrates directly with the macOS secure enclave Keychain to store and retrieve volume passwords, wrapped tightly behind LocalAuthentication policies requiring TouchID or system password authentication.
- **Biometrics Lock Shield ([LockOverlayView](Quiper/Components/LockOverlayView.swift))**: Designed a premium, interactive glassmorphic overlay for locked engines that shields web content, featuring:
  - Custom geometric scanner tick rendering and pulse/glow animations that adapt dynamically to TouchID states.
  - Native password entry fallback with custom animated field shaking on validation failures.
- **Interactive Full-Window Quit Overlay ([QuitOverlayView](Quiper/Components/QuitOverlayView.swift))**: Implemented a glassy, visual-effect-based overlay covering both the web view and top bar during shutdown, blocking all mouse/keyboard inputs via overridden hit-testing and event tracking.
- **Delayed Persistent Webview Architecture**: Added in-memory, non-persistent webview loading for locked encrypted engines. Real persistent WebViews are only instantiated and swapped in after successful biometric validation and volume mounting.

### Changed

- **Deferred Core App Startup Lifecycle ([App.swift](Quiper/App.swift))**: Re-architected application initialization in `AppDelegate.applicationDidFinishLaunching` to completely defer status bar item creation, main window building, menu structures, and persistent webview instantiations until the Onboarding Wizard is completed, preventing the premature generation of empty default databases.
- **Enforced Source Cache Erasure**: Purges the legacy unencrypted `WebsiteData` folder automatically once onboarding wraps up, reclaiming disk space and ensuring no unencrypted login states are exposed.
- **Complete Environment Isolation for Settings and WebKit Data ([project.pbxproj](Quiper.xcodeproj/project.pbxproj), [Constants.swift](Quiper/Constants.swift))**: Unified both application settings and WebKit caches to resolve dynamically under the app's bundle identifier (`app.sassanh.quiper.Quiper` / `app.sassanh.quiper.QuiperDev`). This isolates cookies, logins, and configurations between the Xcode debug run and the production `/Applications` version completely, eliminating namespace collisions and session interference.
- **Automatic Settings Directory Migration on Launch ([Main.swift](Quiper/Main.swift))**: Implemented a zero-configuration migration routine on startup that automatically moves older Application Support data (`Quiper` / `QuiperDev`) to the new bundle identifier-based folders seamlessly without losing settings, logins, or scripts.
- **CI/CD Delivery Format**: Migrated the release artifact packaging from `.zip` compression to a standard macOS DMG disk image (`.dmg`) using `hdiutil` in the delivery workflow, providing a native drag-to-install experience. Artifact attestations have been updated to sign the disk image.
- **Documentation Refined (README Overhaul)**:
  - Completely rewrote the `README.md` opening hook and Highlights to focus aggressively on core user value propositions (Instant Overlay, Persistent Sessions, Biometric Sandboxing).
  - Added a prominent **Verifiable Safety** section providing a copy-pasteable AI Audit Prompt, allowing users to verify the app is telemetry-free and cryptographically attested using their own trusted AI assistant.
  - Added a strict **Local Protection Only** disclaimer to clarify that Biometric Storage encrypts *local* data on the Mac, but does not protect or encrypt server-side conversations sent to providers like OpenAI.
  - Aggressively pruned boilerplate filler and useless technical explanations to keep the documentation sleek and impactful.

- **Engine Settings Sidebar Reorganization & Secure Storage Migration ([SettingsView](Quiper/SettingsView.swift))**:
  - Reorganized the advanced settings split-pane sidebar into clear, structured categories with **Storage & Security** positioned as the first category, followed by `Routing`, `Customization`, and `Custom Actions`. All items feature premium SF Symbol icons.
  - Set the default selection on entering engine settings to **Secure Storage** for a seamless, immediate look at security parameters.
  - Migrated the monolithic **Security & Privacy** controls (APFS SparseBundle toggles, Auto-Lock Policies, and Inactivity Timeout minutes) out of the main detail body and into a dedicated first-class tab inside the sidebar list, significantly de-cluttering the engine configuration interface.
- **MainWindowController Architectural Decomposition**: Refactored the 3,800+ line god class `MainWindowController` into highly focused, single-responsibility domain extensions:
  - `MainWindowController+InputHandling.swift` for command shortcuts, modifier flags, and keyboard routing.
  - `MainWindowController+Appearance.swift` for continuous vibrancy, blur window coordination, and color schemes.
  - `MainWindowController+Selectors.swift` for segmented controllers and collapsible popups.
  - `MainWindowController+SessionManagement.swift` for session step increments, empty states, and tab lifecycles.
  - `MainWindowController+WebViewObservers.swift` for title, loading, and navigation observation.
  - `MainWindowController+HeaderVisibility.swift` for hover tracking and margins.
  - `MainWindowController+Actions.swift` for custom scripts, menu selections, and lock timers.
- **Inline Class Extraction**: Extracted five monolithic helper structures and types out of `MainWindowController` into dedicated files: [HoverIconButton.swift](Quiper/HoverIconButton.swift), [HoverTextField.swift](Quiper/HoverTextField.swift), [RefreshStopButton.swift](Quiper/RefreshStopButton.swift), [NavigationButtonGroup.swift](Quiper/NavigationButtonGroup.swift), and [Zoom.swift](Quiper/Zoom.swift).
- **Non-Blocking Safe App Termination**: Refactored `applicationShouldTerminate` to return `.terminateLater`, performing unmounting asynchronously in background tasks to prevent main-thread AppKit locks.
- **Biometric Pad Scale Transform**: Integrated a CoreAnimation layer transform inside `embedBiometricView` to visually scale the native `LAAuthenticationView` perfectly to a 36x36 scanner target while completely removing explicit width/height constraints to resolve Auto Layout warnings.
- **Settings Window Dimension Integrity**: Optimally adjusted the `SettingsWindow` to start at `800x500` and reduced the `minSize` constraint to `720x480` to completely eliminate UI clipping and truncation across all tab views while preserving a compact desktop footprint.
- **Biometrics Concurrency Safety**: Wrapped `NotificationCenter` observers inside safe asynchronous `Task { @MainActor in ... }` blocks in [LockOverlayView.swift](Quiper/Components/LockOverlayView.swift) to resolve strict Swift 6 concurrency warnings.
- **WKUIDelegate Deduplication inside WebViewManager**: Cleaned up over 80 lines of identical alerts, prompts, confirmation panels, and file dialog implementations by forwarding the main view's delegate methods directly to the shared `PopupUIDelegate.shared` singleton.
- **Redundant Log and Stale Code Cleanup**: Stripped unnecessary `NSLog` traces from the `showSession()` layout pipeline and purged stale comments and empty line gaps inside `WebViewManager.swift`.
- **Settings Class and Model Decomposition**: Decoupled settings models and serialization definitions from the main `Settings` singleton orchestrator inside [Settings.swift](Quiper/Settings.swift). Extracted 15+ sub-models, enums, structs, and custom coders—including `AutoLockPolicy`, `UpdatePreferences`, `WindowAppearanceSettings`, and `AppShortcutBindings`—into a clean, focused [SettingsModels.swift](Quiper/SettingsModels.swift) file.
- **App Controller and Status Bar Decomposition**: Extracted status-item, menu builders, and icon loader routines from the core [App.swift](Quiper/App.swift) orchestrator. Moved classes and structures like `StatusBarController`, `StatusButtonFactory`, `StatusIconProvider`, and `StatusMenuBuilder` into a newly dedicated [StatusBar.swift](Quiper/StatusBar.swift) file, trimming over 340 lines of layout builder boilerplate from the app's entry lifecycle.

### Fixed

- **Robust Migration File Copy**: Swallowed minor file-read or lock warnings gracefully during database transfers to prevent a single locked system cache file from aborting the entire user session migration.
- **App Update Deadlock on Relaunch**: Fixed a critical AppKit threading bug where clicking the "Relaunch Now" button on an update prompt would asynchronously hang the application on the "Securing Storage" screen indefinitely. Ensured the relaunch process unrolls outside the modal event loop and explicitly executes `NSApp.reply` on the `@MainActor`.
- **Cleared App Shortcuts Swallowing the 'a' Key**: Fixed a regression in [MainWindowController+InputHandling.swift](Quiper/MainWindowController+InputHandling.swift) where clearing an App Shortcut (e.g. Next Session) would set its configuration to `keyCode: 0` without modifiers. Since `0` maps to the hardware 'A' key, typing 'a' globally triggered the disabled shortcut. Added explicit validation to ignore disabled configurations during event handling, and backed the fix with a new test suite in [MainWindowControllerShortcutTests.swift](QuiperTests/MainWindowControllerShortcutTests.swift).
- **Standardized Window Menu and Cmd+W Close Tab Navigation**: Resolved a critical HIG collision where `Cmd+W` (historically bound to "Hide Quiper" in the application and window menus) intercepted standard closing behavior. Standardized `Cmd+H` for app hiding, added a standard "Close Session" menu item mapped to `Cmd+W`, and routed it natively down the responder chain using custom overrides in [OverlayWindow](Quiper/OverlayWindow.swift) and [MainWindowController](Quiper/MainWindowController.swift).
- **Session Selector Segment Selection Reset on Empty Engine**: Fixed a UI regression where closing the last session and showing the empty state page left segment "1" visually highlighted as selected due to `syncSelectorSelections()` overriding the deselected state back to index 0.
- **Click Pass-Through Protection on Initial Connect**: Fixed an issue where borderless transparent windows allowed mouse clicks, right clicks, and dragging to pass through to background windows during initial webview connection/blank-page states. Added a custom hit-test capturing [WindowContentView](Quiper/OverlayWindow.swift) and set a micro-opacity backdrop to guarantee the window is solid to the Window Server without affecting visual transparency.
- **Unified Blurred Backdrop for the Top-Bar**: Fixed a transparency issue where background/desktop text sharply bled through the top-bar's background in visible mode, causing visual clutter and readability confusion. Expanded [backgroundEffectView](Quiper/MainWindowController.swift) and [contentColorView](Quiper/MainWindowController.swift) to cover the entire unified window height, softly blurring background pixels and aligning with Safari-grade continuous window vibrancy.
- **Layout Margin Preservation on Session Switch**: Resolved a layout bug in hidden top-bar mode where switching sessions caused the new webview's wrapper to expand and fill the entire window frame, overwriting the 8px transparent margin layout. Implemented a fallback in [updateLayout()](Quiper/Components/WebViewManager.swift) to reuse and preserve the active content frame (`currentContentFrame`).
- **Neutral Settings Nomenclature ("Toolbar" Renaming)**: Corrected a logical contradiction where settings section and rows were labeled "Top Bar" and "Header Visibility" despite the user being able to render the drag area bar at the bottom. Standardized labels to "Toolbar" and "Toolbar Visibility" inside [AppearanceSettingsView.swift](Quiper/AppearanceSettingsView.swift) to keep phrasing neutral and accurate.
- **Biometrics Focus-Wake, Auto-Reprime & Inactive Focus Release**: Resolved an issue where remaining locked for long periods caused TouchID to time out or become unresponsive, and implemented dynamic biometric context invalidation to immediately release system TouchID focus when Quiper is hidden or deactivated, preventing it from blocking other applications in the background. Added active focus observers for key window and active application lifecycle state changes in [LockOverlayView.swift](Quiper/Components/LockOverlayView.swift) to coordinate acquisition and release of biometric locks seamlessly.
- **Persistent Profile & Session Protection**: Resolved a critical SQLite data race/corruption issue where WebKit created session conflict files inside unmounted folders, causing regular user logouts on rerun.
- **Swift 6 Strict Concurrency Conformity**: Isolated unmounting tasks to a `nonisolated` private function in [App.swift](Quiper/App.swift), ensuring compliance with Swift 6 actor-isolation rules.
- **Keychain errSecAuthFailed Graceful Recovery**: Resolved an issue where biometric or Keychain authentication cancellations/denials produced a cryptic `Keychain error: -25293` dialog. Gracefully mapped `errSecAuthFailed` (-25293) and `errSecUserCanceled` (-128) inside [SecureStorageManager.swift](Quiper/Components/SecureStorageManager.swift) to a human-readable authorization failed state, and enhanced the cancel detection pipeline inside [WebViewManager.swift](Quiper/Components/WebViewManager.swift) to silently clear the loading overlay without displaying annoying warning banners.
- **Software Update Dialog Polish**: Replaced the generic box icon with the Quiper app logo, hid raw build comments from release notes, and appended build numbers to the beta version text.

## [3.3.0] - 2026-05-25

### Added

- **Unified Navigation Button Capsule**: Redesigned back/forward buttons so that when both are active, they seamlessly merge into a single premium rounded capsule divided by a clean vertical hairline separator, providing individual hover-segment highlights while staying perfectly clipped to the container's rounded corner geometries.
- **Safari-style Force Reload and Origin Reload**: Added native alternate menu items and key equivalents:
  - `Cmd+Shift+R` for "Force Reload from Scratch" which reinstantiates the browser tab (loading the initial URL from scratch).
  - `Cmd+Opt+R` for "Reload Page from Origin" which bypasses the local cache on the current page using WebKit's native `reloadFromOrigin()`.
- **Child-Window Integration for Dialogs**: Integrated `SettingsWindow` and `UpdatePromptWindow` directly into the `OverlayWindow` child-window hierarchy, making them natively hide and show together with the main application window.
- **Unblocked Global Hotkeys**: Removed the hotkey-blocking checks when the settings window is active, allowing seamless toggling of the application visibility via global shortcuts.
- **Automatic Focus Restoration**: Enhanced key window focus management so that whenever the application is unhidden, the settings or update dialog automatically re-acquires active keyboard focus.
- **Double-Layered Modal Focus Defense**: Implemented `windowShouldBecomeKey` to return `false` when either settings or update prompt is active, ensuring the main window is barred from acquiring key focus. Updated `windowDidBecomeKey` focus redirection to close the child window loophole, preventing underlying web view keyboard interactions while dialogs are open.
- **Dual-Logo Empty State**: Display active engine icon next to Quiper logo.
- **Self-Healing Favicons**: Automatically scraper-upgrade blurry icons (<96px).

### Changed

- **Standard Page Reloading (`Cmd+R`)**: Updated the default `Cmd+R` behavior to refresh the current page using `webView.reload()` (which is exactly what the toolbar's Refresh button does), instead of instantiating/reloading the service from scratch.
- **Icon Picker Menu**: Refactor picker into a unified 64x64 plain Menu button.
- **Local AI Templates**: Updated custom CSS transparency rules and input focus selectors for `oMLX` and `llama.cpp`.

### Fixed

- **Favicon Resolution**: Support SVG/base64 inline data URIs, force IPv4 for localhost, and fix Grok/squircle color template clipping.
- **Concurrency & Memory Leak Fixes**: Isolated `WebViewManager`, `ConfigPortManager`, and `ShortcutValidator` to `@MainActor`, resolved KVO observer leaks in `MainWindowController.deinit`, and fixed `CheckedContinuation` leaks in `WebViewManager.tearDown`.

## [3.2.0] - 2026-05-23

### Added

- **Engine Icon Management System**: Implemented a comprehensive engine icon management architecture, supporting dynamic Visual Identification for custom browser engines.
- **High-Reliability FaviconFetcher**: Built an asynchronous, multi-tiered favicon resolution engine in [FaviconFetcher.swift](Quiper/Components/FaviconFetcher.swift) that scrapes website HTML for custom icon links, checks direct `/favicon.ico` endpoints, and falls back to the Google Favicon API, auto-resizing images to 32x32 pixels and converting them to PNG-encoded base64 strings.
- **Background Startup Enrichment**: Added automated backfilling of legacy engines' icons on application startup in [Settings.swift](Quiper/Settings.swift), running non-intrusively in background tasks.
- **SwiftUI Interactive Icon Selector**: Created a premium, hover-interactive icon picker in [ServiceDetailView](Quiper/SettingsView.swift) supporting:
  - File picker for manual uploads (`.png`, `.jpeg`, `.image` formats).
  - One-click automatic scraping trigger.
  - Debounced (1s) auto-fetching while typing URLs.
  - Focus-loss trigger for immediate URL resolution.
  - Option to manually remove icons and unset them.
- **Dynamic Empty State Favicons**: Enhanced [EngineRowView](Quiper/Components/EmptyStateView.swift) to dynamically decode and render configured base64 icons at the leading edge of directory items, falling back gracefully to a system symbol (`globe`) when none is set.
- **Engine Activation Preferences**: Added a new setting `autoCreateSessionOnEmptyEngineActivation` (default `true`) allowing users to choose whether switching to an engine with no open sessions immediately instantiates a new session or displays the clean empty state directory instead. Explicit user actions like session digit shortcuts (Cmd+1...9) bypass this check to force session creation.
- **Local AI Engines**: Integrated `llama.cpp` (running on `http://localhost:8080`) and `oMLX` (running on `http://localhost:8000`) into the default engines registry in [Settings.swift](Quiper/Settings.swift).
- **Settings Sidebar Favicons**: Replaced the hardcoded generic "globe" icon in the Settings sidebar list with each engine's dynamically-resolved base64 favicon in [SettingsView.swift](Quiper/SettingsView.swift), utilizing a graceful system fallback if no icon is set.
- **Automatic Template Favicon Fetching**: Implemented automatic favicon enrichment when adding a service in [SettingsView.swift](Quiper/SettingsView.swift)—either solo from a template or in bulk via `"Add All Templates"`. Individual template additions trigger immediate async fetches, while bulk additions cleanly batch and coalesce into a single unified fetch call at the end of the operation, avoiding concurrent duplicate task spawning.

### Changed

- **Agent Guidelines**: Updated [AGENTS.md](AGENTS.md) behavior rules to establish a clear expectation that zero compiler warnings are acceptable across all implementation and refactoring tasks.
- **Default Engine Switch Behavior**: Flipped the default value of `automaticallySwitchEngineOnLastSessionClose` to `true` to match intuitive tab workflows where closing the last session of an engine automatically switches to another active engine.
- **Tabular Session Directories**: Implemented a neat, three-column tabular layout for the nested session rows containing a right-aligned monospaced digit index column, a fixed dot column, and a natural, left-aligned title column. This prevents jagged offsets and aligns the separator dots vertically.

### Fixed

- **Favicon Fetcher Local Engine Enhancements**: Resolved port-stripping bugs inside [FaviconFetcher.swift](Quiper/Components/FaviconFetcher.swift) when resolving direct `/favicon.ico` fetches and scraped HTML link tags, correctly retaining target port numbers (e.g. `:8080`, `:8000`) instead of stripping them and defaulting to port 80.
- **Local Scheme Auto-Normalization**: Added automatic fallback to `http://` instead of `https://` when resolving `localhost` and `127.0.0.1` URLs that lack an explicit protocol scheme in [FaviconFetcher.swift](Quiper/Components/FaviconFetcher.swift).
- **Local SSL/TLS Validation Bypass**: Added custom `FaviconFetcherSessionDelegate` to permit self-signed or invalid SSL/TLS certificates specifically on `localhost`, `127.0.0.1`, and `*.local` connections.
- **Dynamic Theme Resolution on Engine Switch**: Resolved a fundamental AppKit color-resolution bug where calling `.withAlphaComponent()` on dynamic system colors (`.labelColor`, `.secondaryLabelColor`) at view-construction time permanently stripped their dynamic catalog traits, rasterizing them against whatever `NSAppearance.current` happened to be active. When views were rebuilt programmatically outside of standard draw cycles (e.g. engine switches), colors baked in light-mode values on a dark-mode window. Root-cause fix: replaced all statically-resolved alpha colors with `NSColor(name:dynamicProvider:)` factory colors that re-resolve at draw time, and switched `CALayer` color updates from `viewDidChangeEffectiveAppearance` to `updateLayer()` (the proper AppKit hook guaranteed to run under the correct appearance context). Removed the nuke-and-rebuild `viewDidChangeEffectiveAppearance` override and its four cached `last*` properties, which are no longer needed.
- **Single Source of Truth for Session Instantiation**: Unified all session switching and creation routines into `switchSession(to:)` as a Single Source of Truth. Resolved a critical bug where clicking a session number in the segment selector during the empty state page was ignored due to redundant preference checks inside `updateActiveWebview()`. Clicking a session segment now correctly forces instantiation and cleanly transitions out of the empty state, matching keyboard shortcut behavior exactly and eliminating duplicated logic blocks in `handleCommandShortcut()`.
- **Swift 6 Strict Concurrency Warning Compliance**: Refactored `ServiceDetailView` async tasks and `FaviconFetcher` to safely pass Sendable `Data` and copyable `UUID` keys across actor boundaries instead of non-Sendable `@Binding var service` references or AppKit `NSImage` objects. Fully isolated all graphics-context rendering blocks to `@MainActor`.
- **Empty State Missing Variable Compilation**: Restored the accidentally deleted `labelText` definition inside the engine enumeration loop of `EmptyStateView.swift` to resolve compiler errors and restore correct engine and session count labels.
- **Empty State Alignment & RTL Safety**: Added dynamic layout-direction-aware edge insets and `.natural` text alignments to both `EngineRowView` and `SessionChildRowView`, ensuring perfect natural alignment for both LTR and RTL directions. Introduced explicit, instant header centering calculations on engine shifts before any scroll occurs, avoiding off-center text alignment.
- **Session Selector Stale State**: Resolved an issue where selecting an engine with no open sessions could show the last active session of that engine as active in the session segmented control. The session selector is now cleanly deselected (set to `-1`) whenever the empty state is active.
- **Dynamic Theme Synchronization**: Resolved a synchronization failure where the [EmptyStateView](Quiper/Components/EmptyStateView.swift)'s labels, icons, hover highlights, and shortcut key pills did not dynamically adapt to system appearance changes (light/dark mode shift) or manual theme overrides without an application restart. Refactored the static key pill layout into a reactive `KeyPillView` subclass, added `viewDidChangeEffectiveAppearance()` overrides to the subview hierarchy, and enabled automatic, dynamic reconstruction of the empty state layout on appearance transitions.
- **Empty State Controls and Shortcuts Isolation**: Resolved a core architectural issue where computed getters like `activeWebView` and `currentWebView()` lazily instantiated and warmed up background webview sessions on any query (such as window focus restoration, Find bar activations, reload events, or zoom resets) while in the empty state. Refactored both properties into completely passive getters that query the `webViewManager` without side effects, preventing any accidental session warming. Additionally, updated `layoutSelectors()` and `showEmptyState()` to cleanly hide all top-bar navigation, reload, and action controls when no sessions are active, and added a shortcut interceptor to elegantly consume and suppress irrelevant key commands.

## [3.1.0] - 2026-05-17

### Added

- **Empty State Page**: Introduced a dedicated "No open sessions" page that appears when all sessions are closed, featuring a responsive grid of configured engines and their keyboard shortcuts.
  - Engine rows are interactive; clicking a row instantly launches the engine.
- **Navigation Buttons**: Added native back and forward navigation buttons to the top bar.
  - Implemented a custom `NavigationButtonGroup` that renders as a unified, glassy capsule.
  - Buttons automatically show/hide based on `WKWebView` history availability (`canGoBack`/`canGoForward`).
  - Added a long-press history menu (Safari/Chrome style) for both buttons to navigate directly to any page in the history stack.
- **Refresh/Stop Button**: Added a dedicated button after the title that toggles between "Reload" (clockwise arrow) and "Stop" (x-mark) icons based on the current loading state.
- **Find Bar Close Button**: Added a dedicated "Done" button to the find bar overlay, allowing it to be closed via mouse click in addition to the `Escape` key.
- **Close with Middle Click**: Middle-clicking a session closes it immediately, navigating to the nearest other open session or engine. Middle-clicking an engine closes all of its open sessions — a confirmation dialog is shown unless it has exactly one open session and is the currently active engine.

### Changed

- **Session State Reset**: Closing the last active session of an engine now resets its active session index to the first session, ensuring it opens fresh the next time the engine is launched.
- **Selector Alignment**: Dropdown panels for engine and session selectors now open directionally (left/right) to prevent obscuring their buttons in the empty state.
- **Top Bar Layout**: Re-architected the middle section of the top bar to position navigation buttons immediately before the title and the refresh/stop button immediately after it.
- **Auto-Mode Threshold**: Updated the "Auto" display mode calculation to account for the new navigation and refresh/stop buttons, ensuring the title area remains readable.
- **Reset Zoom Shortcut**: Changed the "Reset Zoom" shortcut from `Cmd+Backspace` to `Cmd+Shift+Backspace` to prevent accidental resets while typing. This is reflected in the View menu, shortcut validator, and manual key event handling.

### Fixed

- **Dynamic Popup Window Titles**: Replaced the hardcoded "Login" prefix in internal popup window titles with dynamic key-value observation (KVO) on the popup webview's title property, falling back gracefully to the service name if the page title is empty.
- **Disabled Global Shortcut Mapping**: Fixed a Carbon API registration issue where clearing/unsetting the main global shortcut registered the physical `A` key (keycode `0`) without modifiers as the hotkey and displayed `"A"` in the status bar menu.
- **Find Bar on Window Hide**: Fixed an issue where the find bar (Cmd+F) would remain visible on screen after the global shortcut hid the main window. The find bar is now explicitly closed when the window hides, and it does not reappear on the next window show.
- **Selector Synchronization**: Fixed an issue where the "Engines" placeholder could persist in the engine selector when transitioning out of the empty state.
- **Memory Leaks in Tab Closure**: Resolved multiple issues where closed tabs would fail to release memory, causing it to accumulate in `kernel_task`.
  - Added explicit `stopLoading()` and delegate nil'ing to signal WebKit to terminate background processes.
  - Fixed an issue where orphaned "wrapper" views remained in the view hierarchy after tabs were closed.
  - Implemented `WKUserContentController` cleanup to break configuration-level retain cycles.
- **Popup Window Retain Cycle**: Fixed a self-delegate retain cycle in login/modal popups that prevented them from being deallocated after closing.
- **Find Bar Hover Leaks**: Re-architected the find bar to host its content in a dedicated child `NSPanel` window instead of a subview. This genuinely blocks all mouse hover and scroll events from "leaking" through to the `WKWebView` underneath, resolving an issue where background elements would react to mouse movement over the find bar.

## [3.0.0] - 2026-05-08

### Added

- **Build Provenance Attestation**: All release builds are now stamped with a GitHub artifact attestation — a cryptographically signed record linking the binary to the exact source commit and workflow run that produced it. Verify any release disk image with `gh attestation verify Quiper.dmg --repo sassanh/quiper`.
- **Reproducible CI Builds**: Release artifacts are produced exclusively by GitHub Actions. The README now documents this and explains how to verify the provenance of any downloaded build.

- **Hierarchical Update Channels**: Refactored update settings into a single, intuitive channel selector (Stable, Beta, Nightly).
  - Introduced an inclusive selection UI where choosing a more experimental channel automatically encompasses all stable and pre-release updates to its left.
  - Added seamless data migration to preserve existing user update preferences.

- **Two-Window Architecture for High-Performance Blur**: Implemented a dual-window system that separates window structure from background effects.
  - The main "Host" window handles resizing and UI controls with a minimal blur radius of 1, ensuring the entire frame remains hit-testable for resizes while maintaining a truly transparent border when the bar is hidden.
  - A dedicated "Guest" child window provides hardware-accelerated background blurring using the optimized SkyLight private API, supporting custom user-defined blur radii.
  - Automatically synchronizes geometry and corner radii between windows and manages state resets during application switching for robust multitasking behavior.

- **Expanding Frame Auto-Hide Bar**: When the top/bottom bar is in auto-hide mode, hovering near the window edge reveals the bar outside the content area via an animated border ring — preventing accidental clicks on web content underneath.
  - A thin outline ring is always visible around the window to mark its boundary, fading out when the thick border is revealed.
  - The window casts a drop shadow to distinguish it from windows beneath.

- **Selector Auto-Collapse**: Collapsible selectors now reliably collapse when the cursor moves away, regardless of how they were opened (hover or keyboard shortcut). Collapse policy is centralised in the window controller via a cursor-position monitor rather than being owned by the selector itself.

 and "self-healing," allowing for seamless imports of configuration files from older versions even as the internal schema evolves.

- **Detailed Import Diagnostics**: Failed configuration imports now provide specific technical feedback (e.g., exactly which field or data type is missing/incorrect) instead of generic error messages.

### Fixed

- **CI/CD Test Stability**: Resolved intermittent "Failed to get matching snapshot" timeouts in UI tests.
  - Skipped the Cmd+H (Hide) test, which was causing WebKit snapshot timeouts due to macOS suspending the process.
  - Replaced high-overhead `XCTNSPredicateExpectation` with a more efficient polling mechanism in `BaseUITest`.
  - Optimized verification loops in `LaunchShortcutsUITests`, `NavigationShortcutsUITests`, and `ReorderServicesUITests` to reduce accessibility snapshot pressure on `WebContent` processes.
- **Settings Migration Path**: Added comprehensive fallback mechanisms for all core configuration structures (`Service`, `AppShortcutBindings`, `CustomAction`, `WindowAppearance`), ensuring the app can gracefully recover data from partial or outdated `.quiper` files.
- **Beta Update Channel**: Users can now opt-in to manually-triggered pre-release builds in Settings → Updates. This allows testing of new features before they are officially released without needing to use the more experimental nightly builds.
- **Smart Selector Display Mode**: The "Auto" display mode now dynamically switches between static and compact (collapsible) selectors based on available window width.
  - It automatically collapses whenever there isn't enough room to show at least 120px of the page title between the selectors.
- **Configurable Drag Area Position**: Added a new setting in Appearance → Top Bar to toggle the window drag area between the top and bottom edges of the window.
  - All layout components (web views, find bar, and mouse-hover tracking areas) dynamically adjust their positioning based on the selected setting.
- **Media Capture Support**: Enabled camera and microphone access within webviews.
  - Implemented `WKUIDelegate` hooks to automatically bridge website media requests to the native macOS permission system.
  - Added required camera and microphone hardware entitlements and usage description strings.
- **Header Visibility and Modal Windows**: Implemented a robust, declarative `hasModalWindow` system to ensure the auto-hiding header remains hidden whenever the Settings window or any other modal dialog is open.
- **Selector Expansion Race Condition**: Fixed a race condition where rapidly toggling modifiers could cause animating-out selector panels to be incorrectly classified as modal windows, leading to the header being stuck in a hidden state.
- **CI Test Reliability**: Added `skipModalCheck` to `MainWindowController` to allow unit tests to bypass environmental modal window checks, resolving intermittent failures in CI.
- **Selector Expansion Preferences**: Modifier key expansion now correctly respects the `showHiddenBarOnModifiers` setting, preventing accidental header reveals when keyboard reveals are disabled.
- **Mouse Hover Tracking on Move**: The 50pt sensory area for revealing the hidden header now correctly switches to the bottom edge when the drag area position is set to `.bottom`.
- **Selector Expansion Blocked by Modal Windows**: Modifier-key selector expansion (e.g. holding `Cmd` to reveal engine/session digits) is now suppressed whenever any modal window is open. The check is generic — not tied specifically to the settings window — so it covers all future modal dialogs as well.
- **Settings Window Color Scheme**: Changing the app's color scheme (Light/Dark/System) in Appearance settings now also updates the Settings window immediately. Previously only the main window was updated.
- **Reset Zoom Menu Shortcut**: The reset zoom menu item in the View menu now correctly shows its shortcut "⌘+⌫".
- **Customizable Window Border**: The window outline color and width are now configurable per theme (Light/Dark) in Appearance settings. Width ranges from 0 (hidden) to 4 pt in 0.5 steps; color supports full opacity control.
- **Background Opacity in Color Picker**: The separate Opacity slider has been removed. Background opacity is now set directly through the color picker, which now supports transparency.
- **Selective Web View Corner Masking**: Web view corners are now only rounded on the edge opposite the bar (top bar → bottom corners rounded, bottom bar → top corners rounded), matching the window shape more precisely.
- **Reduced Window Corner Radius**: Corner radius tightened from 10 pt to 6 pt for a cleaner, more modern look.
- **Loading Spinner Alignment**: Vertically aligned the title's loading spinner with the selectors and reduced internal padding for a more balanced layout.
- **Loading Spinner Animation**: Improved animation continuity by switching to a dash-phase based loop, resolving a visual glitch where the spinner would break at the path's seam.
- **Collapsible Selector Hover Expansion**: Fixed hover expansion for selectors when the window is not the key window (e.g., in accessory mode) and ensured they expand immediately when the top bar is revealed under the cursor.
- **Collapsible Selector Behavior**: Selectors now stay open during drag-reordering and after selection, only closing when the mouse leaves the safe zone.
- **Collapsible Selector Accuracy**: Fixed segment hit-testing to accurately handle variable-width labels by using actual rendered frames.
- **Collapsible Selector Stability**: Fixed a memory leak in tracking area management and resolved an issue where dragging would trigger premature collapsing.
- **File Selector Modal Lockup**: Fixed an issue where hiding the application via the global shortcut while a file picker (`NSOpenPanel`) was open would permanently detach the dialog, causing the web view to lock up. The application now auto-cancels any active file pickers gracefully before hiding.

## [2.9.0] - 2026-04-22

### Added

- **Config Export / Import**: Added Export and Import buttons in Settings → General. Exports all settings and action scripts to a single `.quiper` JSON file that can be imported on any machine.

### Fixed

- **Update Detection**: Completely rewrote the mechanism for tracking newer releases. The app now embeds the `GITHUB_RUN_NUMBER` generated during continuous integration as its internal Build Number. The GitHub update payload explicitly includes this number `<!-- BuildNumber: X -->`, ensuring that date-drifting and identical nightly version strings no longer trigger infinite update loops.

## [2.8.1] - 2026-04-22

### Fixed

- **Update Detection**: Fixed a bug where the app's build date was read from the `creationDate` of `Info.plist`, which is preserved when extracting zip archives and therefore always appeared older than the latest release. The app now reads the `modificationDate` of the executable binary, which is reliably set by the linker at build time.

## [2.8.0] - 2026-04-21

### Added

- **Auto-Hiding Top Bar**: Added a new "Hidden" visibility mode for the top bar header.
  - Header renders as an overlay (floating over web content) when hidden, increasing vertical space.
  - Reveal triggers: Mouse hover near the top edge (8pt trigger zone), holding tab/engine shortcut modifier keys, or during session/service switches (0.75s).
  - Added "Show on Modifier Keys" toggle in Appearance settings to allow disabling keyboard-driven reveals.
- **Top Bar Visibility Unit Tests**: Added comprehensive test suite covering settings, alpha state management, modifier key detection, and temporary reveal triggers.
- **Nightly Update Channel**: Added an opt-in setting in the Updates tab to follow experimental build streams.
- **Date-Based Update Checking**: Replaced semantic version parsing with publication date comparisons. This ensures nightly builds are correctly detected based on when they were released, even if the version string is unchanged.
- **CI/CD Maintenance**: Updated GitHub Actions dependencies (Checkout to v6 and Upload-Artifact to v7) for improved reliability.
- **Gray Accent Color**: App accent color is now gray via an `Assets.xcassets` color set, replacing the system accent color.

### Changed

- **UI Refinements**: Improved Segmented Control styling for instantiation state and selected segments, refined Collapsible Selector animations, and updated Settings layout logic.
- **Screenshot Generator**: Updated hero screenshot generation to snapshot the app element instead of the overlay window.

### Fixed

- **Dock Icon Not Removed on Hide**: `Cmd+Q`, `Cmd+H`, and the in-window hide menu item now correctly run the full hide lifecycle (dock policy update, settings dismissal, focus restore). Previously, these paths called `MainWindowController.hide()` directly, bypassing the logic in `AppController.hideWindow()`. The window controller now posts `windowDidShow`/`windowDidHide` notifications after each visibility change, and `AppController` observes them to consistently apply all lifecycle side-effects regardless of what triggered the hide or show.

## [2.7.2] - 2026-02-23

### Added

- **Window Size Toggle**: Added fixed keyboard shortcut `Cmd+M` to toggle between compact and previous window modes.
  - **Compact Mode**: Fixed 550×400 pixels window positioned at top-right corner.
  - **Previous Mode**: Restores the window to its previous size and position before entering compact mode.
  - Falls back to default 800×620 centered window if no previous size is available.
  - Includes smooth animations and proper layout updates after resize.
  - Added comprehensive UI test suite with 3 tests covering main functionality, multiple toggles, and edge cases.

- **Instantiation State Indicators**: Service and session selector segments now visually distinguish between instantiated (warm, webview loaded) and uninstantiated (cold, no webview) tabs.
  - Uninstantiated segments render with a dimmed overlay and lighter text so users can see at a glance which slots have been used vs. are empty.
  - A service is considered instantiated if any of its sessions has a loaded webview; a session is instantiated if its specific webview exists.
  - Works across both `CollapsibleSelector` and static `SegmentedControl` variants, and updates automatically when switching services.
  - Added UI test suite in `InstantiationStateUITests.swift` covering navigation heuristics.

- **Cmd+W Closes Tab**: Pressing `Cmd+W` now uninstantiates the current session and navigates to the nearest previously-used tab (browser-style heuristics: left sessions → right sessions → left services → right services → fallback to session 0) instead of hiding the app.

### Fixed

- **Service Reorder UI Test**: Improved reliability of `ReorderServicesUITests` with better timing and element selection.
  - Increased animation settling timeouts from 1.0 to 2.0 seconds.
  - Added fallback retry logic for segment tapping with improved element selection.
  - Enhanced sync verification between settings window and main window selector.

## [2.7.1] - 2026-02-22

### Fixed

- **CI/CD Test Stability**: Resolved intermittent failures in `testModifierKeysExpandSessionSelector` and `testModifierKeysExpandServiceSelector`.
  - Introduced `skipSafeAreaCheck` in `MainWindowController` to allow reliable keyboard-driven selector expansion in headless test environments.
  - Replaced fixed delays with robust polling mechanisms in modifier key tests, improving execution speed and reliability.
- **Inspector Visibility**: Fixed an issue where docked Developer Tools would not hide correctly when switching sessions or would appear blank when returning. Each session now uses a dedicated container view to reliably manage the visibility of both the web content and its inspector.

## [2.7.0] - 2026-02-21

### Added

- **Screenshot Generation**: Introduced a robust, automated screenshot generation system for marketing and documentation.
  - Added `generate-screenshots.sh` script to automate the entire flow: capture, WebP conversion (80% quality), and asset deployment.
  - New `ScreenshotGenerator` UI test with both Interactive (human-verified) and Non-Interactive (automated) modes.
  - Added `ScreenshotPromptController` for a floating "Take Screenshot" UI during interactive capture.
  - Added `--screenshot-mode` argument to force a 640x480 window size optimized for documentation.
- Added "Claude" to the list of service templates.
- **File Attachment Support**: Implemented `runOpenPanelWith` in the WebKit delegate, allowing the "Attach File" button to function correctly in engines like ChatGPT and Claude.
- **JavaScript Dialogs**: Added support for standard web dialogs (`alert`, `confirm`, and `prompt`) within both main and popup webview windows.

### Changed

- **Improved Selector Accessibility**: Added dedicated accessibility identifiers to `CollapsibleSelector` and `LoadingBorderView` for more reliable UI testing.
- **Claude Action Scripts**: Updated Claude's default action scripts for better compatibility with its latest UI, including improved "New Session" and "Temporary Session" (incognito) logic.
- **JavaScript Execution**: Switched custom action execution to `.page` content world for better compatibility with modern web app security models.

### Fixed

- **Modal Popup Stability**: Fixed a crash that occurred when closing modal popup windows (e.g., Google login windows in Claude or Grok).
- **Focus Restoration**: Improved reliability of restoring focus to the main window after closing a popup or the Settings window.
- Compability: Update open-webui actions to be compatible with the 0.7.2 version
- Compability: Update Gemini actions to be compatible with the latest Gemini UI
- **DevTools Keyboard Shortcuts**: Improved keyboard shortcut handling to prevent app-level shortcuts (like Find, Zoom, and Service switching) from firing when Developer Tools are focused (both docked and separate window). This allows DevTools to consume native shortcuts like `Cmd+F` and `Cmd+G` for its own functionality.

## [2.6.0] - 2025-12-27

### Added

- **Custom Blur Radius**: Implemented precise variable blur control for window background.

### Changed

- **Window Hierarchy**: Updated window hierarchy handling to support dynamic removal of effect views, improving performance and test reliability.

## [2.5.1] - 2025-12-24

### Fixed

- **Color Settings Saving**: Fixed potential color data corruption when saving custom colors by ensuring safe sRGB conversion (`CodableColor`).
- **Focus Restoration**: Fixed an issue where the main window would not regain focus after closing the Settings window via the close button. Implemented robust async focus restoration and updated UI tests to verify strict focus state.

## [2.5.0] - 2025-12-24

### Added

- **Modifier Key Expansion**: Holding the modifier keys for session (e.g. `Cmd+Shift`) or service (e.g. `Cmd+Ctrl`) shortcuts now automatically expands the corresponding collapsible selector in the header for quick visibility.
- **Color Scheme Control**: New appearance setting to force Light or Dark mode, or follow the system setting.
- **Per-Theme Window Backgrounds**: Window appearance settings (blur material or solid color) can now be configured separately for Light and Dark themes. When using "System" color scheme, both theme settings are shown for customization.

### Changed

- Updated default window appearance to use "Solid Color" mode with a refined teal-grey tint.
- **Documentation Refined**: Reorganized `README.md` for better flow and clarity, updated all screenshots with fresh 80% WebP assets, and added 'Custom Actions' documentation.
- Service Hotkeys Layout: Reverted to pre-2.4.0 vertical layout in `ServiceLaunchShortcutRow` for improved clarity.

### Fixed

- **Blur Material Updates**: Fixed blur material style changes not applying on macOS 26 (Tahoe) by using `NSVisualEffectView` consistently across all macOS versions.
- **Solid Color Background**: Fixed solid color mode rendering incorrectly (either covering all content or showing nothing). Now uses a refactored view hierarchy with a dedicated container view to robustly handle both solid and blurred backgrounds.

## [2.4.0] - 2025-12-22

### Added

- Added unit tests for `CollapsibleSelector` to verify initialization, state management, and delegate callbacks.
- **Custom CSS Injection**: Added support for injecting custom CSS into engine sessions.
  - Added "Custom CSS" editor in Engine settings, allowing users to override styles for any service.
  - Configured default transparent backgrounds for ChatGPT, Gemini, Grok, X, and Google to leverage the new WebView transparency.
- **Appearance Settings Tab**: New dedicated tab for visual customization, containing Dock icon visibility and Selector display mode settings.
- **Updates Settings Tab**: Separated update-related settings (version info, check/download preferences) into their own tab.
- **Window Appearance Settings**: Added configurable window background options:
  - Choose between blur effect (with selectable material) or solid color mode
  - Solid color mode includes color picker and opacity slider
  - Changes apply in real-time without restart

### Changed

- Refactored `MainWindowController` logic into dedicated `WebViewManager` and `FindBarViewController` components to improve code organization.
- **Xcode Integration**: Modified the "Quit Quiper" shortcut to behave efficiently based on the environment:
  - **Xcode Environment**: Uses `Cmd+Q` to allow quick quitting during development, preventing accidental quits of the production app.
  - **Standard Environment**: Retains the safe `Cmd+Ctrl+Shift+Q` shortcut to prevent accidental quits during normal usage.
- **WebView Transparency**: Enabled `drawsBackground = false` on WebViews, allowing the window background to show through when the loaded page has a transparent background.
- Renamed `OverlaySegmentedControl` to `SegmentedControl` and moved it to a dedicated file for clarity.
- **Settings Reorganization**: Restructured settings into five focused tabs: Engines, Shortcuts, General, Appearance, and Updates.
- **Global Shortcut**: Moved the "Show/Hide Quiper" shortcut from General to the Shortcuts tab for better discoverability.
- **Code Structure**: Extracted reusable `SettingsSection`, `SettingsRow`, `SettingsToggleRow`, and `SettingsDivider` components to `Components/SettingsComponents.swift`.
- **File Naming**: Renamed `ActionsSettingsView.swift` to `ShortcutsSettingsView.swift` to better reflect its contents.
- **Service Hotkeys Layout**: Updated `ServiceLaunchShortcutRow` to match the compact horizontal layout used by custom action rows.

### Fixed

- **Service Selector Tooltips**: Fixed tooltips always appearing on hover. Tooltips now only appear when the label is truncated.
- **Collapsible Selector Drag**: Fixed drag-and-drop reordering not working in the collapsible service selector's expanded view.

## [2.3.0] - 2025-12-21

### Added

- Collapsible selectors: Introduced `CollapsibleServiceSelector` and `CollapsibleSessionSelector` for a more compact header.
- "Selector Display" setting: New option in Startup settings with **Expanded**, **Compact**, and **Auto** modes. **Auto** mode dynamically switches to compact view when the window width is below 800px.
- Syncing selectors: Both static and collapsible selectors stay perfectly in sync when switching engines or sessions.
- **Fast Selector Tooltips**: Added custom fast-appearing tooltips (200ms delay) to service and session selectors (both static and collapsible) to show full names and page titles on hover. Tooltips are left-aligned and positioned below the elements.
- **Fast Title Tooltip**: Hovering over the page title in the header now shows a fast-appearing custom tooltip with the full title.
- **Tests**: Added `HybridSelectorInteractionsUITests` to test the functionality of the collapsible selectors.
- **CI**: Configured automated upload of the full `TestResult.xcresult` bundle on failure. This provides comprehensive debugging data (screenshots, logs, and timelines) for diagnosing flaky UI tests in GitHub Actions.

### Changed

- Unified settings management: Centralized settings window logic in `AppController` to reduce duplication and improve reliability.

### Fixed

- Fixed friend domain navigations (like X login in Grok) opening in native apps instead of staying in the webview. Uses a WebKit policy that bypasses Universal Links for configured friend domains.
- Fixed a bug where dragging to reorder engines would unexpectedly open the settings window due to circular notification triggers.
- Fixed synchronization issues where newly reordered services weren't immediately reflected in the collapsible overlay.

## [2.2.3] - 2025-12-17

### Fixed

- Fixed "Operation not permitted" error during updates by implementing manual post-build code signing. This allows the app to retain necessary entitlements (e.g., `downloads.read-write`) without Xcode automatically enforcing the App Sandbox, which blocks self-updates.
- Fixed flaky `testClearWebViewData` test by replacing fixed delay with polling expectation.

## [2.2.2] - 2025-12-16

### Added

- Display the active session's title in the overlay header, positioned between the service and session selectors.

### Changed

- Removed unused legacy helper code (`configureItem`, `menuItem`, `keyEquivalent`, `initiateDownload`) from `MainWindowController`.

### Fixed

- Resolves Swift 6 concurrency warnings in webview title observation.

## [2.2.1] - 2025-12-16

### Added

- **Shortcut UI Tests**: Added isolated test classes for in-app shortcuts with proper verification:
  - `ZoomShortcutsUITests`: Tests `Cmd+=`/`Cmd+-` with width-based relative zoom verification
  - `ReloadShortcutsUITests`: Tests `Cmd+r` with dynamic random ID change detection
  - `FindShortcutsUITests`: Tests `Cmd+f` (open), `Cmd+g`/`Enter` (forward), `Cmd+Shift+g`/`Shift+Enter` (backward), `Escape` (close), with custom HTML containing multiple search targets
  - `GeneralShortcutsUITests`: Tests `Cmd+Shift+,` (Settings), `Cmd+h` (Hide), `Cmd+w` (Close)
- **Test Infrastructure**: Added `--test-custom-engines-path` argument for file-based HTML content injection in UI tests

### Changed

- **Test Custom Engines**: Refactored `--test-custom-engines` to accept a count parameter (e.g., `--test-custom-engines=4`)
- **ReorderServicesUITests**: Updated to use `--test-custom-engines=4`
- **CustomActionUITests**: Updated to use `--test-custom-engines=2`

### Fixed

## [2.2.0] - 2025-12-16

### Added

- **UI Tests**: Added `CustomActionUITests` to robustly verify the custom action lifecycle, script execution, and error handling.
- **UI Tests**: Added `DownloadUITests` to verify native file download functionality, ensuring `blob:` files are correctly saved and readable on disk.
- **Unit Tests**: Added `MainWindowControllerTests` to verify core logic like service selection.
- **Test Infrastructure**: Added support for `DistributedNotification` based test signaling (`app.sassanh.quiper.test.beep`) to verify system audible alerts without UI inspection.
- **Development**: Added `scripts/generate_icons.sh` to automate app icon generation.

### Changed

- **Codebase Cleanup**: Removed legacy `share` functionality and associated tests to streamline the codebase.
- **Launch Shortcuts UI Tests:** Fixed a race condition where tests would type hotkeys before the application had finished registering them, by synchronizing the "Saved" status indicator with the hotkey registration task.
- **Launch Shortcuts UI Tests (Refactor):** Refactored `LaunchShortcutsUITests` to align with the robust patterns of `NavigationShortcutsUITests`, replacing flaky "Saved" label checks with deterministic button value verification and implementing comprehensive functional verification for global hotkeys and cleanup.
- **Documentation:** Added comprehensive companion documentation for all UI tests in `QuiperUITests/UserFlows`, covering setups, actions, and expected results for templates, updates, custom actions, and service management.
- **Icons**: Updated App Icon to a new squircle design.
- **UI**: Refined `SettingsView` and `Menu` layouts for consistent spacing and alignment.

### Fixed

- **Downloads**: Fixed an issue where `blob:` URL downloads (e.g., generated images) were failing silently or throwing errors. Implemented native `WKDownload` handling and added necessary Sandbox entitlements (`com.apple.security.files.downloads.read-write`) to allow saving directly to the user's Downloads folder. Verified with `DownloadUITests` which confirms file content integrity.

## [2.1.0] - 2025-12-10

### Added

- **Notification Status**: Added a real-time status indicator to the menu bar menu (e.g., "Notifications: Authorized") that updates automatically when permissions change.
- **Smart Deep Linking**: The "Open System Settings" button now attempts to deep-link directly to Quiper's specific notification settings page, falling back to the general list if needed.
- **Permission Sync**: The app now automatically refreshes permission status when returning to the foreground, ensuring immediate updates without restart.

### Changed

- **UI Clarity**: Renamed "Open Settings" in the General tab to "Open System Settings" to clearly indicate it opens macOS System Settings.

### Fixed

- **Code Coverage**: Fixed Codecov reporting issues by providing industry-standard LCOV coverage reports for better Codecov integration.
- **CI Reliability**: Fixed UI tests in CI by ensuring the app is explicitly activated before simulating hotkeys and using robust scroll-to-find logic.

## [2.0.0] - 2025-12-10

### Added

- **UI Tests**: Added extensive UI tests covering window reordering and other interactions to ensure robustness.
- **Template Management UI Tests**: Implemented comprehensive UI tests for adding and deleting service templates, covering both one-by-one and bulk operations.
- **Code Coverage**: Integrated Codecov for automated test coverage reporting on every CI build.
- **CI/CD Enhancements**: Updated GitHub Actions workflow to run robustly on macOS runners with parallel testing disabled for stability.

### Changed

- **Codebase Cleanup**: Removed extensive debug print statements from the application and UI tests to reduce log noise and improve performance.
- **Project Structure**: Migrated codebase from a simple Swift package project to a full Xcode project structure.
- **Testing Reliability**: Refactored `run-tests-with-coverage.sh` to generate JSON coverage reports and handle headless execution more reliably.

## [1.4.0] - 2025-11-28

### Added

- Added test coverage for `ShortcutFormatter` to verify glyph rendering and fallback behavior.
- Added integration tests for Settings to verify default shortcut configurations, vim-style alternates, and modifier key bindings.
- Migrated tests to Swift Testing framework (`@Test` macro, `#expect` assertions) for modern test runner support.
- Improved Test Quality: Replaced shallow rendering tests with meaningful behavior verification for Settings and Shortcuts.
- New Tests: Added comprehensive tests for `CustomAction`, `Service`, `UpdatePreferences`, and `HotkeyManager` data models.
- Coverage Reporting: Added a script to generate HTML code coverage reports.esting in different bundle locations.

### Changed

- Nightly builds now update a single "nightly" release instead of creating a new release each night.
- Nightly build artifacts set `CFBundleShortVersionString` to include a `-nightly-nonproduction` suffix to signal they are not production builds.

### Fixed

- Fixed an issue where authentication and internal links (sharing the same root domain) were opening in the external browser instead of the app overlay.

## [1.3.0] - 2025-11-25

### Added

- Allow assigning a per-engine global shortcut that launches Quiper straight into that engine.

### Changed

- Allowed bare F1–F20 keys to be recorded and used as shortcuts without requiring modifier keys; non-function keys still require Command/Option/Control/Shift.
- Shortcut formatting now uses glyphs for Return/Escape/arrows and adds labels for F1–F20 plus punctuation/keypad symbols, matching macOS menus.
- Status menu items now display proper modifier-aware shortcuts (e.g., Command+Shift+, for Settings, Command+Option+I for Inspector, Command+Q for Quit) and avoid unmodified key equivalents.
- Settings window now defaults to the Engines tab, with the former Services tab relabeled to "Engines" and General moved to the end of the tab order.
- Global show/hide hotkey (⌥Space, with ⌃Space fallback in Xcode) is now configurable directly in Settings → General without an overlay on the main window.
- Engine launch hotkeys no longer override the global toggle, and ⌘W now hides the overlay in addition to the hotkey.
- Unified the design of all shortcut buttons, adding clear and reset options where applicable for a consistent experience.
- Improved "Shortcut reserved" error messages to explicitly state which action owns the conflicting shortcut (e.g., "Reserved for Settings").
- Global shortcuts (like Show/Hide) are now temporarily disabled while the Settings window is focused to prevent accidental triggering.
- Fixed an issue where the Software Update window could appear behind other windows.

## [1.2.0] - 2025-11-21

### Added

- Introduced initial XCTest target with coverage for `ShortcutValidator` hotkey rules.

### Changed

- Added default shortcuts for next/previous session/service: `⌘⇧←` and `⌘⇧→` to cycle sessions, `⌘⌃←` and `⌘⌃→`.
- Added default alternative vim-like bindings for session/service switching: `⌘H`/`⌘L` for sessions, `⌘⌃H`/`⌘⌃L` for services.
- Added shortcut editor UI: inline primary/alternate badges with per-badge reset, fixed label column, compact widened badges.

## [1.1.0] - 2025-11-20

### Added

- Added a default “Open WebUI” service pointing to <http://localhost:8080> with focus selector, new-session that clears temporary mode, new-temporary-session that enables it, and reload script.

### Changed

- Fixed service selector hit-testing to use AppKit's segment bounds directly, eliminating offset drift when clicking later engine items.
- Improved drag-and-drop reordering feedback to avoid flickering and ensure smooth segment movement.

## [1.0.0] - 2025-11-20

### Added

- Introduced an Update Manager that checks GitHub releases, downloads newer builds, and surfaces update status directly inside Settings. The General tab now shows a “Check for Updates” button beside the version string plus toggles for automatic checking and automatic download.
- Added built-in “New Session”, “New Temporary Session”, and “Reload” custom actions with per-service scripts for ChatGPT, Gemini, Grok, X, and Google so fresh installs have working automation out of the box.

### Changed

- Restyled the General tab so Startup and Updates live inside standard macOS rounded group boxes, added clearer helper copy for each toggle/button, and updated `onChange` usages to the macOS 14-compliant signature to silence deprecation warnings.
- The starter list includes X and Google with sensible focus selectors and action scripts aligned with the new default actions.
- Services tab now includes an “Add from Template” menu (ChatGPT, Gemini, Grok, etc., plus an “Add All” option) so users can quickly re-create the bundled engines without retyping settings.
- General tab gains a “Danger Zone” with buttons to clear saved web data and to erase all local Quiper data (services, actions, shortcuts, and scripts) with confirmation prompts.
- Services tab now includes an "Erase All" control that removes every configured service, custom action, shortcut, and script directory so you can drop back to a factory-fresh state in one click.
- Overlay zoom controls now use `⌘+` / `⌘−` to change web content scale per service (sessions stay in lockstep), remember the level between switches, and add `⌘⌫` to snap back to 100%.
- Added a “Session Actions” menu button beside the settings gear that lists every built-in shortcut (zoom, reload, copy/cut/paste) plus your custom actions so you can trigger them by click while seeing their keyboard equivalents.
- Added a lightweight inline Find bar (⌘F to toggle, ⌘G/⇧⌘G to step results, Escape to dismiss) that uses WebKit’s native find to search the active service and shows live match counts.

### Fixed

- Removing custom actions in Settings → Actions now routes through a trash button with a confirmation alert, so deletions only occur after approval and the related on-disk scripts are cleaned up reliably.
- Deleting services now shows a confirmation alert whether you use the sidebar swipe/delete gesture or the "Remove Service" button. The prompt clarifies that the operation wipes the service’s sessions and custom action scripts so you know exactly what’s affected before confirming.

## [0.3.2] - 2025-11-17

### Added

- Custom action scripts now live as individual `.js` files under `~/Library/Application Support/Quiper/ActionScripts/<service>/<action>.js`, making it easy to edit them in any external editor. The Advanced tab exposes an “Open in Text Editor” button for each action, and Quiper reads the script file at run time so the latest content is always executed.

### Changed

- Hiding the overlay no longer forces focus back to whatever app was active when Quiper opened; macOS now decides which app should be active when the window closes.
- Documented the Gatekeeper bypass steps for unsigned builds in the README, including the need to use System Settings → Privacy & Security → Open Anyway on first launch.
- Reworked the service selector so services activate on mouse-down and drag-and-drop reordering is fully handled by a custom `ServiceSelectorControl`, producing immediate closed-hand feedback and robust hit testing across uneven segment widths.
- Removing a service or a custom action now deletes the corresponding on-disk script files so stale code doesn’t accumulate, and the settings payload keeps service/action script metadata in sync.

## [0.3.1] - 2025-11-14

### Added

- Restored focus to the previously active application whenever Quiper hides, so dismissing the overlay via the global hotkey instantly returns you to your work without an extra click.
- Services can now be reordered directly from the overlay header by dragging the segmented control; the new order is saved immediately.

### Changed

- All preferences now persist inside `~/Library/Application Support/Quiper/settings.json`. The services array and the global hotkey live in one JSON payload, and legacy `hotkey_config.json` files are migrated automatically.
- Updated the README to reflect the consolidated settings file and the revised hotkey persistence model.
- Added an always-visible gear button to the overlay header so Settings is one click away, and tweaked the button styling so it matches light/dark appearances.

## [0.3.0] - 2025-11-13

### Added

- Bridged the web `Notification` API inside every WKWebView so in-app services can request macOS notification permission and deliver local banners, complete with metadata linking back to the originating service/session.
- Added a status-bar menu item that jumps straight to macOS Notification Settings for Quiper, making it easy to re-authorize the app when testing in different bundle locations.

### Fixed

- Clicking a notification banner now activates Quiper, selects the correct service and chat session, and focuses the input for immediate reply.

## [0.2.1] - 2025-11-10

### Fixed

- Switching services now also refreshes the session selector so it reflects the previously active pane for that service, eliminating stale “pane 1” indicators when returning to a different session.

## [0.2.0] - 2025-11-10

### Added

- Rebuilt Quiper as a native Swift/SwiftUI app (replacing the prior Python/Cocoa stack) with an always-on-top `OverlayWindow`, per-engine WKWebView pools, inspector toggles, and keyboard-driven service/session switching.
- Introduced a glassy SwiftUI settings window that lets you add/reorder/remove AI services, edit CSS focus selectors, and toggle login-item installation without leaving the app.
- Added a Carbon-powered hotkey manager with an inline capture overlay so users can redefine the global shortcut at runtime while persisting the selection to disk.
- Bundled the Finder icon directly in the repo and wired it into `build-app.sh`/`CFBundleIconFile` so the `.app` shows the correct badge immediately.

### Changed

- The release build now flows entirely through SwiftPM and copies service logos alongside the new icon to keep the bundle self-contained for CI and local installs.
- README and default settings document the multi-service, multi-instance experience and describe the new `./build-app.sh` entry point for building native artifacts.

### Removed

- Deleted the old Python launcher (`quiper/`), uv/pyproject scaffolding, generated icns assets, and bespoke build scripts in favor of the streamlined Swift target and resources committed under `Sources/Quiper` plus `Supporting`.

### Automation

- `.github/workflows/integration_delivery.yml` drives every artifact: the `build` job on `macos-26` runs `actions/checkout@v4`, executes `./build-app.sh`, compresses with `ditto`, and ships the zip via `actions/upload-artifact@v4`.
- Nightly pre-releases and tag pushes reuse the produced artifact via `actions/download-artifact@v4` and publish with `softprops/action-gh-release@v2`, ensuring the same toolchain (macOS runners + SwiftPM) is exercised before public release.
