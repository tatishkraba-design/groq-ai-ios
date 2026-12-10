import SwiftUI

struct MessageActions {
    var copy: (Message) -> Void
    var select: (Message) -> Void
    var edit: (Message) -> Void
    var regenerate: (Message) -> Void
    var delete: (Message) -> Void
}

/// Одно сообщение в ленте. Equatable — чтобы при стриминге перерисовывалось только изменившееся сообщение.
struct MessageRow: View, Equatable {
    let message: Message
    let renderMarkdown: Bool
    let canRegenerate: Bool
    let isReasoning: Bool
    let actions: MessageActions

    nonisolated static func == (lhs: MessageRow, rhs: MessageRow) -> Bool {
        lhs.message == rhs.message
            && lhs.renderMarkdown == rhs.renderMarkdown
            && lhs.canRegenerate == rhs.canRegenerate
            && lhs.isReasoning == rhs.isReasoning
    }

    var body: some View {
        if message.role == .user {
            userBody
        } else {
            assistantBody
        }
    }

    // MARK: - Пользователь

    private var userBody: some View {
        HStack(alignment: .top) {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 6) {
                if !message.attachments.isEmpty {
                    AttachmentStrip(attachments: message.attachments)
                }
                if !message.content.isEmpty {
                    Text(message.content)
                        .font(.body)
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .contextMenu { userMenu }
                }
                Text(Fmt.time(message.createdAt))
                    .font(.caption2)
                    .foregroundColor(Theme.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var userMenu: some View {
        Button { actions.copy(message) } label: { Label(L("Копировать", "Copy"), systemImage: "doc.on.doc") }
        Button { actions.select(message) } label: { Label(L("Выделить текст", "Select text"), systemImage: "text.cursor") }
        Button { actions.edit(message) } label: { Label(L("Редактировать", "Edit"), systemImage: "pencil") }
        Button(role: .destructive) { actions.delete(message) } label: { Label(L("Удалить", "Delete"), systemImage: "trash") }
    }

    // MARK: - Ассистент

    private var assistantBody: some View {
        HStack(alignment: .top, spacing: 10) {
            LogoView(size: 26)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 8) {
                assistantContent

                if message.status == .failed {
                    ErrorCard(text: message.errorText ?? L("Ошибка генерации.", "Generation error."),
                              retry: canRegenerate ? { actions.regenerate(message) } : nil)
                }
                if message.status == .cancelled {
                    Label(L("Генерация остановлена", "Generation stopped"), systemImage: "stop.circle")
                        .font(.caption)
                        .foregroundColor(Theme.textSecondary)
                }
                if message.status != .streaming {
                    footer
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var assistantContent: some View {
        let parts = ThinkingParser.split(message.content)
        if message.status == .streaming && message.content.isEmpty {
            TypingIndicator(label: isReasoning ? L("Модель рассуждает…", "Reasoning…") : nil)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if let thinking = parts.thinking, !thinking.isEmpty {
                    ThinkingDisclosure(text: thinking, inProgress: parts.answer.isEmpty && message.status == .streaming)
                }
                if !parts.answer.isEmpty {
                    Group {
                        if renderMarkdown {
                            MarkdownView(text: parts.answer)
                        } else {
                            Text(parts.answer).font(.body).foregroundColor(Theme.textPrimary)
                        }
                    }
                    .contentShape(Rectangle())
                    .contextMenu { assistantMenu }
                }
            }
        }
    }

    @ViewBuilder
    private var assistantMenu: some View {
        Button { actions.copy(message) } label: { Label(L("Копировать", "Copy"), systemImage: "doc.on.doc") }
        Button { actions.select(message) } label: { Label(L("Выделить текст", "Select text"), systemImage: "text.cursor") }
        if canRegenerate {
            Button { actions.regenerate(message) } label: { Label(L("Повторить генерацию", "Regenerate"), systemImage: "arrow.clockwise") }
        }
        Button(role: .destructive) { actions.delete(message) } label: { Label(L("Удалить", "Delete"), systemImage: "trash") }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(Fmt.time(message.createdAt))
            if let model = message.modelId {
                Text(GroqModel.displayName(for: model)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if !message.content.isEmpty {
                footerButton("doc.on.doc", L("Копировать", "Copy")) { actions.copy(message) }
                footerButton("text.cursor", L("Выделить текст", "Select text")) { actions.select(message) }
            }
            if canRegenerate {
                footerButton("arrow.clockwise", L("Повторить генерацию", "Regenerate")) { actions.regenerate(message) }
            }
        }
        .font(.caption2)
        .foregroundColor(Theme.textSecondary)
    }

    private func footerButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.footnote)
                .foregroundColor(Theme.textSecondary)
                .frame(width: 30, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - Вспомогательные элементы

struct ErrorCard: View {
    let text: String
    let retry: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(Theme.danger)
                Text(text)
                    .font(.subheadline)
                    .foregroundColor(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let retry {
                Button(action: retry) {
                    Label(L("Повторить", "Retry"), systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundColor(Theme.accent)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.danger.opacity(0.3), lineWidth: 1))
    }
}

struct TypingIndicator: View {
    var label: String?
    @State private var phase = 0
    private let timer = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 7, height: 7)
                        .opacity(phase == index ? 1 : 0.3)
                        .scaleEffect(phase == index ? 1.15 : 1)
                }
            }
            if let label {
                Text(label).font(.footnote).foregroundColor(Theme.textSecondary)
            }
        }
        .padding(.vertical, 8)
        .onReceive(timer) { _ in
            withAnimation(.easeInOut(duration: 0.25)) { phase = (phase + 1) % 3 }
        }
        .accessibilityLabel(L("Идёт генерация ответа", "Generating reply"))
    }
}

struct ThinkingDisclosure: View {
    let text: String
    let inProgress: Bool
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "brain")
                    Text(inProgress ? L("Модель рассуждает…", "Reasoning…") : L("Ход рассуждений", "Reasoning"))
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.bold))
                }
                .font(.footnote.weight(.medium))
                .foregroundColor(Theme.textSecondary)
            }
            .buttonStyle(.plain)
            if expanded {
                Text(text)
                    .font(.footnote)
                    .foregroundColor(Theme.textSecondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}

struct AttachmentStrip: View {
    let attachments: [Attachment]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(attachments) { attachment in
                switch attachment.kind {
                case .image:
                    if let path = attachment.localPath {
                        AttachmentThumbnail(fileName: path, size: 120)
                    } else {
                        AttachmentChip(attachment: attachment)
                    }
                case .document:
                    AttachmentChip(attachment: attachment)
                }
            }
        }
    }
}

struct AttachmentChip: View {
    let attachment: Attachment
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: attachment.kind == .image ? "photo" : "doc.text")
                .foregroundColor(Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(attachment.fileName)
                    .font(.caption.weight(.medium))
                    .foregroundColor(Theme.textPrimary)
                    .lineLimit(1)
                Text(attachment.truncated ? L("обрезан", "truncated") : Fmt.bytes(Int64(attachment.byteSize)))
                    .font(.caption2)
                    .foregroundColor(Theme.textSecondary)
            }
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill").foregroundColor(Theme.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Убрать вложение", "Remove attachment"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: 220, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Миниатюра изображения: декодируется в уменьшенном виде вне главного потока.
struct AttachmentThumbnail: View {
    let fileName: String
    var size: CGFloat = 120
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo").foregroundColor(Theme.textSecondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .task(id: fileName) {
            let url = AttachmentStore.url(for: fileName)
            let maxPixel = size * displayScale
            image = await Task.detached(priority: .utility) {
                ImageAttachmentProcessor.thumbnail(at: url, maxPixel: maxPixel)
            }.value
        }
        .accessibilityLabel(L("Изображение", "Image"))
    }
}
