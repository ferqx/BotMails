# BotMails for Apple: product and acceptance contract

BotMails is a chat client for assigning work to email-addressable Bots. People choose **who** to work with. Each Bot has a recipient address and a bound sending mailbox. Two conversations with the same Bot keep separate histories, drafts, unread state and attachment ownership.

The tables below define acceptance criteria. See the [Apple README](README.md) for current capabilities and the [two-chat results](VALIDATION.md#same-bot-conversation-results) for the verified scope.

## Native experience

| ID | User action | Expected outcome |
| --- | --- | --- |
| CHAT-01 | Start two chats with the same Bot. | Each keeps its own identity, history, draft and unread state. Creating a chat sends nothing. A title is never a routing key. |
| CHAT-02 | Change a group's selection before creating it. | Require two distinct Bots. Show participants before sending. Cancel leaves the current chat and draft intact. |
| CHAT-03 | Compose, navigate, relaunch, or keep typing during send. | Drafts stay with their chats. A successful local commit clears only the submitted draft, never later edits. A failed save keeps the draft. |
| CHAT-04 | Search and switch between All, Groups, Unread and Drafts. | Match titles and Bot names or addresses. Show pinned and recent chats separately. Reset an empty result without losing a draft. Show a newly created chat even if the previous filter would hide it. |
| CHAT-05 | Read a reply, browse older messages and reopen Home. | Mark visible replies in the active chat only. Keep later replies accessible at the bottom. Resume the last selected chat. |
| CHAT-06 | Open both direct chats after a controlled two-chat check on Mac. | Show only the receipts belonging to the selected chat and Bot, in arrival order. Include each in unread state and the sidebar preview. Preserve both drafts, keep sending disabled for the Google binding and exclude live mail from demo history. Reloading a saved receipt never contacts the provider. |
| CHAT-07 | Reopen a saved task and its revision in each of two direct chats. | Show each request and reply once in its own timeline. Only replies affect unread counts. Expand the saved text without opening a file or changing the draft. Reject orphaned, conflicting or cross-chat parents, including when both chats share the same Bot and title. |
| UI-01 | Open Settings on Mac, edit a Bot and close. | One attached two-pane dialog, left-aligned title and upper-right close. Return to the same chat. No duplicate management navigation or global attachment settings. |
| UI-02 | Use header, composer, preview and inspector actions at different widths. | Preserve separate hit areas. Target 44 pt for custom iPhone actions and 36 pt for primary Mac icon actions. Keep Mac filter and inspector close targets at least 32 pt. Avoid scaling the entire workspace. |
| UI-03 | Switch between System, Light and Dark with Settings open. Increase text size or reduce transparency. | The window and open sheet update together. Returning to System follows the current system appearance immediately. The title, sidebar, form labels, values and unselected options remain legible. The opaque fallback keeps the same geometry. Appearance and unread indicator choices persist across launches. |
| UI-04 | Hold a glass action and drag away before releasing. | The pressed action responds individually. Adjacent controls and text fields stay in place. Canceling creates no chat and sends nothing. The draft survives. A subsequent tap sends once. Respect Reduce Motion. |
| UI-05 | Inspect and use Search and More in light and dark appearances. | At rest the two actions form one capsule with straight top and bottom edges. Search and New chat use the same outline. Pressing either half leaves its neighbor still. Each side of the join activates its own action. Mac Details stays separate. |
| FILE-01 | Open a file from a chat, then switch chats. | Show only that chat's attachments. Mac preview stays on the right; iPhone returns to the source chat. Switching clears the old preview. Save Original preserves bytes. Previewing a local file does not send it. |
| FILE-02 | Receive files of the same name in two replies from the same Bot. | Bind each file to its reply and chat. Show the right bytes in the message and inspector. Allow saving an intact original. Refuse a missing, damaged or mismatched copy. Keep files out of quoted reply text. |
| FILE-03 | Read a wide CSV and a Markdown checklist in a narrow preview. | Select one CSV record with every field visible or reachable by scrolling. Preserve quoted text and decimal precision. Show supported Markdown tables as individually labeled records. Treat formulas, embedded content and links as inert text. Unsupported tables remain readable as text within the preview limit. Export all original bytes after switching records. |
| AUTH-01 | Authorize Google on Mac, quit and reopen. | Retain the verified address in Mailboxes and offer it in the Bot editor. Cancel, refusal and incomplete consent create no usable binding. Keep tokens and client secrets out of logs and screenshots. |
| AUTH-02 | Choose a Google mailbox while adding or editing a Bot, save, then reopen. | Both editor entry points list the same accounts as Mailboxes. Recheck the local authorization on save. Show the Bot under its mailbox. Preserve a missing binding, drafts and history. Offer Retry for read errors. Never silently substitute a different sender. |
| AUTH-03 | Create a Bot with a sample address on iPhone, reassign it and relaunch. | Keep the recipient and sending mailbox labels visible. Save requires a mailbox. List the Bot under its new sender only, together with any other Bots assigned there. A Google authorization on Mac stays local to that Mac. |
| DEMO-01 | Send or refresh in a local demo chat. | Label local simulation before sending. During the preview, a chat with any Google-linked Bot allows local drafts only. Never simulate a Google delivery or send to a subset of the group. Existing demo retries keep their original routes. |

Use neutral conversation surfaces and compact attachments; reserve Liquid Glass for floating controls, with an opaque Reduce Transparency fallback.

## Real mail, Mac first

| ID | User action | Expected outcome |
| --- | --- | --- |
| MAIL-01 | Send once to a group with two bound mailboxes. | One private delivery per Bot, using its binding at send time. No shared recipient list or mailbox switch. Binding edits affect future sends only. |
| MAIL-02 | A delivery fails, its acknowledgement is lost, or reply sync fails. | Show status per Bot. Retry only confirmed unsent deliveries. An ambiguous send never auto-retries. A sync error does not ask the user to resend a committed message. |
| MAIL-03 | Send A1, A2 and B1 to the same Bot in chats A and B. Check both normal arrival and A1 arriving last. | Match the receiving account, Bot and original delivery. A gets two replies and B gets one, including after a restart. A1 keeps its original parent. Treat conflicting or ambiguous evidence as unmatched. Record observed delivery order separately from in-memory replay. Header matching does not prove sender authenticity. |
| MAIL-04 | Receive a reply while minimized, then relaunch. | Update the correct chat and unread state once. The notification opens that chat. Reading older messages does not jump or silently clear new replies. Relaunch does not duplicate replies or alerts. |
| MAIL-05 | Disconnect, reauthorize, or let one mailbox expire. | Keep other mailboxes usable. Removal and reauthorization are explicit and do not discard chat history. |
| MAIL-06 | Run a controlled single-Bot Gmail reply check on Mac. | Require the expected recipient, a unique matching route and the bound Google identity. Send once. Verify the sent copy’s Message-ID, original delivery and reply author. Accept a correct first line followed by an automatic quotation. Preserve an uncertain send without replay. Keep live journals separate from the demo. |
| MAIL-07 | Continue an existing conversation after the Bot answers, including after a restart. | Preserve the original subject and Gmail thread ID. Reference the original provider Message-ID and the matched direct parent. A different chat with the same Bot retains a separate thread. Each member of a group has its own private chain. Missing provider evidence cannot silently start a new thread. |
| MAIL-08 | Ask one Bot to recall a different value in each of two original threads and return a text file. | Exclude both old values from the outgoing bodies. Verify the sent copies and inbound parents before comparing each recalled value. Check the mail body and downloaded file separately. Distinguish a matching reply from successful recall and a correct file. |
| MAIL-09 | Run one fictional office assignment and one public research assignment with a follow-up in each original thread. | Send only the approved briefs and wait for each matching direct reply before asking its follow-up. Verify the two separate reference chains and every saved document. Recalculate both budgets independently. Check the research claims against the cited pages and distinguish proposed acceptance cases from executed provider tests. |

## iPhone release order

1. **Simulator, offline:** verify isolated same-Bot chats, draft persistence, per-Bot group retry, settings and unread indicators, and chat-owned attachment previews. The CI runner creates and deletes its own simulator. Save an attachment through the Files picker and compare its original bytes outside the app sandbox; a screenshot of the picker does not prove the file was saved.
2. **Physical iPhone, controlled Gmail:** connect through iOS OAuth, bind a Bot to the authorized sender, and send from the normal composer. Return to the foreground and verify that each reply arrives once in its own same-Bot conversation after another sync and relaunch. Verify denied/canceled/expired authorization, draft retention, and ambiguous-send recovery without a blind resend. Include HTML-only replies, inline images, identical attachment names with different contents, and one downloaded original verified by digest.
3. **Expand only after that:** test independent group delivery from different bound accounts, outgoing attachments, and user-visible notification behavior separately. In-app unread is not a system notification; foreground sync is not a guarantee of immediate delivery on a locked iPhone. Outlook and generic IMAP are not enabled by Gmail acceptance.

The current iPhone build uses demo mailboxes; the Mac-only OAuth and command-line Gmail checks are not iPhone release evidence.

## Release evidence

For two chats with one Bot, assess reply routing (MAIL-03), thread continuity (MAIL-07), recall and task accuracy (MAIL-08, MAIL-09), and file ownership (FILE-02, FILE-03) separately. Verify routing against the original delivery before evaluating the answer. To demonstrate recall, omit the facts being tested from the follow-up. Record which facts the Bot recovered in each thread. A successful exchange establishes recall only for the observed turns.

Record each result against its ID, exact commit, platform and OS, evidence link and outcome (`pass`, `fail`, `not run`, or `blocked`).
Core fixtures prove logic, native UI tests prove interaction and only controlled live mail proves actual provider delivery. A CI job that executes zero steps is not evidence. Use synthetic fixtures and explicitly authorized accounts for live acceptance.

Compare native Mac and iPhone screenshots with the editable design, including light/dark, narrow widths and Reduce Transparency. Record simulators separately from physical devices. Test iOS foreground catch-up independently; do not promise delivery while suspended. Public OAuth distribution, any always-on relay, and replacement of Electron on `main` are separate release decisions.

The [background verification instructions](README.md#background-verification) cover local SwiftUI rendering and in-process Mac button actions without activating a desktop window. Keep these results separate from hosted Mac pointer and keyboard tests. The [editable reference frames](README.md#design-verification) define the layout targets.

## Code boundaries

- Keep the demo store and a real-mail store separate. An authorized client does not turn the demo into production.
- Give each account session its own verified identity, refresh and disconnect lifecycle. Route with immutable send-time bindings; do not derive history from an editable Bot record.
- Separate committing a local message, attempting provider delivery, and syncing replies. Persist before external effects and reconcile an unknown outcome before allowing another attempt.
- Keep reply matching in the shared core and presentation in SwiftUI. The controlled check records a rewritten Message-ID from the authenticated sent copy. General mail sync must preserve this behavior, deduplicate within each account and expose unresolved replies without assigning them automatically.
- Keep live message bodies and Gmail resource IDs out of the offline journal. Resolve every attachment in its original mailbox and message. Store private files by local reply and attachment identifiers. Verify the length and digest before displaying or exporting a cached copy.
