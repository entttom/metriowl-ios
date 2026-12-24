import AVFoundation
import Core
import DesignSystem
import PhotosUI
import Strings
import SwiftUI
import UIKit

/// A conversation: history with images and internal notes, the reply field with images and aids, status,
/// assignment, diagnostics and links to the web.
public struct ChatView: View {
    @State private var model: ChatModel
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var showsPhotoPicker = false
    @State private var showsCamera = false
    @State private var cameraDenied = false
    @State private var showsDiagnostics = false
    @State private var zoomed: SupportAttachment?
    @FocusState private var inputFocused: Bool
    @State private var isVisible = false
    @State private var replyCommand = KeyCommand()
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    public init(model: ChatModel) {
        _model = State(initialValue: model)
    }

    public var body: some View {
        Group {
            if model.notFound {
                EmptyState(L("This conversation no longer exists"), message: L("It may have been deleted in the web, or you no longer have access to its app.")) {
                    Button(L("Back to the list")) { dismiss() }
                        .buttonStyle(.glassProminent)
                }
                .accessibilityIdentifier("chat.notFound")
            } else if let detail = model.detail {
                if sizeClass == .regular {
                    // A third column beside the chat on large screens (spec "Große Bildschirme"). Only there: on a
                    // phone an inspector inside the navigation stack keeps the chat from opening.
                    history(detail)
                        .inspector(isPresented: $showsDiagnostics) { DiagnosticsView(model: model) }
                } else {
                    history(detail)
                }
            } else {
                ProgressView()
            }
        }
        .safeAreaInset(edge: .bottom) {
            if model.detail != nil, model.canWrite { composer }
        }
        .overlay(alignment: .top) { noticeBanner }
        .animation(.snappy, value: model.notice)
        .haptics(success: model.notice)
        .navigationTitle(model.detail?.conversation.appName ?? L("Conversation"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task { await model.load() }
        .task(id: model.conversationID) { await watch() }
        .sheet(isPresented: Binding(
            get: { sizeClass != .regular && showsDiagnostics }, set: { showsDiagnostics = $0 })) {
            DiagnosticsView(model: model)
        }
        .focusedSceneValue(\.startReply, isVisible && model.canWrite ? replyCommand : nil)
        .onAppear {
            replyCommand.action = { inputFocused = true }
            isVisible = true
        }
        .onDisappear { isVisible = false }
        .sheet(item: $zoomed) { attachment in ImageViewer(attachment: attachment, model: model) }
        .fullScreenCover(isPresented: $showsCamera) {
            CameraPicker { data in model.attach(data) }
                .ignoresSafeArea()
        }
        .photosPicker(
            isPresented: $showsPhotoPicker, selection: $pickedPhotos,
            maxSelectionCount: max(1, (model.imageLimits?.maxImagesPerReply ?? 1) - model.images.count),
            matching: .images)
        .onChange(of: pickedPhotos) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items {
                    if let file = try? await item.loadTransferable(type: ImageFile.self) { model.attach(file.data) }
                }
                pickedPhotos = []
            }
        }
        .alert(L("Couldn't do that"), isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(model.error ?? "")
        }
        .alert(L("No access to the camera"), isPresented: $cameraDenied) {
            Button(L("Open Settings")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("To take a photo for a reply, allow MetriOwl to use the camera in the Settings app."))
        }
    }

    /// While the chat is visible: new messages every few seconds, and no banner for this chat.
    private func watch() async {
        OpenConversation.shown(model.conversationID)
        defer { OpenConversation.hidden(model.conversationID) }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { break }
            await model.refresh()
        }
    }

    // MARK: History

    private func history(_ detail: SupportConversationDetail) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if model.isOffline || model.showsAge, let fetchedAt = model.fetchedAt {
                        StaleLabel(fetchedAt, isOffline: model.isOffline)
                    }
                    header(detail)
                    if model.hasEarlier {
                        Button(L("Earlier messages")) { model.showEarlier() }
                            .buttonStyle(.glass)
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("chat.earlier")
                    }
                    ForEach(model.shownMessages) { message in
                        MessageBubble(
                            message: message, translation: model.translations[message.id],
                            offersTranslation: model.offersAids && message.isFromUser && !model.aiDisabled,
                            image: { await model.image($0) },
                            open: { zoomed = $0 },
                            translate: { Task { await model.translate(message) } })
                            .id(message.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .defaultScrollAnchor(.bottom)
            // A chat shorter than the screen starts at the top. Aligned to the bottom it ignored the input field, and the
            // last message lay behind it with nothing to scroll.
            .defaultScrollAnchor(.top, for: .alignment)
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await model.load() }
            .onChange(of: model.detail?.messages.last?.id) { _, last in
                if let last { withAnimation { proxy.scrollTo(last, anchor: .bottom) } }
            }
        }
    }

    private func header(_ detail: SupportConversationDetail) -> some View {
        let conversation = detail.conversation
        return VStack(alignment: .leading, spacing: 6) {
            if let subject = conversation.subject, !subject.isEmpty {
                Text(subject).font(.headline)
            }
            HStack(spacing: 6) {
                StatusBadge(SupportLabels.status(conversation.status), tone: ConversationRow.tone(conversation.status))
                    .accessibilityIdentifier("chat.status")
                Text([SupportLabels.category(conversation.category), SupportLabels.platform(conversation.installation?.platform)]
                    .joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Palette.muted)
            }
            if let assignee = model.isMine ? L("You") : detail.assignee {
                Label(L("Assigned to %@", assignee), systemImage: "person")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .accessibilityIdentifier("chat.assignee")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Palette.panel2, in: .rect(cornerRadius: 12))
    }

    // MARK: Composer

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(L("Write"), selection: $model.mode) {
                Text(L("Reply")).tag(ChatModel.Mode.reply)
                Text(L("Internal note")).tag(ChatModel.Mode.note)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("chat.mode")
            if model.mode == .note {
                Label(L("Only your team sees notes. The user gets nothing."), systemImage: "lock")
                    .font(.caption)
                    .foregroundStyle(Palette.warning)
            }
            if let original = model.originalText {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Your text")).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                        Text(original).font(.caption).lineLimit(3)
                    }
                    Spacer()
                    Button(L("Use again")) { model.restoreOriginal() }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
                .padding(8)
                .background(Palette.panel3, in: .rect(cornerRadius: 8))
                .accessibilityIdentifier("chat.original")
            }
            if !model.images.isEmpty { pendingImages }
            TextField(
                model.mode == .note ? L("Note for your team") : L("Reply to the user"), text: $model.text, axis: .vertical
            )
            .lineLimit(1...6)
            .focused($inputFocused)
            .padding(10)
            .background(model.mode == .note ? Palette.warningBg : Palette.panel, in: .rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(model.mode == .note ? Palette.warning : Palette.line))
            .accessibilityIdentifier("chat.input")
            .dropDestination(for: ImageFile.self) { files, _ in
                guard model.canAttach else { return false }
                for file in files { model.attach(file.data) }
                return true
            }
            HStack(spacing: 10) {
                if model.imageLimits != nil, model.mode == .reply {
                    Menu {
                        Button { showsPhotoPicker = true } label: { Label(L("Photo library"), systemImage: "photo") }
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button { openCamera() } label: { Label(L("Camera"), systemImage: "camera") }
                        }
                    } label: {
                        Label(L("Attach image"), systemImage: "paperclip")
                            .labelStyle(.iconOnly)
                    }
                    .disabled(!model.canAttach)
                    .accessibilityIdentifier("chat.attach")
                }
                if model.offersAids { aidsMenu }
                if model.mode == .reply {
                    Toggle(L("Resolve"), isOn: $model.resolveOnSend)
                        .toggleStyle(.button)
                        .font(.subheadline)
                        .accessibilityIdentifier("chat.resolve")
                }
                Spacer()
                Button {
                    inputFocused = false
                    Task { await model.send() }
                } label: {
                    if model.isSending {
                        ProgressView()
                    } else {
                        Label(model.mode == .note ? L("Add note") : L("Send"), systemImage: "paperplane.fill")
                            .fontWeight(.semibold)
                    }
                }
                .buttonStyle(.glassProminent)
                .tint(model.mode == .note ? Palette.warning : Palette.accentSolid)
                .dimmedWhenDisabled()
                .disabled(!model.canSend)
                // Spec mobile/app-experience, "Senden per Tastatur".
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityIdentifier("chat.send")
            }
            .buttonStyle(.glass)
            if let reason = model.writesBlockedReason {
                Text(reason).font(.caption).foregroundStyle(Palette.muted)
                    .accessibilityIdentifier("chat.blocked")
            } else if let reason = model.aiUnavailable, model.offersAids {
                Text(reason).font(.caption).foregroundStyle(Palette.muted)
                    .accessibilityIdentifier("chat.aiUnavailable")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var aidsMenu: some View {
        Menu {
            if !model.templates.isEmpty {
                Menu {
                    ForEach(model.templates) { template in
                        Button(template.name) { model.use(template) }
                    }
                } label: {
                    Label(L("Template"), systemImage: "text.badge.plus")
                }
            }
            Button { Task { await model.requestDraft() } } label: {
                Label(L("AI draft"), systemImage: "sparkles")
            }
            .disabled(model.aiDisabled)
            Button { Task { await model.translateReply() } } label: {
                Label(L("Translate for the user"), systemImage: "character.bubble")
            }
            .disabled(model.aiDisabled || model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if let reason = model.aiUnavailable {
                Text(reason)
            }
        } label: {
            if model.busy {
                ProgressView()
            } else {
                Label(L("Reply aids"), systemImage: "wand.and.stars")
                    .labelStyle(.iconOnly)
            }
        }
        .accessibilityIdentifier("chat.aids")
    }

    private var pendingImages: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(model.images) { image in
                    ZStack(alignment: .topTrailing) {
                        if let picture = UIImage(data: image.prepared.data) {
                            Image(uiImage: picture)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 64, height: 64)
                                .clipShape(.rect(cornerRadius: 8))
                        }
                        Button { model.removeImage(image.id) } label: {
                            Image(systemName: "xmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.6))
                        }
                        .accessibilityLabel(L("Remove image"))
                        .offset(x: 6, y: -6)
                    }
                    .accessibilityIdentifier("chat.pendingImage")
                }
            }
            .padding(.top, 6)
        }
    }

    private func openCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted: cameraDenied = true
        default: showsCamera = true
        }
    }

    // MARK: Toolbar, notice

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button(L("Done")) { inputFocused = false }
                .accessibilityIdentifier("chat.keyboardDone")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if model.canWrite, let conversation = model.detail?.conversation {
                    if !model.isMine {
                        Button { Task { await model.claim() } } label: { Label(L("Claim"), systemImage: "person.badge.plus") }
                            .accessibilityIdentifier("chat.claim")
                    }
                    if model.isAssigned {
                        Button { Task { await model.unassign() } } label: {
                            Label(L("Remove assignment"), systemImage: "person.badge.minus")
                        }
                    }
                    ForEach(SupportLabels.statuses.filter { $0 != conversation.status }, id: \.self) { status in
                        Button { Task { await model.setStatus(status) } } label: {
                            Label(statusAction(status), systemImage: statusIcon(status))
                        }
                        .accessibilityIdentifier("chat.status.\(status)")
                    }
                }
                Button { showsDiagnostics = true } label: { Label(L("Diagnostics"), systemImage: "stethoscope") }
                    .accessibilityIdentifier("chat.diagnostics")
                Section(L("Block, delete and announcements are in the web.")) {
                    Button { openURL(model.webURL) } label: { Label(L("Open in the web"), systemImage: "safari") }
                        .accessibilityIdentifier("chat.web")
                }
            } label: {
                Label(L("Actions"), systemImage: "ellipsis.circle")
            }
            .disabled(model.detail == nil)
            .accessibilityIdentifier("chat.actions")
        }
    }

    private func statusAction(_ status: String) -> String {
        switch status {
        case "open": L("Reopen")
        case "waiting_for_user": L("Mark as waiting for user")
        default: L("Mark as resolved")
        }
    }

    private func statusIcon(_ status: String) -> String {
        switch status {
        case "open": "arrow.uturn.backward"
        case "waiting_for_user": "hourglass"
        default: "checkmark.circle"
        }
    }

    @ViewBuilder private var noticeBanner: some View {
        if let notice = model.notice {
            Label(notice.text, systemImage: notice == .noteAdded ? "lock" : "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.success)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.regularMaterial, in: .capsule)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("chat.notice")
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: notice.text) {
                    try? await Task.sleep(for: .seconds(6))
                    if model.notice == notice { model.notice = nil }
                }
        }
    }
}

/// Image bytes from the photo library, the camera or a drop.
struct ImageFile: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { ImageFile(data: $0) }
    }
}
