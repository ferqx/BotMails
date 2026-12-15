# BotMails

BotMails is a native SwiftUI chat client for macOS 14+ and iOS 17+. Each Bot has a bound sending mailbox. A group message produces one independent delivery per Bot, with no shared recipient list or chat history.

## Chat and email

Create direct or group chats, filter by group, unread replies or drafts, and resume the last chat from Home. Drafts and messages persist separately for each conversation. Preview images, PDFs, Markdown, CSV and text. Select a CSV record to see its fields, or save the original file from the preview.

On iPhone, [connect Google](apps/apple/README.md#google-authorization-on-iphone) under **More → Mailboxes**, then choose **More → Bots**. On Mac, go to **Settings → Bots** and choose **Add bot** or **Edit bot**. Under **Sending mailbox**, select your authorized Google address and choose **Save**. Find the assigned Bots in **Settings → Mailboxes**.

On iPhone, a **Gmail · Real email** chat lets you review the addresses and confirm a text email. Use **Refresh replies** in the chat to check Gmail, then tap a received file to download and save it. Follow-ups continue the verified thread for each Bot. Mixed Google/demo groups and the Mac Google composer keep drafts only. **Local demo** mailboxes simulate messages on this device. There is no background delivery service or system notification support.

## Multiple chats with one Bot

Start a separate chat for each task. Each chat keeps its own history, draft and unread state, even when the Bot and sending mailbox are the same.

The [controlled Mac checks](apps/apple/VALIDATION.md#same-bot-conversation-results) matched all nine Gmail replies to the correct chat across three runs. The [office and research run](apps/apple/README.md#office-and-research-tasks) accounted for four replies and four files. Each follow-up continued its own email thread.

The [Mac reply tool](apps/apple/README.md#controlled-mac-reply-check) handles these live checks separately. Open a checked chat to read saved results and choose **Save original** to export a verified file. The iPhone simulator checks use local examples. Normal builds and tests send no mail.

## Build and verify

From the repository root, with Xcode and XcodeGen installed, run the shared and offline model tests and generate the native project.

```sh
cd apps/apple
swift test
xcodegen generate
```

See [Apple development and verification](apps/apple/README.md) for the background checks, interactive Xcode run, design references and live-mail boundaries. [Product acceptance](apps/apple/PRODUCT.md) distinguishes shipped features from release criteria.
