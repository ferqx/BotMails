# BotMails

BotMails is a native SwiftUI client for macOS and iPhone. Chats are organized around Bots; each Bot has its own bound sender account. Group messages represent independent deliveries rather than a shared email thread.

## Current status

The app is a local chat preview. On macOS, Google authorization can verify an account; it does not enable real sending, syncing, or Bot binding. Local image, PDF, and text/Markdown attachment previews are available. Live mail delivery and system notifications are not wired up.

## Run and test

See [Apple development and acceptance](apps/apple/README.md) for XcodeGen, the shared core, and macOS and iPhone UI tests.

```sh
cd apps/apple
swift test
xcodegen generate
open BotMails.xcodeproj
```
