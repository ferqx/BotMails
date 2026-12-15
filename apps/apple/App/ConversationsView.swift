import BotMailsCore
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct ConversationsView: View {
    private struct EmailConfirmation: Identifiable {
        let id = UUID()
        let routes: String
        let action: @MainActor () -> Void
    }
    @State private var emailConfirmation: EmailConfirmation?
    let demo: DemoSession
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var transparency = MailTransparency()
    @State private var selection: UUID?
    @State private var compactColumn: NavigationSplitViewColumn = .sidebar
    #if os(iOS)
    @State private var section = MailSection.home
    #endif
    #if os(macOS)
    @State private var quickSheet: MacQuickSheet?
    #else
    @State private var showingNewChat = false
    @State private var chatTitle = ""
    @State private var chosenBots: Set<UUID> = []
    #endif
    @State private var search = ""
    @State private var showingSearch = false
    #if os(macOS)
    @State private var showingSettings = false
    @State private var chatDetailsOwner: UUID?
    #else
    @State private var management: MailManagement?
    #endif
    @State private var showingDocumentPicker = false
    @State private var importOwner: UUID?
    #if os(macOS)
    @State private var previewDocuments: [NativeAttachment] = []
    @State private var selectedAttachmentID: String?
    #else
    @State private var importedDocument: NativeAttachment?
    @State private var attachmentPresentation: AttachmentPresentation?
    @State private var inspectedChat: Conversation?
    #endif
    @State private var documentError = false
    @AppStorage("botmails.appearance") private var appearance = MailAppearance.system
    @AppStorage("botmails.pins") private var pinStorage = ""
    @AppStorage("botmails.readReplies") private var seenReplyStorage = ""
    @AppStorage("botmails.replyAlerts") private var replyAlerts = true
    @AppStorage("botmails.lastChat") private var lastChat = ""
    @FocusState private var searchFocused: Bool
    @State private var filter = ChatFilter.all

    init(demo: DemoSession, initialSelection: UUID? = nil) {
        self.demo = demo
        _selection = State(initialValue: initialSelection)
    }

    private var chrome: Color { MailSurface.chrome.color(for: colorScheme) }
    private var canvas: Color { MailSurface.canvas.color(for: colorScheme) }

    private var outgoing: Color {
        colorScheme == .dark ? Color(white: 0.23) : Color(red: 0.922, green: 0.922, blue: 0.898)
    }

    private var backdrop: LinearGradient {
        LinearGradient(colors: [canvas, colorScheme == .dark ? canvas :
            Color(red: 0.933, green: 0.945, blue: 0.902)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var seenReplies: Set<UUID> {
        Set(seenReplyStorage.split(separator: ",").compactMap { UUID(uuidString: String($0)) })
    }

    private var pinned: Set<UUID> {
        if pinStorage.isEmpty { return Set(demo.conversations.prefix(1).map(\.id)) }
        return Set(pinStorage.split(separator: ",").compactMap { UUID(uuidString: String($0)) })
    }

    private func togglePin(_ id: UUID) {
        var next = pinned
        if next.contains(id) { next.remove(id) } else { next.insert(id) }
        pinStorage = "v1," + next.map(\.uuidString).sorted().joined(separator: ",")
    }

    private func unreadReplies(in chat: Conversation) -> [ChatHistory.Event] {
        let read = seenReplies
        return demo.timeline(in: chat.id).filter { $0.isReply && !read.contains($0.id) }
    }

    private func markRead(_ ids: Set<UUID>) {
        let seen = seenReplies
        guard !ids.isSubset(of: seen) else { return }
        seenReplyStorage = seen.union(ids).map(\.uuidString).sorted().joined(separator: ",")
    }

    private var unreadConversations: [Conversation] {
        demo.conversations.filter { !unreadReplies(in: $0).isEmpty }.sorted {
            (unreadReplies(in: $0).last?.date ?? .distantPast) >
                (unreadReplies(in: $1).last?.date ?? .distantPast)
        }
    }

    private var conversations: [Conversation] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return demo.conversations.filter { chat in
            switch filter {
            case .groups where chat.bots.count < 2: return false
            case .unread where unreadReplies(in: chat).isEmpty: return false
            case .drafts where demo.drafts[chat.id]?.canSend != true: return false
            default: break
            }
            return text.isEmpty || chat.title.localizedStandardContains(text) ||
                chat.bots.contains { $0.name.localizedStandardContains(text) || $0.address.localizedStandardContains(text) }
        }.sorted {
            (demo.lastActivity(in: $0.id) ?? .distantPast) > (demo.lastActivity(in: $1.id) ?? .distantPast)
        }
    }

    private var resumeChat: Conversation? {
        demo.conversations.first { $0.id.uuidString == lastChat } ?? demo.conversations.first
    }

    private func revealCreatedChat(_ chat: Conversation) {
        search = ""
        searchFocused = false
        if filter != .groups || chat.bots.count == 1 { filter = .all }
        open(chat)
    }

    var body: some View {
        content
            .mailAppearance(appearance)
            .alert(item: $emailConfirmation) { confirmation in
                Alert(title: Text("Send real email?"), message: Text(verbatim: confirmation.routes),
                      primaryButton: .default(Text("Send"), action: confirmation.action),
                      secondaryButton: .cancel())
            }
            .onChange(of: selection) { _, id in
                if let id { lastChat = id.uuidString }
                demo.flushDrafts()
                if demo.ready, id != nil { Task { await demo.reloadReceipts() } }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { demo.flushDrafts() }
                else if demo.ready { Task { await demo.reloadReceipts() } }
            }
            .onDisappear { demo.flushDrafts() }
            #if os(macOS)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                demo.flushDrafts()
            }
            .sheet(item: $quickSheet) { item in
                quickSheetContent(item)
                    .mailAppearance(appearance)
            }
            #else
            .sheet(isPresented: $showingNewChat) {
                newChat.preferredColorScheme(colorScheme)
            }
            .sheet(item: $management) { item in
                // A sheet can retain its last override after a nil preference.
                // Use the presenting window's resolved scheme for System.
                managementDetail(item).preferredColorScheme(colorScheme)
            }
            .fullScreenCover(item: $attachmentPresentation) { presentation in
                AttachmentBrowser(documents: presentation.documents)
                    .preferredColorScheme(colorScheme)
            }
            .sheet(item: $inspectedChat) { chat in
                MobileChatDetails(demo: demo, conversation: chat, documents: attachments(in: chat))
                    .preferredColorScheme(colorScheme)
            }
            #endif
            .fileImporter(isPresented: $showingDocumentPicker, allowedContentTypes: [.data]) { result in
                guard let owner = importOwner, selection == owner else { return }
                do {
                    let document = try NativeAttachment(localFile: result.get())
                    #if os(iOS)
                    importedDocument = document
                    #endif
                    openAttachments([document])
                } catch let error as CocoaError where error.code == .userCancelled {
                    // The picker was dismissed without selecting a file.
                } catch {
                    documentError = true
                }
            }
            .alert("Could not open the file", isPresented: $documentError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Choose a local file no larger than 20 MB.")
            }
    }

    @ViewBuilder
    private var content: some View {
        #if os(iOS)
        TabView(selection: $section) {
            NavigationStack { home }
                .tabItem { Label("Home", systemImage: "house") }.tag(MailSection.home)
            conversationSplit
                .tabItem { Label("Chats", systemImage: "bubble.left") }.tag(MailSection.chats)
            NavigationStack { more }
                .tabItem { Label("More", systemImage: "square.grid.2x2") }.tag(MailSection.more)
        }
        .tint(.primary)
        #else
        macWorkspace
        #endif
    }

    #if os(macOS)
    @ViewBuilder
    private func quickSheetContent(_ item: MacQuickSheet) -> some View {
        switch item {
        case .directChat, .groupChat:
            MacChatCreationSheet(demo: demo, isGroup: item == .groupChat) { chat in
                quickSheet = nil
                revealCreatedChat(chat)
            }
        case .bot:
            MailBotEditor(demo: demo)
        case .mailbox:
            MacMailboxSetupSheet { _ in demo.refreshMailboxes() }
        }
    }

    // Keep the approved sidebar and workspace geometry independent of AppKit's
    // sidebar material and split-view toolbar. The window controls remain native.
    private var macWorkspace: some View {
        GeometryReader { viewport in
            HStack(spacing: 6) {
                macSidebar
                    .frame(width: min(318, max(246, viewport.size.width * 318 / 1236)))
                    .padding(.leading, 8)
                    .padding(.vertical, 8)
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .sheet(isPresented: $showingSettings) {
                MacSettingsSheet(
                    appearance: $appearance,
                    replyAlerts: $replyAlerts,
                    demo: demo,
                    viewport: viewport.size
                )
            }
        }
        .frame(minWidth: 820, minHeight: 480)
        .background(backdrop)
        .ignoresSafeArea(.container, edges: .top)
    }

    private func macChatDetailsButton(_ conversation: Conversation) -> some View {
        Button {
            let wasOpen = chatDetailsOwner == conversation.id
            clearAttachments()
            if !wasOpen { chatDetailsOwner = conversation.id }
        } label: {
            MailActionIcon(symbol: chatDetailsOwner == conversation.id ? "info.circle.fill" : "info.circle")
        }
        .modifier(MailGlassActions())
        .accessibilityLabel("Chat details")
        .accessibilityAddTraits(chatDetailsOwner == conversation.id ? .isSelected : [])
        .help("Chat details")
        .accessibilityIdentifier("mac-chat-details")
    }

    private var macSidebar: some View {
        VStack(spacing: 0) {
            macListHeader
            chatResults
            Button { showingSettings = true } label: {
                Label("Settings", systemImage: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("mac-open-settings")
        }
        .background {
            let shape = RoundedRectangle(cornerRadius: 23)
            shape.fill(LinearGradient(colors: transparency.isReduced ? [chrome, chrome] : [chrome.opacity(0.68), chrome.opacity(0.20)],
                                      startPoint: .top, endPoint: .bottom))
                .overlay {
                    shape.strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.15 : 0.075), lineWidth: 0.7)
                }
        }
    }
    #else
    private var conversationSplit: some View {
        NavigationSplitView(preferredCompactColumn: $compactColumn) {
            VStack(spacing: 0) {
                HStack {
                    Text("Chats").font(.largeTitle.weight(.bold))
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                if showingSearch {
                    chatSearch
                        .onAppear { searchFocused = true }
                        .padding(10)
                        .modifier(MailGlass(radius: 16))
                        .padding(.horizontal, 18)
                        .padding(.top, 6)
                }
                chatFilters
                chatResults
            }
            .background(backdrop)
            .toolbar {
                MailToolbarGroup(placement: .topBarLeading) { filterMenu }
                MailToolbarGroup(placement: .topBarTrailing, grouped: true) {
                    Button {
                        showingSearch.toggle()
                        if showingSearch { searchFocused = true } else { search = "" }
                    } label: {
                        MailActionIcon(symbol: "magnifyingglass")
                    }
                    .accessibilityIdentifier("toggle-chat-search")
                    .accessibilityLabel("Search chats")
                    newChatButton()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationSplitViewColumnWidth(min: 245, ideal: 300, max: 365)
        } detail: {
            detail
        }
        .tint(.primary)
    }
    #endif

    @ViewBuilder
    private var detail: some View {
        #if os(iOS)
        if section == .home {
            home
        } else if section == .more {
            more
        } else {
            conversationDetail
        }
        #else
        if selection == nil {
            home
        } else {
            conversationDetail
        }
        #endif
    }

    @ViewBuilder
    private var conversationDetail: some View {
        if let conversation = demo.conversations.first(where: { $0.id == selection }) {
            chatWithAttachmentPreview(conversation)
                .modifier(ChatWindowTitle(title: conversation.title))
                #if os(iOS)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        conversationHeading(conversation, size: 34)
                    }
                    MailToolbarGroup(placement: .topBarTrailing, grouped: true) {
                        conversationSearchButton
                        chatActions(conversation)
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.hidden, for: .tabBar)
                #endif
        } else {
            ContentUnavailableView("Choose a conversation", systemImage: "bubble.left.and.bubble.right")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(canvas)
        }
    }

    private func open(_ conversation: Conversation) {
        #if os(iOS)
        section = .chats
        #endif
        #if os(macOS)
        if selection != conversation.id { clearAttachments() }
        #endif
        selection = conversation.id
        compactColumn = .detail
    }

    private var conversationSearchButton: some View {
        Button {
            #if os(iOS)
            selection = nil
            compactColumn = .sidebar
            showingSearch = true
            #endif
            searchFocused = true
        } label: {
            MailActionIcon(symbol: "magnifyingglass")
        }
        #if os(macOS)
        .help("Search chats")
        #endif
        .accessibilityLabel("Search chats")
        .accessibilityIdentifier("conversation-search")
    }

    private var inboxShortcut: some View {
        Button {
            #if os(iOS)
            section = .chats
            #endif
            compactColumn = .sidebar
            selection = nil
            search = ""
            showingSearch = false
            filter = .all
        } label: {
            MailActionIcon(symbol: "line.3.horizontal.decrease")
                .overlay(alignment: .topTrailing) {
                    if replyAlerts, !unreadConversations.isEmpty {
                        Circle().fill(MailStyle.accent).frame(width: 7, height: 7).offset(x: -8, y: 7)
                    }
                }
        }
        .accessibilityLabel("Chat list")
    }

    private func newChatButton() -> some View {
        #if os(macOS)
        Menu {
            Button("New chat", systemImage: "square.and.pencil") { quickSheet = .directChat }
                .disabled(!demo.ready || demo.busy || demo.bots.isEmpty)
            Button("Start group chat", systemImage: "person.2") { quickSheet = .groupChat }
                .disabled(!demo.ready || demo.busy || demo.bots.count < 2)
            Divider()
            Button("Add Bot", systemImage: "face.smiling") { quickSheet = .bot }
                .disabled(!demo.ready || demo.busy)
            Button("Add mailbox", systemImage: "envelope.badge") { quickSheet = .mailbox }
        } label: {
            MailActionIcon(symbol: "plus")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .modifier(MailGlassActions())
        .help("Create")
        .accessibilityLabel("Create")
        .accessibilityIdentifier("mac-create-menu")
        #else
        Button {
            beginNewChat()
        } label: {
            MailActionIcon(symbol: "plus")
        }
        .accessibilityLabel("New chat")
        .accessibilityIdentifier("new-chat")
        .disabled(!demo.ready || demo.busy)
        #endif
    }

    #if os(iOS)
    private func beginNewChat() {
        chosenBots = []
        chatTitle = ""
        showingNewChat = true
    }
    #endif

    private var homeHeroSpacing: CGFloat {
        #if os(macOS)
        12
        #else
        8
        #endif
    }

    private var homeBadgeSize: CGFloat {
        #if os(macOS)
        46
        #else
        52
        #endif
    }

    private var homeHeroFont: Font {
        #if os(macOS)
        .system(size: 27, weight: .bold)
        #else
        .title2.weight(.bold)
        #endif
    }

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: homeHeroSpacing) {
                    MailBotBadge(names: demo.bots.map(\.name), size: homeBadgeSize)
                    Text("What’s on your list?")
                        .font(homeHeroFont)
                        .accessibilityIdentifier("mail-home-title")
                    Text("Demo chats stay on this device.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                #if os(macOS)
                .padding(.top, 146)
                .padding(.bottom, 36)
                #else
                .padding(.top, 50)
                .padding(.bottom, 49)
                #endif

                if let latest = demo.latestReplyConversation {
                    Button {
                        open(unreadConversations.first ?? latest)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "envelope")
                                .foregroundStyle(MailStyle.accent)
                                .frame(width: 40, height: 40)
                                .background(MailStyle.accent.opacity(0.10), in: Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                let count = unreadConversations.reduce(0) { $0 + unreadReplies(in: $1).count }
                                Text(count == 0 ? "Replies" : "\(count) new \(count == 1 ? "reply" : "replies")").font(.headline)
                                Text(verbatim: unreadConversations.isEmpty ? latest.title :
                                     unreadConversations.map(\.title).joined(separator: " and ")).font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .background(chrome, in: RoundedRectangle(cornerRadius: 20))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home-replies")
                }
                sectionLabel("Pick up where you left off")
                    #if os(macOS)
                    .padding(.top, 45)
                    .padding(.bottom, 14)
                    #else
                    .padding(.top, 61)
                    .padding(.bottom, 8)
                    #endif
                if !demo.ready, let error = demo.error {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(error)
                        Button("Try again") { Task { await demo.load() } }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                    }
                } else if demo.ready, let conversation = resumeChat {
                    Button { open(conversation) } label: {
                        conversationRow(conversation, home: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .background(chrome, in: RoundedRectangle(cornerRadius: 16))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home-resume")
                }
            }
            #if os(macOS)
            .frame(maxWidth: 460)
            #endif
            .padding(20)
            .frame(maxWidth: 550)
            .frame(maxWidth: .infinity)
        }
        .background(backdrop)
        #if os(iOS)
        .toolbar {
            MailToolbarGroup(placement: .topBarLeading) { inboxShortcut }
            MailToolbarGroup(placement: .topBarTrailing) {
                Button { openManagement(.settings) } label: { MailActionIcon(symbol: "slider.horizontal.3") }
                    .accessibilityLabel("Settings")
            }
        }
        #endif
    }

    #if os(iOS)
    private var more: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Manage").font(.largeTitle.weight(.bold))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8),
                                         count: dynamicTypeSize.isAccessibilitySize ? 1 : 2),
                          spacing: 12) {
                    ForEach(MailManagement.tiles) { item in
                        Button { openManagement(item) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.headline)
                                Text(item.subtitle).font(.caption2).foregroundStyle(.secondary)
                                Image(systemName: item.symbol)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(item.tint)
                                    .frame(width: 35, height: 35)
                                    .background(item.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 11))
                                    .padding(.top, 6)
                            }
                            .frame(maxWidth: .infinity, minHeight: 94, alignment: .leading)
                            .padding(13)
                            .background(chrome, in: RoundedRectangle(cornerRadius: 23))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("more-\(item.rawValue)")
                    }
                }
                settingsCard
                    .padding(.top, 28)
            }
            .padding(18)
            .frame(maxWidth: 550)
            .frame(maxWidth: .infinity)
        }
        .background(backdrop)
        #if os(iOS)
        .navigationTitle("More")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            MailToolbarGroup(placement: .topBarLeading) { inboxShortcut }
            MailToolbarGroup(placement: .topBarTrailing) {
                Button { openManagement(.settings) } label: { MailActionIcon(symbol: "slider.horizontal.3") }
                    .accessibilityLabel("Settings")
                    .accessibilityIdentifier("more-settings")
            }
        }
        #endif
    }

    private var settingsCard: some View {
        VStack(spacing: 0) {
            settingsRow(.appearance, value: appearance.rawValue)
            Divider().padding(.leading, 44)
            settingsRow(.language, value: "English")
        }
        .background(chrome, in: RoundedRectangle(cornerRadius: 22))
    }

    private func settingsRow(_ item: MailManagement, value: String) -> some View {
        Button { openManagement(item) } label: {
            HStack(spacing: 12) {
                Image(systemName: item.symbol).frame(width: 18)
                Text(item.title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(value).font(.caption).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14).frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func openManagement(_ item: MailManagement) {
        management = item
    }

    private func managementDetail(_ item: MailManagement) -> some View {
        MailManagementSheet(
            item: item, demo: demo, appearance: $appearance, replyAlerts: $replyAlerts,
            attachments: { managementAttachmentDetail },
            onDone: { management = nil }
        )
    }

    private var managementAttachmentDetail: some View {
        var entries = demo.conversations.flatMap { chat in
            attachments(in: chat).map { NativeAttachmentLibrary.Entry(document: $0, source: chat.title) }
        }
        if let importedDocument {
            entries.insert(.init(document: importedDocument, source: "Local preview"), at: 0)
        }
        return NativeAttachmentLibrary(documents: entries)
    }
    #endif

    private func openAttachments(_ documents: [NativeAttachment]) {
        guard !documents.isEmpty else { return }
        #if os(macOS)
        chatDetailsOwner = nil
        previewDocuments = documents
        selectedAttachmentID = documents.count == 1 ? documents.first?.id : nil
        #else
        attachmentPresentation = AttachmentPresentation(documents: documents)
        #endif
    }

    #if os(macOS)
    private func clearAttachments() {
        previewDocuments = []
        selectedAttachmentID = nil
        chatDetailsOwner = nil
    }

    private var attachmentPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if previewDocuments.count > 1 && selectedAttachmentID != nil {
                    Button { selectedAttachmentID = nil } label: {
                        MailActionIcon(symbol: "chevron.left", size: 32)
                    }
                    .accessibilityLabel("Back to attachments")
                    .accessibilityIdentifier("attachment-back")
                }
                Text("Attachments").font(.headline)
                Spacer()
                Button(action: clearAttachments) { MailActionIcon(symbol: "xmark", size: 32) }
                    .accessibilityLabel("Close attachments")
                    .accessibilityIdentifier("attachment-close")
            }
            .buttonStyle(MailInlineActionStyle())
            .padding(12)
            Divider()
            if previewDocuments.count > 1 && selectedAttachmentID != nil {
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        ForEach(previewDocuments) { document in
                            Button { selectedAttachmentID = document.id } label: {
                                Text(verbatim: document.name)
                                    .lineLimit(1)
                                    .padding(.horizontal, 8).padding(.vertical, 6)
                                    .background(selectedAttachmentID == document.id ? outgoing : .clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selectedAttachmentID == document.id ? .isSelected : [])
                            .accessibilityIdentifier("attachment-tab-\(document.id)")
                        }
                    }
                    .padding(8)
                }
                .scrollIndicators(.hidden)
                Divider()
            }
            if let document = previewDocuments.first(where: { $0.id == selectedAttachmentID }) {
                NativeAttachmentPreview(document: document).id(document.id)
            } else {
                List(previewDocuments) { document in
                    Button { selectedAttachmentID = document.id } label: {
                        NativeAttachmentRow(document: document)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("attachment-item-\(document.id)")
                }
                .scrollContentBackground(.hidden)
            }
        }
        .background(chrome)
    }
    #endif

    #if os(iOS)
    private var canCreateChat: Bool {
        !chosenBots.isEmpty && demo.ready && !demo.busy
    }

    private func completeNewChat() {
        guard canCreateChat,
              let conversation = demo.createConversation(title: chatTitle, botIDs: chosenBots)
        else { return }
        showingNewChat = false
        revealCreatedChat(conversation)
    }

    private var newChat: some View {
        NavigationStack {
            Form {
                Section("Chat name") {
                    TextField("Optional", text: $chatTitle)
                        .accessibilityIdentifier("new-chat-name")
                        .listRowBackground(Rectangle().fill(MailSurface.chrome))
                }
                Section {
                    ForEach(demo.bots, id: \.id) { bot in
                        let selected = chosenBots.contains(bot.id)
                        Button {
                            if selected { chosenBots.remove(bot.id) }
                            else { chosenBots.insert(bot.id) }
                        } label: {
                            HStack(spacing: 10) {
                                MailBotBadge(names: [bot.name], size: 26)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(verbatim: bot.name)
                                    Text(verbatim: bot.address).font(.caption).foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected ? MailStyle.accent : Color.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("new-chat-bot-\(bot.name)")
                        .listRowBackground(Rectangle().fill(MailSurface.chrome))
                    }
                } header: {
                    Text("Choose bots")
                } footer: {
                    Text(chosenBots.count > 1
                         ? "Group chat with \(chosenBots.count) Bots. Each delivery is private."
                         : "Select one Bot for a direct chat or two or more for a group.")
                        .accessibilityIdentifier("new-chat-summary")
                }
                if let error = demo.error {
                    Text(error).foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("New chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showingNewChat = false }
                        .accessibilityIdentifier("cancel-chat")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create", action: completeNewChat)
                        .buttonStyle(.borderedProminent)
                        .tint(MailStyle.accent)
                        .disabled(!canCreateChat)
                        .accessibilityIdentifier("create-chat")
                }
            }
        }
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.fraction(0.90), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground {
            let surface = Rectangle().fill(MailSurface.canvas)
            if transparency.isReduced {
                surface
            } else {
                Rectangle().fill(.thickMaterial).overlay(surface.opacity(0.72))
            }
        }
    }
    #endif

    private var chatSearch: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(colorScheme == .dark ? Color(white: 0.82) : Color(white: 0.35))
            #if os(macOS)
            let placeholder = "Search chats"
            #else
            let placeholder = "Search chats"
            #endif
            TextField(placeholder, text: $search)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                #endif
                .focused($searchFocused)
                .accessibilityIdentifier("chat-search")
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        #if os(iOS)
                        .frame(width: 44, height: 44)
                        #else
                        .frame(width: 30, height: 30)
                        #endif
                        .contentShape(Rectangle())
                }
                .buttonStyle(MailInlineActionStyle())
                .accessibilityLabel("Clear search")
            }
        }
    }

    #if os(macOS)
    private var macListHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("BotMails").font(.system(size: 19, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                newChatButton()
            }
            .padding(.horizontal, 13)
            .padding(.bottom, 11)
            HStack {
                chatSearch
                if filter == .all && search.isEmpty && !searchFocused {
                    Text("⌘ K").font(.caption).foregroundStyle(.secondary)
                }
                filterMenu
                Button("Focus search") { searchFocused = true }
                    .keyboardShortcut("k", modifiers: .command)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 13)
            .frame(height: 41)
            .modifier(MailGlass(radius: 21))
            .padding(.horizontal, 9)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mac-chat-search-surface")
            .contextMenu {
                Button(filter == .groups ? "Show all chats" : "Show groups only") {
                    filter = filter == .groups ? .all : .groups
                }
            }
        }
        .padding(.top, 41)
        .padding(.bottom, 18)
    }
    #endif

    private var filterMenu: some View {
        Menu {
            Picker("Filter chats", selection: $filter) {
                ForEach(ChatFilter.allCases, id: \.self) { option in
                    Label(option.rawValue, systemImage: option.symbol).tag(option)
                }
            }
        } label: {
            Image(systemName: filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                .font(.system(size: MailStyle.actionSize == 44 ? 19 : 16, weight: .medium))
                .overlay(alignment: .topTrailing) {
                    #if os(iOS)
                    if replyAlerts, !unreadConversations.isEmpty, filter == .all {
                        Circle().fill(MailStyle.accent).frame(width: 6, height: 6).offset(x: 3, y: -2)
                    }
                    #endif
                }
                #if os(macOS)
                .frame(width: 32, height: 32).contentShape(Rectangle())
                #else
                .frame(width: 44, height: 44).contentShape(Rectangle())
                #endif
        }
        #if os(macOS)
        .menuStyle(.button)
        .buttonStyle(MailInlineActionStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Filter chats")
        #endif
        .accessibilityLabel("Filter chats")
        .accessibilityValue(filter.rawValue)
        .accessibilityIdentifier("chat-filter-menu")
    }

    private var chatFilters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                filterButton(.all)
                filterButton(.groups)
                if filter == .unread || filter == .drafts { filterButton(filter) }
            }
            .padding(.horizontal, 19)
        }
        .scrollIndicators(.hidden)
    }

    private func filterButton(_ option: ChatFilter) -> some View {
        let active = filter == option
        return Button { filter = option } label: {
            Text(option.rawValue)
                .font(.subheadline.weight(active ? .semibold : .regular))
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(active ? outgoing : chrome, in: Capsule())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(MailInlineActionStyle())
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("chat-filter-\(option.rawValue.lowercased())")
    }

    private var chatResults: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            if filter != .all {
                Button { filter = .all } label: {
                    Label(filter.rawValue, systemImage: "xmark.circle.fill")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .frame(minHeight: 30)
                        .background(outgoing, in: Capsule())
                }
                .buttonStyle(MailInlineActionStyle())
                .accessibilityLabel("Show all chats")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.bottom, 10)
            }
            #endif
            conversationList
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if !demo.ready {
                        if let error = demo.error {
                            ContentUnavailableView {
                                Label("Chats unavailable", systemImage: "exclamationmark.triangle")
                            } description: { Text(error) } actions: {
                                Button("Try again") { Task { await demo.load() } }
                            }
                        } else {
                            ProgressView("Loading chats")
                        }
                    } else if conversations.isEmpty {
                        ContentUnavailableView {
                            Label(search.isEmpty ? filter.emptyTitle : "No matching chats", systemImage: filter.symbol)
                        } description: {
                            if !search.isEmpty { Text("Search by chat name, Bot name or Bot email.") }
                        } actions: {
                            if !search.isEmpty || filter != .all {
                                Button("Show all chats") { search = ""; filter = .all }
                                    .buttonStyle(.bordered)
                                    .controlSize(.large)
                                    .accessibilityIdentifier("reset-chat-filters")
                            }
                        }
                    }
                }
        }
    }

    @ViewBuilder
    private var conversationList: some View {
        let visible = demo.ready ? conversations : []
        let pins = pinned
        let favorites = visible.filter { pins.contains($0.id) }
        let recent = visible.filter { !pins.contains($0.id) }
        #if os(iOS)
        List(selection: $selection) {
            if !favorites.isEmpty {
                Section { ForEach(favorites) { conversation in mobileChatRow(conversation, isPinned: true) } }
                header: { sectionLabel("Pinned") }
            }
            if !recent.isEmpty {
                Section { ForEach(recent) { conversation in mobileChatRow(conversation, isPinned: false) } }
                header: { sectionLabel("Recent") }
            }
        }
        .listStyle(.plain)
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden)
        .modifier(MailDisclosureVisibility())
        #else
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if !favorites.isEmpty {
                    sectionLabel("Pinned").padding(.horizontal, 9).padding(.bottom, 3)
                    ForEach(favorites) { conversation in listButton(conversation, isPinned: true) }
                }
                if !recent.isEmpty {
                    sectionLabel("Recent").padding(.horizontal, 9).padding(.top, 24).padding(.bottom, 3)
                    ForEach(recent) { conversation in listButton(conversation, isPinned: false) }
                }
            }
            .padding(.horizontal, 7)
            .padding(.bottom, 10)
        }
        .scrollIndicators(.hidden)
        #endif
    }

    #if os(iOS)
    private func mobileChatRow(_ conversation: Conversation, isPinned: Bool) -> some View {
        NavigationLink(value: conversation.id) {
            conversationRow(conversation)
                .padding(.horizontal, 9)
                .background(isPinned ? outgoing : .clear, in: RoundedRectangle(cornerRadius: 16))
        }
        .accessibilityIdentifier("conversation-\(conversation.title)")
        .listRowInsets(EdgeInsets(top: 2, leading: 18, bottom: 2, trailing: 18))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .contextMenu {
            Button(isPinned ? "Unpin" : "Pin", systemImage: isPinned ? "pin.slash" : "pin") {
                togglePin(conversation.id)
            }
        }
    }
    #endif

    private func sectionLabel(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.caption2.weight(.bold)).tracking(1.3).textCase(.uppercase)
            .foregroundStyle(.secondary)
    }

    private func listButton(_ conversation: Conversation, isPinned: Bool) -> some View {
        Group {
            #if os(iOS)
            NavigationLink(value: conversation.id) {
                conversationRow(conversation)
            }
            #else
            Button { open(conversation) } label: {
                conversationRow(conversation)
            }
            #endif
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 9)
        .background(selection == conversation.id ? outgoing : .clear,
                    in: RoundedRectangle(cornerRadius: 16))
        .accessibilityAddTraits(selection == conversation.id ? .isSelected : [])
        .accessibilityIdentifier("conversation-\(conversation.title)")
        .contextMenu {
            Button(isPinned ? "Unpin" : "Pin", systemImage: isPinned ? "pin.slash" : "pin") {
                togglePin(conversation.id)
            }
        }
    }

    private func conversationRow(_ chat: Conversation, home: Bool = false) -> some View {
        let unread = replyAlerts && !unreadReplies(in: chat).isEmpty
        let draft = demo.drafts[chat.id]
        let hasDraft = draft?.canSend == true
        let text = hasDraft ? "Draft: \(draft?.body ?? "")" : preview(for: chat)
        #if os(macOS)
        let avatar: CGFloat = home ? 36 : 32
        let titleFont: Font = .system(size: 14, weight: .semibold)
        let previewFont: Font = .system(size: 12)
        #else
        let avatar: CGFloat = 36
        let titleFont: Font = .subheadline.weight(.semibold)
        let previewFont: Font = .footnote
        #endif
        return HStack(spacing: 10) {
            MailBotBadge(names: chat.bots.map(\.name), size: avatar)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: chat.title)
                    .font(titleFont)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                Text(verbatim: text)
                    .font(previewFont.weight(hasDraft ? .medium : .regular))
                    .foregroundStyle(hasDraft ? .primary : .secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
            }
            Spacer(minLength: 0)
            if home {
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .trailing, spacing: 7) {
                    if !dynamicTypeSize.isAccessibilitySize, let date = demo.lastActivity(in: chat.id) {
                        Text(verbatim: activityTime(date))
                            .font(.caption2).foregroundStyle(.secondary)
                            .lineLimit(1).fixedSize()
                    }
                    if unread {
                        Circle().fill(MailStyle.accent).frame(width: 7, height: 7)
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: chat.title))
        .accessibilityValue(Text(verbatim: (unread ? "Unread replies. " : "") + text))
    }

    private func activityTime(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if calendar.isDate(date, equalTo: Date(), toGranularity: .weekOfYear) {
            return date.formatted(.dateTime.weekday(.abbreviated))
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    private func preview(for conversation: Conversation) -> String {
        switch demo.timeline(in: conversation.id).last {
        case .workRequest(let task):
            return task.title
        case .workReply(let task):
            return task.response.isEmpty ? task.title : task.response
        case .receipt(let item):
            return item.answer
        case .reply(let entry, _):
            let bot = demo.history.deliveries[entry.deliveryID]?.bot ?? "Bot"
            return conversation.bots.count == 1 ? entry.reply.body : "\(bot): \(entry.reply.body)"
        case .message(let message):
            return "You: \(message.body)"
        case nil:
            if conversation.bots.count == 1 && conversation.bots.first?.name == conversation.title {
                return "No messages yet"
            }
            return conversation.bots.map(\.name).joined(separator: ", ")
        }
    }

    @ViewBuilder
    private func chatWithAttachmentPreview(_ conversation: Conversation) -> some View {
        #if os(macOS)
        HStack(spacing: 0) {
            chat(conversation)
                .frame(minWidth: 310)
            if chatDetailsOwner == conversation.id {
                Divider()
                chatDetails(conversation)
            } else if !previewDocuments.isEmpty {
                Divider()
                attachmentPanel
                    .frame(minWidth: 220, idealWidth: 300, maxWidth: 330)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("attachment-rail")
            }
        }
        .onChange(of: conversation.id) { _, _ in clearAttachments() }
        #else
        chat(conversation)
        #endif
    }

    #if os(macOS)
    private func chatDetails(_ conversation: Conversation) -> some View {
        let documents = attachments(in: conversation)
        let active = documents.first { $0.id == selectedAttachmentID }
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                if active != nil {
                    Button { selectedAttachmentID = nil } label: {
                        MailActionIcon(symbol: "chevron.left", size: 32)
                    }
                    .accessibilityLabel("Back to chat details")
                    .accessibilityIdentifier("mac-chat-details-back")
                }
                Text(active == nil ? "Chat details" : "Attachments").font(.headline)
                Spacer()
                Button(action: clearAttachments) { MailActionIcon(symbol: "xmark", size: 32) }
                    .accessibilityLabel("Close chat details")
                    .accessibilityIdentifier("mac-chat-details-close")
            }
            .buttonStyle(MailInlineActionStyle())
            .padding(12)
            Divider()
            if let active {
                NativeAttachmentPreview(document: active).id(active.id)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: conversation.title).font(.headline)
                        Text(verbatim: conversation.bots.map(\.name).joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 12)
                        HStack {
                            Text("Attachments").font(.headline)
                            Spacer()
                            Text(documents.count.formatted()).foregroundStyle(.secondary)
                        }
                        .padding(.bottom, 6)
                        if documents.isEmpty {
                            Text("No attachments in this chat.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(documents) { document in
                                Button { selectedAttachmentID = document.id } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: document.symbol)
                                            .foregroundStyle(.secondary)
                                            .frame(width: 14)
                                            .accessibilityHidden(true)
                                        Text(verbatim: document.name)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer(minLength: 2)
                                        Text(verbatim: document.sizeLabel)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .fixedSize()
                                    }
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 5)
                                    .frame(height: 32)
                                    .background(chrome, in: RoundedRectangle(cornerRadius: 9))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(verbatim: document.name))
                                .accessibilityValue(Text(verbatim: document.sizeLabel))
                                .accessibilityIdentifier("mac-chat-file-\(document.id)")
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
                .accessibilityIdentifier("mac-chat-attachments")
            }
        }
        .background(canvas)
        .frame(minWidth: active == nil ? 240 : 220,
               idealWidth: active == nil ? 240 : 300,
               maxWidth: active == nil ? 240 : 330)
    }

    #endif

    private func attachments(in conversation: Conversation) -> [NativeAttachment] {
        var seen: Set<String> = []
        return demo.timeline(in: conversation.id).flatMap { event -> [NativeAttachment] in
            switch event {
            case .reply(let reply, let message): fixtureAttachments(message, reply: reply)
            case .receipt(let receipt): savedAttachments(receipt.attachments ?? [], owner: receipt.id)
            case .workReply(let task): savedAttachments(task.attachments, owner: task.id)
            case .message, .workRequest: []
            }
        }.filter { seen.insert($0.id).inserted }
    }

    private func savedAttachments(_ files: [SavedAttachment], owner: UUID) -> [NativeAttachment] {
        guard let folder = demo.receipts.attachmentDirectories[owner] else { return [] }
        return files.map { NativeAttachment(saved: $0, directory: folder) }
    }

    private func chat(_ conversation: Conversation) -> some View {
        let events = demo.timeline(in: conversation.id)
        let hasReceipts = demo.receipts.byChat[conversation.id] != nil
        return VStack(spacing: 0) {
            #if os(macOS)
            GeometryReader { geometry in
                let narrow = geometry.size.width < 500
                HStack(spacing: narrow ? 4 : 12) {
                    conversationHeading(conversation, size: narrow ? 0 : 42)
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        macChatDetailsButton(conversation)
                        HStack(spacing: 0) {
                            conversationSearchButton
                            chatActions(conversation)
                        }
                        .modifier(MailGlassActions(grouped: true))
                    }
                    .fixedSize()
                }
                .padding(.leading, narrow ? 14 : 35)
                .padding(.trailing, narrow ? 12 : 22)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(height: 83)
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)
                .padding(.leading, 31)
                .padding(.trailing, 24)
            #endif
            if let error = demo.error {
                Text(error).font(.caption).foregroundStyle(.secondary)
                    .padding(8)
            }
            if demo.receipts.readFailed && (!conversation.supportsDemoDelivery || hasReceipts) {
                Label("Some saved receipts couldn’t be loaded.", systemImage: "exclamationmark.circle")
                    .font(.callout).padding(8)
                    .accessibilityIdentifier("receipt-load-error")
            }
            ChatTimeline(
                events: events,
                previousCodes: demo.receipts.previousCodes,
                participants: conversation.bots.map(\.name).joined(separator: " · "),
                supportsDemoDelivery: conversation.supportsDemoDelivery,
                canRead: isReadingChat,
                onRead: markRead,
                message: sentBubble,
                reply: { entry, parent in
                    replyBubble(entry)
                    ForEach(entry.reply.attachments ?? []) { file in
                        downloadButton(file, entry: entry, chatID: parent.conversationID)
                    }
                    let files = fixtureAttachments(parent, reply: entry)
                    if !files.isEmpty { attachmentCard(files) }
                },
                files: { owner, attachments in
                    let files = savedAttachments(attachments, owner: owner)
                    if !files.isEmpty { attachmentCard(files, owner: owner) }
                }
            )
            .id(conversation.id)
            if let error = demo.draftError {
                HStack {
                    Text(error).font(.caption)
                    Button("Try again") { demo.flushDrafts() }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }
                .padding(8)
            }
            if demo.canEmail(conversation) {
                HStack {
                    if demo.busy { ProgressView() }
                    Label("Gmail · Real email", systemImage: "envelope")
                    Spacer()
                    refreshEmailButton(conversation)
                }
                .font(.footnote)
                .padding(.horizontal, 16)
            } else if !conversation.supportsDemoDelivery {
                Label(hasReceipts ? "Receipts are read-only. New messages stay in drafts." :
                      "Draft only. Email requires an eligible iPhone chat with Google mailboxes and real Bot addresses.", systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20)
                    .accessibilityIdentifier("chat-draft-only")
            }
            composer(conversation)
                .frame(maxWidth: .infinity)
        }
        #if os(iOS)
        .background(backdrop)
        #endif
    }

    private var isReadingChat: Bool {
        guard scenePhase == .active, !showingDocumentPicker else { return false }
        #if os(iOS)
        return section == .chats && !showingNewChat && management == nil &&
            attachmentPresentation == nil && inspectedChat == nil
        #else
        return !showingSettings && quickSheet == nil
        #endif
    }

    private func conversationHeading(_ conversation: Conversation, size: CGFloat) -> some View {
        let names = conversation.bots.map(\.name).joined(separator: " · ")
        return HStack(spacing: 9) {
            if size > 0 && !dynamicTypeSize.isAccessibilitySize {
                MailBotBadge(names: conversation.bots.map(\.name), size: size)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: conversation.title)
                    #if os(macOS)
                    .font(.system(size: size == 0 ? 16 : 21, weight: .bold))
                    #else
                    .font(.headline.weight(.bold))
                    #endif
                    .lineLimit(1)
                    .accessibilityLabel(Text(verbatim: conversation.title))
                    .accessibilityIdentifier("mac-conversation-header")
                HStack(spacing: 5) {
                    Group {
                        if conversation.supportsDemoDelivery {
                            Text("Local demo")
                                .accessibilityHint("Messages stay on this device. No email is sent.")
                                .accessibilityIdentifier("chat-local-demo")
                        } else if demo.canEmail(conversation) {
                            Text("Gmail")
                        } else if demo.receipts.byChat[conversation.id] != nil {
                            Text("Gmail receipts")
                                .accessibilityHint("Saved replies are read-only.")
                                .accessibilityIdentifier("chat-gmail-receipts")
                        } else {
                            Text("Draft only")
                                .accessibilityIdentifier("chat-draft-status")
                        }
                    }
                    .fontWeight(.medium)
                    .layoutPriority(1)
                    ViewThatFits(in: .horizontal) {
                        Text(verbatim: "· \(names)").fixedSize()
                        Text("· \(conversation.bots.count) \(conversation.bots.count == 1 ? "Bot" : "Bots")").fixedSize()
                        EmptyView()
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: names))
                    .accessibilityIdentifier("conversation-participants")
                }
                #if os(macOS)
                .font(.system(size: 13))
                #else
                .font(.caption2)
                #endif
                .foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private func chatActions(_ conversation: Conversation) -> some View {
        Menu {
            #if os(iOS)
            Button("Chat details", systemImage: "info.circle") { inspectedChat = conversation }
                .accessibilityIdentifier("chat-details")
            #endif
            if conversation.supportsDemoDelivery { syncButton }
            if demo.history.deliveries.values.contains(where: {
                $0.conversationID == conversation.id && !SendingMailboxes.demo.contains($0.sender)
            }) { refreshEmailButton(conversation) }
            if !conversation.supportsDemoDelivery || demo.receipts.byChat[conversation.id] != nil {
                Button("Reload saved receipts", systemImage: "arrow.clockwise") {
                    Task { await demo.reloadReceipts() }
                }
                .accessibilityIdentifier("reload-receipts")
                .disabled(!demo.ready)
            }
            let isPinned = pinned.contains(conversation.id)
            Button(isPinned ? "Unpin" : "Pin", systemImage: isPinned ? "pin.slash" : "pin") {
                togglePin(conversation.id)
            }
        } label: {
            MailActionIcon(symbol: "ellipsis")
        }
        #if os(macOS)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .help("Conversation options")
        #endif
        .accessibilityLabel("Conversation options")
        .accessibilityIdentifier("conversation-actions")
    }

    private func fixtureAttachments(_ message: ThreadState.Message, reply: ThreadState.ArchivedReply) -> [NativeAttachment] {
        guard SendingMailboxes.demo.contains(reply.reply.mailbox),
              demo.history.deliveries[reply.deliveryID]?.bot == "Reader",
              message.id == demo.history.events[message.conversationID]?.first?.id else { return [] }
        if message.conversationID == demo.conversations.first?.id, message.body == DemoSession.releaseTask {
            return [.releaseNotes]
        }
        if message.conversationID == demo.conversations.dropFirst().first?.id, message.body == DemoSession.researchTask {
            return NativeAttachment.releaseBundle
        }
        return []
    }

    private func attachmentCard(_ documents: [NativeAttachment], owner: UUID? = nil) -> some View {
        #if os(macOS)
        let width: CGFloat = 286
        let height: CGFloat = 36
        let indent: CGFloat = 65
        #else
        let width: CGFloat = 272
        let height: CGFloat = 44
        let indent: CGFloat = 44
        #endif
        return HStack {
            Button { openAttachments(documents) } label: {
                HStack(spacing: 7) {
                    if documents.count == 1, let document = documents.first {
                        NativeAttachmentRow(document: document)
                    } else {
                        Label("\(documents.count) attachments", systemImage: "paperclip")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: width, minHeight: height)
                .background(chrome, in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(owner.map { "receipt-attachment-\($0.uuidString)" }
                ?? (documents.count == 1 ? "release-attachment" : "attachment-bundle"))
            Spacer(minLength: 8)
        }
        .padding(.leading, indent)
    }

    private func refreshEmailButton(_ chat: Conversation) -> some View {
        Button {
            Task { await demo.refreshEmail(in: chat.id) }
        } label: {
            Label("Refresh replies", systemImage: "arrow.clockwise").frame(minHeight: 44)
        }
        .disabled(demo.busy)
        .accessibilityIdentifier("refresh-gmail")
    }

    private func downloadButton(_ file: ReplyAttachment, entry: ThreadState.ArchivedReply, chatID: UUID) -> some View {
        Button {
            Task {
                guard let bytes = await demo.download(file.id, from: entry.id, in: chatID),
                      selection == chatID, isReadingChat else { return }
                openAttachments([NativeAttachment(downloaded: file, bytes: bytes)])
            }
        } label: {
            Label { Text(verbatim: file.name).lineLimit(2) } icon: { Image(systemName: "arrow.down.circle") }
                .frame(minHeight: 44)
        }
        .disabled(demo.busy)
    }

    private var syncButton: some View {
        Button { Task { await demo.refresh() } } label: {
            Label("Refresh demo replies", systemImage: "arrow.clockwise")
        }
        .labelStyle(.titleAndIcon)
        .accessibilityIdentifier("sync-replies")
        .disabled(!demo.ready || demo.busy)
    }

    private func sentBubble(_ message: ThreadState.Message) -> some View {
        let items = message.deliveryIDs.compactMap { demo.history.deliveries[$0] }
        return HStack(alignment: .top) {
            Spacer(minLength: 38)
            VStack(alignment: .trailing, spacing: 8) {
                Text(verbatim: message.body)
                    #if os(macOS)
                    .font(.system(size: 16))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 280, alignment: .leading)
                    .padding(.horizontal, 21).padding(.vertical, 13)
                    .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
                    #else
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 15).padding(.vertical, 13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    #endif
                    .textSelection(.enabled)
                    .background(outgoing, in: RoundedRectangle(cornerRadius: 23))
                if !items.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            ForEach(items) { delivery in deliveryLabel(delivery) }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .trailing, spacing: 4) {
                            ForEach(items) { delivery in deliveryLabel(delivery) }
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(outgoing, in: RoundedRectangle(cornerRadius: 15))
                    ForEach(items.filter { $0.state == .notSent }) { delivery in retryButton(delivery) }
                }
            }
            #if os(macOS)
            .frame(maxWidth: 419, alignment: .trailing)
            #else
            .frame(maxWidth: 405, alignment: .trailing)
            #endif
        }
    }

    private func deliveryLabel(_ delivery: Delivery) -> some View {
        HStack(spacing: 5) {
            if delivery.state == .replied {
                Image(systemName: "checkmark").foregroundStyle(.green)
            } else if delivery.state == .notSent || delivery.state == .unknown {
                Circle().fill(Color(red: 0.69, green: 0.37, blue: 0.25)).frame(width: 5, height: 5)
            }
            Text(verbatim: "\(delivery.bot) \(status(delivery.state).lowercased())")
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func retryButton(_ delivery: Delivery) -> some View {
        Button {
            if SendingMailboxes.demo.contains(delivery.sender) {
                Task { await demo.retry(delivery.id) }
            } else {
                emailConfirmation = EmailConfirmation(routes: "\(delivery.sender) → \(delivery.recipient)\n\n\(delivery.body)") {
                    Task { await demo.retryEmail(delivery.id) }
                }
            }
        } label: {
            Text("Retry")
                .fontWeight(.semibold)
                .padding(.horizontal, 14)
                #if os(macOS)
                .frame(minWidth: 72, minHeight: 32)
                #else
                .frame(minWidth: 80, minHeight: 40)
                #endif
                .background(chrome, in: Capsule())
                .frame(minHeight: MailStyle.actionSize)
                .contentShape(Rectangle())
        }
        .disabled(demo.busy)
        .buttonStyle(MailInlineActionStyle())
        .accessibilityLabel(Text(verbatim: "Retry \(delivery.bot)"))
        .accessibilityIdentifier("retry-\(delivery.bot)")
    }

    private func replyBubble(_ entry: ThreadState.ArchivedReply) -> some View {
        let botName = demo.history.deliveries[entry.deliveryID]?.bot ?? "Bot"
        #if os(macOS)
        let avatar: CGFloat = 39
        let spacing: CGFloat = 15
        #else
        let avatar: CGFloat = 31
        let spacing: CGFloat = 9
        #endif
        return HStack(alignment: .top, spacing: spacing) {
            MailBotBadge(names: [botName], size: avatar)
                .padding(.top, avatar == 39 ? 30 : 9)
                .padding(.leading, avatar == 39 ? 5 : 0)
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: botName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(colorScheme == .dark ? Color(red: 0.72, green: 0.83, blue: 0.70)
                                     : Color(red: 0.27, green: 0.40, blue: 0.28))
                // Incoming mail is always inert text.
                Text(verbatim: entry.reply.body)
                    #if os(macOS)
                    .font(.system(size: 16))
                    .lineSpacing(5)
                    .frame(maxWidth: 302, alignment: .leading)
                    #else
                    .font(.subheadline)
                    #endif
                    .textSelection(.enabled)
            }
            #if os(macOS)
            .padding(.horizontal, 23).padding(.vertical, 14)
            .frame(maxWidth: 530, minHeight: 108, alignment: .leading)
            #else
            .padding(.horizontal, 15).padding(.vertical, 14)
            .frame(maxWidth: 490, alignment: .leading)
            #endif
            .background(chrome, in: RoundedRectangle(cornerRadius: 24))
            Spacer(minLength: 4)
        }
    }

    private func composer(_ conversation: Conversation) -> some View {
        let live = demo.canEmail(conversation)
        let prompt: LocalizedStringKey = conversation.supportsDemoDelivery ? "Demo message" : (live ? "Email message" : "Write a draft")
        let draft = Binding(
            get: { demo.drafts[conversation.id]?.body ?? "" },
            set: { demo.editDraft($0, in: conversation.id) }
        )
        return HStack(alignment: .center, spacing: 0) {
            Button {
                importOwner = conversation.id
                showingDocumentPicker = true
            } label: {
                MailActionIcon(symbol: "plus")
            }
            .buttonStyle(MailInlineActionStyle())
            .help("Preview a local file without sending it")
            .accessibilityLabel("Preview a local file")
            .accessibilityIdentifier("composer-attach")
            TextField(prompt, text: draft,
                      prompt: Text(prompt).foregroundColor(colorScheme == .dark
                          ? Color(white: 0.73) : Color(white: 0.39)), axis: .vertical)
                .accessibilityIdentifier("message-composer")
                .disabled(!demo.ready)
                .id(conversation.id)
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                #if os(macOS)
                .font(.system(size: 13))
                #endif
                .padding(.vertical, 7)
            Button {
                guard let submitted = demo.drafts[conversation.id] else { return }
                if live {
                    let routes = conversation.bots.map { "\($0.sender) → \($0.address)" }.joined(separator: "\n")
                    emailConfirmation = EmailConfirmation(routes: routes) {
                        Task { await demo.sendEmail(submitted, confirmed: conversation) }
                    }
                } else {
                    Task { await demo.send(submitted) }
                }
            } label: {
                Label("Send demo message", systemImage: "arrow.up")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .buttonStyle(MailSendStyle())
            .help(conversation.supportsDemoDelivery ? "Send locally without emailing a bot" : (live ? "Review email recipients" : "Sending unavailable"))
            .accessibilityLabel(conversation.supportsDemoDelivery ? "Send demo message" : (live ? "Review and send email" : "Send unavailable"))
            .accessibilityIdentifier("send-message")
            #if os(macOS)
            .keyboardShortcut(.return, modifiers: .command)
            #endif
            .disabled((!conversation.supportsDemoDelivery && !live) || !demo.ready || demo.busy ||
                      demo.drafts[conversation.id]?.canSend != true)
        }
        .modifier(MailComposerSurface())
        .frame(maxWidth: 950)
        #if os(macOS)
        .padding(.leading, 34)
        .padding(.trailing, 34)
        .padding(.top, 4)
        .padding(.bottom, 39)
        #else
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .padding(.bottom, 9)
        #endif
    }

    private func status(_ state: Delivery.State) -> String {
        switch state {
        case .queued: "Queued"
        case .sending: "Sending…"
        case .sent: "Sent"
        case .notSent: "Not sent"
        case .unknown: "Send outcome unknown"
        case .replied: "Replied"
        }
    }
}

private struct ChatWindowTitle: ViewModifier {
    let title: String

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(macOS)
        if #available(macOS 15.0, *) {
            // The avatar/title item replaces the default app label; the window controls remain.
            content.toolbar(removing: .title)
        } else {
            content.navigationTitle(title)
        }
        #else
        content.navigationTitle(title)
        #endif
    }
}

private enum ChatFilter: String, CaseIterable {
    case all = "All", groups = "Groups", unread = "Unread", drafts = "Drafts"

    var symbol: String {
        switch self {
        case .all: "bubble.left.and.bubble.right"
        case .groups: "person.2"
        case .unread: "envelope.badge"
        case .drafts: "square.and.pencil"
        }
    }

    var emptyTitle: String {
        switch self {
        case .all: "No chats"
        case .groups: "No group chats"
        case .unread: "No unread replies"
        case .drafts: "No drafts"
        }
    }
}

private enum MailSection: String, CaseIterable, Identifiable {
    case home, chats, more

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .home: "Home"
        case .chats: "Chats"
        case .more: "More"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .chats: "bubble.left"
        case .more: "square.grid.2x2"
        }
    }
}
