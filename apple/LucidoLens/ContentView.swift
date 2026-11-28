import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import Translation

struct ContentView: View {
    @Bindable var model: LensModel
    @State private var showSettings = CommandLine.arguments.contains("-demo-settings")
    @State private var photoItem: PhotosPickerItem?
    @State private var showFileImporter = false
    @FocusState private var editorFocused: Bool
    @State private var selection: TextSelection?

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    statusLine
                    inputCard
                    actionRow
                    resultArea.id("result")
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 16)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            // A finished answer often starts below the fold, on a phone almost always: bring it up.
            .onChange(of: model.phase) { _, phase in
                switch phase {
                case .result, .consent, .error, .blocked, .setup:
                    withAnimation { scroller.scrollTo("result", anchor: .top) }
                default: break
                }
            }
            }
            .navigationTitle("Lucido Lens")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showSettings = true } label: {
                        Label(L.t(.settings), systemImage: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(model: model)
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        model.setImage(OCR.cgImage(from: data))
                    }
                    photoItem = nil
                }
            }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.image]) { result in
                guard case let .success(url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) { model.setImage(OCR.cgImage(from: data)) }
            }
            .onDrop(of: [.image, .plainText], isTargeted: nil) { providers in
                handleDrop(providers)
            }
        }
        #if os(macOS)
        // Cmd+V anywhere in the window, including images, which the text box cannot take.
        .background {
            Button("") { pasteShortcut() }
                .keyboardShortcut("v", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .onAppear { if model.image == nil { editorFocused = true } }
        #endif
        .translationTask(translationConfiguration) { session in
            // Apple shows its own prompt to download the language files.
            try? await session.prepareTranslation()
            await model.translationDownloaded()
        }
        .task { await model.start() }
    }

    private var horizontalPadding: CGFloat {
        #if os(iOS)
        return 16
        #else
        return 24
        #endif
    }

    // MARK: Status

    private var statusLine: some View {
        HStack(spacing: 6) {
            Image(systemName: model.deviceOK ? "checkmark.shield" : "exclamationmark.shield")
                .foregroundStyle(model.deviceOK ? Color.green : Color.orange)
            Text(model.deviceLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(model.target.name)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Input

    @ViewBuilder
    private var inputCard: some View {
        if let image = model.image {
            imageLayout {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
                    .frame(maxWidth: imageMaxWidth, maxHeight: 160, alignment: .leading)
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.t(.imageInput)).font(.headline)
                    if let t = model.imageText, !t.isEmpty {
                        Text(t).font(.callout).foregroundStyle(.secondary).lineLimit(8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .padding(.trailing, 36)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .overlay(alignment: .topTrailing) { clearButton }
        } else {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $model.text, selection: $selection)
                    .font(.body)
                    .focused($editorFocused)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 140, maxHeight: 240)
                    .padding(8)
                    .padding(.trailing, model.text.isEmpty ? 0 : 28)
                if model.text.isEmpty {
                    Text(L.t(.inputPlaceholder))
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
            }
            .background(cardBackground)
            .overlay(alignment: .topTrailing) { if !model.text.isEmpty { clearButton } }
        }
    }

    /// Side by side on the Mac; on a phone the image goes on top so the read text gets the full width.
    private var imageLayout: AnyLayout {
        #if os(iOS)
        AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        #else
        AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        #endif
    }

    private var imageMaxWidth: CGFloat {
        #if os(iOS)
        .infinity
        #else
        160
        #endif
    }

    private var clearButton: some View {
        Button { model.clear() } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.title3)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.t(.clear))
        .help(L.t(.clear))
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 12)
            #if os(iOS)
            .fill(Color(uiColor: .secondarySystemBackground))
            #else
            .fill(Color(nsColor: .textBackgroundColor))
            #endif
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
    }

    // MARK: Actions

    private var actionRow: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button { paste() } label: {
                    Label(L.t(.paste), systemImage: "doc.on.clipboard").frame(maxWidth: .infinity)
                }
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(L.t(.chooseImage), systemImage: "photo").frame(maxWidth: .infinity)
                }
                #if os(macOS)
                .contextMenu { Button(L.t(.chooseImage)) { showFileImporter = true } }
                #endif
            }
            .buttonStyle(.bordered)
            .controlSize(.large)

            Button {
                editorFocused = false
                Task { await model.explain() }
            } label: {
                Text(L.t(.explain)).font(.headline).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.isBusy || (model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.image == nil))
            .keyboardShortcut(.return, modifiers: .command)
        }
    }

    // MARK: Result

    @ViewBuilder
    private var resultArea: some View {
        switch model.phase {
        case .idle:
            if model.text.isEmpty && model.image == nil { EmptyStateView() }
        case .readingImage:
            ProgressRow(text: L.t(.readingImage))
        case let .working(onDevice):
            ProgressRow(text: onDevice ? L.t(.workingDevice) : L.t(.workingCloud))
        case let .result(box):
            ResultView(box: box) { model.requestTranslationDownload() }
        case let .consent(info):
            ConsentView(info: info) { answer in Task { await model.answerConsent(answer) } }
        case let .blocked(message, canRetry):
            MessageCard(title: L.t(.blockedTitle), message: message, systemImage: "lock.shield",
                        actionTitle: canRetry ? L.t(.retry) : nil) { Task { await model.explain() } }
        case let .setup(message):
            MessageCard(title: L.t(.blockedTitle), message: message, systemImage: "apple.intelligence")
        case let .error(message):
            MessageCard(title: L.t(.errorTitle), message: message, systemImage: "exclamationmark.triangle")
        case .canceled:
            MessageCard(title: L.t(.cancel), message: L.t(.canceled), systemImage: "hand.raised")
        }
    }

    private var translationConfiguration: TranslationSession.Configuration? {
        model.translationRequest.map { TranslationSession.Configuration(source: $0.source, target: $0.target) }
    }

    // MARK: Input helpers

    private func paste() {
        #if os(iOS)
        if let img = UIPasteboard.general.image, let cg = img.cgImage {
            model.setImage(cg)
        } else if let s = UIPasteboard.general.string {
            model.setImage(nil)
            model.text = s
        }
        #else
        let pb = NSPasteboard.general
        if let img = NSImage(pasteboard: pb), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil),
           pb.string(forType: .string) == nil {
            model.setImage(cg)
        } else if let s = pb.string(forType: .string) {
            model.setImage(nil)
            model.text = s
        }
        #endif
    }

    #if os(macOS)
    /// Cmd+V. An image on the clipboard always becomes the input (the text box only takes text).
    /// Text goes in at the cursor when the box has focus, otherwise it fills the box.
    private func pasteShortcut() {
        let pb = NSPasteboard.general
        let hasImage = NSImage.canInit(with: pb) && pb.string(forType: .string) == nil
        if editorFocused && model.image == nil && !hasImage, let s = pb.string(forType: .string) {
            insertAtCursor(s)
        } else {
            paste()
            if model.image == nil { editorFocused = true }
        }
    }

    /// Replaces the selection (or inserts at the cursor) the way a normal paste does.
    private func insertAtCursor(_ s: String) {
        let text = model.text
        guard case let .selection(range)? = selection?.indices,
              range.lowerBound >= text.startIndex, range.upperBound <= text.endIndex else {
            model.text = text + s
            return
        }
        let start = text.distance(from: text.startIndex, to: range.lowerBound)
        var updated = text
        updated.replaceSubrange(range, with: s)
        // Clear the old selection first: setting text and selection in the same update makes the
        // text box restore its previous text. The cursor moves after the new text is in.
        selection = nil
        model.text = updated
        DispatchQueue.main.async {
            selection = TextSelection(insertionPoint: updated.index(updated.startIndex, offsetBy: start + s.count))
        }
    }
    #endif

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data, let cg = OCR.cgImage(from: data) else { return }
                Task { @MainActor in model.setImage(cg) }
            }
            return true
        }
        if provider.canLoadObject(ofClass: String.self) {
            _ = provider.loadObject(ofClass: String.self) { s, _ in
                guard let s else { return }
                Task { @MainActor in model.setImage(nil); model.text = s }
            }
            return true
        }
        return false
    }
}

struct EmptyStateView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L.t(.emptyTitle)).font(.headline)
            #if os(macOS)
            Text(L.t(.emptyBodyMac)).font(.callout).foregroundStyle(.secondary)
            #else
            Text(L.t(.emptyBodyPhone)).font(.callout).foregroundStyle(.secondary)
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }
}

struct ProgressRow: View {
    var text: String
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(text).foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }
}

struct MessageCard: View {
    var title: String
    var message: String
    var systemImage: String
    var actionTitle: String? = nil
    var action: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage).font(.headline)
            Text(message).font(.callout).foregroundStyle(.secondary)
            if let actionTitle {
                Button(actionTitle, action: action).buttonStyle(.bordered).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.5)))
    }
}
