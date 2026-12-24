import Core
import DesignSystem
import Strings
import SwiftUI
import UIKit

/// One message: the user's on the left, the team's on the right, internal notes marked across the width, automatic
/// messages small in the middle.
struct MessageBubble: View {
    let message: SupportMessage
    let translation: String?
    let offersTranslation: Bool
    let image: (SupportAttachment) async -> Data?
    let open: (SupportAttachment) -> Void
    let translate: () -> Void

    var body: some View {
        if message.authorKind == "system" {
            Text(message.body ?? "")
                .font(.caption)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .accessibilityIdentifier("chat.system")
        } else if message.isNote {
            VStack(alignment: .leading, spacing: 6) {
                Label(L("Internal note"), systemImage: "lock.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.warning)
                content
                time
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Palette.warningBg, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.warning.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("chat.note")
        } else {
            HStack {
                if !message.isFromUser { Spacer(minLength: 40) }
                VStack(alignment: message.isFromUser ? .leading : .trailing, spacing: 6) {
                    VStack(alignment: .leading, spacing: 6) {
                        content
                        if let translation {
                            Divider()
                            Text(translation)
                                .font(.callout)
                                .foregroundStyle(Palette.textSecondary)
                                .accessibilityIdentifier("chat.translation")
                        }
                    }
                    .padding(12)
                    .background(message.isFromUser ? Palette.panel3 : Palette.accentSoft, in: .rect(cornerRadius: 16))
                    HStack(spacing: 8) {
                        time
                        if offersTranslation, translation == nil, message.body?.isEmpty == false {
                            Button(L("Translate"), action: translate)
                                .buttonStyle(.glass)
                                .controlSize(.small)
                                .accessibilityIdentifier("chat.translate")
                        }
                    }
                }
                if message.isFromUser { Spacer(minLength: 40) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(message.isFromUser ? "chat.message.user" : "chat.message.team")
        }
    }

    @ViewBuilder private var content: some View {
        if let body = message.body, !body.isEmpty {
            Text(body)
                .font(.body)
                .textSelection(.enabled)
        }
        if !message.attachments.isEmpty {
            HStack(spacing: 6) {
                ForEach(message.attachments) { attachment in
                    AttachmentThumbnail(attachment: attachment, image: image)
                        .onTapGesture { open(attachment) }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel(L("Image"))
                        .accessibilityIdentifier("chat.image")
                }
            }
        }
    }

    private var time: some View {
        Text(message.createdAt.formatted(date: .abbreviated, time: .shortened))
            .font(.caption2)
            .foregroundStyle(Palette.muted)
    }
}

/// An image of a message, loaded on demand.
struct AttachmentThumbnail: View {
    let attachment: SupportAttachment
    let image: (SupportAttachment) async -> Data?
    @State private var data: Data?

    var body: some View {
        Group {
            if let data, let picture = UIImage(data: data) {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(Palette.muted.opacity(0.15))
                    .overlay { Image(systemName: "photo").foregroundStyle(Palette.muted) }
            }
        }
        .frame(width: 120, height: 120)
        .clipShape(.rect(cornerRadius: 10))
        .task(id: attachment.id) { data = await image(attachment) }
    }
}

/// An image large, with pinch to zoom.
struct ImageViewer: View {
    let attachment: SupportAttachment
    let model: ChatModel
    @State private var data: Data?
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let data, let picture = UIImage(data: data) {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(scale)
                        .gesture(
                            MagnifyGesture()
                                .onChanged { scale = max(1, min(5, lastScale * $0.magnification)) }
                                .onEnded { _ in lastScale = scale })
                        .onTapGesture(count: 2) {
                            withAnimation { scale = scale > 1 ? 1 : 2.5 }
                            lastScale = scale
                        }
                        .accessibilityIdentifier("chat.zoomedImage")
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
        }
        .task { data = await model.image(attachment) }
    }
}

/// The system camera; returns the photo as JPEG.
struct CameraPicker: UIViewControllerRepresentable {
    let picked: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker

        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.9) {
                parent.picked(data)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
