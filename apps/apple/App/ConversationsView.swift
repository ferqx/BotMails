import BotMailsCore
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct ConversationsView: View {
    let demo: DemoSession
    @Environment(\.colorScheme) private var colorScheme
    #if os(iOS)
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    #endif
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
    @State private var importedDocument: NativeAttachment?
    @State private var previewDocuments: [NativeAttachment] = []
    @State private var selectedAttachmentID: String?
    @State private var startedInAttachmentList = false
    #if os(iOS)
    @State private var showingAttachmentPreview = false
    #endif
    @State private var documentError = false
    @AppStorage("botmails.appearance") private var appearance = "System"
    @AppStorage("botmails.pins") private var pinStorage = ""
    @AppStorage("botmails.readReplies") private var seenReplyStorage = ""
    @AppStorage("botmails.replyAlerts") private var replyAlerts = true
    @FocusState private var searchFocused: Bool
    #if os(macOS)
    @State private var macLayoutUnit: CGFloat = 1
    #endif
    @State private var groupsOnly = false
    @State private var drafts: [UUID: String] = [:]

    private var chrome: Color {
        colorScheme == .dark ? Color(white: 0.14) : .white
    }

    private var canvas: Color {
        colorScheme == .dark ? Color(white: 0.085) : Color(red: 0.969, green: 0.969, blue: 0.953)
    }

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

    private func unreadReplies(in chat: Conversation) -> [ThreadState.ArchivedReply] {
        let ids = Set(demo.state.messages.filter { $0.conversationID == chat.id }.flatMap(\.deliveryIDs))
        let read = seenReplies
        return demo.state.replies.filter { ids.contains($0.deliveryID) && !read.contains($0.id) }
    }

    private func markRead(_ chat: Conversation) {
        let unread = unreadReplies(in: chat)
        guard !unread.isEmpty else { return }
        seenReplyStorage = seenReplies.union(unread.map(\.id)).map(\.uuidString).sorted().joined(separator: ",")
    }

    private var unreadConversations: [Conversation] {
        demo.conversations.filter { !unreadReplies(in: $0).isEmpty }
    }

    private var conversations: [Conversation] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = groupsOnly ? demo.conversations.filter { $0.bots.count > 1 } : demo.conversations
        guard !text.isEmpty else { return visible }
        return visible.filter { conversation in
            conversation.title.localizedCaseInsensitiveContains(text) ||
                conversation.bots.contains { $0.name.localizedCaseInsensitiveContains(text) }
        }
    }

    var body: some View {
        content
            .preferredColorScheme(appearance == "Light" ? .light : appearance == "Dark" ? .dark : nil)
            #if os(macOS)
            .sheet(item: $quickSheet) { item in
                switch item {
                case .directChat, .groupChat:
                    MacChatCreationSheet(demo: demo, isGroup: item == .groupChat, canvas: canvas, chrome: chrome) { chat in
                        quickSheet = nil
                        search = ""
                        if chat.bots.count == 1 { groupsOnly = false }
                        open(chat)
                    }
                case .bot:
                    MailBotEditor(demo: demo)
                        .frame(minWidth: 380, minHeight: 260)
                case .mailbox:
                    MacMailboxSetupSheet(canvas: canvas, chrome: chrome)
                }
            }
            #else
            .sheet(isPresented: $showingNewChat) { newChat }
            .sheet(item: $management) { managementDetail($0) }
            #endif
            #if os(iOS)
            .fullScreenCover(isPresented: $showingAttachmentPreview, onDismiss: clearAttachments) {
                NavigationStack {
                    attachmentPanel
                        .navigationTitle("Attachments")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Back", action: goBackFromAttachment)
                                    .accessibilityIdentifier("attachment-back")
                            }
                        }
                }
            }
            #endif
            .fileImporter(isPresented: $showingDocumentPicker, allowedContentTypes: [.data]) { result in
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
    // Keep the approved sidebar and workspace geometry independent of AppKit's
    // sidebar material and split-view toolbar. The window controls remain native.
    private var macWorkspace: some View {
        GeometryReader { viewport in
            let unit = min(1, max(0.78, viewport.size.width / 1236))
            HStack(spacing: 6) {
                macSidebar
                    .frame(width: 318)
                    .padding(.leading, 8)
                    .padding(.vertical, 8)
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: viewport.size.width / unit, height: viewport.size.height / unit)
            .scaleEffect(unit, anchor: .topLeading)
            .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
            .onAppear { macLayoutUnit = unit }
            .onChange(of: unit) { _, value in macLayoutUnit = value }
            .sheet(isPresented: $showingSettings) {
                MacSettingsSheet(
                    appearance: $appearance,
                    replyAlerts: $replyAlerts,
                    demo: demo,
                    viewport: viewport.size,
                    canvas: canvas,
                    chrome: chrome
                )
            }
        }
        .background(backdrop)
        .ignoresSafeArea(.container, edges: .top)
    }

    private var macSidebar: some View {
        VStack(spacing: 0) {
            macListHeader
            if conversations.isEmpty {
                ContentUnavailableView.search(text: search)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                conversationList
            }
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
            shape.fill(LinearGradient(colors: [chrome.opacity(0.68), chrome.opacity(0.20)],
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
                        .modifier(MailGlass(radius: 16, fallback: chrome))
                        .padding(.horizontal, 18)
                        .padding(.top, 6)
                }
                chatFilters
                if conversations.isEmpty {
                    ContentUnavailableView.search(text: search)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    conversationList
                }
            }
            .background(backdrop)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { inboxShortcut }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showingSearch.toggle()
                        if showingSearch { searchFocused = true } else { search = "" }
                    } label: {
                        Image(systemName: "magnifyingglass")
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
                    ToolbarItemGroup(placement: .topBarTrailing) {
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
        markRead(conversation)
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
            #if os(macOS)
            Image(systemName: "magnifyingglass")
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
            #else
            Image(systemName: "magnifyingglass")
            #endif
        }
        #if os(macOS)
        .buttonStyle(MacChromePressStyle())
        .modifier(MacChromeTarget())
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
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .overlay(alignment: .topTrailing) {
                    if replyAlerts, !unreadConversations.isEmpty {
                        Circle().fill(MailStyle.accent).frame(width: 6, height: 6).offset(x: 3, y: -2)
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
            Image(systemName: "plus")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .modifier(MacChromeTarget())
        .modifier(MacChromeBackground(radius: 18, fallback: chrome))
        .help("Create")
        .accessibilityLabel("Create")
        .accessibilityIdentifier("mac-create-menu")
        #else
        Button {
            beginNewChat()
        } label: {
            Image(systemName: "plus")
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
                    Text("Try a task locally. No email is sent.")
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
                ForEach(demo.conversations.prefix(1)) { conversation in
                    Button { open(conversation) } label: {
                        conversationRow(conversation)
                            .overlay(alignment: .trailing) {
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .background(chrome, in: RoundedRectangle(cornerRadius: 16))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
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
            ToolbarItem(placement: .topBarLeading) { inboxShortcut }
            ToolbarItem(placement: .topBarTrailing) {
                Button { openManagement(.settings) } label: { Image(systemName: "slider.horizontal.3") }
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
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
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
            ToolbarItem(placement: .topBarLeading) { inboxShortcut }
            ToolbarItem(placement: .topBarTrailing) {
                Button { openManagement(.settings) } label: { Image(systemName: "slider.horizontal.3") }
                    .accessibilityLabel("Settings")
                    .accessibilityIdentifier("more-settings")
            }
        }
        #endif
    }

    private var settingsCard: some View {
        VStack(spacing: 0) {
            settingsRow(.appearance, value: appearance)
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
        NativeAttachmentLibrary(documents: NativeAttachment.fixtures + [importedDocument].compactMap { $0 }, chrome: chrome)
    }
    #endif

    private func documentContent(_ document: NativeAttachment) -> some View {
        NativeAttachmentPreview(document: document).navigationTitle(document.name)
    }

    private func openAttachments(_ documents: [NativeAttachment]) {
        guard !documents.isEmpty else { return }
        #if os(macOS)
        chatDetailsOwner = nil
        #endif
        previewDocuments = documents
        startedInAttachmentList = documents.count > 1
        selectedAttachmentID = documents.count == 1 ? documents.first?.id : nil
        #if os(iOS)
        showingAttachmentPreview = true
        #endif
    }

    private func clearAttachments() {
        previewDocuments = []
        selectedAttachmentID = nil
        startedInAttachmentList = false
        #if os(macOS)
        chatDetailsOwner = nil
        #endif
    }

    private func goBackFromAttachment() {
        if startedInAttachmentList && selectedAttachmentID != nil {
            selectedAttachmentID = nil
        } else {
            #if os(iOS)
            showingAttachmentPreview = false
            #else
            clearAttachments()
            #endif
        }
    }

    private var attachmentPanel: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            HStack(spacing: 8) {
                if startedInAttachmentList && selectedAttachmentID != nil {
                    Button(action: goBackFromAttachment) {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("Back to attachments")
                    .accessibilityIdentifier("attachment-back")
                }
                Text("Attachments").font(.headline)
                Spacer()
                Button(action: clearAttachments) { Image(systemName: "xmark") }
                    .accessibilityLabel("Close attachments")
                    .accessibilityIdentifier("attachment-close")
            }
            .buttonStyle(.borderless)
            .padding(16)
            Divider()
            if startedInAttachmentList && selectedAttachmentID != nil {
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
            #endif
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
                .accessibilityIdentifier("attachment-list")
            }
        }
        .background(chrome)
    }

    #if os(iOS)
    private var canCreateChat: Bool {
        !chosenBots.isEmpty && !demo.busy
    }

    private func completeNewChat() {
        guard canCreateChat,
              let conversation = demo.createConversation(title: chatTitle, botIDs: chosenBots)
        else { return }
        showingNewChat = false
        open(conversation)
    }

    private var newChat: some View {
        NavigationStack {
            Form {
                Section("Chat name") {
                    TextField("Optional", text: $chatTitle)
                        .accessibilityIdentifier("new-chat-name")
                        .listRowBackground(chrome)
                }
                Section("Choose bots") {
                    ForEach(demo.bots, id: \.id) { bot in
                        let selected = chosenBots.contains(bot.id)
                        Button {
                            if selected { chosenBots.remove(bot.id) }
                            else { chosenBots.insert(bot.id) }
                        } label: {
                            HStack(spacing: 10) {
                                MailBotBadge(names: [bot.name], size: 26)
                                Text(verbatim: bot.name)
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
                        .listRowBackground(chrome)
                    }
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
        .presentationDetents([.fraction(0.90)])
        .presentationDragIndicator(.visible)
        .presentationBackground {
            if reduceTransparency {
                canvas
            } else {
                Rectangle()
                    .fill(.thickMaterial)
                    .overlay(canvas.opacity(0.72))
            }
        }
    }
    #endif

    private var chatSearch: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            #if os(macOS)
            let placeholder = "Search conversations"
            #else
            let placeholder = "Search chats"
            #endif
            TextField(placeholder, text: $search)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .accessibilityIdentifier("chat-search")
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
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
                Text(groupsOnly ? "Groups" : "⌘ K").font(.system(size: 11)).foregroundStyle(.secondary)
                Button("Focus search") { searchFocused = true }
                    .keyboardShortcut("k", modifiers: .command)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 13)
            .frame(height: 41)
            .modifier(MailGlass(radius: 21, fallback: chrome))
            .overlay {
                Capsule()
                    .strokeBorder(Color.primary.opacity(searchFocused ? 0.43 : 0), lineWidth: 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 9)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mac-chat-search-surface")
            .contextMenu {
                Button(groupsOnly ? "Show all chats" : "Show groups only") { groupsOnly.toggle() }
            }
        }
        .padding(.top, 41)
        .padding(.bottom, 18)
    }
    #endif

    private var chatFilters: some View {
        HStack(spacing: 8) {
            filterButton("All", groups: false)
            filterButton("Groups", groups: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 19)
        .padding(.bottom, 8)
    }

    private func filterButton(_ title: String, groups: Bool) -> some View {
        let active = groupsOnly == groups
        return Button {
            groupsOnly = groups
        } label: {
            Text(title)
                .font(.subheadline.weight(active ? .semibold : .regular))
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(active ? outgoing : chrome, in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(groups ? "chat-filter-groups" : "chat-filter-all")
    }

    @ViewBuilder
    private var conversationList: some View {
        let favorites = conversations.filter { pinned.contains($0.id) }
        let unpinned = conversations.filter { !pinned.contains($0.id) }
        let recent = Array(unpinned.filter { demo.isCustomChat($0.id) }.reversed())
            + unpinned.filter { !demo.isCustomChat($0.id) }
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
                macConversationRow(conversation)
            }
            #endif
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 9)
        .background(isPinned || selection == conversation.id ? outgoing : .clear,
                    in: RoundedRectangle(cornerRadius: 16))
        .accessibilityIdentifier("conversation-\(conversation.title)")
        .contextMenu {
            Button(isPinned ? "Unpin" : "Pin", systemImage: isPinned ? "pin.slash" : "pin") {
                togglePin(conversation.id)
            }
        }
    }

    #if os(macOS)
    private func macConversationRow(_ conversation: Conversation) -> some View {
        HStack(spacing: 12) {
            MailBotBadge(names: conversation.bots.map(\.name), size: 32)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: conversation.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(verbatim: preview(for: conversation))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .lineLimit(1).accessibilityHidden(true)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 8) {
                if let date = demo.state.messages.last(where: { $0.conversationID == conversation.id })?.createdAt {
                    Text(date, format: .dateTime.hour().minute())
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
                if replyAlerts, !unreadReplies(in: conversation).isEmpty {
                    Circle().fill(MailStyle.accent).frame(width: 7, height: 7)
                        .accessibilityLabel("Unread replies")
                }
            }
        }
        .frame(height: 56)
        .contentShape(Rectangle())
    }
    #endif

    private func conversationRow(_ conversation: Conversation) -> some View {
        HStack(spacing: 9) {
            MailBotBadge(names: conversation.bots.map(\.name), size: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: conversation.title)
                    .font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(verbatim: preview(for: conversation))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .lineLimit(1).accessibilityHidden(true)
            }
            Spacer(minLength: 3)
            if replyAlerts, !unreadReplies(in: conversation).isEmpty {
                Circle().fill(MailStyle.accent).frame(width: 7, height: 7)
                    .accessibilityLabel("Unread replies")
            }
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private func preview(for conversation: Conversation) -> String {
        guard let message = demo.state.messages.last(where: { $0.conversationID == conversation.id })
        else { return conversation.bots.map(\.name).joined(separator: ", ") }
        if let reply = demo.state.replies.last(where: { message.deliveryIDs.contains($0.deliveryID) }),
           let sender = demo.state.deliveries.first(where: { $0.id == reply.deliveryID }) {
            return "\(sender.bot): \(reply.reply.body)"
        }
        return "You: \(message.body)"
    }

    @ViewBuilder
    private func chatWithAttachmentPreview(_ conversation: Conversation) -> some View {
        #if os(macOS)
        HStack(spacing: 0) {
            chat(conversation)
            if chatDetailsOwner == conversation.id {
                Divider()
                chatDetails(conversation)
            } else if !previewDocuments.isEmpty {
                Divider()
                attachmentPanel
                    .frame(minWidth: 220, idealWidth: 300, maxWidth: 330)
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
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("Back to chat details")
                    .accessibilityIdentifier("mac-chat-details-back")
                }
                Text(active == nil ? "Chat details" : "Attachments").font(.headline)
                Spacer()
                Button(action: clearAttachments) { Image(systemName: "xmark") }
                    .accessibilityLabel("Close chat details")
                    .accessibilityIdentifier("mac-chat-details-close")
            }
            .buttonStyle(.borderless)
            .padding(16)
            Divider()
            if let active {
                NativeAttachmentPreview(document: active).id(active.id)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Attachments")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 3)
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
                                    .frame(height: 30)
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
        .background(chrome)
        .frame(minWidth: active == nil ? 240 : 220,
               idealWidth: active == nil ? 240 : 300,
               maxWidth: active == nil ? 240 : 330)
    }

    private func attachments(in conversation: Conversation) -> [NativeAttachment] {
        var seen: Set<String> = []
        let messages = demo.state.messages.filter { $0.conversationID == conversation.id }
        return messages.flatMap { message in
            demo.state.replies
                .filter { message.deliveryIDs.contains($0.deliveryID) }
                .flatMap { fixtureAttachments(message, reply: $0) }
        }.filter { seen.insert($0.id).inserted }
    }
    #endif

    private func chat(_ conversation: Conversation) -> some View {
        let messages = demo.state.messages.filter { $0.conversationID == conversation.id }
        return VStack(spacing: 0) {
            #if os(macOS)
            HStack(spacing: 12) {
                conversationHeading(conversation, size: 42)
                Spacer()
                HStack(spacing: 0) {
                    conversationSearchButton
                    Button {
                        if chatDetailsOwner == conversation.id {
                            clearAttachments()
                        } else {
                            clearAttachments()
                            chatDetailsOwner = conversation.id
                        }
                    } label: {
                        Image(systemName: "info.circle")
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(MacChromePressStyle())
                    .modifier(MacChromeTarget(selected: chatDetailsOwner == conversation.id))
                    .help("Chat details")
                    .accessibilityLabel("Chat details")
                    .accessibilityIdentifier("mac-chat-details")
                    chatActions(conversation)
                }
                .modifier(MacChromeBackground(radius: 18, fallback: chrome))
            }
            .frame(height: 83)
            .padding(.leading, 35)
            .padding(.trailing, 22)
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
            GeometryReader { viewport in
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: messageGap) {
                            if let date = messages.first?.createdAt {
                                Text(Calendar.current.isDateInToday(date) ? "Today" :
                                     date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    .padding(.horizontal, 13).padding(.vertical, 6)
                                    .background(outgoing, in: Capsule())
                            }
                            ForEach(messages) { message in
                                sentBubble(message)
                                ForEach(demo.state.replies.filter { message.deliveryIDs.contains($0.deliveryID) }) { entry in
                                    replyBubble(entry)
                                    let files = fixtureAttachments(message, reply: entry)
                                    if !files.isEmpty { attachmentCard(files) }
                                }
                            }
                            Color.clear.frame(height: 1).id("latest-message")
                        }
                        .frame(maxWidth: 950)
                        #if os(macOS)
                        .padding(.leading, 34)
                        .padding(.trailing, 33)
                        .padding(.top, 24)
                        .padding(.bottom, 18)
                        #else
                        .padding(.horizontal, 16)
                        .padding(.vertical, 18)
                        #endif
                        .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .top)
                    }
                    .defaultScrollAnchor(messages.count <= 1 ? .top : .bottom)
                    .scrollIndicators(.hidden)
                    .onChange(of: messages.last?.id) { _, _ in
                        proxy.scrollTo("latest-message", anchor: .bottom)
                    }
                }
            }
            .id(conversation.id)
            composer(conversation)
                .frame(maxWidth: .infinity)
        }
        #if os(iOS)
        .background(backdrop)
        #endif
        .onAppear { markRead(conversation) }
        .onChange(of: conversation.id) { _, _ in markRead(conversation) }
        .onChange(of: demo.state.replies.count) { _, _ in markRead(conversation) }
    }

    private func conversationHeading(_ conversation: Conversation, size: CGFloat) -> some View {
        HStack(spacing: 11) {
            MailBotBadge(names: conversation.bots.map(\.name), size: size)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: conversation.title)
                    #if os(macOS)
                    .font(.system(size: 21, weight: .bold))
                    #else
                    .font(.headline.weight(.bold))
                    #endif
                    .lineLimit(1).accessibilityIdentifier("mac-conversation-header")
                HStack(spacing: 5) {
                    Text("Local demo")
                        .fontWeight(.medium)
                        .layoutPriority(1)
                        .accessibilityHint("Messages stay on this device. No email is sent.")
                        .accessibilityIdentifier("chat-local-demo")
                    Text("·").accessibilityHidden(true)
                    Text(verbatim: conversation.bots.map(\.name).joined(separator: " · "))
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
            syncButton
            let isPinned = pinned.contains(conversation.id)
            Button(isPinned ? "Unpin" : "Pin", systemImage: isPinned ? "pin.slash" : "pin") {
                togglePin(conversation.id)
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .medium))
            #if os(macOS)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
            #endif
        }
        #if os(macOS)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .modifier(MacChromeTarget())
        .help("Conversation options")
        #endif
        .accessibilityLabel("Conversation options")
        .accessibilityIdentifier("conversation-actions")
    }

    private func fixtureAttachments(_ message: ThreadState.Message, reply: ThreadState.ArchivedReply) -> [NativeAttachment] {
        guard demo.state.deliveries.first(where: { $0.id == reply.deliveryID })?.bot == "Reader" else { return [] }
        if message.id == demo.state.messages.first?.id && message.body == DemoSession.releaseTask {
            return [.releaseNotes]
        }
        if message.id == demo.state.messages.first(where: { $0.conversationID == message.conversationID })?.id,
           message.body == DemoSession.researchTask {
            return NativeAttachment.releaseBundle
        }
        return []
    }

    private func attachmentCard(_ documents: [NativeAttachment]) -> some View {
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
            .accessibilityIdentifier(documents.count == 1 ? "release-attachment" : "attachment-bundle")
            Spacer(minLength: 8)
        }
        .padding(.leading, indent)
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
        let items = demo.state.deliveries.filter { message.deliveryIDs.contains($0.id) }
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
                    .font(.caption2.weight(.semibold))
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

    private var messageGap: CGFloat { 18 }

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
            Task { await demo.retry(delivery.id) }
        } label: {
            Text("Retry")
                .fontWeight(.semibold)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(chrome, in: Capsule())
                #if os(macOS)
                .frame(minWidth: 44, minHeight: 27)
                #else
                .frame(minWidth: 44, minHeight: 44)
                #endif
                .contentShape(Rectangle())
        }
        .disabled(demo.busy)
        .buttonStyle(.plain)
        .accessibilityIdentifier("retry-\(delivery.bot)")
    }

    private func replyBubble(_ entry: ThreadState.ArchivedReply) -> some View {
        let botName = demo.state.deliveries.first { $0.id == entry.deliveryID }?.bot ?? "Bot"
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
                    .foregroundStyle(colorScheme == .dark ? Color.green : Color(red: 0.27, green: 0.40, blue: 0.28))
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

    private var composerControlSize: CGFloat {
        #if os(macOS)
        36
        #else
        44
        #endif
    }

    private func composerActionIcon(_ symbol: String) -> some View {
        #if os(macOS)
        let diameter: CGFloat = 32
        #else
        let diameter: CGFloat = 36
        #endif
        return Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: diameter, height: diameter)
            .background(MailStyle.accent, in: Circle())
            .frame(width: composerControlSize, height: composerControlSize)
            .contentShape(Rectangle())
    }

    private func composer(_ conversation: Conversation) -> some View {
        let draft = Binding(
            get: { drafts[conversation.id, default: ""] },
            set: { drafts[conversation.id] = $0 }
        )
        return HStack(alignment: .center, spacing: 0) {
            Button { showingDocumentPicker = true } label: {
                Image(systemName: "plus")
                    .frame(width: composerControlSize, height: composerControlSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Preview a local file")
            TextField("Try a message locally…", text: draft, axis: .vertical)
                .accessibilityIdentifier("message-composer")
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                #if os(macOS)
                .font(.system(size: 13))
                #endif
                .padding(.vertical, 7)
            Button {
                let body = draft.wrappedValue
                Task {
                    if await demo.send(body, in: conversation), draft.wrappedValue == body {
                        draft.wrappedValue = ""
                    }
                }
            } label: {
                composerActionIcon("arrow.up")
            }
            .buttonStyle(.plain)
            .help("Send locally without emailing a bot")
            .accessibilityLabel("Send demo message")
            .accessibilityIdentifier("send-message")
            #if os(macOS)
            .keyboardShortcut(.return, modifiers: .command)
            #endif
            .disabled(!demo.ready || demo.busy || draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .modifier(MailComposerSurface(fallback: chrome))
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
