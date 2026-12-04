# Token Jar security and privacy review

This is a release-gate template. It records required evidence and unresolved questions; it does not claim that a build, Provider, permission, or release passed. Replace `{{PLACEHOLDER}}` only in an external review record. Never put credentials, cookies, raw quota responses, or personal paths in this file.

**Channel scope (2026-09-06):** The current owner-approved distribution channel is
an ad-hoc, unnotarized GitHub prerelease; see the current-channel section of
[Distribution.md](Distribution.md). Developer ID, provisioning, notarization,
clean-host acceptance and full AC sign-off below describe the future stable
channel, not completed prerelease evidence. A prerelease must disclose unperformed
live/hardware checks and must still stop for secret leaks, source/path violations,
unexpected entitlements/payloads, failing verification, or known unsafe behavior.
All six composed adapters use external-provider credentials; app-owned
data-protection Keychain access is not a prerequisite of these sources and is
not promised to work under ad-hoc signing. Never weaken its fail-closed behavior.

## Review identity and decision

| Field | Operator value |
| --- | --- |
| Candidate version/build | `{{VERSION}}` / `{{BUILD_NUMBER}}` |
| Source revision | `{{SOURCE_REVISION}}` |
| Artifact SHA-256 | `{{ARTIFACT_SHA256}}` |
| Bundle ID / Team ID | `{{BUNDLE_ID}}` / `{{TEAM_ID}}` |
| Developer ID identity | `{{DEVELOPER_IDENTITY}}` |
| Review evidence directory | `{{EVIDENCE_DIRECTORY}}` |
| Security reviewer | `{{SECURITY_REVIEWER}}` |
| Review date (with offset) | `{{REVIEW_TIMESTAMP}}` |
| Decision | `UNRESOLVED — do not publish until every blocker is closed` |

A release is blocked by any blank required cell, failed command, unreviewed path, unapproved permission, direct Provider I/O, secret finding, entitlement/import mismatch, or unresolved Provider-source decision.

## Provider source, path, permission, and TCC/FDA matrix

Complete one row for every source actually used. “Official” applies only to the provider-owned, documented boundary; an undocumented method, endpoint, or storage layout remains explicitly labeled `watch` even when reached through an official client. Organization, team, and billing surfaces retain their real names and never masquerade as consumer quota. CodexBar `5e119a9ad76e3453058dab323f98e480f478d049` is the pinned delegated-coordinator policy reference, and OpenUsage `56378e5765f85d38ff413036fd984afe3d4664e4` is the pinned read-only comparison. Neither is a runtime dependency or proof. Token Jar adopts only the preferred Claude OAuth usage path and bounded per-collection recovery, not fallback chains, browser-cookie imports, credential caches, usage scraping, local estimates, or unapproved sources.

| Provider / source kind | Official documentation URL + revision/date | Exact endpoint or canonical path/pattern | Owner that writes/rotates it | Exact files/records and raw fields | Scoped capability/API + mutation flags | Symlink/canonical-containment proof | Permission class / TCC or FDA location | FDA or broad grant required? | User-initiated explanation and pane | Denial/revocation behavior | Before/after mutation evidence | Reviewer/status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Codex / official app-server | `https://developers.openai.com/codex/app-server/` / `{{CODEX_DOC_REVISION}}` | `account/rateLimits/read` and optional `account/read` with `refreshToken: false` over separate allowlisted `codex app-server` stdio processes (at most two at once) for `~/.codex` and every `CODEX_HOME`/`~/.codex-*` home holding `auth.json` | Codex CLI owns and rotates each native session | every keyed primary/secondary `usedPercent`, exact arithmetic complement, duration/reset, balance credit, reset-credit record, and optional account email; account source identity keeps failures and snapshots independent | narrow size/time-bounded Core `CodexAccountUsageReader`; file-store override for every non-default home; no auth mutation methods; `auth.json` opened read-only for identity claims only when two or more homes exist | allowlisted executable candidates and fixed home directories only | none identified | no | terminal login instructions in Distribution.md | missing secondary directory omitted; individual source failure retains only that source's stale data; optional identity failure never substitutes another account | both native homes returned distinct ChatGPT emails and successful usage on 2026-09-05; final application-candidate rerun separate | **SOURCE ACCEPTED — two native sources validated** |
| Claude / unofficial Claude Code OAuth source | pinned CodexBar `5e119a9ad76e3453058dab323f98e480f478d049` coordinator policy; OpenUsage `56378e5765f85d38ff413036fd984afe3d4664e4` read-only comparison | fixed OAuth usage/profile GETs; exact file/Keychain slots (Keychain via `/usr/bin/security find-generic-password -s <service> -a <user> -w`) | Claude Code owns stores and `.oauth_refresh.lock` | `user:profile`; per-slot rejected-token memory (at most two) | silent first reread; one owner-refresh opportunity per account per collection; no POST/write/cache | exact allowlists; empty mode-0700 recovery workspace | none; `security` is trusted by the item ACL Claude Code writes (`apple-tool:`), no Keychain dialog; 5-second bounded subprocess, terminated on timeout/cancel | no broad grant | non-secret progress UI; `RecoveryAction.runSourceCLI` when a session is still unusable after the refresh | 403 no recovery; Keychain read failure (lock, timeout, non-zero exit) keeps stale data; next scheduled cycle retries | 2026-09-16 explicit-only evidence is historical and superseded; authenticated token rotation unverified | **WATCH — authenticated token rotation unverified** |
| Grok / Grok CLI SuperGrok credits, read-only session, CLI-owned renewal | Grok CLI 1.0.44 official stable build (`https://x.ai/cli/stable`) and CodexBar Grok reference / 2026-09-29 | every official OIDC scope and the legacy sign-in entry in `~/.grok/auth.json` (read-only); fixed proxy/conditional billing endpoints; `grok models` at fixed executable paths | Grok CLI owns and rotates the store under `~/.grok/auth.json.lock` | per-entry token/expiry/client identity/user_id/email, quota/reset/source metadata | scoped read only; at most one bounded `grok models` launch per collection; no POST to `auth.x.ai`, no write | canonical owner path, `O_NOFOLLOW`, owner-only mode, single link; empty mode-0700 launch directory | none identified | no | no System Settings request | missing/revoked requests `grok login`; still-expired after the CLI run shows `runSourceCLI` and is reread on the transient schedule | fake-credential CLI experiments and package tests; no real Grok account on the development host | **WATCH — decision (b), 2026-09-29** |
| Cursor / immutable Cursor.app owner session | Cursor usage/limits docs and CodexBar Cursor reference / `{{CURSOR_DOC_REVISION}}` | `ItemTable[cursorAuth/accessToken, cursorAuth/cachedEmail]` in `~/Library/Application Support/Cursor/User/globalStorage/state.vscdb` opened with `immutable=1`, then `GET https://cursor.com/api/usage-summary` | Cursor.app owns and rotates the JWT | billing cycle/type flags; individual and team quota blocks, plan breakdowns, source percentages, and optional cached email | exact immutable SQLite capability plus exact HTTPS destination; token validation and endpoint authentication unchanged; email is display-only | canonical owner path opened with `O_NOFOLLOW`, descriptor-bound immutable SQLite, fixed DB/table/two-key query, ordinary-table and duplicate-row rejection | current host immutable open succeeded without TCC; final actual-open proof required | no broad grant observed; manifest declares only UserDefaults | no System Settings request | missing/expired/rejected session requests source-owner login; I/O/schema failure remains stale; absent/invalid email text is omitted | live main/WAL/SHM facts unchanged under immutable read; email and final frozen rerun pending | **WATCH — live usage shape validated; layout/endpoint undocumented** |
|| Doubao / official arkcli plan usage | `https://github.com/volcengine/ark-cli` / current | `arkcli usage plan --format json` over the allowlisted arkcli executable | arkcli owns and rotates SSO | every Coding/Agent plan window and source used/total/remaining/percentage/reset field; exact same-row remaining/percentage arithmetic only when omitted | narrow size/time-bounded Core `DoubaoPlanUsageReader`; no auth mutation methods | allowlisted executable candidates only | none identified | no | not applicable | missing executable/session requests `arkcli auth login`; generic CLI failure remains stale | no mutation | **WATCH — official arkcli plan usage; never OpenAPI AK/SK** |
| Antigravity / official agy CLI usage | `https://antigravity.google` / agy 1.5.15, 2026-11-23 | `agy --output-format json --log-file /dev/null -p /usage` over the allowlisted agy executable in an new owner-only `mkdtemp` directory with `PATH=/bin:/usr/sbin:/sbin` (no `/usr/bin/open`, so agy cannot open a browser sign-in; checked with agy 1.5.20 on 2026-11-30); `mdat` of the login Keychain generic password `gemini`/`antigravity` through `/usr/bin/security find-generic-password` without `-w` for the default account; for each `~/.agy-<name>` account, the same run with `HOME=~/.agy-<name>` and `AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1` (that folder has no login Keychain, so a renewal agy tried to save there made macOS show "Keychain Not Found"; checked with agy 1.5.24 on 2026-12-05) and only the attributes (type, owner, link count, mode, inode, mtime) of `<folder>/.gemini/antigravity-cli/antigravity-oauth-token`, reached by opening the home directory and every folder with `O_NOFOLLOW`; the file is opened only `O_EVTONLY | O_NOFOLLOW` (no read access), and every attribute is read through Foundation at the descriptor's `F_GETPATH` path, which must still be the descriptor's inode | agy owns and renews its Keychain sign-in and each folder's file sign-in | envelope `status`, `command.name`, `num_turns`, `error`, stderr sign-in prompt; every bucket's `id`, `window`, `remaining_fraction`, `reset_time`, group `name` | narrow size/time-bounded Core `AntigravityUsageReader` (stdout and stderr each capped at 4 MiB, 30-second limit; Keychain lookup 5-second limit); no Antigravity network route; no auth mutation, no token read | allowlisted executable candidates only; attribute-only Keychain listing, skipped while the console is locked; folder chain opened with `O_DIRECTORY | O_NOFOLLOW` and each folder required to be the user's and not group/other-writable, the sign-in file to be the user's single-link regular file with no group/other bits, opened only `O_EVTONLY` and never read; a folder failing that is listed as an unsafe-path failure and agy is not started for it | none identified | no | not applicable | missing Keychain item or sign-in file asks to sign in with agy without starting it; a sign-in prompt or authentication error asks to sign in with agy and pauses that account's launches until its item or file (re-read after the failed run unless the console locked meanwhile) changes or 15 minutes pass, other accounts unaffected; a model turn or other CLI failure stays stale | no mutation | **WATCH — official CLI, undocumented `/usage` output** |

### Accepted source decision and remaining live gates

The WATCH Claude source retains rejected-token identity independently for the exact file and Keychain slots (at most two), including after adopting the other store's fresh token. This prevents A/B oscillation. Only valid `user:profile` `claudeAiOauth` with more than 60 seconds remaining is usable; MCP is forbidden.

Near expiry (60 seconds or less) or usage HTTP 401 rereads the exact file first, then the exact-account Keychain when no usable file session exists, and adopts a changed valid token. The parent retries usage at most once with that changed token. HTTP 403 never recovers. Failure retains the prior in-memory snapshot as stale; a Keychain read failure keeps its own `.retry` action, a session still unusable after the bounded owner refresh is `claude.session.refresh-required` with `RecoveryAction.runSourceCLI`, and a missing/revoked login requires source-owner sign-in.

Every scheduled, manual, startup, restart, wake, and network-restore Claude collection first rereads credentials silently and has `allowsClaudeRecovery=true`; no Keychain dialog authority exists. The Keychain item is read only through `/usr/bin/security find-generic-password -s <service> -a <user> -w` with a 5-second timeout; the process is terminated on timeout or cancellation and late data is discarded. Claude Code writes the item with that tool, so its ACL (`apple-tool:` partition) trusts `security`: no dialog is shown, and Claude Code's token rewrites cannot revoke access. If an item's ACL did not trust `security`, the tool would wait on a dialog until the timeout terminates it; Token Jar never shows or requests one. Exit 44 means no item; any other non-zero exit, timeout, or launch failure is a Keychain read error with `.retry` that keeps stale data. There is at most one owner-refresh opportunity per account per collection, preventing a tight retry loop.

Each recovery preserves the exact account. The screen-unlocked guard applies before a Keychain read; a locked screen or any Keychain read failure aborts that read before any owner CLI and the schedule retries later. Expired or rejected credentials may cause at most one bounded owner `/usage` launch per account per collection, followed by one reread. Claude Code may show its own permission UI during that launch; Token Jar does not and cannot bypass macOS authentication. The UI shows collection progress, not inferred internal phases.

Historical evidence remains scoped to its date: on 2026-09-07, the production Swift adapter and network capability recovered used 0% and remaining 100% from a validated active-period proto3 implicit zero after a period-only proxy response, and all 97 package tests passed for that pre-renewal implementation. Earlier live probing rejected the Grok ACP `x.ai/billing` path because official Grok 1.0.13 returned JSON-RPC -32601.

Historical v4 live HTTP 200/manual/background evidence remains scoped to that revision; v1-v4 and clean `489ba51` artifacts are superseded and nonpublishable. Inspection of Claude Code 2.1.234 embedded JavaScript found the `/usage` forced-renewal path using the official lock. A hand-driven no-tools probe reached the Usage panel while `claude auth status` reported `loggedIn:false`. Neither probe proves authenticated rotation or the current automatic per-collection recovery boundary.

The 2026-09-16 package 206/12 ×3, app 35, bilingual UI 2, audit, catalog, release-tool, and unsigned universal build results verified the superseded explicit-repair-only policy at that revision. They do not establish current silent-recovery success (`/usr/bin/security` Keychain reads, no dialog). Authenticated token rotation and live-token verification for this change remain pending; installation and deployment were not performed for this change.

2026-09-18 final source QA passed all 212 package tests in 12 suites three consecutive times, 13 release-tool tests, Provider I/O audit, 91-key bilingual/resource/plist checks, Swift parsing, and CI YAML validation. CLT tests required the explicit installed Testing macro plugin path. Earlier toolchain lookup failures and the new fixture's async semaphore compile error were corrected before these final passes. Changed-source credential-pattern scanning passed; gitleaks/full history scanning is unperformed.

The first candidate's process-policy force-enable was rejected by review and removed. The native `SecItemCopyMatching` path, its process-policy handling, and its worker-lifetime limitation were later removed entirely: the Keychain item is now read only by the bounded `/usr/bin/security` subprocess, which is terminated on timeout or cancellation, so no late native call or dialog can outlive its waiter.

Xcode app/UI automation remains excluded by owner direction. Source `7e3d024` passed both CI runners; a separate clean checkout built a universal 0.1.13 (14) app with Xcode 27.0. The owner explicitly authorized copying the existing Sparkle key to lab's login Keychain. Authenticated SSH plus a 0600 FIFO carried it directly to the official importer in lab's GUI session; no private-key file, argument, log, or Git payload was created. Public-key readback matched `SUPublicEDKey`; the FIFO was removed and the master key retained. Native GUI approvals allowed lab packaging to complete without weakening ACLs. The extracted signed ZIP passed architecture, code signature, entitlement, payload, Sparkle pin, and leakage audits. Gitleaks 8.30.1 found no leaks in 59 source commits or the extracted app. Five-second startup smoke passed with provider/updater/login-item autostart disabled.

The prerelease is published and feed commit `4d5ef72` carries the exact generated signed feed. Independently downloaded public feed, ZIP, and checksums matched generated bytes and metadata; CryptoKit verified feed and archive Ed25519 signatures using only the pinned public key. ZIP SHA-256: `9727d747e0b071b2ccc44afd6329b9afc2b09815a7e1f235f5e21cd7b8e99ce4`. This is publication/cryptographic evidence, not authenticated Claude token rotation, Sparkle installation/relaunch, clean/quarantined bootstrap, or physical Intel evidence; those remain unverified.

For v0.1.10 on 2026-09-11, the user explicitly accepted prerelease publication with natural-expiry changed-token renewal, real upgrade, physical Intel, and clean/quarantined-host checks disclosed as unverified. This does not waive failed CI, security or payload audits, clean-revision packaging, signed update verification, or remote publication gates. Source CI must pass on the repair commit before publication.

### Usage refresh policy and Grok renewal decision (2026-09-29)

- Scheduling: each provider has its own next check. Success waits 5 minutes; transient failures retry after 60 seconds and double up to 5 minutes; HTTP 429 waits for the larger of `Retry-After` and 60 seconds; authentication-action states are reread quietly every 60 seconds with Claude recovery budgets unchanged. A 15-second wall-clock tick finds due providers and a two-slot pool starts the next provider as soon as one finishes.
- Sleep/network: `NSWorkspace` sleep/wake notifications and `NWPathMonitor` (behind `SystemActivityMonitoring`) stop scheduled collection during sleep, hold it after wake until the path is satisfied or 30 seconds pass, and make network-class stale providers due when the path returns. These carry no provider data.
- Manual refresh within 30 seconds of a provider's last collection start reuses the current state. Opening the usage window or menu collects providers whose last success is older than 60 seconds under the same floor and `Retry-After`.
- Claude supplemental requests: `/api/oauth/profile` once per access token and the reset-ticket query at most every 30 minutes per account, cached only in process memory; expired tickets are removed from display.
- Multi-account discovery: Codex homes (`~/.codex`, `CODEX_HOME`, `~/.codex-*` with `auth.json`, deduplicated by JWT account-identity claims read only when two or more homes exist, at most two app-servers at once); Claude sign-ins (default, `CLAUDE_CONFIG_DIR`, `~/.claude-*`, Keychain service `Claude Code-credentials-<sha256(dir)[0:8]>` or `<dir>/.credentials.json`, identity from `.claude.json`, owner-refresh budget per account, `CLAUDE_CONFIG_DIR` passed to that account's owner refresh); Grok scopes in `auth.json` deduplicated by `user_id`.
- Grok decision, rule (b): experiments with the official Grok CLI 1.0.44 build and fake credentials showed that the CLI rereads `auth.json` under a blocking `flock` on `~/.grok/auth.json.lock` and adopts a sibling's rotation, but Token Jar's former `.token-tank-auth.lock` did not exclude it, and a CLI `invalid_grant` without an observable sibling rotation deletes the entry. Rule (a) was therefore not proven safe. `grok models` renews an expired session non-interactively without model usage, so Token Jar now lets the CLI renew and only reads the file. The CLI exits 0 even when renewal fails, so Token Jar requires a usable token after rereading. No real Grok account was available for live validation.

## Ownership and immutability contract

- Token Jar accepts only Claude AI OAuth credentials, never MCP tokens. It neither changes Claude credentials nor item ACLs/user Keychain settings, sends a refresh POST, nor creates a token cache. Every Claude collection first rereads the exact stores silently and may, if needed, use one bounded recovery opportunity per account that lets Claude Code rotate its own AI OAuth store under `.oauth_refresh.lock`.
- Token Jar may write app-owned generic-password Keychain items through the Core credential capability. It mutates no external-owner store. Since 2026-09-29 the former Grok renewal (refresh grant plus same-file replacement) is removed; the Grok CLI renews its own session when Token Jar runs `grok models` once per collection.
- External CLI/browser stores are immutable to Token Jar. Token Jar no longer creates `~/.grok/.token-tank-auth.lock`; a lock left by an older version is not touched. The provider I/O audit fails if any source mentions `oauth2/token`, `grant_type`, or that lock name.
- External reads use source-specific capabilities with canonical containment, no recursive discovery, and no unreviewed symlink or Keychain-service scan. Write-capable operations and metadata/content mutation are forbidden. Discovery enumerates only the home directory's immediate `.codex-*` and `.claude-*` names (no recursion) and ignores symlinked directories. Provider code cannot instantiate filesystem, network, Security, process, WebKit, or browser APIs.

| Check | Fixture/path identifier | Before facts | Read operation | After facts | Expected result | Evidence / status |
| --- | --- | --- | --- | --- | --- | --- |
| Owner writes fixture | `{{FIXTURE_ID}}` | `{{BEFORE_FACTS}}` | owner-controlled update only | `{{AFTER_OWNER_UPDATE}}` | change belongs to owner | `{{OWNER_UPDATE_EVIDENCE}}` |
| Token Jar read | `{{FIXTURE_ID}}` | `{{BEFORE_FACTS}}` | `{{READ_CAPABILITY}}` with read-only mode | `{{AFTER_READ_FACTS}}` | bytes/metadata unchanged | `{{READ_IMMUTABILITY_EVIDENCE}}` |
| Missing/removed source | `{{FIXTURE_ID}}` | `{{PRESENT_FACTS}}` | source removed by owner | `{{MISSING_FACTS}}` | typed external-session-missing; no login unless contract says so | `{{MISSING_SOURCE_EVIDENCE}}` |
| Unsafe symlink/path escape | `{{SYMLINK_FIXTURE_ID}}` | `{{LINK_FACTS}}` | canonicalization attempt | `{{DENIAL_FACTS}}` | permission/path-unsafe; no follow or fallback scan | `{{SYMLINK_EVIDENCE}}` |

## App credentials and Keychain class

The external `Claude Code-credentials` item is read-only to Token Jar and is read only through `/usr/bin/security find-generic-password -s <service> -a <user> -w` with `<user>` = `NSUserName()`; service-only lookup is forbidden because it selected another OS account during QA. The subprocess has a 5-second timeout and is terminated on timeout or cancellation; late data is discarded. Claude Code writes the item with `security`, so the item ACL trusts it (`apple-tool:` partition): no dialog is shown, and Claude Code's token rewrites on every refresh cannot revoke access. Were an item's ACL not to trust `security`, the tool would wait on a dialog until the timeout terminates it. Every scheduled/manual/startup/restart collection first performs this bounded exact-account reread after the screen-unlocked guard. Screen lock, timeout, or non-zero exit keeps stale data and retries on the schedule; no owner CLI is launched for them. Token Jar changes no ACL or user Keychain setting, calls no `SecItem*`/LocalAuthentication API for the Claude item, and cannot bypass macOS authentication. Claude Code may still show its own permission UI during the collection's single bounded owner launch.

| Case | Required behavior | Evidence |
| --- | --- | --- |
| Normal post-first-unlock read | Read only the app-owned item through Core; do not expose its value to diagnostics or Provider source code. | `{{KEYCHAIN_NORMAL_EVIDENCE}}` |
| Claude Keychain read | `/usr/bin/security find-generic-password -s <service> -a <user> -w` for the exact service and `NSUserName()` account; every collection silently rereads first; 5-second timeout, process terminated on timeout/cancel, late data discarded; exit 44 = no item, other failures = `.retry` with stale data | package tests of the reader; a manual probe on the development Mac returned the item without a dialog in about 0.06 s; authenticated token rotation remains unverified |
| Explicit Provider rejection/revocation | Show the app-owned login action only when the Provider contract identifies rejection/revocation. | `{{KEYCHAIN_REVOKED_EVIDENCE}}` |
| Item deleted by the user | Show app credential setup; never conflate deletion with a temporary lock and never use a plaintext fallback. | `{{KEYCHAIN_DELETED_EVIDENCE}}` |
| Device migration/restore | `ThisDeviceOnly` item does not migrate; require setup on the new device. | `{{KEYCHAIN_MIGRATION_EVIDENCE}}` |

## Snapshot and persistence review

Provider snapshots, raw quota values/responses, reset times, error payloads, copied session data, correlation payloads, and last-known-good values are memory-only for v1. Relaunch begins `neverLoaded`; quitting clears snapshots. Token Jar creates no Claude credential or usage cache. External native Claude stores remain Claude Code-owned, and Token Jar persists no provider session. Claude profile results (keyed by an access-token SHA-256 digest) and reset-ticket results (at most 30 minutes old) are process-memory only. Only non-secret display preferences may persist in `UserDefaults`.

| Storage surface | Allowed data | Forbidden data | Check/evidence |
| --- | --- | --- | --- |
| Keychain | App-owned credentials; read-only exact `Claude Code-credentials` and `Claude Code-credentials-<sha256(config dir)[0:8]>` AI OAuth access | MCP token acceptance/renewal, copies, ACL changes, user-setting changes, raw responses/snapshots | `{{KEYCHAIN_STORE_SCAN}}` |
| UserDefaults/preferences | Non-secret display settings only | Credentials, snapshot, raw response, errors, session data | `{{PREFERENCES_SCAN}}` |
| Files/cache/temp | Read-only native `~/.claude/.credentials.json` and `<config dir>/.credentials.json`; read-only `.claude.json` identity fields; read-only Codex `auth.json` identity claims; Claude runner's and Grok runner's empty mode-0700 temporary workdirs removed after bounded cleanup | Claude credentials, snapshots, raw TUI/output, or other auth data in its workdir; copied response/error/session data; legacy Claude cache fallback; Grok backup/other store | `{{FILES_CACHE_SCAN}}` |
| Logs/crash reports | Redacted category, duration, result class, provider ID where safe | Tokens, cookies, headers, account IDs, raw values/responses | `{{LOG_PRIVACY_SCAN}}` |

## Static Provider boundary audit

Run the checked-in source audit without adding suppressions:

```sh
/bin/bash Scripts/audit-provider-io.sh
```

The audit is restricted to `Sources/CodexProvider`, `Sources/ClaudeProvider`, `Sources/GrokProvider`, `Sources/CursorProvider`, `Sources/DoubaoProvider`, and `Sources/AntigravityProvider`. It must fail closed on direct `FileManager`, `FileHandle`, `Data(contentsOf:)`, `String(contentsOf:)`, POSIX file/open/metadata calls, `URLSession`, `URLRequest`, `Network`/`NW*`, sockets, `SecItem*`/Security, `Process`/shell APIs, `NSWorkspace`, `NSAppleScript`/Apple Events, WebKit/SafariServices, runtime reflection, dynamic loading, filesystem enumeration, and write/delete/rename/chmod/chown APIs. Parsing/value Foundation APIs and injected Core `NetworkRequest` are allowed.

Record the source revision, complete findings output, target file list, and review result. A Provider cannot suppress a finding or import a new dependency to bypass the boundary; move I/O to an audited Core/app composition capability or stop the lane.

| Static check | Expected result | Evidence |
| --- | --- | --- |
| Provider source target list exactly six | no missing/extra target; deterministic sorted scan | `{{STATIC_TARGET_EVIDENCE}}` |
| Forbidden imports/symbols | zero findings | `{{STATIC_FINDINGS_EVIDENCE}}` |
| Package dependency graph | Provider depends only on Domain and narrow Core capabilities | `{{PACKAGE_GRAPH_EVIDENCE}}` |
| Third-party/bundled runtime dependencies | none unless separately approved and reviewed | `{{DEPENDENCY_REVIEW}}` |

## Dynamic open, network, and mutation audit

Static scanning is defense-in-depth. Compose each Provider with recording capabilities and sanitized fixtures, then intercept actual operations. Compare every observed operation to the source/path matrix; an unlisted open, destination, descriptor mode, recursive traversal, symlink resolution, write, rename, delete, chmod, chown, Apple Event, process launch, or browser operation is a failure.

- Filesystem: allow exact read-only provider paths and the empty mode-0700 temporary workdirs of the bounded Claude recovery and the Grok CLI launch, both removed after cleanup. The Claude workdir must contain no credential, snapshot, response, error, or raw TUI persistence. Do not scan a home directory.
- Network: record the injected request destination, method, header classes without values, timeout, cancellation, status, and body size. Claude is limited to OAuth `GET /api/oauth/usage`, optional same-token `GET /api/oauth/profile`, and optional same-token `GET /api/oauth/usage?cedar_ember=1&skip_spend=1` at `api.anthropic.com`. The supplemental reset query permits only that exact query string, no request body, and at most 15 seconds; arbitrary, duplicate, encoded, or profile query parameters remain forbidden. Its `cedar_ember.grants` quantity/expiration schema comes from integrity-verified official Claude Code 2.1.280 native source, not a live-account proof. Only primary usage may retry once with a changed valid token; supplemental errors do not authorize recovery. HTTP 403 does not repair. No reset-redemption, inference, or Admin API request.
- Keychain: accept only `claudeAiOauth`; MCP is forbidden. Read only the exact service plus account `NSUserName()` through `/usr/bin/security find-generic-password … -w` (5-second timeout, terminated on timeout/cancel). Every collection silently rereads first. Screen lock, timeout, or non-zero exit aborts that read and keeps stale data. Do not accept late results or change ACLs/user settings.
- Process/browser/automation: each collection may launch at most one fixed no-tools owner `/usage` process per account, only after silent reread shows expired or rejected credentials. Prompt veto precedes readiness/success, trust is accepted only in the verified-empty workspace and never after `/usage`, and failure launches no replacement. The Grok CLI may be launched once per collection only as `grok models` (fixed executable candidates, empty mode-0700 directory, closed stdin, fixed environment without `GROK_*`, 30-second limit, 256 KiB output cap) after an expired or proxy-rejected session. Browser automation, cookie import, login approval, and PTY usage scraping remain forbidden.
- Mutation: hash and stat reviewed fixtures before and after. Token Jar must not POST, write, copy, or persist Claude or Grok tokens. Claude Code alone may rotate its store under `.oauth_refresh.lock` during the collection's bounded recovery, and the Grok CLI alone may rotate `~/.grok/auth.json` under `auth.json.lock` during the collection's single `grok models` launch; Token Jar rereads and requires a usable token.

| Dynamic scenario | Observed opens/destinations | Mutation/ownership result | Error mapping | Evidence |
| --- | --- | --- | --- | --- |
| Fresh success | `{{SUCCESS_OPERATIONS}}` | `{{SUCCESS_IMMUTABILITY}}` | none | `{{SUCCESS_DYNAMIC_EVIDENCE}}` |
| External owner atomic replacement | `{{OWNER_REPLACEMENT_OPERATIONS}}` | re-read new owner version; no Token Jar lock/copy/write | `{{OWNER_REPLACEMENT_ERROR}}` | `{{OWNER_REPLACEMENT_EVIDENCE}}` |
| Claude bounded collection recovery | exact source slots; silent first reread; one owner-refresh opportunity per account with one bounded owner launch | Claude Code owns rotation/lock; Token Jar performs no token POST/write/copy/cache | still-unusable session reports `claude.session.refresh-required` / `runSourceCLI`; Keychain read failure keeps stale data and `.retry` | superseded explicit-only synthetic evidence is historical; authenticated rotation remains unverified |
| Grok CLI-owned renewal | `~/.grok/auth.json` read, one `grok models` launch from an empty mode-0700 directory, reread | Token Jar writes nothing; the CLI may rotate under `auth.json.lock` | still-expired session reports `runSourceCLI`; missing CLI reports `grok.cli-refresh.executable-missing` | package tests with fake store/refresher and a fake executable; real Grok renewal unverified |
| Offline/timeout/429 | `{{NETWORK_FAILURE_OPERATIONS}}` | no local mutation | stale/retry; no login | `{{NETWORK_FAILURE_EVIDENCE}}` |
| Permission denial/TCC revoke | `{{PERMISSION_OPERATIONS}}` | no fallback scan or workaround | permissionDenied/stale; frozen System Settings action | `{{PERMISSION_EVIDENCE}}` |
| Malformed/schema change | `{{SCHEMA_OPERATIONS}}` | no snapshot persistence | data-format/schema stale | `{{SCHEMA_EVIDENCE}}` |

## TCC/FDA permission stop gate

Discovery that a required source is TCC-protected, needs Full Disk Access, needs Files and Folders consent, or needs a similarly broad user grant **stops the affected Provider lane for separate explicit consensus**. It is not routine onboarding and is not waived by a successful local test. The reviewer must record exact location, minimum grant, user explanation, denial behavior, and why no narrower source exists before any approval.

- The request, if approved, is initiated by the user from the affected Provider setup/recovery surface and names the Provider, exact read-only quota purpose, and System Settings pane.
- General permission denial or revocation remains stale and never triggers a workaround. For Claude, a Keychain read failure (screen lock, timeout, non-zero `security` exit) keeps its `.retry` action, preserves the in-memory value, and launches no additional CLI in that collection; a session still unusable after the bounded owner refresh maps to `claude.session.refresh-required` with `RecoveryAction.runSourceCLI`. Token Jar never shows a Keychain dialog and has no repair action.
- Token Jar never changes permissions or ownership and never edits, resets, disables, or bypasses TCC or SIP. Do not use `tccutil reset`, modify the TCC database, disable SIP, inject entitlements, grant Terminal-wide access, or instruct the user to weaken system protections.
- Browser automation, cookie import, PTY usage scraping, arbitrary interactive CLI driving, and Apple Events are forbidden. The sole Claude PTY exception is one fixed no-tools owner `/usage` attempt per account during a collection's bounded recovery. It never supplies usage data or automates login/browser approval; a Keychain read failure launches nothing. The approved Codex app-server boundary is provider-documented JSON-RPC, not UI automation.
- User-initiated account addition is a handoff, not automation. Only after the user names a Codex or Claude account in Settings does Token Jar write one mode-0700 `.command` script to the temporary directory and open it with Terminal through LaunchServices (no Apple Events). The script deletes itself, creates `~/.codex-<name>` or `~/.claude-<name>` (mode 0700) when missing or empty, and runs `codex login -c 'cli_auth_credentials_store="file"'` with `CODEX_HOME` or `claude auth login` with `CLAUDE_CONFIG_DIR` from the allowlisted executables (else `PATH`); the user completes the official login, and Token Jar never reads input, drives the CLI, or handles tokens. A folder holding other files is refused. Token Jar then only checks for `auth.json`, `.credentials.json`, or an `oauthAccount` record in `.claude.json` every 2 seconds for at most 15 minutes. Removing an account only records its source ID in preferences and deletes no file or Keychain item.

| Provider | Exact protected location | Minimum requested permission | Why narrower read is impossible | User explanation/pane | Denial/revocation | Consensus decision |
| --- | --- | --- | --- | --- | --- | --- |
| Codex | allowlisted CLI executable only; Token Jar does not open the Codex credential store | none | official app-server owns credential access | no System Settings request | missing/revoked owner session requests Codex login; generic failure stays stale | no TCC/FDA grant approved |
| Claude | exact file/service/OAuth/executable | no Keychain dialog (`/usr/bin/security`, trusted by the item ACL, 5-second bounded subprocess); no TCC/FDA | exact read-only credentials; every collection silently rereads first and may launch one owner CLI per account only for expired/rejected credentials | non-secret progress UI; Claude Code may show its own permission UI during bounded recovery | 403 does not recover; Keychain read failure keeps stale data; still-unusable session shows `runSourceCLI`; missing/revoked requires `claude auth login`; next scheduled cycle may retry | no direct token POST/write/copy/cache, authentication bypass, or ACL/user-setting mutation; WATCH |
| Grok | `~/.grok/auth.json` (read-only); fixed `grok` executables; primary `cli-chat-proxy.grok.com/v1/billing?format=credits`; conditional `grok.com/grok_api_v2.GrokBuildBilling/GetGrokCreditsConfig` | none | Grok CLI owns and renews the store; Token Jar reads it and may run `grok models` once per collection | no System Settings request | missing/revoked login requests `grok login`; a session still expired after the CLI run shows "Run the Grok CLI once to renew"; after a first proxy 401/403, reread once and retry once; unknown proxy usage and failed/unrecognized fallback remain unknown with proxy metadata preserved | no TCC/FDA grant required |
| Cursor | `~/Library/Application Support/Cursor/User/globalStorage/state.vscdb` and active SQLite sidecars | none observed; final candidate actual-open proof pending | immutable fixed-record read avoids browser stores and SQLite lock/SHM mutation | no System Settings request | permission denial remains stale and stops the lane; no fallback or broad prompt | no broad grant approved; current-host immutable open succeeded |
|| Doubao | allowlisted arkcli executable only; Token Jar does not open the Volcengine credential store | none | official arkcli owns credential access | no System Settings request | missing/revoked owner session requests `arkcli auth login`; generic failure stays stale | no TCC/FDA grant required |
| Antigravity | allowlisted agy executable; attributes of the login Keychain item `gemini`/`antigravity`, never its secret; attributes of `~/.agy-<name>/.gemini/antigravity-cli/antigravity-oauth-token`, opened only `O_EVTONLY` (no read access) and never read, through an `O_NOFOLLOW` folder chain | none (Settings › Add Account only creates `~/.agy-<name>` with mode 700 in the Terminal script it opens) | official agy owns every sign-in | no System Settings request | missing or rejected sign-in asks to sign in with agy; that account's launches pause until its Keychain item or sign-in file changes or 15 minutes pass; generic failure stays stale | no TCC/FDA grant required |

## Logs, fixtures, archive, and secret scan

Use sanitized fixtures with unique canary values held outside the repository. Scan source, package build output, archive, exported app, DMG/ZIP staging, logs, crash reports, preferences, evidence, and CI artifacts. Retain command, tool version, scope, pattern class, and result; never retain the canary secret itself.

| Surface | Scan scope | Secret classes | Expected result | Evidence |
| --- | --- | --- | --- | --- |
| Source/fixtures | repository and test resources | seeded canaries, API-key/token/cookie-shaped values, account IDs | zero findings | `{{SOURCE_SECRET_SCAN}}` |
| Build/archive/export | `.xcarchive`, app, frameworks, resources | same plus embedded credentials/private keys | zero findings | `{{ARCHIVE_SECRET_SCAN}}` |
| Logs/crash/diagnostics | collected runtime output | headers, cookies, raw responses, paths, identifiers | zero findings; redaction verified | `{{LOG_SECRET_SCAN}}` |
| Evidence/CI artifacts | `{{EVIDENCE_DIRECTORY}}`, workflow artifacts | credentials, tokens, unredacted requests | zero findings | `{{EVIDENCE_SECRET_SCAN}}` |

A finding blocks the release. Do not hide, truncate, or delete a failing line to obtain a clean scan; rotate any test credential and repeat the full review.

## Entitlements, signing, and import inspection

Inspect the exact Developer ID candidate and every nested code object. Record unedited output and compare it with the approved release record:

```sh
/usr/bin/codesign --display --verbose=4 "{{APP_PATH}}"
/usr/bin/codesign --verify --deep --strict --verbose=4 "{{APP_PATH}}"
/usr/bin/codesign -d --entitlements :- "{{APP_PATH}}"
/usr/bin/codesign -d -r- --verbose=4 "{{APP_PATH}}"
/usr/bin/otool -L "{{APP_PATH}}/Contents/MacOS/Token Jar"
/usr/bin/find "{{APP_PATH}}" -type f -print
```

Required findings:

- Developer ID Application identity and Team ID match the release record; designated requirement is captured from the signed app, not invented.
- The embedded Developer ID profile authorizes the exact application identifier used as the data-protection Keychain default group; profile-derived application/team identifiers and any Keychain group contain no extra shared group.
- Hardened Runtime remains enabled. The user approved only `com.apple.security.cs.disable-library-validation=true` for ad-hoc hosts to load Sparkle without a Team ID. App Sandbox, JIT, unsigned executable memory, Automation, Apple Events, and broad temporary exceptions remain absent. Re-enable library validation for Developer ID distribution.
- Only pinned Sparkle 2.9.6 and its exact framework/Autoupdate/Updater.app/distributed XPC inventory are approved. Lookalike or extra payloads are rejected. WebKit references are vendor-only; `SUShowReleaseNotes=false` disables HTML release-note UI.
- `LSUIElement` remains true. No login item or embedded browser is added. Sparkle's audited installer/relaunch processes may run during user-approved updates; the application delegate finishes provider shutdown before relaunch.

### Native signed-update threat model

Sparkle replaces the JSON checker entirely: scheduling, preferences, download,
verification, installation and relaunch are vendor-managed. Provider capabilities
are unchanged; no shell installer or parallel notification checker remains.

| Threat | Required control |
| --- | --- |
| Feed compromise | HTTPS signed appcast, pinned `SUPublicEDKey`, `SURequireSignedFeed=true`, `SUSignedFeedFailureExpirationInterval=0`; invalid metadata fails closed indefinitely |
| Corrupt/substituted archive | Ed25519 signature and `SUVerifyUpdateBeforeExtraction=true`, then Sparkle's installation checks |
| Unreviewed executable | Exact pinned vendor inventory, strict signatures, host/dependency import and payload gates; no blanket helper allowance |
| Signing-key theft/loss | Operator login Keychain account `token-jar-updates`; no private-key export/logging/publication; secure Keychain backup; key loss requires a manually installed new trust root |
| Silent install | Automatic checks can be disabled; `SUAllowsAutomaticUpdates=false` and `SUAutomaticallyUpdate=false`; native update approval required |
| Provider data leakage | No account/usage/credentials passed to Sparkle; system profiling and release notes disabled |
| Shutdown race | Preserve asynchronous AppModel termination before replacement/relaunch |
| Bad signed release | Retain prior verified app/assets/feed; test old-to-new installation; publish assets before feed; monotonic build numbers and manual rollback |
| Library injection risk | Approved host-only library-validation exception, all other Hardened Runtime protections retained, exact entitlement dictionary audited; remove exception when Developer ID becomes available |

The fixed feed is
`https://raw.githubusercontent.com/nahwan-kim/token-jar/main/appcast.xml`.
Packaging generates versioned archive URLs in this repository's GitHub Releases.
GitHub/CDN receives ordinary HTTP connection metadata including IP address.
Sparkle may follow hosting redirects; cryptographic validation, not a zero-redirect
claim, is the update trust boundary. Its app-private preferences, cache and
staging files contain update material, not provider snapshots.

Ad-hoc signing is not Apple publisher verification. EdDSA authenticates continuity
from the public key embedded at first manual installation, not the initial
download's provenance. Gatekeeper, quarantine, translocation, read-only locations,
and authorization remain ordinary macOS gates. Never remove quarantine or disable
Gatekeeper/SIP to make tests pass. Versions through 0.1.3 need manual bootstrap.

| Inspection | Actual output reference | Reviewer result |
| --- | --- | --- |
| Signature identity/flags | `{{CODESIGN_DISPLAY_EVIDENCE}}` | `{{SIGNATURE_RESULT}}` |
| Entitlements | `{{ENTITLEMENTS_EVIDENCE}}` | `{{ENTITLEMENTS_RESULT}}` |
| Designated requirement | `{{DESIGNATED_REQUIREMENT_EVIDENCE}}` | `{{DESIGNATED_REQUIREMENT_RESULT}}` |
| Linked imports/dependencies | `{{IMPORT_EVIDENCE}}` | `{{IMPORT_RESULT}}` |
| Nested payload inventory | `{{PAYLOAD_EVIDENCE}}` | `{{PAYLOAD_RESULT}}` |

## Privacy data-flow record

| Data | In-memory lifetime | Keychain | Preferences/disk | Network destination | Logs/diagnostics | Deletion/quit behavior |
| --- | --- | --- | --- | --- | --- | --- |
| Raw quota values and reset times | process lifetime only | no | no | `{{PROVIDER_DESTINATIONS}}` response only | redacted result class/duration; no raw values | cleared on quit; no snapshot file |
| Optional account email | snapshot/process lifetime; compact provider header and full tooltip/accessibility text | no | no | same provider-owned source only | never | cleared on quit; stale snapshots retain only their own email |
| App-owned credential | transient process use | yes, frozen class | no | injected request only | never | Keychain owner action only |
| External CLI/app owner session | read buffer only; Claude profile results keyed by a token digest | no copy or cache | owner store only; Token Jar writes none | exact accepted source only | never | buffer released after parse; memory results cleared on quit |
| Display preferences and stable opaque representative quota ID | UI/process lifetime | no | UserDefaults only; account/source identity components are SHA-256-digested before ID construction | none | no secrets or raw account identifiers | user reset/remove |
| Errors/correlation IDs | in-memory state | no | no raw payload | no secret headers/body | redacted class only | cleared on quit |
| Update feed/archive | Sparkle operation lifetime | release signing key only on operator machine, never client | Sparkle preferences/cache/staging | signed GitHub feed and versioned GitHub/CDN archive | Sparkle update status, no provider data | Sparkle-managed cleanup |

The host `PrivacyInfo.xcprivacy` declares app-private `UserDefaults` (`CA92.1`). Host/Core direct FileTimestamp imports remain prohibited. The pinned Sparkle 2.9.6 payload does not ship a separate privacy manifest; updater-only filesystem imports are an explicit vendor exception, not evidence of App Store privacy compliance. A future App Store/privacy submission requires a separate review of Sparkle's actual required-reason API uses and declarations. Do not add `3B52.1` for the automatic Cursor.app path or copy an unrelated SDK's reason.

## AC-11 numeric evidence procedure

Run each of the three independent measurements against the exact process and final regular-file DMG/ZIP artifact:

```sh
/bin/bash Scripts/measure-idle.sh "{{PID}}" "{{EVIDENCE_DIRECTORY}}/run-1" "{{ARTIFACT_PATH}}"
```

Use a new evidence directory for runs 2 and 3. `status=NUMERIC_PASS` means only that all 361 samples, 360 intervals, CPU, maximum RSS, drift, stable-process fingerprint, and artifact-hash gates passed. It is **not** AC-11 sign-off. A reviewer must still match the retained host facts to the frozen physical reference-host requirements and attach proof that all five Providers reached terminal state once under the normal five-minute schedule after warm-up. Notarization and clean-host evidence remain separate release gates.

## Release sign-off checklist

The following checklist is intentionally unresolved until evidence is attached. A checkbox is not a claim that the release passed.

- [ ] All six Provider source rows have an exact source/path/permission/TCC record and complete raw-field inventory.
- [ ] Codex uses only the approved app-server boundary and sends no authentication or mutation method.
- [ ] Claude retains rejected identities per exact file/Keychain slot, adopts a changed valid external token on near-expiry/401 reread, retries HTTP once only with that token, and never repairs on 403.
- [ ] Grok reads every official OIDC/legacy session in `~/.grok/auth.json` read-only, deduplicated by user_id; an expired or proxy-rejected session runs `grok models` at most once per collection from a fixed executable path, empty directory, 30-second limit, and 256 KiB output cap, then rereads the file and retries the primary proxy once. Token Jar sends no refresh grant and writes no Grok file. The unchanged same-session, no-cookie, 6-second billing fallback runs only after a successful proxy response with unknown usage and preserves proxy reset/source metadata. No cookies, Grok ACP stdio, interactive CLI driving, manual-token UI, local estimates, or xAI Management API.
- [ ] Cursor reads only the fixed Cursor.app SQLite record with `immutable=1`, persists no token, imports no browser session, and calls only usage-summary.
- [ ] Doubao uses only the approved arkcli usage-plan boundary and never signs OpenAPI requests or copies Volcengine credentials.
- [ ] Antigravity starts only the allowlisted agy executable with the literal `/usage` arguments and without `/usr/bin` on `PATH` (no browser sign-in), reads only the attributes of agy's Keychain item, never starts agy without that item or again within 15 minutes of a sign-in prompt unless the item changes, and sends no network request of its own.
- [ ] Each `~/.agy-<name>` account runs that same command with `HOME` set to its folder and `AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1` (the default account never gets it), with executable candidates still from the real home, is detected only by the attributes of its sign-in file reached through `O_NOFOLLOW` folders owned by the user, opens that file only `O_EVTONLY | O_NOFOLLOW` and never reads it, reports a symlinked or foreign folder as an unsafe path without starting agy, and pauses only itself after a sign-in prompt.
- [ ] Scheduled, manual, startup, restart, wake, and network-restore Claude collections silently reread exact credentials first; all have `allowsClaudeRecovery=true`, while `isUserInitiated` truthfully records the trigger. No Keychain dialog authority, cooldown, or repair action exists; the item is read only through `/usr/bin/security find-generic-password … -w` with a 5-second timeout and termination on timeout/cancel.
- [ ] Each account has at most one owner-refresh opportunity and one bounded owner `/usage` launch per collection for expired/rejected credentials. Keychain read failures (screen lock, timeout, non-zero exit) keep stale data, launch no owner CLI, and retry on the schedule. No Keychain dialog is ever shown by Token Jar.
- [ ] No quota snapshot, raw response, copied session data, or error payload persists on disk; relaunch starts `neverLoaded`. Token Jar creates no Claude or Grok credential cache and persists no provider session; Claude profile/reset-ticket results are memory-only.
- [ ] Static Provider I/O audit passes with the exact six-target scope and no suppression.
- [ ] Dynamic audits cover silent first reread, near-expiry and 401 changed-token-only single HTTP retry, 403 no-recovery, stale retention with `.retry` for `keychainUnavailable` and `claude.session.refresh-required` / `runSourceCLI` for a still-unusable session, `security` timeout/cancel termination, exit-44 and non-zero-exit mapping, truthful initiation state, five-minute cadence, one opportunity per account per collection, progress lifecycle, screen-lock abort, no tight loop, and forbidden fallbacks. Authenticated token rotation remains a live-verification gap.
- [ ] Logs, fixtures, archive, exported product, evidence, and CI artifacts contain no secrets or raw account identifiers.
- [ ] Entitlements, signature, designated requirement, imports, nested payloads, and Hardened Runtime match the approved record; App Sandbox and Release coverage instrumentation are absent, the app is stripped, and no user-home build path, browser, updater, or helper exists.
- [ ] TCC/FDA need was either disproven or separately approved with a narrow user-initiated explanation; no SIP/TCC hack, Automation, or Apple Event was used.
- [ ] The manifest declares only required-reason APIs actually used; direct FileTimestamp APIs and the inapplicable `3B52.1` reason remain absent.
- [ ] Distribution evidence is retained: artifact SHA-256, official HTTPS URL, Developer ID, notarization response, staple validation, and clean-host Gatekeeper output.
- [ ] Frozen AC-11 evidence has three independent `NUMERIC_PASS` runs with 361 rows and 360 intervals each, stable-process fingerprints, CPU `< 1.00%`, maximum RSS `< 102400 KiB`, drift gate, reference-host facts, exact artifact facts, and separately reviewed provider terminal-state evidence attached.

Security reviewer: `{{SECURITY_REVIEWER}}`  Signature/date: `{{SECURITY_SIGNOFF}}`

Release owner: `{{RELEASE_OWNER}}`  Decision record: `{{RELEASE_DECISION_RECORD}}`

Until every applicable item has evidence and every Provider-source blocker is explicitly closed, the candidate remains blocked and this document must not be presented as a passed release review.
