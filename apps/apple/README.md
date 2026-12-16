# BotMails for Apple platforms

BotMails runs on iOS 17+ and macOS 14+. **Local demo** conversations use synthetic deliveries and replies. They never open an authorized mailbox, contact a Bot or send a file. On each device, Google authorization is a separate, optional flow.

## Use the preview

| Action | iPhone | Mac |
| --- | --- | --- |
| Start a chat | Chats → **+**, then select one Bot or several for a group. | Sidebar **+** → **New chat** or **Start group chat**. A group requires at least two different Bots. |
| Find a chat | **Search** on Chats or in the conversation header. **All** and **Groups** are quick filters. | Search in the sidebar, use **⌘K** or choose **Search** in the chat header. |
| Filter the list | Open the filter menu at the top left of Chats. | Open the filter menu in the search field. The search field also has a group filter in its context menu. |
| Inspect files | Conversation options → **Chat details**. Open a file from a message and use Back to return. | **Chat details** opens the right inspector. Switching chats clears the previous preview. |
| Manage Bots | **More** → **Bots**. | **Settings** → **Bots**, or sidebar **+** → **Add Bot**. |
| Choose a sending mailbox | Select a Google or demo address in the Bot editor. | In **Add bot** or **Edit bot**, open **Sending mailbox**, choose a Google or demo address, then **Save**. |
| Change preferences | **More** → **Settings**. | **Settings** at the bottom of the sidebar opens an attached sheet. Close it with × or Escape. |

**Bot email** is the recipient. **Sending mailbox** is the address assigned to that Bot. On iPhone, **More → Mailboxes** shows Google and demo addresses and the Bots using them. Each device has its own authorizations.

Search matches titles, Bot names and Bot addresses. **All**, **Groups**, **Unread** and **Drafts** work together with search. Pinned chats stay in their own section. Chats within a section are ordered by recent activity, including edits to a draft. **Pick up where you left off** opens the last selected chat.

Under **Settings → Appearance**, choose **System** to follow changes in the system appearance or **Light** or **Dark** to override it. The change takes effect with Settings open and persists across launches.

### Drafts, replies and retries

- A chat has its own UUID, even when another chat has the same title or Bot. Repeated default names receive a number. Creating a chat sends nothing.
- Drafts are saved locally after a short pause and flushed when switching conversations or leaving the foreground. Sending commits one draft revision to the journal. A failed commit keeps it. A successful commit clears only that revision, including when a later edit has identical text. A reply sync failure leaves the committed message intact.
- Open **Release review** to try a group task. Reader replies immediately. Writer initially shows **Not sent**. Retry Writer separately. Only a confirmed unstarted delivery can be retried. A retry keeps its original sender and recipient, even after a Bot edit.
- Replies appear in local arrival order. Reading an older part of a conversation only marks visible replies read while the chat is active. Use **Jump to latest** to return to the bottom. **Unread indicators** controls in-app badges. System notifications are unavailable.
- After a [two-chat check](#two-chats-with-the-same-bot) on this Mac, open each chat to see **Gmail receipts**. The timestamps show when a task was queued locally and when its reply was saved. A verified follow-up identifies the earlier response. The app reads saved summaries on launch, when active again and when selecting a chat. **Conversation options → Reload saved receipts** rereads the local files without contacting Gmail. Drafts take priority in the sidebar preview.
- Select a received file under a Mac receipt or open **Chat details → Attachments**. The right panel previews the file. Use the download button, **Save original**, to choose a location for an unchanged copy. Switching conversations closes the panel. Identically named attachments have different internal IDs. A missing or modified copy cannot be previewed or exported.
- The composer **+** previews a local file up to 20 MiB. **Save original** exports its bytes. Text, CSV and Markdown previews support UTF-8 up to 512 KiB. Files in the seeded conversations are synthetic examples.
- Open **Research → Attachments → Sources.csv** to switch between records. On iPhone, tap the current record to choose another. On Mac, a short list of unique names uses a segmented control. Larger sets use a menu. A CSV with a header, 2–32 columns and 1–200 records can use this layout up to 128 KiB. Quoted fields keep embedded commas, newlines and decimal precision. Irregular or larger tables fall back to text within the preview limit.
- A supported Markdown pipe table shows each row under its first column, with field names above the other values. Formulas and remote content are inert. **Save original** preserves the whole file, including rows outside the current view.
- **More → Attachments** on iPhone shows each file’s source chat and size. Search by filename or chat title. The last local import for this session appears as **Local preview** and is never added to a conversation.

## Build

Use Xcode 26 or later for system Liquid Glass, XcodeGen 2.44+ and an installed iOS Simulator runtime. Xcode 16 and earlier supported OS releases use opaque custom controls. Run these commands from `apps/apple`.

```sh
swift test
xcodegen generate
```

Keep the explicit initializers for `ConversationsView`, `MailGlass` and `MailGlassActions` when editing their controls. With Swift 6.3 in Xcode 26.6, the private transparency property can make the synthesized memberwise initializer inaccessible. The app supplies only the view inputs. SwiftUI supplies the accessibility settings.

For an interactive run, open `BotMails.xcodeproj` and select the **BotMails** scheme on My Mac or an iPhone Simulator. The generated project, derived data, test results and local credentials stay outside version control.

### Background verification

See the [verification record](VALIDATION.md) for the tested versions, evidence and limits.

Run the complete background checks with one command from this folder.

```sh
bash scripts/check-background.sh all
```

Use `mac` or `ios` instead of `all` to limit the platform checks. Every run includes shared and offline tests. The script records the Git base, checksums of the build inputs and results under `DerivedData/Checks/`. It creates a new iPhone simulator from an installed runtime, runs it without a Simulator window, and removes only that temporary device on exit. Existing devices and desktop settings are left alone. The script runs on demand and does not install a scheduled job.

The following Mac checks build the application and UI tests without launching a foreground test runner. **BotMailsOffscreen** loads the same SwiftUI sources in unshown hosting views. It disables foreground activation, targets its own accessibility elements and uses isolated local data. It never synthesizes mouse or keyboard input on the desktop. A direct invocation writes PNGs to `DerivedData/MacOffscreen`. The background script uses a fresh `MacOffscreen/` folder in each report.

On macOS 26 and later with Xcode 26 or later and Metal, the runner uses Core Animation to render the test view into a local texture. This captures the glass outline without reading the desktop. Inspect the full conversation and the `-Controls.png` crops before and after opening Details. The runner checks both edges of the capsule between the icon centers and allows one pixel of variation for antialiasing. Without Metal the log records a skip for glass rendering. Bitmap captures still support the text checks but can omit the glass and parts of a split view.

The settings check keeps the workspace and one 760 × 530 pt settings view alive through seven appearance states. It invokes the actual segmented control's action and compares the selected option, stored preference and both window appearances. It changes only the offscreen process's AppKit appearance and an isolated preference suite. It samples ten text regions per state, including both unselected appearance options. Compare `Settings-ReturnLight.png` and `Settings-ReturnDark.png` with the corresponding system states. The images show inactive windows, so the selected segment can have a different tint in the foreground.

The mailbox check uses synthetic identities. It inspects the native menu items in both Bot editor states, selects a Google address through the pop-up button's action and invokes Save. The runner reopens the offline profile, verifies the Bot under Mailboxes and checks the draft-only state in a mixed chat. Separate runs of the editor simulate a missing account and a temporary read failure. Retry must restore the selected address. No menu is opened over the desktop and no Keychain item is read.

The Mac receipt check uses two local chats for a synthetic Bot. The test transport supplies replies in reverse order. In one unshown workspace the runner switches from the first chat to the second and back, counts the visible receipt rows and read markers, and checks separate drafts. It opens two same-name files, writes the original bytes through the document wrapper and blocks a damaged copy. The runner also expands and collapses task replies, switches CSV records and checks the rendered Markdown sections in a second chat. No desktop save panel opens.

The iPhone tests use two local demo chats, send two tasks in the first and one in the second, then reopen the app and check each timeline. The CSV test checks the record menu's 44 pt target, changes records and returns to the original chat. On a disposable **BotMails Checks** simulator, the export test also opens the system Files picker and saves the synthetic `Checklist.txt`. The script checks the exported bytes in the file provider’s storage before deleting that simulator. It excludes the temporary file staged by the app. On other devices the test skips this write.

```sh
xcodebuild -scheme BotMails -destination 'platform=macOS' -derivedDataPath DerivedData/mac CODE_SIGN_IDENTITY=- build-for-testing
xcodebuild -scheme BotMailsOffscreen -destination 'platform=macOS' -derivedDataPath DerivedData/mac CODE_SIGN_IDENTITY=- build
DerivedData/mac/Build/Products/Debug/BotMailsOffscreen
```

For iPhone, choose a dedicated simulator UDID from `xcrun simctl list devices available`. Run the XCTest suite without opening Simulator.app. The result bundle path must be new for each run.

```sh
xcodebuild -scheme BotMails -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
  -derivedDataPath DerivedData/ios -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- \
  -resultBundlePath DerivedData/iPhone-$(date +%Y%m%d-%H%M%S).xcresult test
```

The [Apple CI workflow](../../.github/workflows/apple.yml) runs full Mac pointer and keyboard tests and uses the same disposable simulator and Files byte check for iPhone. The iOS job uploads its report, including the XCTest result bundle on test failure. **Running the Mac UI suite locally takes over the active desktop.** Use the offscreen command for background work. Offscreen rendering exercises layout and button actions but cannot reproduce the active window compositor, physical pointer behavior or system sheets.

### Design verification

Compare the same build with the editable [iPhone](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=0-1) and [macOS](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=2-2) pages. Retain native status bars, safe areas, window controls and the **Local demo** label. Use the actual archived content, timestamps and file sizes.

| Surface | Editable reference | Reference size in points |
| --- | --- | --- |
| iPhone | [Home](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=22-856), [Chats](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=22-958), [New chat](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=22-720), [Conversation](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=22-626), [More](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=3-309) | 360 × 752 |
| Mac | [Home](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=22-426), [Conversation](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=22-8) | 1236 × 704 |
| Mac inspector | [Conversation details](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=80-2) | 1476 × 704 |
| Mac account management | [Mailboxes](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-7), [Bots](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-28), [Add Bot](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=60-2), [Edit Bot](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-69) | 1236 × 704 |
| iPhone account management | [Mailboxes](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-171), [Edit Bot](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-256) | 360 × 752 |

Follow Apple's [materials](https://developer.apple.com/design/human-interface-guidelines/materials) and [accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) guidance. Glass belongs to navigation and controls. Messages, attachment lists and form content have opaque surfaces. Test the opaque fallback, light and dark appearances, Dynamic Type and narrow widths. Check the actual button bounds and spacing as well as the visible glyphs.

On Mac the chat header keeps Details, Search and More at the conversation edge as the inspector opens. Primary icon targets are 36 × 36 pt. Search and More share a 72 × 36 pt surface. The filter and inspector close targets are 32 × 32 pt. On iPhone the custom actions target 44 × 44 pt. Section headings and message content can grow with Dynamic Type. The Mac layout narrows the sidebar and compacts the heading without scaling the window content.

### Appearance and readability

SwiftUI applies [preferredColorScheme](https://developer.apple.com/documentation/swiftui/view/preferredcolorscheme%28_%3A%29) to the enclosing presentation. The main window applies the saved preference. An iPhone sheet or full-screen cover follows the presenting window’s resolved color scheme, including a switch back to System while the sheet is open. Each Mac presentation observes the preference. On Mac, System observes the application's [effective appearance](https://developer.apple.com/documentation/appkit/nsappearancecustomization) so a window's previous override cannot determine the next system color scheme. `MailSurface` resolves the neutral background against the local SwiftUI environment, alongside the labels. Keep window-specific color values out of sheet initializers.

Check the settings title, section headings, sidebar selection, unselected options and form values against Apple's [Dark Mode contrast guidance](https://developer.apple.com/design/human-interface-guidelines/dark-mode). Switch from Dark to System on a light system and from Light to System on a dark system. The sheet should update without closing, reopening or resetting its selected section.

### Button feedback

On iPhone, `testComposerSendUsesFullNativeTapTarget` checks the actual Attach and Send buttons in the accessibility hierarchy. Each target must measure at least 44 × 44 pt. The test captures the compact composer with Send disabled and enabled, then taps 90% of the way across Send and checks that exactly one local message appears.

On supported systems, the [interactive Liquid Glass effect](https://developer.apple.com/documentation/SwiftUI/Applying-Liquid-Glass-to-custom-views) belongs to each toolbar action, including menu triggers. Search and More share a passive capsule with circular ends inside a zero-spacing glass container. The same design pairs Search and New chat on iPhone. Each half retains its own hit region and can expand beyond the resting outline. The enabled send button has its own tinted glass surface. The composer and search field backgrounds stay passive. Embedded actions and opaque controls use SwiftUI's pressed state. Reduce Motion keeps a contrast cue and skips the custom enlargement.

Check that both edges between the icons stay straight at rest in light and dark appearances. On Mac, leave 6 pt between the Details circle and the 72 × 36 pt capsule. Open and close the inspector to check alignment. On iPhone, hold Search, drag out and release. The menu must stay closed and the original capsule must return. Tap just left of the join to search and just right to open More.

To check the interaction, press and hold **New chat**, then drag outside and release. The neighboring search icon should remain in place and the picker should stay closed. Repeat with an enabled **Send** button. Canceling must keep the draft. A tap near the trailing edge must send exactly once. Keep disabled controls inert. Compare the initial, held and released states, as a static screenshot alone cannot verify motion. The [Mac interaction](https://developer.apple.com/videos/play/wwdc2026/269/) is tuned for a pointer and can differ from touch.

Record the source revision, OS, viewport and capture paths. Review the initial group conversation before retry. Treat simulator, offscreen and foreground screenshots separately. Keep visual acceptance open for unverified states.

For the secondary screens, compare [iPhone attachments](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-293), [in-app notifications](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-330), [Mac group creation](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=87-319) and [Mac general settings](https://www.figma.com/design/TEApvkAKLTkbAMzv7lywnl/?node-id=46-135). Bot pickers use the actual demo address to distinguish names. Empty chats show the selected Bots before the first send.

The original visual references also include Simone Giannangeli’s [iOS](https://www.figma.com/community/file/1371557934947420911/whatsapp-screens-2025-with-meta-ai-ui-for-ios) and [Mac](https://www.figma.com/community/file/1485395366629964492/whatsapp-desktop-ui-for-macos) community UI kits. The BotMails avatars are drawn locally, and native SF Symbols represent actions.

## Google authorization on iPhone

1. Use a Google Cloud project with Gmail API enabled and an **iOS** OAuth client for `com.ferqx.botmails`. If consent is in testing, use an allowed test account.
2. Open **More → Mailboxes → Add Google mailbox**. Enter the public iOS client ID ending in `.apps.googleusercontent.com`. The app remembers this public ID. Do not paste a desktop client file or a secret.
3. Choose **Sign in with Google**. The system web session uses the reversed client ID with `:/oauth2redirect`, state validation and PKCE. The app checks both Gmail scopes and reads the profile address before storing the grant in this device’s unlocked-only Keychain.
4. In **More → Bots**, edit or add a Bot, choose the address under **Sending mailbox** and save. UI test profiles disable sign-in and use no real Keychain accounts.

### Email a Bot from iPhone

- Set a real recipient address on every Bot and bind each to a Google mailbox. A group that mixes Google and demo senders keeps drafts only. The built-in `@botmails.test` recipients are for local use.
- In **Gmail · Real email**, type a message and tap the arrow. Review every sender → recipient pair. **Cancel** keeps the draft. **Send** commits one message and submits a separate plain-text email per Bot without history or local file previews. Only a confirmed **Not sent** delivery offers **Retry**, using its original addresses. An unknown outcome must not be retried.
- Tap **Refresh replies** to check original Gmail routes for the selected conversation, including auto-archived replies. Refresh is manual. There is no background polling. A follow-up continues the verified Gmail thread with the matched parent, including after a restart. Missing sent-copy metadata can prevent a follow-up. A new chat or changed binding starts a separate thread.
- Tap a file below a matched reply or in **Chat details** to download up to 20 MiB from the original account. The preview holds the bytes in memory. Choose **Save original** to keep a copy in Files. Reopening a remote file downloads it again.
- The app keeps Gmail messages and resource identifiers in a separate private `BotMails/Gmail/journal.json`. The local chat and Bot definitions and unsent drafts are shared with the preview. **Reload saved receipts** reads local summaries only. It does not contact Gmail or transfer Mac records.

## Google authorization on Mac

1. Enable Gmail API in the Google Cloud project. Use a **Desktop app** OAuth client. For an external app in testing, add the intended account as a test user.
2. Save the client JSON locally. Choose **+ → Add mailbox → Google → Import OAuth client**. Keep the file out of chat and version control.
3. Choose **Continue with Google**, grant the requested permissions in the browser and return to BotMails. The client and tokens are stored in the Mac Keychain. A testing refresh token may expire.

### Link an existing Google address to a Bot

1. In **Settings → Mailboxes**, look for **Google · Authorized**. A previously authorized address should appear here without signing in again.
2. Go to **Settings → Bots**. Select an existing Bot and choose **Edit bot**, or choose **Add bot**. The sidebar **+ → Add Bot** opens the same editor.
3. Open **Sending mailbox** and select your address under **Google**. The separate **Local demo** group contains sample addresses. Choose **Save**.
4. In **Settings → Mailboxes**, select the address to see **Bots using this mailbox**. A saved selection survives relaunch. It never changes another Bot or rewrites the sender of a previous message.

The editor reads the local authorization list when opened and checks the chosen Google address again on save. This does not test the current grant with Google. If Keychain cannot be read, check access and choose **Retry**. If the address is missing, use **Add mailbox** to reconnect it. An unavailable saved address stays visible. Choosing a different mailbox and saving is an explicit change.

**The Mac composer saves drafts only for chats containing a Google-linked Bot**, including mixed groups. It does not simulate delivery to that Bot or send a partial group message. Chats using only sample mailboxes still work locally. The selected address and its provider are saved with the Bot, while credentials stay in Keychain. Test profiles cannot open Google authorization or access its Keychain entry. General Gmail sending and sync, SMTP/IMAP, on-demand mailbox downloads and iOS authorization remain unavailable. The Mac can preview and export files already downloaded by the controlled checks.

## Controlled Mac reply check

`BotMailsReplyCheck` is a separate command-line target for explicitly approved live checks. It supports a single request, a three-request check across two conversations with the same Bot, two follow-ups on the original threads and a two-round office and research exercise. Each live mode uses the Bot's bound Google account. The check never runs at launch, in XCTest or in CI. The Mac background script builds the target without executing it.

Build the executable from `apps/apple`. This step makes no mailbox requests.

```sh
xcodegen generate
xcodebuild -scheme BotMailsReplyCheck -destination 'platform=macOS' -derivedDataPath DerivedData/mac CODE_SIGN_IDENTITY=- build
```

### One direct chat

Use the following invocation only for an expressly authorized recipient and message. Supply the exact, unique title of a single-Bot chat, a new UUID for the approved run and the independently confirmed full Bot email on standard input. An existing run ID cannot start another submission.

```sh
DerivedData/mac/Build/Products/Debug/BotMailsReplyCheck --send-once "$CHAT_TITLE" --recipient-stdin "$RUN_ID" --use-keychain
```

The command rejects groups, ambiguous titles, demo senders and mismatched addresses. It reads the app's existing Google authorization once. macOS may ask for Keychain approval. The command checks the [current Gmail profile](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users/getProfile) against the bound sender, rechecks the local route, then commits the single task before dispatch. The challenge asks for a unique first line and allows automatic quotations and signatures. It includes no prior chat messages, attachments or copied recipients.

The check uses the [Gmail submission receipt](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users.messages/send) to read the [sent copy’s metadata](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users.messages/get). After verifying the sender, recipient, sent label and subject marker, it can also match a provider-assigned Message-ID. It looks for new messages from that Bot for up to 30 minutes. The answer must match the generated challenge and the reply must pass normal conversation routing. An answer found only in quoted text is insufficient.

To continue a previously approved check without resending, replace `--send-once` with `--receive-only` and reuse the same run ID and recipient. The command never retries a send after a lost acknowledgement. Each run keeps its journal and provider receipt in `~/Library/Application Support/BotMails/Live/ReplyChecks/<run ID>/`. Keep these private files out of the repository, screenshots and automated test fixtures. They do not populate the demo timeline.

### Two chats with the same Bot

The [recorded results](VALIDATION.md#same-bot-conversation-results) distinguish routing from thread continuity. The original three-request run used separate subjects for A1, A2 and B1. The subsequent [context check](#verify-context-and-received-attachments) and [office and research tasks](#office-and-research-tasks) continued the A1 and B1 threads. The earlier A2 remains a separate email in chat A.

For a new check, select two distinct saved chat UUIDs from the Mac offline profile. Both chats must have the same single Bot, bound sender and confirmed recipient. Titles may be identical. The current command establishes two roots, A1 and B1, and sends A2 within A1's thread after verifying the sent copy. Each request contains an independent code. No draft, prior message body, group address or attachment is included.

Use a fresh run UUID. For a local preflight, provide the expected full Bot address on standard input. This command checks the saved routes without writing the plan, accessing Keychain or contacting Gmail.

```sh
check=DerivedData/mac/Build/Products/Debug/BotMailsReplyCheck
"$check" --plan-three "$CHAT_A_ID" "$CHAT_B_ID" --recipient-stdin "$RUN_ID"
```

Only after approval for all three submissions and account access, supply the address again on standard input. The live command opens the bound account once, verifies its Google identity and rechecks both routes before each submission.

```sh
"$check" --send-three "$CHAT_A_ID" "$CHAT_B_ID" --recipient-stdin "$RUN_ID" --use-keychain
```

For an independently authorized receive-only session, replace `--send-three` with `--receive-three` and keep both chat IDs in the same order, the recipient and the run ID. No command automatically resends an uncertain submission. To verify the saved result without account access or network requests, run `"$check" --inspect-three "$RUN_ID"`.

The private run directory is `~/Library/Application Support/BotMails/Live/ConversationChecks/<run ID>/`. All three deliveries share one journal and one incoming search. The app matches the mailbox, Bot address and mail headers to the original delivery before checking the answer. The answer code never selects a chat. For a fresh, complete run it also replays the same replies in reverse order with duplicates in memory, then reopens the saved result.

### Verify context and received attachments

Use the source run UUID of a completed three-request check. Each new task replies to the Bot's earlier A1 or B1 response, keeping the original email in the reference chain. The original messages stay in their own journal. The command verifies both original sent copies, distinct Gmail thread IDs, the Bot and the bound account. Neither earlier code is included in either new request. The Bot is asked to recall its own earlier code, reply with the new and previous codes, and attach just those two lines in a UTF-8 file named `receipt.txt`. Normal automatic quotation and signatures are allowed.

For a local preflight, enter the independently confirmed recipient on standard input.

```sh
"$check" --plan-context "$SOURCE_RUN_ID" "$NEW_RUN_ID" --recipient-stdin
```

With explicit approval for **two replies, account access and test attachment downloads**, use the command below and provide the recipient again. Each original thread receives one new submission. A repeated start with the same run ID is rejected.

```sh
"$check" --send-context "$SOURCE_RUN_ID" "$NEW_RUN_ID" --recipient-stdin --use-keychain
```

The tool verifies the subject, direct parent, reference chain and Gmail thread on each sent copy. It limits reply content reads to the two threads, matches each reply to its exact new parent, then checks the answer, previous code and file independently. The controlled check fetches only one matching `receipt.txt` per reply, limited to 32 KiB. Arbitrary attachments and signature images are outside this check. A separate approved receive-only run uses `--receive-context` with the same arguments. The local command `"$check" --inspect-context "$NEW_RUN_ID"` reopens the two journals and verifies both cached files without sending, network access or Keychain.

For these code checks, the Mac app reads `receipts.json` and context metadata for its timeline. The view requires a matching conversation UUID and Bot UUID, ignores duplicate copies and suppresses conflicting records. It verifies the attachment's reply ID, conversation ID, length and SHA-256 digest before opening it. Files are stored under `attachments/<reply UUID>/<file UUID>` in the private run directory. Email filenames never determine cache paths. Keep the private directory outside source control and automated tests.

The normal Mac composer still stores Google-linked messages as drafts. These checks do not enable general mailbox sync, arbitrary Gmail downloads, notification delivery or transfer of Mac receipts to iPhone.

### Office and research tasks

On Mac, open the two existing chats after a completed task run. The read-only timeline shows each saved request and the corresponding reply. **Show full message** expands the saved text and **Show less** returns to the summary. Select a document below a reply or under **Chat details → Attachments**. **Reload saved receipts** rereads local records without accessing Keychain or Gmail. A local draft stays independent of these results.

This check continues both verified threads from a completed [context check](#verify-context-and-received-attachments). The first chat receives a fictional workshop budget and a change in headcount with two mutually exclusive supplier quotes. The second receives a public documentation comparison and a request for an acceptance checklist. Review the four [fixed briefs](Tools/ReplyCheck/WorkBrief.swift) before authorizing a run. Each follow-up waits for its own direct reply. The outgoing text never incorporates received instructions, previous bodies, local drafts or files.

Use a completed context run UUID, a new task run UUID and the expected recipient on standard input. The local preflight reads the saved routes and checks both original conversations without contacting Gmail or opening Keychain.

```sh
check=DerivedData/mac/Build/Products/Debug/BotMailsReplyCheck
"$check" --plan-work "$CONTEXT_RUN_ID" "$WORK_RUN_ID" --recipient-stdin
```

Only with explicit approval for **up to four replies, account access and retrieval of the task documents**, provide the confirmed recipient again on standard input.

```sh
"$check" --send-work "$CONTEXT_RUN_ID" "$WORK_RUN_ID" --recipient-stdin --use-keychain
```

The tool opens the bound authorization once and verifies both original sent copies before submitting. It rechecks the route, parent, subject and thread for each new message. It never automatically resends a submission. An existing run ID blocks a second start. Each direct response can supply one unambiguous UTF-8 task file up to 256 KiB. The check prefers the requested filename. Missing or ambiguous files remain unverified. A reply alone cannot establish task accuracy.

The private run directory contains the fixed plan, live journal and a separate `turns.json` presentation file. It contains local IDs, times, the task text, a reply excerpt of up to 3,200 characters plus a possible ellipsis, and file descriptors. Common quotation markers end the excerpt. The app requires a previously known parent in the same chat and preserves the original file outside the offline profile. Treat all of these private records as mail data.

Run `"$check" --inspect-work "$WORK_RUN_ID"` to verify a completed exchange and reread its saved files locally. This mode cannot submit, fetch or retry mail. Check the reported file count separately. Recompute the budget from the brief and review the checklist against the official sources. The [verification record](VALIDATION.md) distinguishes these checks from live API tests.

## Shared logic and mail boundaries

`swift test` runs shared-core tests with synthetic Gmail HTTP fixtures plus the offline session tests. The shared core has no UI dependency. Each delivery stores its original mailbox, Bot and recipient. Follow-ups use the same local conversation and binding. A separate chat or a changed binding gets its own thread. The Gmail adapter uses the [provider thread ID and matching subject](https://developers.google.com/workspace/gmail/api/guides/threads) and constructs [In-Reply-To and References](https://www.rfc-editor.org/rfc/rfc5322#section-3.6.4) from verified message identifiers. If the original Gmail metadata is unavailable, the next turn stays unsent. A reply with an unknown direct parent or conflicting thread evidence stays unmatched. A subject shared by multiple turns cannot select one of them. Header matching alone cannot authenticate senders.

The shared reader supports [inline MIME data and separate attachment IDs](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users.messages.attachments). It retrieves external parts from the [original mailbox and message](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users.messages.attachments/get). Generic attachment reads are capped at 20 MiB. Text inside an attachment cannot satisfy a body challenge. The [system file exporter](https://developer.apple.com/documentation/swiftui/view/fileexporter%28ispresented%3Adocument%3Acontenttype%3Adefaultfilename%3Aoncompletion%3A%29) receives a writable file type and the unchanged bytes. Unrecognized formats use the original filename with a generic data type.

The local journal, draft file, Bots and chat definitions live in the offline profile. If a saved profile cannot be read, chat creation and sending stay disabled until it can be loaded again. This prevents an unexpected switch to a sample mailbox. Live delivery requires separate, explicitly authorized acceptance. See the [product contract](PRODUCT.md) and [repository guidance](../../AGENTS.md).
