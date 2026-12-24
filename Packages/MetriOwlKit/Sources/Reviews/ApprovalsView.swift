import Core
import DesignSystem
import Strings
import SwiftUI

public struct ApprovalsView: View {
    @State private var model: ApprovalsModel
    @State private var overrideReason = ""

    public init(model: ApprovalsModel) {
        _model = State(initialValue: model)
    }

    public var body: some View {
        List {
            if let notice = model.notice {
                Label(notice, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Palette.success)
                    .accessibilityIdentifier("approvals.notice")
            }
            if model.items.isEmpty {
                if model.isLoading && !model.loaded {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else {
                    EmptyState(L("Nothing to approve"), message: L("No answer is waiting for your approval."))
                        .listRowSeparator(.hidden)
                        .accessibilityIdentifier("approvals.empty")
                }
            }
            ForEach(model.items) { item in
                Section {
                    NavigationLink(value: ReviewsRoute.review(item.review.id)) {
                        ReviewRow(item: item.review)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("Answer")).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                        Text(item.body)
                        if let gate = item.qualityGate { GateSummary(gate: gate) }
                        if let name = item.requestedByName {
                            Text(L("Submitted by %@", name)).font(.caption).foregroundStyle(Palette.muted)
                        }
                    }
                    Button {
                        Task { await model.approve(item) }
                    } label: {
                        HStack {
                            Spacer()
                            if model.approving == item.id { ProgressView() } else { Text(L("Approve and publish")).fontWeight(.semibold) }
                            Spacer()
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .dimmedWhenDisabled()
                    .disabled(model.approving != nil)
                    .accessibilityIdentifier("approvals.approve")
                }
            }
        }
        .navigationTitle(L("Approvals"))
        .haptics(success: model.notice)
        .haptics(failure: model.message)
        .task { await model.load() }
        .refreshable { await model.load() }
        .alert(L("Couldn't do that"), isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(model.message ?? "")
        }
        .sheet(isPresented: Binding(get: { model.gate != nil }, set: { if !$0 { model.gate = nil } })) {
            if let pending = model.gate, let item = model.items.first(where: { $0.id == pending.draftID }) {
                gateSheet(item, gate: pending.gate)
            }
        }
    }

    private func gateSheet(_ item: PendingApproval, gate: QualityGate) -> some View {
        NavigationStack {
            Form {
                Section { GateSummary(gate: gate) }
                if gate.warns {
                    Button(L("Publish anyway")) { Task { await model.approve(item, acknowledgeWarning: true) } }
                } else if model.canOverrideGate {
                    Section {
                        TextField(L("Reason for the override"), text: $overrideReason, axis: .vertical)
                        Button(L("Publish with override"), role: .destructive) {
                            Task { await model.approve(item, overrideReason: overrideReason) }
                        }
                        .disabled(overrideReason.trimmingCharacters(in: .whitespaces).count < 8)
                    } footer: {
                        Text(L("As an admin you can publish a blocked answer. The reason needs at least 8 characters and is recorded."))
                    }
                }
            }
            .navigationTitle(gate.warns ? L("Quality gate: warning") : L("Quality gate: blocked"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { model.gate = nil } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
