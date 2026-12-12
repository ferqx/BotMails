# BotMails for Apple: product and acceptance contract

BotMails is a chat client for assigning work to email-addressable Bots. People choose **who** to work with, not which mailbox to switch to. A Bot has a recipient address and a bound sender mailbox. A conversation owns a separate history regardless of which Bot it uses; this is not a promise about the Bot's remote memory.

These are acceptance criteria, not a list of shipped features. See the [Apple README](README.md) for setup and current limitations.

## Native experience

| ID | User action | Expected outcome |
| --- | --- | --- |
| CHAT-01 | Start two chats with the same Bot. | Each keeps its own identity, history, draft and unread state. Creating a chat sends nothing. A title is never a routing key. |
| CHAT-02 | Change a group's selection before creating it. | Require two distinct Bots. Show participants before sending. Cancel leaves the current chat and draft intact. |
| CHAT-03 | Compose, navigate, relaunch, or keep typing during send. | Drafts stay with their chats. A successful local commit clears only the submitted draft, never later edits. A failed save keeps the draft. |
| UI-01 | Open Settings on Mac, edit a Bot and close. | One attached two-pane dialog, left-aligned title and upper-right close. Return to the same chat. No duplicate management navigation or global attachment settings. |
| FILE-01 | Open a file from a chat, then switch chats. | Show only that chat's attachments. Mac preview stays on the right; iPhone returns to the source chat. Switching clears the old preview. Save Original preserves bytes. Previewing a local file does not send it. |
| AUTH-01 | Authorize Google on Mac, quit and reopen. | Retain the verified address. Show **Authorized only** until binding and transport work. Cancel, refusal and incomplete consent create no usable binding. Keep tokens and client secrets out of logs and screenshots. |
| DEMO-01 | Send or refresh in a local demo chat. | Label the demo before sending. Simulated replies never imply real email delivery. Keep demo and real account data separate. |

Use neutral conversation surfaces and compact attachments; reserve Liquid Glass for floating controls, with an opaque Reduce Transparency fallback.

## Real mail, Mac first

| ID | User action | Expected outcome |
| --- | --- | --- |
| MAIL-01 | Send once to a group with two bound mailboxes. | One private delivery per Bot, using its binding at send time. No shared recipient list or mailbox switch. Binding edits affect future sends only. |
| MAIL-02 | A delivery fails, its acknowledgement is lost, or reply sync fails. | Show status per Bot. Retry only confirmed unsent deliveries. An ambiguous send never auto-retries. A sync error does not ask the user to resend a committed message. |
| MAIL-03 | Send A1, A2 and B1 to one Bot in chats A and B; reply to A1 last. | Check receiving account and expected Bot. A direct A1 reply goes to A1, not A2 or B1. Conflicting or ambiguous evidence does not update a guessed chat or delivery. Header matching does not prove sender authenticity. |
| MAIL-04 | Receive a reply while minimized, then relaunch. | Update the correct chat and unread state once. The notification opens that chat. Reading older messages does not jump or silently clear new replies. Relaunch does not duplicate replies or alerts. |
| MAIL-05 | Disconnect, reauthorize, or let one mailbox expire. | Keep other mailboxes usable. Removal and reauthorization are explicit and do not discard chat history. |

## Release evidence

Record each result against its ID, exact commit, platform and OS, evidence link and outcome (`pass`, `fail`, `not run`, or `blocked`).
Core fixtures prove logic, native UI tests prove interaction and only controlled live mail proves actual provider delivery. A CI job that executes zero steps is not evidence. Use synthetic fixtures and explicitly authorized accounts for live acceptance.

Compare native Mac and iPhone screenshots with the editable design, including light/dark, narrow widths and Reduce Transparency. Record simulators separately from physical devices. Test iOS foreground catch-up independently; do not promise delivery while suspended. Public OAuth distribution, any always-on relay, and replacement of Electron on `main` are separate release decisions.

## Code boundaries

- Keep the demo store and a real-mail store separate. An authorized client does not turn the demo into production.
- Give each account session its own verified identity, refresh and disconnect lifecycle. Route with immutable send-time bindings; do not derive history from an editable Bot record.
- Separate committing a local message, attempting provider delivery, and syncing replies. Persist before external effects and reconcile an unknown outcome before allowing another attempt.
- Keep reply matching in the shared core and presentation in SwiftUI. Before a production rollout, verify provider Message-ID preservation or record the ID returned by the provider, add account-scoped deduplication, and expose unresolved replies without assigning them automatically.
