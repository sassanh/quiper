# Repository Guidelines

## Project Structure & Module Organization

- macOS app code lives in `Quiper/`. Entry points: `Main.swift` (launch), `App.swift` (app delegate), and `MainWindowController.swift` plus its extensions (overlay window + tab stacks). Reusable views sit in `Quiper/Components/`, with helpers beside the entry points (e.g., `OverlayWindow.swift`, `ShortcutRecorder.swift`, `WebViewManager.swift`).
- Code shared by macOS and iOS lives in `QuiperShared/`: constants (`Constants.swift`), settings models and persistence (`SharedSettings.swift`, `SettingsCodec.swift`), and the notification bridge (`WebNotificationBridge.swift`).
- iOS app code lives in `QuiperiOS/`; the login-item link helper lives in `QuiperLinkHelper/`.
- Settings UI: `Quiper/Settings.swift`, `Quiper/SettingsView.swift`, and `Quiper/Components/SettingsComponents.swift`.
- Assets: `Quiper/Assets.xcassets`, `Quiper/logo/`, and `Supporting/Info.plist`. Release builds drop `Quiper.app` at repo root.

## Build, Test, and Development Commands

- `xcodebuild -project Quiper.xcodeproj -scheme Quiper -configuration Debug -destination "platform=macOS" build` — Debug build (macOS 14.6+ deployment target).
- `./build-app.sh` — universal Release bundle (arm64 + x86_64) + Info.plist + assets + codesign; outputs `Quiper.app` at repo root.
- The macOS scheme is `Quiper`; the iOS scheme is `QuiperiOS`.
- Ensure a current Xcode toolchain is installed (`xcode-select --install`; the repo builds with Xcode 27.2).

## Coding Style & Naming Conventions

- Swift 5 language mode with `SWIFT_APPROACHABLE_CONCURRENCY` enabled; write concurrency-clean code that also passes under Swift 6 rules. Use 4-space indentation and file-scoped `import`s.
- Types and protocols in UpperCamelCase; properties, functions, locals in lowerCamelCase; constants prefer `let`.
- Favor `struct` and `enum` for value semantics; mark classes `final` unless subclassed.
- Keep UI work on the main thread; isolate side effects in helpers (e.g., notification dispatch, hotkey capture).
- Follow the [Settings Styling Standards](docs/settings-styling.md) when adding or modifying rows, sections, and controls in the Settings window.
- If you introduce formatting, use `swift-format` defaults; avoid reflowing unchanged code.

## Testing Guidelines

- The XCTest targets are `QuiperTests` (macOS unit), `QuiperUITests` (macOS UI), `QuiperiOSTests` (iOS unit), and `QuiperiOSUITests` (iOS UI).
- Prefer focused unit tests for shortcut parsing, notification metadata, and settings serialization. Run only macOS unit tests with:
  `xcodebuild test -project Quiper.xcodeproj -scheme Quiper -destination "platform=macOS" -only-testing:QuiperTests`
- To run tests with code coverage, run `./tests-with-coverage.sh [macos-unit|macos-ui|ios-unit|ios-ui|macos-all]` (defaults to `macos-all`).
- For UI changes, include a quick manual checklist (hotkey capture, overlay show/hide, service switching) in the PR.

## Commit & Pull Request Guidelines

- Follow the Conventional Commits-style prefixes: `feat:`, `fix:`, `docs:`, `style:`, `refactor:`, `perf:`, `test:`, `build:`, `ci:`, `chore:`, `revert:` (see recent history).
- Keep subject lines imperative, lowercase, and concise: `feat(ui): add session actions menu`.
- **DO NOT CREATE ONE-LINE COMMITS**: Every commit must include a meaningful description body explaining the value delivered and the important behavior changes, unless the user explicitly requests a subject-only commit.
- **Do not pollute commit messages or changelogs with irrelevant technical details. Write clearly and focus strictly on the value delivered to the reader.**
- **Treat changelog updates as release bookkeeping: include the file when appropriate, but never mention changelog maintenance in a commit subject or body. Describe the user-facing change instead.**
- Use a bulleted list (`- Details...`) in the body for multiple changes, starting each bullet with a capital letter. **CRITICAL: Do NOT use multiple `-m` flags for bullet points (e.g. `git commit -m "sub" -m "- 1" -m "- 2"`), as this inserts a blank line between every single bullet. Instead, pass the body as a single multiline string or use a temporary file to keep bullet points adjacent.**
- **Write changelog entries only as what the final version delivers to the user** — the value delivered, not the journey. Never describe implementation details, intermediate failures, fixes done along the way, or debugging that led to the result. Readers see only the diff and the final behavior; the changelog must describe exactly that, in a few concise bullets.
- PRs should summarize behavior change, list manual tests, and note platform (macOS version, Intel/Apple Silicon). Add screenshots or short screen recordings for UI-facing edits and mention if settings schema changes.

## Releases

- A release preparation commit should add a small paragraph at the top of the relevant changelog section explaining the main things done since last commits, only highlights, not more than 3 items.

## Configuration & Security Notes

- User settings live at `~/Library/Application Support/app.sassanh.quiper.Quiper/settings.json` (and `app.sassanh.quiper.QuiperDev/settings.json` in Debug); include migrations if you change its shape or location.
- Notifications use the WebKit bridge; ensure new features respect macOS notification permissions and sandbox expectations.

## Settings Persistence & Migration Rules

- **Establish semantics from evidence before changing persisted data.** Inspect the active encoder, decoder, existing migrations, representative stored data, and relevant history. Never infer a field’s purpose, a version’s meaning, or the repository’s compatibility policy from its name or type.
- **Do not invent missing migration inputs.** Release boundaries, defaults, compatibility windows, and old-to-new mappings must come from authoritative repository evidence or explicit user direction. If a material input cannot be established, ask before implementing.
- **Use only authoritative migration predicates.** A migration condition must state exactly what metadata it compares, what that metadata represents, and why the comparison proves the migration is eligible. Never substitute a convenient proxy for an unknown boundary.
- **Separate detection, transformation, persistence decisions, and persistence.** Treat them as distinct stages with names that truthfully describe completed state versus pending work. A flag that records a completed decode-time transformation must not be named as though the transformation is still required.
- **Keep schema direction explicit.** Follow the repository’s established compatibility contract; normally, legacy representations belong only at the decoding boundary, the in-memory model represents the current schema, and encoding emits only the current schema. Do not retain obsolete model state merely to make migration code convenient.
- **Require migrations to be deterministic, lossless, and idempotent.** Handle missing, partial, mixed, unknown, and newer data conservatively. Re-reading migrated output must not migrate again or change values.
- **Verify the entire transition.** Cover legacy decoding and exact value mapping, current-schema round trips, removal of obsolete encoded data, and stable repeated reads. Add focused tests for these guarantees, but do not execute them without the explicit approval required below.

## Agent Behavior Rules

- **BUILD WARNINGS ARE NOT ACCEPTABLE**: When implementing or refactoring code, always aim for zero compiler warnings. Code must be written cleanly, following the strict concurrency guidelines of Swift 6, and avoiding deprecated APIs. Any warnings introduced during changes must be resolved immediately before completing the task.
- **DO NOT RUN TESTS WITHOUT EXPLICIT APPROVAL**: Never execute any test suites, unit tests, integration tests, or UI test commands (e.g., `xcodebuild test`, `swift test`, or helper test scripts) unless explicitly requested and approved by the user in the current message context.
- **NEVER KILL QUIPER PROCESSES WITHOUT EXPLICIT APPROVAL**: Do not run `pkill`, `killall`, `kill`, or any other process termination against Quiper (including `pkill -x Quiper`, `killall Quiper`, or broad name matches). Production and Debug both run as process name `Quiper`; killing by name will also terminate the user's day-to-day production app. To relaunch a Debug build, launch the new binary without stopping other instances—or ask the user to quit the Debug app themselves. Only terminate a Quiper process if the user explicitly asks you to in the current message.
- **NEVER READ PRODUCTION QUIPER DATA WITHOUT EXPLICIT APPROVAL**: Do not read the production app state under `~/Library/Application Support/app.sassanh.quiper.Quiper/` unless the user explicitly asks for it in the current message.
