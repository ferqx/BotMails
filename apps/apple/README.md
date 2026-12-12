# BotMails for Apple platforms

SwiftUI app for macOS 14+ and iOS 17+. Chat and Bot flows are visibly labeled **Local demo**; sending and refreshing in these chats never exchange email. The macOS Google setup optionally makes Google OAuth/token/profile requests to authorize an account, but the app does not send or sync real mail.

The native demo uses the system tab bar and toolbars, with Liquid Glass on supported iOS/macOS 26 controls and opaque surfaces when Reduce Transparency is enabled or the OS lacks glass. Home shows the latest archived reply, Chats keeps the existing delivery lifecycle, and More lets you add or edit offline bots, inspect their bound sending mailboxes, browse local attachments, and control appearance and unread badges. Bot and chat definitions are saved alongside the local message journal. Changing a bot’s sending mailbox affects future deliveries only. Local sample and imported text previews work. Real mail, received attachment downloads and notifications are not wired into the app. macOS has separate Google authorization setup; iOS remains unchanged.

On macOS, choose **Settings** at the bottom of the main sidebar to open an attached two-pane sheet. **General** contains appearance and language; **Notifications** controls in-app unread indicators and reports that system notifications are not enabled. Choose **Close** (×) or press Escape to close the sheet. The same **Settings** sheet contains Mailboxes and Bots. The sidebar **+** offers **New chat** (one Bot), **Start group chat** (at least two), **Add Bot**, and **Add mailbox**. You can start several independent chats with the same Bot; a default title collision adds a numeric suffix. Creating either kind of chat does not send mail. The mailbox picker is also available from Settings → Mailboxes and lists providers before collecting any details; Google has authorization-only setup on macOS; the other providers are not connected. Open **Chat details** from a conversation header to browse and preview that conversation’s attachments; use **Save Original** from the file preview. The main sidebar keeps the conversation list, search, new-chat button and Settings; no separate management window or navigation buttons. Closing Settings restores the active chat and its draft.

## Product acceptance

See [the product and acceptance contract](PRODUCT.md) for the demo, authorization and real-mail milestones.

The shared core distinguishes a direct reply (`In-Reply-To`) from ancestry (`References`). A known direct parent wins over same-chat ancestry. A contradictory marker, unknown direct parent, or references that match multiple deliveries without a direct parent or valid delivery marker do not acknowledge any delivery. Legacy subject-only replies with one known marker still work. Ambiguous mail is not shown in a guessed chat; there is no unresolved-mail queue yet.

## Authorize Google on macOS

1. In the existing Google Cloud project, enable Gmail API. Use an OAuth client of type **Desktop app**, not Web or iOS. For an External app in Testing, add the intended Google account under **Test users**.
2. Download that client's JSON to the Mac. In BotMails use **+ → Add mailbox → Google → Import OAuth client**. Do not paste the JSON into chat or commit it.
3. Choose **Continue with Google**. Your default browser opens Google. Grant both requested Gmail permissions and return to BotMails. The app shows the Gmail address returned by Google and stores the imported client and tokens in the Mac Keychain.

This verifies the account only. Authenticated Bot binding, Gmail send/receive, and iOS Google setup are not enabled. Test profiles cannot open OAuth or access your Keychain entry. A Google testing refresh token can expire; authorize again if necessary.

## Run

Use Xcode 26 and a current iOS Simulator runtime to test native Liquid Glass. Xcode 16 remains supported with opaque custom controls. Install XcodeGen:

```sh
brew install xcodegen
cd apps/apple
swift test
xcodegen generate
open BotMails.xcodeproj
```

Select the BotMails scheme and choose My Mac or an iPhone simulator. Open **Release review**, send a message, and retry Writer separately. The demo uses two synthetic sender accounts without a global account picker. The chat list can be searched by chat title or Bot name, and filtered to groups. Incoming and outgoing bubbles use a neutral palette. Drafts are kept separate during navigation. Demo messages and replies survive relaunch in a separate local journal; the demo never imports an existing mail profile. No test credentials are required.

## Chat design references

The iPhone list and Mac two-pane chat use [Simone Giannangeli’s iOS UI kit](https://www.figma.com/community/file/1371557934947420911/whatsapp-screens-2025-with-meta-ai-ui-for-ios)
and [macOS UI kit](https://www.figma.com/community/file/1485395366629964492/whatsapp-desktop-ui-for-macos)
as community visual references. The SwiftUI layout and controls are original: no WhatsApp
logos, artwork, wallpaper, brand color or call controls are included. An unconfirmed delivery
is distinct from one that did not start; only the latter shows Retry.

On macOS we checked the template’s light/dark Messages frames, Reply screen, and the
Header, Chats row, Message bubble and Input bar components instead of just its cover.
The 314 pt reference list uses 48 pt avatars with a 14 pt title and 13 pt preview;
BotMails follows that density, with search beneath the title and a single filter
toggle beside it. In the chat pane, the existing toolbar carries the avatar, title,
and sync action. Messages use a compact 360 pt maximum bubble, with actual delivery
states in place of WhatsApp-style read receipts and a separate Retry control only
for unsent deliveries. The composer stays at the bottom with one send control.
No unsupported attachment, call, quote, or third-pane buttons are added. The iPhone
layout remains unchanged in this desktop pass. The Mac conversation canvas uses
original low-contrast monochrome mail motifs and soft sprout-faced Bot avatars, with two badges layered
for group chats. Pale sage and lilac are used inside the avatars only. The artwork
is procedural and never loads images from emails.

## Mail pipeline verification

`swift test` drives the same Swift core through a local Gmail HTTP fixture: a group task uses
each Bot's original sender, matching replies go back to the original chat, and reopening the
journal does not duplicate replies. It also tests disconnecting one mailbox losing a send receipt, and reopening halfway through a group send. On reopen, only
recipients whose send was never started can be retried.
The Gmail REST adapter consumes a mailbox-specific access token; interactive sign-in and secure
credential storage still need to be connected to the app. No fixture requests reach Gmail.

## Migration boundaries

- The shared Swift package models one group message with independent deliveries, recorded sender/recipient pairs, retry only before a confirmed send attempt, and reply validation and deduplication. It has no UI or external dependency.
- Next pieces are interactive login and secure account storage, connecting the app’s journal to the Gmail adapter, SMTP/IMAP, notifications, and received attachment handling. Real network acceptance is separate from the offline and fixture tests.
- macOS can sync while the app is running; iOS foreground sync can be reliable, but system-scheduled background refresh cannot promise an immediate reply notification. See [Apple's background task guidance](https://developer.apple.com/documentation/uikit/using-background-tasks-to-update-your-app). No separate server is needed for the demo or foreground sync.
- CI runs shared-core unit tests and launches the real app via XCTest on hosted macOS and an iPhone Simulator. Test artifacts contain the result bundles. Neither run covers a physical iPhone or real mailbox authentication/delivery.

See [the native run and validation instructions above](#run) for the current app, and the [repository guidance](../../AGENTS.md) for development rules.

## Visual acceptance for UI changes

1. Record the approved Figma frame or node link, intended viewport, OS version and appearance. Identify any behavior that does not yet exist and must not appear as a working control.
2. Capture the matching screen and meaningful interaction states from the actual macOS app and iPhone simulator (or device). Record the build SHA, screenshot artifact and capture viewport. Do not use the Figma export or a browser mock as implementation evidence.
3. Compare the screenshots side by side: navigation hierarchy, component placement and spacing, glass/opaque boundaries, visual hierarchy, empty/error states, and light/dark or Reduce Transparency where affected. Record each intentional deviation and its reason. If navigation, layout or states do not match, mark visual acceptance open even when CI passes.



### Liquid Glass visual verification

Compare screenshots from the exact commit with the editable project design before claiming visual parity.
Capture Home, Chats, More, and the initial group conversation before retry. Native traffic lights,
status bars, safe areas, and Apple's material rendering depend on the platform and viewport.
The offline attachment is a working local preview; it is not an attachment received from Gmail.
The Notifications tile configures in-app unread indicators only. System mail notifications,
real attachment transport, and language translation are not part of this preview.

### macOS header controls

The sidebar **+** opens the creation menu. In a chat, **Search** focuses the
sidebar search field, **Chat details** toggles the right-side inspector, and
**Conversation options** opens the Refresh demo replies and Pin/Unpin menu.
On macOS, the chat commands stay at the trailing edge of the chat header, in
the order Details, Search, More. They follow that edge when the right inspector
opens, and never sit beside the window controls. The sidebar **+** remains in
the sidebar header. These are native SwiftUI Buttons and Menus with the system
glass style on macOS 26, and a bordered fallback on older systems or with
Reduce Transparency enabled.

New Chat, Settings and Add Mailbox keep their close actions at the sheet's
top right, using the same native button style. The composer retains a passive
glass backing and native Attach/Send buttons; on iPhone the navigation bar owns
its existing trailing actions. Message, attachment and form content stay matte.
Native UI tests verify both clicking and placement before and after opening
the Mac inspector; design screenshots should be compared to the resulting native build.

On iPhone, verify the composer’s Attach and Send buttons are each at least 44 × 44 pt in the accessibility hierarchy. Capture the compact composer with Send empty and enabled, then tap near the edge of Send and verify exactly one local message is added. This checks the real control, not an outer layout frame.
