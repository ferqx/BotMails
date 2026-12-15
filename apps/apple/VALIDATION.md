# Apple verification

The [product contract](PRODUCT.md) defines acceptance. The [Apple README](README.md#design-verification) links to the editable BotMails frames. This record distinguishes synthetic background checks, native UI checks and separately authorized single-chat and two-chat Gmail runs on Mac.

## iPhone Gmail integration · 2026-12-15

Local changes based on `1b5cfcd`, Xcode 27.3. All 39 Swift tests passed. The [phone session test](Tests/BotMailsCoreTests/ThreadAttachmentTests.swift) used synthetic Gmail HTTP responses to verify a separate mail journal, relaunch, two turns, direct parent headers, deduplication and original bytes for same-named external and inline files. The [authorization tests](Tests/BotMailsCoreTests/GmailAuthorizationTests.swift) covered callback rejection and renewal without a desktop secret.

On the iPhone 17e simulator running iOS 26.5, the focused native tests for composer taps, Google binding across relaunch and email confirmation passed. The extended [email interaction test](UITests/ConversationFlowTests.swift) also passed with the attachment reopened from Chat details. The provider was simulated throughout. The unsigned iOS Release build and Mac compatibility build passed. Physical devices, live OAuth, actual Gmail delivery and live attachment retrieval were not tested.

## Same Bot conversation results

**Passed for two direct chats on one Mac using the same Bot, recipient and Gmail account.** Across three controlled runs on 2026-12-12, all nine distinct replies matched their intended deliveries. Chat A received five replies and chat B received four. No cross-chat or duplicate entries were found. The counts exclude the separate single-chat checks.

| Live check | Replies in A | Replies in B | Verified files | What the run demonstrated |
| --- | ---: | ---: | ---: | --- |
| [Routing](README.md#two-chats-with-the-same-bot) · MAIL-03 | 2 | 1 | 0 | Each response matched its own sent copy. This earlier build used three subjects. A2 belonged to chat A but had its own email thread. |
| [Context](README.md#verify-context-and-received-attachments) · MAIL-07, MAIL-08, FILE-02 | 1 | 1 | 2 | Each follow-up continued A1 or B1. Both replies recovered their own earlier code. The two same-name text files retained different, correct contents. |
| [Office and research](README.md#office-and-research-tasks) · MAIL-09, FILE-03 | 2 | 2 | 4 | Each task and revision stayed in its original thread. A retained the budget terms and returned two CSV files. B retained the provider order and returned two Markdown files. |

**Thread continuity.** The six submissions after the routing run continued two distinct Gmail threads. Each referenced the matching Bot reply in its own thread. The earlier A2 remained separate. The Debug and Release tools reopened all three runs locally and reproduced the counts above. Reopening generated no new deliveries.

**Shared logic and native UI.** Reverse arrival and duplicate delivery were exercised by replay. The live routing run observed A1, A2, then B1. Mac offscreen checks covered switching chats, independent drafts, unread state, attachment previews and export. The iPhone simulator used synthetic messages and files. See the [background regression](#background-regression-for-office-and-research) for the build and test results.

**Limits.** The live checks used the separate Mac tool. The regular Google-linked composer still saves drafts only. Physical iPhone mail delivery, sustained high concurrency and long-term Bot recall were outside these runs.

## Reproduce the checks

From `apps/apple`, run `bash scripts/check-background.sh all`. Each run writes a private report under `DerivedData/Checks/`. Generated screenshots and build products are excluded from Git. Use the report's `environment.txt` to identify the Git base and toolchain. The local changes are uncommitted, so the base alone cannot identify the build. From `apps/apple`, verify the source files with `shasum -a 256 --check <report>/sources.sha256`.

## Evidence by surface

| Surface | Coverage | Evidence in the run directory |
| --- | --- | --- |
| Shared logic | Private group delivery, original binding, retry safety, direct parents, ambiguous replies, old journal data, duplicate submissions and sync failures | `core.log`, BotMailsCoreTests |
| Offline session | Separate same-Bot drafts, relaunch, editing during a send, retrying failed writes, invalid bindings and late replies. Mailbox checks cover adding and editing Bots, changing authorizations, reloading and retaining drafts in Google-linked chats. | `core.log`, BotMailsDemoTests |
| Mac native views | Unshown SwiftUI views at 820 × 520, 900 × 560, 1236 × 704 and 1476 × 704 pt. The runner activates the inspector and send controls in process. It renders glass into a Metal texture and checks both edges between the icons. | `mac-offscreen.log`, `MacOffscreen/` |
| iPhone Simulator | Native XCTest with a separate test profile in each case. See the result bundle for the individual tests and the manifest for screenshot names. | `iPhone.xcresult`, `iphone-summary.json`, `iPhone/manifest.json` |
| Foreground Mac UI | Physical pointer feedback, keyboard input, sheet attachment, window chrome and active window reflections require a separate desktop. | Open. The background run kept the desktop available. |
| Real mail | A direct check, three requests across two chats, two context follow-ups and four office and research tasks used an existing Gmail account and one external Bot. Separate checks verified reply routing, thread continuity, recall, task results and received files. | See MAIL-03 and MAIL-06 through MAIL-09 below. Private email and attachments stay outside build and test reports. |
| Physical devices and notifications | No physical iPhone, iPad or background system notification test was performed. | Not run |

## MAIL-09, CHAT-07 and FILE-03 · Office and research tasks

**Four direct replies and four task files verified.** This [controlled Mac run](README.md#office-and-research-tasks) had approval for up to four messages to one Bot, one Keychain prompt and retrieval of the corresponding task files. It used the two distinct Gmail threads from the context check below. Each initial task replied to that thread's last verified Bot message. Each revision waited for its own new response, then replied to it. The separate live tool had SHA-256 `cbf3c23be8f8c658ca86d00676fd2e381ccfa9a193c8c76cbcdc7e6a5686dc2c`. The normal app composer remained draft-only for Google-linked chats.

| Task | Queued | Gmail accepted | Reply archived | Original document |
| --- | --- | --- | --- | --- |
| Office budget | 22:26:04 | 22:26:05 | 22:28:25 | CSV, 214 bytes |
| API research | 22:26:17 | 22:26:18 | 22:28:25 | Markdown, 4,166 bytes |
| Revised budget | 22:28:27 | 22:28:28 | 22:29:36 | CSV, 389 bytes |
| Acceptance checklist | 22:28:41 | 22:28:42 | 22:30:44 | Markdown, 7,682 bytes |

Times are local to Asia/Shanghai on 2026-12-12. Archival includes polling delay. The four sent copies matched their expected subjects, parent Message-IDs, reference chains and Gmail thread IDs. Each response matched the original mailbox, Bot and exact new parent in the same thread. Both local inspection builds reopened the saved exchanges and verified the cached bytes. Four submissions produced four distinct replies, with two per chat and no automatic resend. There were no outgoing files, copied mail bodies or other recipients.

- **Office result passed.** The revision changed headcount and offered two mutually exclusive quotes. It omitted the original budget ceiling, deposit, reserve percentage and unchanged rates. Independent decimal arithmetic matched all 44 numeric fields in the two CSV files, including the four headcounts. Only one revised quote fit. The Bot kept the deposit out of the reserve adjustment and subtracted it once from outstanding supplier payments. A separate recalculation with one more attendee confirmed the stated overrun risk.
- **Research coverage passed with one wording issue.** The follow-up omitted both provider names. The checklist retained their order and supplied actions, observable pass criteria and failure handling for four scenarios per provider. The two documents cited 14 distinct Google Developers or Microsoft Learn pages. The first report used an ambiguous pair of pronouns. Gmail's [Message.id](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users.messages) locates the API resource. The parent email's [Message-ID](https://www.rfc-editor.org/rfc/rfc5322#section-3.6.4) belongs in In-Reply-To. The original attachment was preserved. The eight listed cases are proposed checks. This run did not call Microsoft Graph or execute that matrix.
- **Private Mac preview passed.** Unshown views opened both initial files and the two revised files from their private cache. The budget inspector switched records and showed the corresponding fields. The checklist exposed two tables of four scenarios each. All four document wrappers exported byte-identical copies. No foreground app, desktop input, system save panel or iPhone mailbox was used. Real task bodies, provider IDs and documents remain outside source control and fixtures.

### Background regression for office and research

The report is in `DerivedData/Checks/20261212T145538Z.zsnIAt/`. Its 56-file manifest has SHA-256 `2088e43d407d6e7c8c591ff03dc4cb19acc35061848dbd25c85d065fdfb3b8cc`. The Git base was `30d618d4777b0d42006f6fb400614f613cc48d15` with local changes. The host used macOS 27.2.1 on Apple silicon, Xcode 27.2 and Swift 6.4.2.

- **Shared logic and local sessions passed.** Debug and Release each passed 36 core and 19 offline tests. Synthetic cases cover two independent multi-turn threads, duplicate ingestion, replies arriving out of order, swapped documents, invalid parent identity and chronology, independent drafts, relaunch and disabled live submission. CSV cases include a UTF-8 BOM, multiline quoted cells, escaped quotes, numeric precision, inert formula-like text, malformed records and size limits. Markdown cases cover multiple tables and literal fallback.
- **Mac passed offscreen.** Debug and Release each produced 54 synthetic captures. The runner opened both chats in a single unshown workspace, expanded and collapsed responses, checked two readable Markdown sections, changed the CSV selection, verified the displayed value changed and compared original bytes. See `MacOffscreen/Work-CSV.png`, `MacOffscreen/Work-Markdown.png`, `MacOffscreen-Release/` and the corresponding logs. Both Release applications and the separate command built. The Debug Mac app passed signature verification.
- **iPhone Simulator passed.** All 21 tests passed on an iPhone 17e running iOS 26.5. XCTest reported zero failures, skips or runtime warnings. The CSV record control measured at least 44 × 44 pt. Selecting another row updated both fields and the Back actions returned to the original conversation. The Files test saved a 55-byte synthetic text file and the stored bytes matched. See `iphone-summary.json`, `files-export.log` and the CSV record, Files export and same-Bot relaunch captures listed in `iPhone/manifest.json`. The disposable simulator was removed. The script verified all input checksums at completion.
- **Design and build boundaries.** Compared the same build with the editable [iPhone conversation](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=22-626), [Mac conversation](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=22-8) and [Mac inspector](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=80-2) frames. Native controls, demo labeling, timestamps and actual file sizes remain visible. The editable frames define the conversation layout. They do not specify the task documents. The normal app binaries omit the command-line submission modes. The source files, public docs and test captures contain no private task data. See `binary-checks.txt`.

## MAIL-07, MAIL-08 and FILE-02 · Original threads and attachments

**Both follow-ups passed.** The operator authorized exactly two new email replies, one Keychain prompt and retrieval of the two test attachments. The [context check](README.md#verify-context-and-received-attachments) reused the original A1 and B1 conversations from the three-request check below. The earlier A2 had its own subject and was left intact. No new message attempted to merge those older threads. The live check executable had SHA-256 `465206493ee393c9a9f6deadbf584f9913dc0b06ff3469f811f016110c118e8f`.

Both tasks were queued at 21:46:53 local time on 2026-12-12 in Asia/Shanghai. Each new message asked for the new code and the previous code from that email thread, together in the reply and in one small UTF-8 text attachment. Neither earlier code, old body nor any attachment was sent. Automatic quotations in the Bot response were allowed.

| Original | Gmail accepted | Reply archived | Previous code | Received attachment |
| --- | --- | --- | --- | --- |
| A1 | 21:46:54 | 21:49:04 | Matched A1 | `receipt.txt`, 31 bytes, both lines matched |
| B1 | 21:47:07 | 21:49:47 | Matched B1 | `receipt.txt`, 31 bytes, both lines matched |

The two original sent copies had different Gmail thread IDs. In each new sent copy, the subject and Gmail thread ID matched its original. In-Reply-To identified that Bot's earlier reply. References contained the provider's original Message-ID and the Bot response ID. Both replies identified their own new sent copy as direct parent and retained the correct Gmail thread. Reopening the saved records reproduced both mappings. The correct prior code appeared before the quotation in each reply. This demonstrates recall for these two threads only.

**Received files.** Both responses contained a separate Gmail attachment resource. The check downloaded only the requested text file in each matched reply. Distinct reply and file UUIDs kept the identical filenames separate. Each download matched its recorded size, SHA-256 digest and expected pair of lines. The two digests differed. A private, inactive Mac render opened each file from its own receipt and showed the corresponding two lines. The app's document wrapper wrote each original to a separate private directory. Re-reading each exported file confirmed exact byte equality. The Mac system save panel, desktop mouse and keyboard were left untouched. Real iPhone mail reception, other live file types and arbitrary inbox downloads were not tested.

### Background regression for threads and attachments

The report is in `DerivedData/Checks/20261212T140155Z.j52rwM/`. Its 51-file source manifest has SHA-256 `65b1237b7bc1689db3cce9dbdf2a3f95af1fdb78f43175d268afd4a65a4216b7`. The background script has SHA-256 `8d31d7d8e41173b62359323ea26c985ae1aaa2debc4258ccb146f8fc7b2f19c6`. The Git base was `30d618d4777b0d42006f6fb400614f613cc48d15` with local changes, using Xcode 27.2, Swift 6.4.2 and macOS 27.2.1 on Apple silicon.

- **Shared logic and local sessions passed.** Debug and Release each passed 35 shared tests and 14 session tests. The synthetic Gmail service rewrites outgoing identifiers. Cases cover two chats with one Bot, private group routes, follow-ups queued before the original acknowledgement, missing thread metadata, changed bindings, forged reference chains, old journals, duplicate replies, ambiguous subjects and mislabeled sent copies. Attachment cases cover external and inline data, messages with files only, unsafe paths, wrong owners, identical names, malformed lengths, size limits, corrupt cache entries and symlinks.
- **Mac passed offscreen.** The app opened each synthetic attachment from its own chat. Switching chats dismissed the old preview. Both original byte comparisons passed. The damaged copy displayed an error with Save disabled. Debug and Release produced 52 captures each. See `MacOffscreen/Attachment-A.png`, `Attachment-B.png`, `Attachment-Damaged.png`, `MacOffscreen-Release/` and the two offscreen logs. The Debug desktop bundle and foreground test bundle compiled without launching. Both Release apps and the Release command built.
- **Saved results reopened.** The final Debug and Release tools independently read the two completed checks, distinguishing the three independent subjects from the two actual threaded replies. Both verified the original records and the two downloaded files without another mailbox request. The Mac Debug bundle passed local code-signature verification. The two normal Release applications contain none of the explicit send commands. The source, project files and public documentation contain no live addresses, identifiers or challenge codes. See `binary-checks.txt`.
- **iPhone export.** The first focused run found a file-type warning and a test that recognized only the English Save button. The exported type now belongs to the document's writable types. The picker can use the device language independently of the app. The focused rerun saved the synthetic `Checklist.txt` in the temporary simulator's Files storage. The 55 bytes matched the source. The temporary staging copy was excluded.
- **Full iPhone regression passed.** The iPhone 17e simulator on iOS 26.5 passed 21 tests with no failures, skips or reported runtime warnings. The full run repeated the two-chat relaunch and Files export tests. The saved 55-byte original had SHA-256 `ddcef2cdabfa57c194e12b40e76bb7992389d1b16a3929b3bcd984a82f4265f8`. The test device was removed and the source checksums matched. See `iphone-summary.json`, `files-export.log`, the result bundle and the two same-Bot chat captures. The design comparison used the editable [iPhone conversation](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=22-626) and [Mac conversation](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=22-8) frames. Attachment previews and receipt text reflect the checked content.

## MAIL-03 and CHAT-06 · One Bot in two direct chats

**Real mail passed for three direct replies across two chats on Mac.** One new conversation was created alongside the existing one. Both use the same Bot UUID, Google account and recipient. Approval covered three individual submissions and one Keychain prompt. The operator allowed automatic quotations and signatures. No prior conversation history, attachment, copied recipient or automatic resend was used. The previous single-chat check was kept separate.

The [three-request command](README.md#two-chats-with-the-same-bot) ran on macOS 27.2.1 with a live executable of SHA-256 `5daebf3113c08f20ca63ae603965fa2eb495b610d0be598a82814f0d0f6f9943`. The times below are local to Asia/Shanghai on 2026-12-12. Elapsed times include polling, from local task commit to reply archive.

| Request | Local commit | Gmail accepted | Reply saved | Elapsed | Parent check |
| --- | --- | --- | --- | --- | --- |
| A1 | 21:10:10 | 21:10:11 | 21:10:40 | 30.23 s | Direct to A1 |
| A2 | 21:10:23 | 21:10:24 | 21:10:53 | 29.69 s | Direct to A2 |
| B1 | 21:10:37 | 21:10:38 | 21:11:07 | 30.34 s | Direct to B1 |

All three tasks were submitted before the first observed reply. This earlier build used three distinct subjects. It verified per-chat routing only. Gmail changed all three outgoing Message-IDs. Each reply’s In-Reply-To matched its own verified sent copy. The single receiving search fed the same delivery journal for both chats. The mailbox, Bot address and original mail headers determined the route. Only then was the first line compared with the independent code for that task. Reopening the journal and its saved summary confirmed three distinct parent IDs and three distinct reply IDs, with two replies in A and one in B. No reply crossed chats or appeared twice.

**Order matters for interpreting this result.** The observed order was A1, A2, B1. The reverse order B1, A2, A1 was exercised in memory using the original outbound state, presenting each response twice. A1 still matched its original delivery and duplicate ingestion produced no new entries. The external Bot did not deliver A1 last in this run. This check establishes local reply routing and says nothing about the Bot's remote conversation memory.

**Native presentation.** The Mac app reads a summary for the matching chat and Bot without opening any email or reading Keychain. A separate private render of the two chat panes used the saved summaries with masked account details and isolated preferences. The two panes displayed their own two and one matching rows. The foreground app remained untouched. New Google-linked messages in the normal composer are still local drafts. iPhone does not load these Mac receipts.

### Background regression for the two-chat build

The report is in `DerivedData/Checks/20261212T132540Z.HQNwPM/`. Git base `30d618d4777b0d42006f6fb400614f613cc48d15` has local changes. The 46-file build input manifest has SHA-256 `271bcac13ba772bdbc76e03eaaea595fad68ff66399bf369cb40046cf55ba90e`. The host used Xcode 27.2, Swift 6.4.2 and macOS 27.2.1 on Apple silicon.

- **Shared and offline tests passed.** Both Debug and Release passed 28 shared tests and 13 session tests. Synthetic cases include a single Bot in same-title chats, a mismatched challenge, conflicting headers, reversed arrival, repeated ingestion, partial summaries, wrong Bot membership, conflicting files, local drafts and reopening without credentials.
- **Mac offscreen checks passed.** The runner used a synthetic Bot. It opened A, switched to B and returned to A. Visible row counts were 2, 1 and 2. Cumulative read counts were 2, 3 and 3. The other chat stayed unread until selected, each draft survived, and the Google-bound composer remained unable to send. The 14 sampled answer and timestamp regions had minimum contrast of 6.79 to 1 across dark, light and narrow windows. See `MacOffscreen/Receipts-A.png`, `Receipts-B.png`, `Receipts-Return.png`, `Receipts-Narrow.png` and `mac-offscreen.log`. These synthetic captures follow the editable [Mac conversation](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=22-8) geometry with receipt-specific content on opaque surfaces.
- **Builds passed.** The Mac app and foreground UI test bundle compiled without opening a desktop window. Both platform Release applications and the standalone Release command built. Neither Release application was installed or launched.
- **iPhone Simulator passed.** All 20 native tests passed on the iPhone 17e simulator with iOS 26.5. After relaunch the first local chat with the same Bot contained exactly A1 and A2 with two replies. The second contained B1 and one reply. These tests used the offline transport.

## MAIL-06 controlled live reply

**Passed for one direct route on macOS 27.2.1.** The independent command-line target used the existing Gmail authorization, the saved chat UUID and the Bot’s bound sender and verified recipient. The live executable had SHA-256 `0c4bb5f9f80cdbec0564e0c9d7135a08b27ec3f3a47f60034ca22e97af4ca6bc`. The Git base and compiler versions are recorded below. Timestamps are local to Asia/Shanghai on 2026-12-12.

| Gmail acceptance | Observation |
| --- | --- |
| 20:29:18 | The original saved recipient had a different domain. The provider accepted one message. The operator stopped polling that address after the correction and changed only the Bot recipient. This run establishes no successful reply. |
| 20:34:07 | The corrected recipient received the request. The Dot reported that it could not suppress automatic quoting, as the initial request required. No email response was observed during this check. |
| 20:38:49 | An independently approved check allowed the default quotation and signature. A matching reply was observed at 20:39:25. Its first line exactly matched the new challenge. The quoted request followed it. |

The successful run verified the Google profile before submission, then read the sent copy by receipt ID and checked the sender, sole recipient and unique subject. Gmail had changed the outgoing Message-ID. The reply's In-Reply-To matched that provider-assigned ID. Reopening the private journal showed one submission and one reply for the original chat and delivery. The full expected answer did not occur in the request. None of the three runs retried a submission.

This check used the [standalone live command](README.md#controlled-mac-reply-check). The normal chat composer remains draft-only for Google-linked Bots. No real message, address, credential or provider receipt is included in the synthetic test fixtures. The check does not establish group delivery, unattended background sync, notification delivery or a full OAuth lifecycle.

### Background regression after the live check

The report is in `DerivedData/Checks/20261212T124320Z.Hytb9M/`. The 39-file source manifest has SHA-256 `e80aa7e28d8c05adc5a8b3643916d6b42ddb948e2828cfb8a9b6b4a00c77f76b`. Debug and Release each passed 25 shared tests and 11 offline session tests. New synthetic tests cover a renewed credential with the wrong identity, the sent copy’s metadata, a rewritten direct parent across relaunch, conflicting references, deduplication, automatic quotation and a time-limited, sender-specific reply search. Both Release apps built. Mac offscreen checks passed and the command-line target was compiled without running it.

The iPhone 17e Simulator on iOS 26.5 passed all 19 native tests with no failures, skips or recorded runtime warnings. The Mac offscreen runner produced 45 captures. The Mac desktop app and its foreground test bundle compiled without launching. The separate Release check executable built successfully. The temporary simulator was removed. See `iphone-summary.json`, `mac-offscreen.log`, `reply-check-release.log` and `binary-checks.txt` in this report.

## Mailbox binding and appearance build

- The mailbox binding run is in `DerivedData/Checks/20261212T115919Z.CtP6yY/`. Its sorted 35-file manifest has SHA-256 `7c47983b49e0944a27cd5a89781995f7dc416a02fc695ca671827af53b9166dd`. The Git base was `30d618d4777b0d42006f6fb400614f613cc48d15` with working-tree changes. The host used Xcode 27.2, Swift 6.4.2 and macOS 27.2.1 on Apple silicon.
- Shared logic passed 20 tests. The offline session passed 11. The Release package run used the same core and model sources and also passed 31 tests.
- Both unsigned Release builds passed. The iOS device build declares all four iPad orientations and keeps the iPhone defaults. The Mac Debug bundle passed local signature verification. A supplemental binary check found the mailbox control and confirmed that both Release binaries exclude the synthetic Google address and its debug flag. See `binary-checks.txt`. These checks do not establish device or provider behavior.
- The Mac application and its UI test bundle compiled. The separate offscreen command passed. Measured frames were 36 × 36 pt for creation, chat header, composer, sheet close and Save Original. The sidebar filter and inspector close were 32 × 32 pt. The group creation action was 139 × 40 pt. See `mac-offscreen.log` and the Home, Opaque, Wide-Details, Narrow-Details, NewChat, Settings and Preview PNGs.
- The final iPhone 17e Simulator run on iOS 26.5 passed 19 native tests with zero failures, skips or recorded runtime warnings. The run verified mailbox selection and reassignment, the 44 pt custom controls, the separation of adjacent actions, chat navigation, draft recovery, group selection, filters, unread state, per-Bot retry, file navigation, appearance changes with the sheet open and settings persistence. Attachment export was checked through the presence and dimensions of Save Original. The system file dialog and exported bytes were not exercised.

| Contract | Result and scope | Evidence |
| --- | --- | --- |
| CHAT-01 to CHAT-03 | Pass for local model and iPhone. Mac in-process send and inspector draft preservation passed. | DemoSessionTests and ConversationFlowTests |
| CHAT-04 and CHAT-05 | Pass for iPhone filter, read and resume scenarios. Late reply order passed in the offline model. | Draft filter, unread, search and group selection tests |
| UI-01 | Mac settings layout and live appearance changes checked in an unshown hosting view. Foreground sheet attachment, active selection tint and keyboard handling remain open. | Settings.png, Settings-ReturnLight.png and Settings-ReturnDark.png |
| UI-02 and UI-03 | Mac target sizes, capsule outlines and 70 settings contrast samples passed. New chat and mailbox setup were reviewed in both appearances. The iPhone test verified the selection and the actual row color before leaving Settings. | MacOffscreen captures, testAppearanceChangesWithoutReopeningSettings and iPhone accessibility conversation |
| UI-04 | Pass for iPhone press, cancel and edge tap. Mac target stability passed. Animated Mac pointer feedback remains open. | Press-feedback.mp4, Search-feedback.mp4 and Mac offscreen checks |
| UI-05 | Mac capsule geometry passed in light and dark appearances. On iPhone, taps near the join activated Search and More independently. | Dark-Controls.png, Conversation-Controls.png, testConversationHeaderSearch and testChatDetailsShowsCurrentFilesAndReturnsToDraft |
| FILE-01 | iPhone preview, return path and per-chat file list passed. Mac preview rendered. System export remains open. | Attachment library, details and multiple attachment tests, Preview.png |
| AUTH-02 | Pass with synthetic Google addresses on Mac. Selecting an account, saving, checking membership, reopening and recovering a temporarily unreadable account were exercised in process. | Bot-Mailbox-Selected.png, Settings-Mailboxes.png, Bot-Reopened.png, Bot-Unavailable.png and Bot-ReadError-Recovered.png |
| AUTH-03 | Pass on iPhone Simulator. The test created a Bot with a sample address, changed the sender, relaunched and checked both mailbox rows and the new mailbox detail. | testNewBotAndMailboxReassignmentSurviveRelaunch and testManagementDetailsAndLocalPreferencesSurviveRelaunch |
| DEMO-01 | Pass for offline tests. Group sends and retries use independent, stored bindings. Google-linked chats keep drafts without creating simulated deliveries or partially sending a group message. | Shared-core and demo tests, Chat-DraftOnly.png and iPhone group-send tests |
| AUTH-01, MAIL-01, MAIL-02, MAIL-04 and MAIL-05 | These live runs used a previously authorized sender. They did not validate group mail, all failure modes, system notifications or a full account lifecycle. | See MAIL-06 for the first live result. |
| CHAT-06, MAIL-03, MAIL-07 and MAIL-08 | Passed for two actual direct chats and two follow-ups in the original threads. Reverse order and duplicates were exercised in memory. | Separate private live records and the synthetic native checks documented above. |
| FILE-02 | Passed for two same-name received text files on Mac. The simulator used a local text fixture. | Private file exports, synthetic attachment checks and Files export verification. |
| MAIL-06 | One authorized direct Gmail round trip passed, including the provider-assigned direct parent and quoted reply. | Private live receipt and journal outside the repository. |

## AUTH-02 mailbox binding

The reported Mac issue involved two lists. Mailboxes showed the Google address while the Bot editor, save validation and profile restore accepted only the two demo senders. The editor and Mailboxes now use the same set of account identities. Saving a Google binding rechecks local authorization. No credential is written to the Bot profile.

The Mac check verifies the Google and Local demo menu headings, item order, enabled options, selected address, button bounds and Save state. It invokes the actual pop-up control's target without opening a menu on the desktop. The Settings check verifies that the linked account announces its assigned Bot. The capture shows the same Bot in the details section. The mixed-chat check enters a nonempty draft and verifies that Send stays disabled.

The original light editor footer measured 3.95 to 1 in the offscreen check. The updated editor uses a semantic foreground with higher contrast for the guidance. Across five states the runner samples 17 regions including the title, sending mailbox label, guidance and enabled selected address. The minimum measured contrast was 7.23 to 1 in light appearance and 7.86 to 1 in dark appearance. The check excludes disabled menu items. The unavailable address is also repeated in the guidance.

A missing Google account keeps its address visible and disables Save for that selection. A separate temporary read error shows Retry. Triggering Retry restores the selection and enables Save. These tests inject synthetic addresses or use the isolated debug profile. They exercise no real Keychain reads, Google consent, token refresh or live mail. The foreground Mac XCTest for the two editor entry points was compiled only.

A supplemental run used the same app views and a synthetic account list that changed while the editor stayed open. New entries appeared without changing the selected sender. When the selected account disappeared just before Save, the write was rejected and the previous binding remained. Restoring the account and pressing Save explicitly succeeded. The check verified the full selected address and tooltip for a long address. The compact pop-up truncates long text. The full value wraps in the account detail. The same unshown Settings sheet switched Light → Dark → Light in both Mailboxes and Bots. See `Supplement/BindingChecks.swift`, `Supplement/run.log` and the local captures in that folder.

## AUTH-03 iPhone mailbox selection

The initial iPhone menu label reported a height of 34.33 pt. The native menu now has a full-width label with a 44 pt minimum height. The test checks the hit area before and after assigning the first mailbox, taps at 94% of the width when adding a Bot and at 6% when editing it, then selects two different demo addresses. The iPhone tests use an isolated simulator and never import Mac accounts.

## UI-03 appearance verification

The supplemental reproductions and recordings in this section are from the earlier appearance run at `DerivedData/Checks/20261212T104004Z.403MlA/`. The current background run repeats the seven Mac appearance states and the iPhone appearance test.

The failure was reproduced with a light canvas passed to a dark settings sheet. The reverse combination also made the labels hard to read. See `Comparison/Settings-PriorLight.png` and `Comparison/Settings-PriorDark.png` for isolated reproductions using the previous code. A second check found that clearing an override could change the AppKit window appearance while leaving the hosted SwiftUI view in its previous mode.

The Mac runner keeps the workspace and settings view alive in two separate unshown windows. It invokes the native segmented control's action, then compares its selection, the preference in the isolated test suite and the effective appearances of both windows. Changes to the test process's AppKit appearance simulate System without changing desktop settings. The runner samples the rendered title, sidebar, headings, form labels, language value and unselected segments on each transition. It does not simulate a physical click or present a foreground sheet.

| Test process | Sequence | Captures in `MacOffscreen/` | Lowest sampled contrast |
| --- | --- | --- | --- |
| Light | System → Dark → System | `Settings.png`, `Settings-Dark.png`, `Settings-ReturnLight.png` | 7.09, 7.49, 7.09 |
| Dark | System → Light → System | `Settings-SystemDark.png`, `Settings-Light.png`, `Settings-ReturnDark.png` | 7.49, 7.09, 7.49 |
| Back to light | System stays selected | `Settings-SystemLight.png` | 7.09 |

Each ratio compares sampled glyph luminance to the median luminance of its immediate background, using sRGB relative luminance. The threshold is 4.5 to 1. This is a regression check on ten regions in a 760 × 530 pt reference sheet, with the active segment excluded. It cannot certify every text style, user setting or display. The same build rendered New chat and Add mailbox in both appearances and retained the 36 pt close targets.

The previous light-on-light and dark-on-dark reproductions both failed the new title check. The log is in `Comparison/reproduction.log`. In a supplemental run, in-process accessibility actions opened Notifications, Mailboxes, Bots and General in sequence. Each section was captured in light, dark and restored system appearance using a synthetic profile. The restored system captures matched the initial light images byte for byte. The captures are in `SettingsSections/`. These supplemental comparisons are separate from the seven-state General test.

A supplemental 1× texture run used the app's opaque control fallback. In `SettingsOpaque1x/`, the forced dark image stayed identical when the test process changed back to light. Selecting System then restored the original light image. No host accessibility settings were changed.

On iPhone the first recording exposed a mismatch between the selected option and the sheet. When switching from Dark to System on a light device, the checkmark moved and the presenting window turned light, but the open sheet stayed dark. The fixed presentation follows the actual window color scheme. The test samples the System row after each selection and compares its brightness with the expected appearance while the sheet is still open.

Focused runs on a temporary iPhone 17e passed with both a light and a dark system appearance. See `Comparison/iPhone-Previous-System.png`, `Comparison/iPhone-LightSystem.png` and `Comparison/iPhone-DarkSystem.png`. These comparisons are supplemental to the full suite.

The earlier appearance run also includes the local `Appearance-switch.mp4` recording. In this light system environment the sheet went from System to Dark, Light, Dark and back to System. At 13.19 seconds both the checkmark and the light background are visible before Done is tapped. See `Appearance/frames.txt` and the native screenshots in that iPhone result bundle.

## UI-04 and UI-05 interaction verification

After integrating the iPhone composer check from `97d642a`, both focused tests passed on an iPhone 17e simulator running iOS 26.5. `testComposerSendUsesFullNativeTapTarget` verified that Attach and Send each measured at least 44 × 44 pt. An edge tap sent exactly one local message. `testPressAndDragAwayKeepsDraftAndDoesNotSend` verified cancellation and draft preservation. The captures of the empty and enabled composer are listed in `DerivedData/Checks/Chats-iOS-send-target.fzbV7V/iPhone/manifest.json`. This focused run supplements the [21-test background run](#background-regression-for-office-and-research). The app sources were unchanged.

The earlier toolbar recording run is archived under `DerivedData/Checks/20261212T095655Z.mNrkD9/`. The recording measurements below describe that build with a synthetic profile. The background script saves the XCTest attachments by default. The extra recordings and their decoded frames are local verification artifacts.

- `Search-feedback.mp4` shows the dark conversation toolbar. The test held Search, dragged outside and released. Neither action fired. Tapping 90% across Search then opened the search field. A separate test tapped 10% across More, opened the details menu, previewed a file and returned to the draft. Both taps landed 4.4 pt from the shared edge.
- `Press-feedback.mp4` shows New chat and Send in light appearance. Dragging off New chat kept the picker closed. Dragging off Send kept the draft. Tapping the enabled Send button at 90% of its width committed one message.

| Visible element | Resting | Held | Settled | Sample times in seconds |
| --- | --- | --- | --- | --- |
| Search glyph | 70 × 71 px | 96 × 97 px | 70 × 71 px | Search recording at 0.10, 2.13 and 4.30 |
| Neighboring More glyph | 66 × 14 px | 66 × 14 px | 66 × 14 px | Same three frames and position |
| New chat plus glyph | 60 × 60 px | 81 × 81 px | 60 × 60 px | Press recording at 0.00, 1.70 and 4.28 |
| Neighboring Search glyph | 70 × 71 px | 70 × 71 px | 70 × 71 px | Same three frames and position |
| Send surface | 108 × 108 px | 155 × 155 px | 108 × 108 px | Press recording at 10.25, 11.20 and 12.70 |

`Press/MeasureVideo.swift` measures visible pixels in the decoded 3× simulator recordings. See the `-samples.txt` files and PNGs in that directory. The values depend on frame timing and compression. The app delegates the animation to SwiftUI and retains a 44 × 44 pt touch target.

The earlier iPhone PNGs show the same top and bottom edges at rows 141 and 272 across all 133 samples between the icon centers. The four captures cover the light Chats toolbar, the light conversation and the dark conversation before and after canceling Search. See `Press/Capsule.txt` in the earlier toolbar report.

On Mac, the 36 × 36 pt Details button sits 6 pt from the 72 × 36 pt Search and More capsule. The runner checks the individual frames before, during and after inspector presentation. It compares vertical contrast across the straight part of each edge in a 6 pt strip centered on the expected boundary. Across nine 2× Metal captures, all 18 edges were level across the 72 sampled columns. The test does not synthesize desktop pointer input.

For a separate regression check, the same conversation was rendered with the previous two-circle treatment. It produced a 2 px deviation and failed the one-pixel tolerance. Compare `Comparison/Previous-Dark-Controls.png` with `MacOffscreen/Dark-Controls.png` in the earlier Mac report at `DerivedData/Checks/20261212T100703Z.NpsWZJ/`. A separate 1× texture render also passed. These checks use only the app's own views.

## Design comparison

- **Mac mailbox binding** uses the [Mailboxes](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-7), [Bots](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-28), [Add Bot](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=60-2) and [Edit Bot](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-69) frames. The native sheet keeps the 760 × 530 pt settings layout. Mailboxes puts the full-width list above account details so provider status and a longer address can share one row. The editor keeps Cancel, the operation title and Save together at the top. It uses a wider native form with inline labels, a grouped pop-up and extra space for local authorization errors.
- **iPhone mailbox binding** follows [Edit Bot](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-256) and [Mailboxes](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-171). Name, recipient and sender labels stay visible when filled. The mailbox list shows the assigned Bot names. Back and Done keep their native navigation behavior.
- **Settings** follows the [editable General frame](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-135) at a reference viewport of 1236 × 704 pt. The sheet remains 760 × 530 pt, with a two-column layout, left-aligned header, native appearance picker and top-right close control. Inactive offscreen controls can have a different selection tint from an active sheet.
- **Mac** uses the reference sidebar width at the reference viewport. Details sits to the left of the shared Search and More group. The buttons move with the conversation edge when the inspector opens. A narrow pane omits the header avatar and keeps readable type. The inspector shows the title, participants and file count.
- **iPhone** uses native safe areas and a system tab bar. The editable frames are 360 × 752 pt. The 390 × 844 pt simulator has different insets. Custom toolbar actions use 44 pt targets, slightly larger than the 42 pt reference group. When names would truncate, the header shows the Bot count. Chat details lists full participants.
- **Content** keeps the Local demo warning, real local timestamps, file sizes and delivery state. The picker includes Bot addresses. The file library identifies the source chat. These values intentionally differ from the static design examples.
- **Accessibility** uses the app's opaque control fallback in the Mac narrow and opaque captures. The iPhone fixture exercises larger text and that same fallback in dark appearance. Neither changes host settings. The Metal captures show static control outlines. The active window's lighting, hover transitions and pointer feedback remain unverified.
