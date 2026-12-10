import PhotosUI
import SwiftUI

/// Нижняя панель: многострочный ввод, вложения, голосовой ввод, отправка/остановка.
struct ComposerView: View {
    @ObservedObject var vm: ChatViewModel
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var models: ModelStore
    @StateObject private var speech = SpeechInputService()
    @FocusState private var inputFocused: Bool

    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showConsent = false
    @State private var consentTarget: AttachTarget = .file
    @State private var speechBase = ""

    enum AttachTarget {
        case file
        case photo
    }

    private var supportsVision: Bool {
        models.model(withId: vm.currentConfig.model)?.supportsVision == true
    }

    var body: some View {
        VStack(spacing: 8) {
            if !vm.pendingAttachments.isEmpty || vm.isProcessingAttachment {
                pendingStrip
            }
            if let error = speech.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(Theme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(alignment: .bottom, spacing: 8) {
                attachMenu
                inputField
                sendButton
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity)
        .background(Theme.background.opacity(0.98).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Divider().opacity(0.4) }
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: DocumentTextExtractor.allowedTypes,
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { vm.attachDocument(from: url) }
            case .failure(let error):
                vm.showError(error)
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { item in
            guard let item else { return }
            photoItem = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    vm.attachImage(data: data)
                } else {
                    vm.showError(L("Не удалось загрузить изображение.", "Couldn't load the image."))
                }
            }
        }
        .onChange(of: speech.transcript) { transcript in
            guard speech.isRecording, !transcript.isEmpty else { return }
            vm.input = speechBase.isEmpty ? transcript : speechBase + " " + transcript
        }
        .onDisappear { speech.stop() }
        .alert(L("Отправка файлов в Groq", "Sending files to Groq"), isPresented: $showConsent) {
            Button(L("Понятно, продолжить", "I understand, continue")) {
                settings.fileConsentGiven = true
                let target = consentTarget
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { present(target) }
            }
            Button(L("Отмена", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("Текст документов (TXT, PDF, DOCX и др.) извлекается на устройстве и отправляется в Groq API вместе с вашим сообщением. Изображения отправляются только моделям с поддержкой изображений. Файлы не загружаются ни на какие другие серверы.",
                   "Document text (TXT, PDF, DOCX, etc.) is extracted on the device and sent to Groq API together with your message. Images are sent only to models that support them. Files are not uploaded to any other server."))
        }
    }

    // MARK: - Элементы

    private var pendingStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(vm.pendingAttachments) { attachment in
                    if attachment.kind == .image, let path = attachment.localPath {
                        ZStack(alignment: .topTrailing) {
                            AttachmentThumbnail(fileName: path, size: 64)
                            Button {
                                vm.removePendingAttachment(attachment)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(Color.white, Color.black.opacity(0.6))
                            }
                            .buttonStyle(.plain)
                            .padding(3)
                            .accessibilityLabel(L("Убрать изображение", "Remove image"))
                        }
                    } else {
                        AttachmentChip(attachment: attachment) { vm.removePendingAttachment(attachment) }
                    }
                }
                if vm.isProcessingAttachment {
                    ProgressView().padding(.horizontal, 12)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private var attachMenu: some View {
        Menu {
            Button {
                requestAttach(.file)
            } label: {
                Label(L("Документ (TXT, PDF, DOCX…)", "Document (TXT, PDF, DOCX…)"), systemImage: "doc.text")
            }
            if supportsVision {
                Button {
                    requestAttach(.photo)
                } label: {
                    Label(L("Изображение", "Image"), systemImage: "photo")
                }
            } else {
                Button {} label: {
                    Label(L("Изображения не поддерживаются этой моделью", "Images aren't supported by this model"), systemImage: "photo")
                }
                .disabled(true)
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(Theme.textPrimary)
                .frame(width: 40, height: 40)
                .background(Theme.card, in: Circle())
        }
        .disabled(vm.isGenerating)
        .accessibilityLabel(L("Прикрепить файл", "Attach file"))
    }

    private var inputField: some View {
        HStack(alignment: .bottom, spacing: 2) {
            TextField(L("Сообщение", "Message"), text: $vm.input, axis: .vertical)
                .lineLimit(1...6)
                .focused($inputFocused)
                .foregroundColor(Theme.textPrimary)
                .padding(.leading, 14)
                .padding(.vertical, 10)

            Button {
                toggleSpeech()
            } label: {
                Image(systemName: speech.isRecording ? "waveform.circle.fill" : "mic")
                    .font(.system(size: speech.isRecording ? 22 : 17))
                    .foregroundColor(speech.isRecording ? Theme.accent : Theme.textSecondary)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .padding(.trailing, 4)
            .padding(.bottom, 2)
            .accessibilityLabel(speech.isRecording ? L("Остановить диктовку", "Stop dictation") : L("Голосовой ввод", "Voice input"))
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .stroke(speech.isRecording ? Theme.accent : Theme.separator, lineWidth: 1))
    }

    @ViewBuilder
    private var sendButton: some View {
        if vm.isGenerating {
            Button {
                vm.stopGeneration()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(Theme.accentGradient, in: Circle())
            }
            .accessibilityLabel(L("Остановить генерацию", "Stop generating"))
        } else {
            Button {
                send()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 40, height: 40)
                    .background(vm.canSend ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.textSecondary.opacity(0.35)),
                                in: Circle())
            }
            .disabled(!vm.canSend)
            .accessibilityLabel(L("Отправить", "Send"))
        }
    }

    // MARK: - Действия

    private func send() {
        if speech.isRecording { speech.stop() }
        speechBase = ""
        vm.send()
    }

    private func toggleSpeech() {
        if speech.isRecording {
            speech.stop()
        } else {
            speechBase = vm.input.trimmed
            Task { await speech.start(languageCode: Lang.current) }
        }
    }

    private func requestAttach(_ target: AttachTarget) {
        if settings.fileConsentGiven {
            present(target)
        } else {
            consentTarget = target
            showConsent = true
        }
    }

    private func present(_ target: AttachTarget) {
        inputFocused = false
        switch target {
        case .file: showFileImporter = true
        case .photo: showPhotoPicker = true
        }
    }
}
