import Core
import DesignSystem
import Strings
import SwiftUI

/// A review with history, notes, labels, similar reviews, translation and the answer field.
public struct ReviewDetailView: View {
    @State private var model: ReviewDetailModel
    @State private var noteText = ""
    @State private var showsNoteField = false
    @State private var overrideReason = ""
    @State private var confirmOverride = false
    @FocusState private var answerFocused: Bool
    /// nil follows the width: the context column opens by itself only where the review keeps enough room beside it.
    @State private var showsContext: Bool?
    @State private var hasRoomForContext = false
    @State private var isVisible = false
    @State private var replyCommand = KeyCommand()
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    public init(model: ReviewDetailModel) {
        _model = State(initialValue: model)
    }

    public var body: some View {
        Group {
            if model.notFound {
                EmptyState(L("This review no longer exists"), message: L("The reviewer may have deleted it in the store, or you no longer have access to its app.")) {
                    Button(L("Back to the list")) { dismiss() }
                        .buttonStyle(.glassProminent)
                }
                .accessibilityIdentifier("review.notFound")
            } else if let detail = model.detail {
                content(detail)
            } else {
                ProgressView()
            }
        }
        .overlay(alignment: .bottom) { noticeBanner }
        .navigationTitle(model.detail?.review.appName ?? L("Review"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .focusedSceneValue(\.startReply, isVisible && model.canRespond ? replyCommand : nil)
        .onAppear {
            replyCommand.action = { answerFocused = true }
            isVisible = true
        }
        .onDisappear { isVisible = false }
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(item: Binding(get: { model.gate.map(GateBox.init) }, set: { if $0 == nil { model.gate = nil } })) { box in
            gateSheet(box.gate)
        }
        .alert(L("Couldn't do that"), isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(model.error ?? "")
        }
        .modifier(OutcomeFeedback(notice: model.notice, error: model.error))
    }

    /// What happened after sending, visible wherever the list is scrolled.
    @ViewBuilder private var noticeBanner: some View {
        if let notice = model.notice {
            Label(notice.text, systemImage: notice == .awaitingApproval ? "hourglass" : "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(notice == .awaitingApproval ? Palette.info : Palette.success)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.regularMaterial, in: .capsule)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("review.notice")
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: notice.text) {
                    try? await Task.sleep(for: .seconds(8))
                    if model.notice == notice { model.notice = nil }
                }
        }
    }

    private func content(_ detail: ReviewDetail) -> some View {
        List {
            if model.isOffline || model.showsAge, let fetchedAt = model.fetchedAt {
                StaleLabel(fetchedAt, isOffline: model.isOffline)
                    .listRowBackground(Color.clear)
            }
            reviewSection(detail.review)
            if let other = model.assignedToOther {
                Section {
                    Label(L("Assigned to %@. You can read this review but not change it.", other), systemImage: "lock")
                        .font(.callout)
                        .foregroundStyle(Palette.textSecondary)
                        .accessibilityIdentifier("review.assignedToOther")
                }
            }
            if let response = detail.review.publishedResponse {
                Section(L("Published answer")) {
                    Text(response)
                        .textSelection(.enabled)
                }
            }
            if let draft = detail.openDraft, draft.status == "awaiting_approval" {
                Section(L("Waiting for approval")) {
                    Text(draft.body)
                    if let gate = draft.qualityGate { GateSummary(gate: gate) }
                }
            }
            if model.canRespond, detail.review.publishedResponse == nil, detail.openDraft?.status != "awaiting_approval" {
                answerSection(detail)
            }
            notesSection(detail)
            if sizeClass != .regular { contextSections(detail) }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        // On large screens history and similar reviews stand in a third column (spec "Große Bildschirme").
        .inspector(isPresented: Binding(get: { contextShown }, set: { showsContext = $0 })) {
            List { contextSections(detail) }
                .listStyle(.insetGrouped)
                .inspectorColumnWidth(min: 280, ideal: 320, max: 400)
                .accessibilityIdentifier("review.context")
        }
        // Measured outside the inspector: the width of the whole detail column, with or without the context.
        // Only the answer is state: storing the width itself starts a layout pass for every step of a turn.
        .onGeometryChange(for: Bool.self) { $0.size.width >= Self.contextMinWidth } action: { hasRoomForContext = $0 }
    }

    /// A detail column narrower than this (iPhone Duo unfolded, iPad 11" in landscape) would leave the review a sliver
    /// beside the context, or the context would cover it.
    nonisolated private static let contextMinWidth: CGFloat = 900

    private var contextShown: Bool {
        sizeClass == .regular && (showsContext ?? hasRoomForContext)
    }

    @ViewBuilder private func contextSections(_ detail: ReviewDetail) -> some View {
            if !detail.history.isEmpty {
                Section(L("History")) {
                    ForEach(Array(detail.history.prefix(20).enumerated()), id: \.offset) { _, event in
                        HStack(alignment: .firstTextBaseline) {
                            Text(HistoryLabels.text(event.event))
                                .font(.subheadline)
                            Spacer()
                            VStack(alignment: .trailing) {
                                if let name = event.userName { Text(name).font(.caption) }
                                if let date = event.createdAt {
                                    Text(date.formatted(.relative(presentation: .named)))
                                        .font(.caption2)
                                        .foregroundStyle(Palette.muted)
                                }
                            }
                        }
                    }
                }
            }
            if let similar = model.similar, !(similar.publishedExamples.isEmpty && similar.similarReviews.isEmpty) {
                Section(L("Similar reviews")) {
                    ForEach(similar.publishedExamples + similar.similarReviews) { example in
                        DisclosureGroup {
                            if let answer = example.publishedResponseBody {
                                Text(answer)
                                    .font(.callout)
                                    .foregroundStyle(Palette.textSecondary)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                if let rating = example.rating { Stars(rating) }
                                Text(example.body ?? "").font(.subheadline).lineLimit(3)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
    }

    private func reviewSection(_ review: ReviewItem) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    if let rating = review.rating { Stars(rating) }
                    Spacer()
                    StatusBadge(ReviewLabels.status(review.status), tone: ReviewRow(item: review).tone)
                }
                .accessibilityElement(children: .combine)
                if let title = review.title, !title.isEmpty {
                    Text(title).font(.headline)
                }
                Text(review.body ?? "")
                    .textSelection(.enabled)
                    .accessibilityIdentifier("review.body")
                if let translation = model.reviewTranslation?.body {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("Translation")).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                        Text(translation).font(.callout)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.panel3, in: .rect(cornerRadius: 10))
                    .accessibilityIdentifier("review.translation")
                } else if model.isForeignLanguage {
                    Button(L("Translate")) { Task { await model.translate() } }
                        .disabled(model.busy || model.isOffline)
                        .accessibilityIdentifier("review.translate")
                }
                Text(meta(review))
                    .font(.caption)
                    .foregroundStyle(Palette.muted)
                if let labels = review.labels, !labels.isEmpty {
                    Text(labels.map(\.name).joined(separator: " · "))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.accent)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func meta(_ review: ReviewItem) -> String {
        var parts: [String] = []
        if let reviewer = review.reviewer { parts.append(reviewer) }
        if let version = review.appVersion { parts.append(L("Version %@", version)) }
        if let territory = review.territory { parts.append(CountryName.localized(territory)) }
        if let platform = review.platform { parts.append(platform == "IOS" ? "iOS" : platform.capitalized) }
        if let device = review.device, !device.isEmpty { parts.append(device) }
        if let date = review.reviewDate { parts.append(date.formatted(date: .abbreviated, time: .shortened)) }
        parts.append(ReviewLabels.priority(review.priority))
        return parts.joined(separator: " · ")
    }

    // MARK: Answer

    private func answerSection(_ detail: ReviewDetail) -> some View {
        Section {
            TextEditor(text: $model.text)
                .frame(minHeight: 140)
                .focused($answerFocused)
                .accessibilityIdentifier("review.answer")
                .accessibilityLabel(L("Your answer"))
                .overlay(alignment: .topLeading) {
                    if model.text.isEmpty {
                        Text(L("Write an answer…"))
                            .foregroundStyle(Palette.muted)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            if let max = detail.responseRules?.maxChars {
                Text(L("%lld of %lld characters", model.text.count, max))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(model.text.count > max ? Palette.danger : Palette.muted)
            }
            if let back = model.lastBacktranslation?.body, model.detail?.openDraft?.body == model.text {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Back-translation")).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                    Text(back).font(.callout)
                }
                .accessibilityIdentifier("review.backtranslation")
            }
            // Side by side, below each other in the largest text sizes (spec "Bedienungshilfen").
            AnswerToolsLayout {
                if !model.templates.isEmpty {
                    Menu {
                        ForEach(model.templates) { template in
                            Button(template.name) { Task { await model.use(template: template) } }
                        }
                    } label: {
                        Label(L("Template"), systemImage: "text.badge.plus")
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("review.template")
                }
                Button { Task { await model.requestAIDraft() } } label: {
                    Label(L("AI draft"), systemImage: "sparkles")
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                }
                .accessibilityIdentifier("review.ai")
                if model.isForeignLanguage {
                    Button { Task { await model.backtranslate() } } label: {
                        Label(L("Back-translate"), systemImage: "arrow.left.arrow.right")
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(model.text.isEmpty)
                }
            }
            .buttonStyle(.borderless)
            .labelStyle(.compact)
            .font(.subheadline)
            .fullRowSeparator()
            .disabled(model.busy || model.isOffline)
            Button {
                answerFocused = false
                Task { await model.publish() }
            } label: {
                HStack {
                    Spacer()
                    if model.isPublishing { ProgressView() } else {
                        Text(model.detail?.youCan?.needsApproval == true ? L("Submit for approval") : L("Publish"))
                            .fontWeight(.semibold)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.glassProminent)
            .dimmedWhenDisabled()
            .disabled(model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isPublishing || model.isOffline)
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityIdentifier("review.publish")
            if let reason = model.writesBlockedReason {
                Text(reason).font(.caption).foregroundStyle(Palette.muted)
            }
        } header: {
            Text(L("Your answer"))
        } footer: {
            if !model.text.isEmpty {
                Text(L("Your text stays on this device until you send or discard it."))
            }
        }
    }

    // MARK: Notes

    @ViewBuilder private func notesSection(_ detail: ReviewDetail) -> some View {
        if !detail.notes.isEmpty || model.canAddNotes {
            Section(L("Internal notes")) {
                ForEach(detail.notes) { note in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(note.body)
                        Text([note.userName, note.createdAt?.formatted(.relative(presentation: .named))].compactMap { $0 }
                            .joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(Palette.muted)
                    }
                }
                if model.canAddNotes {
                    if showsNoteField {
                        TextField(L("Note for your team"), text: $noteText, axis: .vertical)
                            .accessibilityIdentifier("review.noteField")
                        Button(L("Add note")) {
                            Task {
                                if await model.addNote(noteText) {
                                    noteText = ""
                                    showsNoteField = false
                                }
                            }
                        }
                        .disabled(noteText.trimmingCharacters(in: .whitespaces).isEmpty || model.busy || model.isOffline)
                    } else {
                        Button { showsNoteField = true } label: {
                            Label(L("Add note"), systemImage: "note.text.badge.plus")
                        }
                        .accessibilityIdentifier("review.addNote")
                    }
                }
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if sizeClass == .regular {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showsContext = !contextShown } label: { Label(L("Context"), systemImage: "sidebar.trailing") }
                    .accessibilityIdentifier("review.toggleContext")
            }
        }
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button(L("Done")) { answerFocused = false }
                .accessibilityIdentifier("review.keyboardDone")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if model.canClaim {
                    Button { Task { await model.claim() } } label: { Label(L("Claim"), systemImage: "person.badge.plus") }
                }
                if model.isMine {
                    Button { Task { await model.release() } } label: { Label(L("Release"), systemImage: "person.badge.minus") }
                }
                if model.canWork {
                    Menu(L("Priority")) {
                        ForEach(ReviewLabels.priorities, id: \.self) { priority in
                            Button {
                                Task { await model.setPriority(priority) }
                            } label: {
                                if model.detail?.review.priority == priority {
                                    Label(ReviewLabels.priority(priority), systemImage: "checkmark")
                                } else {
                                    Text(ReviewLabels.priority(priority))
                                }
                            }
                        }
                    }
                    if !model.allLabels.isEmpty {
                        Menu(L("Labels")) {
                            ForEach(model.allLabels) { label in
                                Button {
                                    Task { await model.toggle(label: label) }
                                } label: {
                                    if (model.detail?.review.labels ?? []).contains(where: { $0.id == label.id }) {
                                        Label(label.name, systemImage: "checkmark")
                                    } else {
                                        Text(label.name)
                                    }
                                }
                            }
                        }
                    }
                    if ["no_reply", "ignored"].contains(model.detail?.review.status ?? "") {
                        if model.canAddNotes {
                            Button { Task { await model.reopen() } } label: { Label(L("Reopen"), systemImage: "arrow.uturn.backward") }
                        }
                    } else if model.detail?.review.publishedResponse == nil {
                        Button { Task { await model.setStatus("no_reply") } } label: {
                            Label(L("Done without reply"), systemImage: "checkmark")
                        }
                        Button { Task { await model.setStatus("ignored") } } label: { Label(L("Ignore"), systemImage: "eye.slash") }
                    }
                }
                if !model.text.isEmpty {
                    Button(role: .destructive) { model.discardText() } label: {
                        Label(L("Discard answer"), systemImage: "trash")
                    }
                }
                Button {
                    var url = model.context.account.instance
                    url.append(path: "reviews/\(model.reviewID)")
                    openURL(url)
                } label: {
                    Label(L("Open in the web"), systemImage: "safari")
                }
            } label: {
                Label(L("Actions"), systemImage: "ellipsis.circle")
            }
            .disabled(model.detail == nil)
            .accessibilityIdentifier("review.actions")
        }
    }

    // MARK: Quality gate

    private func gateSheet(_ gate: QualityGate) -> some View {
        NavigationStack {
            Form {
                Section {
                    GateSummary(gate: gate)
                }
                if gate.warns {
                    Section {
                        Button(L("Publish anyway")) {
                            Task { await model.publish(acknowledgeWarning: true) }
                        }
                        .accessibilityIdentifier("gate.continue")
                    } footer: {
                        Text(L("Check the warnings. You can edit the text or publish it as it is."))
                    }
                } else if model.canOverrideGate {
                    Section {
                        TextField(L("Reason for the override"), text: $overrideReason, axis: .vertical)
                        Button(L("Publish with override"), role: .destructive) { confirmOverride = true }
                            .disabled(overrideReason.trimmingCharacters(in: .whitespaces).count < 8)
                    } footer: {
                        Text(L("As an admin you can publish a blocked answer. The reason needs at least 8 characters and is recorded."))
                    }
                } else {
                    Section {
                        Text(L("This answer can't be published as it is. Edit the text and try again."))
                            .accessibilityIdentifier("gate.blocked")
                    }
                }
            }
            .navigationTitle(gate.warns ? L("Quality gate: warning") : L("Quality gate: blocked"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Edit text")) { model.gate = nil }
                }
            }
            .confirmationDialog(L("Publish despite the block?"), isPresented: $confirmOverride, titleVisibility: .visible) {
                Button(L("Publish"), role: .destructive) {
                    Task { await model.publish(overrideReason: overrideReason) }
                }
                Button(L("Cancel"), role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct GateBox: Identifiable {
    let gate: QualityGate
    var id: String { gate.status + gate.issues.map(\.code).joined() }
}

/// The issues of a quality gate, most severe first.
public struct GateSummary: View {
    let gate: QualityGate

    public init(gate: QualityGate) {
        self.gate = gate
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            StatusBadge(title, tone: gate.blocks ? .critical : gate.warns ? .warning : .good)
            ForEach(gate.issues.sorted { $0.severity == "block" && $1.severity != "block" }) { issue in
                Label(issue.message, systemImage: issue.severity == "block" ? "xmark.octagon" : "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(issue.severity == "block" ? Palette.danger : Palette.warning)
            }
        }
        .accessibilityIdentifier("gate.summary")
    }

    var title: String {
        if gate.overriddenAt != nil { return L("Overridden") }
        return switch gate.status {
        case "block": L("Blocked")
        case "warning": L("Warning")
        default: L("Passed")
        }
    }
}

enum HistoryLabels {
    static func text(_ event: String) -> String {
        switch event {
        case "review.claimed", "review.assigned": L("Assigned")
        case "review.released", "review.unassigned": L("Assignment removed")
        case "review.status_changed": L("Status changed")
        case "review.priority_changed": L("Priority changed")
        case "review.snoozed": L("Snoozed")
        case "review.unsnoozed": L("Back in the queue")
        case "review.reopened": L("Reopened")
        case "review.sla_breached": L("Response time exceeded")
        case "review.sla_warning": L("Response time almost reached")
        case "review.labels_auto_classified": L("Labels assigned automatically")
        case "review.severity_escalated": L("Priority raised automatically")
        case "review.triaged": L("Sorted automatically")
        case "response.published", "review.response_published": L("Answer published")
        case "response.approval_requested": L("Submitted for approval")
        case "response.approved": L("Answer approved")
        case "draft.created", "review.draft_created": L("Draft saved")
        case "review.note_added": L("Note added")
        default: event.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: ".", with: ": ")
        }
    }
}

/// The tools under the answer: in a row while they fit, else below each other (large text, narrow windows).
private struct AnswerToolsLayout<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 24) { content }
            VStack(alignment: .leading, spacing: 4) { content }
        }
    }
}

/// Motion and haptics for the outcome of an action; its own step because the chain above is long for the type checker.
private struct OutcomeFeedback: ViewModifier {
    let notice: ReviewDetailModel.Notice?
    let error: String?

    func body(content: Content) -> some View {
        content
            .animation(.snappy, value: notice)
            .haptics(success: notice)
            .haptics(failure: error)
    }
}
