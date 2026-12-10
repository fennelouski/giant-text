import Foundation

enum TVSignRoute: String {
    case preview, display, editor

    static let resumeWindow: TimeInterval = 18 * 60 * 60

    static func restored(lastOpened: TimeInterval, saved: String, now: TimeInterval) -> Self {
        let elapsed = now - lastOpened
        guard lastOpened > 0, elapsed >= 0, elapsed <= resumeWindow else { return .preview }
        return Self(rawValue: saved) ?? .preview
    }

    var remoteToggle: Self { self == .display ? .editor : .display }
}

#if os(tvOS)
import SwiftUI
import SwiftData
import UIKit

/// A TV surface rather than a scaled-up version of the touch editor.
struct TVSignStudio: View {
    private enum Target: Hashable { case sign, play, text, edit, appearance, undo, clear, display }

    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \TextDocument.lastModified, order: .reverse) private var documents: [TextDocument]
    @AppStorage("giantText.tv.lastOpened.v1") private var lastOpened: Double = 0
    @AppStorage("giantText.tv.route.v1") private var savedRoute = TVSignRoute.preview.rawValue
    @AppStorage("giantText.tv.backdrop.v1") private var backdrop: TVSignBackdrop = .solid
    @AppStorage("giantText.tv.stockPhotoID.v1") private var photoID = ""
    @AppStorage("giantText.tv.photoBlur.v1") private var photoBlur = 20
    @State private var stock: [TVStockPhoto] = []
    @State private var photo: UIImage?
    @State private var photoUnavailable = false
    @FocusState private var focus: Target?
    @State private var state = ContentViewState()
    @State private var actions: ContentViewActions?
    @State private var route: TVSignRoute = .preview
    @State private var activeVisit = false
    @State private var appearance = false
    @State private var clearing = false
    @State private var preferredTarget: Target?
    @State private var debugNow: TimeInterval?

    private let shellInk = Color(red: 0.068, green: 0.075, blue: 0.081)
    private let shellSurface = Color(red: 0.112, green: 0.125, blue: 0.132)
    private let paper = Color(red: 0.97, green: 0.95, blue: 0.90)
    private let focusGold = Color(red: 1, green: 0.79, blue: 0.38)

    private var signScheme: ColorScheme { state.appearanceMode.colorScheme ?? .dark }
    private var hasText: Bool { !state.attributedText.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var phrase: Binding<String> {
        Binding(get: { state.attributedText.string }, set: { value in
            guard value != state.attributedText.string else { return }
            let original = state.attributedText
            let replacement = NSAttributedString(string: value)
            state.attributedText = replacement
            actions?.updateDocument(attributedText: replacement)
            actions?.addToHistory(oldValue: original, newValue: replacement)
        })
    }

    var body: some View {
        Group {
            switch route {
            case .display: fullSign
            case .preview, .editor: studio
            }
        }
        .background(shellInk.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onPlayPauseCommand(perform: toggleRemoteMode)
        .onChange(of: phase, initial: true) { _, phase in
            if phase == .active { openVisit() }
            if phase == .background { activeVisit = false }
        }
        .onAppear {
            guard actions == nil else { return }
            let actions = ContentViewActions(state: state, modelContext: modelContext, documents: documents)
            self.actions = actions
            actions.ensureDocumentExists()
            actions.loadDocument()
            #if DEBUG
            applyFixture()
            #endif
            if phase == .active { openVisit() }
        }
        .onChange(of: route) { _, mode in
            guard activeVisit else { return }
            savedRoute = mode.rawValue
            resetFocus()
        }
        .task(id: backdrop == .photo ? photoID : nil) {
            await loadPhoto()
        }
        .sheet(isPresented: $appearance, onDismiss: { focus = .appearance }) {
            stylePanel
        }
        .confirmationDialog(LocalizationManager.clearText, isPresented: $clearing) {
            Button(LocalizationManager.clearText, role: .destructive) { phrase.wrappedValue = "" }
            Button(LocalizationManager.cancel, role: .cancel) {}
        }
        .alert("Couldn't Save Text", isPresented: Binding(
            get: { state.persistenceError != nil }, set: { if !$0 { state.persistenceError = nil } }
        )) {
            Button(LocalizationManager.ok, role: .cancel) { state.persistenceError = nil }
        } message: {
            Text(state.persistenceError ?? "")
        }
    }

    private var fullSign: some View {
        Button {
            move(to: .editor, focus: .text)
        } label: {
            sign(animated: true, emptyLabel: false, fillsScreen: true)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .focused($focus, equals: .display)
        .onExitCommand(perform: toggleRemoteMode)
        .defaultFocus($focus, .display)
        .accessibilityLabel(LocalizationManager.giantTextDisplay)
        .accessibilityValue(state.attributedText.string)
        .accessibilityIdentifier("TVFullSign")
    }

    private var studio: some View {
        VStack(spacing: 24) {
            Button {
                if route == .editor { focus = .text }
                else { move(to: .editor, focus: .text) }
            } label: {
                sign(animated: false, emptyLabel: true)
                    .clipShape(RoundedRectangle(cornerRadius: 26))
                    .overlay {
                        RoundedRectangle(cornerRadius: 26)
                            .strokeBorder(focus == .sign ? focusGold : paper.opacity(0.15),
                                          lineWidth: focus == .sign ? 5 : 1)
                    }
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .focused($focus, equals: .sign)
            .onExitCommand(perform: toggleRemoteMode)
            .accessibilityLabel(LocalizationManager.editText)
            .accessibilityValue(state.attributedText.string)
            .accessibilityIdentifier("TVSignPreview")
            .frame(maxHeight: .infinity)
            .shadow(color: .black.opacity(0.28), radius: 28, x: 0, y: 14)

            if route == .editor {
                TextField(LocalizationManager.editText, text: phrase)
                    .font(.system(size: 35, weight: .medium))
                    .foregroundStyle(paper)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 24)
                    .frame(height: 72)
                    .background(shellSurface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(focus == .text ? focusGold : paper.opacity(0.15),
                                          lineWidth: focus == .text ? 4 : 1)
                    }
                    .focused($focus, equals: .text)
                    .onExitCommand(perform: toggleRemoteMode)
                    .focusEffectDisabled()
                    .accessibilityIdentifier("TVTextField")
                    .onSubmit { focus = .play }
            }

            HStack(spacing: 18) {
                control(LocalizationManager.display, icon: "play.fill", target: .play, prominent: true) {
                    move(to: .display)
                }
                if route == .preview {
                    control(LocalizationManager.editText, icon: "pencil", target: .edit) {
                        move(to: .editor, focus: .text)
                    }
                }
                control(LocalizationManager.appearance, icon: "circle.lefthalf.filled", target: .appearance) {
                    appearance = true
                }
                if route == .editor {
                    control(LocalizationManager.undo, icon: "arrow.uturn.backward", target: .undo) {
                        actions?.undoLastChange()
                    }
                    .disabled(state.currentHistoryIndex <= 0)
                    control(LocalizationManager.clearText, icon: "trash", target: .clear) { clearing = true }
                        .disabled(!hasText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .defaultFocus($focus, .play)
    }

    private func sign(animated: Bool, emptyLabel: Bool, fillsScreen: Bool = false) -> some View {
        let actualTheme = state.currentTheme()
        let theme = backdrop == .solid ? actualTheme : ColorTheme(
            id: "TVBackdrop", name: "", lightBackground: actualTheme.lightBackground,
            lightText: CodableColor(.white), darkBackground: actualTheme.darkBackground, darkText: CodableColor(.white)
        )
        let background = TVBackdropView(selection: backdrop, base: actualTheme.backgroundColor(for: signScheme),
                                        photo: photo, blur: CGFloat(photoBlur), live: animated || appearance)
        let content = hasText ? state.attributedText
            : NSAttributedString(string: emptyLabel ? String(localized: "giant_text") : "")
        return AnimatedTextDisplay(
            attributedText: content,
            colorScheme: signScheme, theme: theme,
            animation: animated ? state.selectedAnimation : .none,
            intensity: state.animationIntensity, isClippingEnabled: state.isClippingEnabled,
            useSerifFont: state.useSerifFont, kerning: state.kerning,
            isBold: state.isBold, isItalicized: state.isItalicized
        )
        .opacity(hasText ? 1 : 0.38)
        .background {
            if fillsScreen { background.ignoresSafeArea() } else { background }
        }
        .accessibilityHidden(true)
    }

    private func control(_ title: LocalizedStringKey, icon: String, target: Target,
                         prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 27, weight: .semibold))
                .padding(.horizontal, 28)
                .frame(height: 67)
                .foregroundStyle(focus == target || prominent ? shellInk : paper)
                .background(focus == target ? focusGold : prominent ? paper : shellSurface,
                            in: RoundedRectangle(cornerRadius: 13))
                .overlay {
                    RoundedRectangle(cornerRadius: 13)
                        .strokeBorder(focus == target ? paper : paper.opacity(0.16), lineWidth: focus == target ? 2 : 1)
                }
                .opacity((target == .undo && state.currentHistoryIndex <= 0) || (target == .clear && !hasText) ? 0.43 : 1)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .focused($focus, equals: target)
        .onExitCommand(perform: toggleRemoteMode)
        .accessibilityIdentifier("TVControl.\(target)")
    }

    private var stylePanel: some View {
        @Bindable var styling = state
        return HStack(spacing: 44) {
            sign(animated: false, emptyLabel: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 26))
            ScrollView {
                VStack(alignment: .leading, spacing: 21) {
                    Text(LocalizationManager.appearance).font(.system(size: 51, weight: .semibold))
                    Picker("Background", selection: $backdrop) {
                        ForEach(TVSignBackdrop.allCases, id: \.self) { item in Text(item.title).tag(item) }
                    }
                    .accessibilityIdentifier("TVBackdropPicker")
                    if backdrop == .photo {
                        if !stock.isEmpty {
                            Picker("Photo", selection: $photoID) {
                                ForEach(stock) { item in Text(item.title).tag(item.id) }
                            }
                            if let current = stock.first(where: { $0.id == photoID }) {
                                Text(current.credit).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if photoUnavailable {
                            Button("Retry Photos") { Task { await loadPhoto() } }
                        }
                        Picker("Photo Blur", selection: $photoBlur) {
                            Text("None").tag(0)
                            Text("Low").tag(8)
                            Text("Medium").tag(20)
                            Text("High").tag(40)
                        }
                    }
                    Picker(LocalizationManager.themeSection, selection: $styling.selectedThemeId) {
                        ForEach(ColorTheme.allThemes) { theme in Text(theme.name).tag(theme.id) }
                    }
                    Toggle(LocalizationManager.randomThemeDaily, isOn: $styling.useRandomTheme)
                    Picker(LocalizationManager.appearance, selection: $styling.appearanceMode) {
                        ForEach(AppearanceMode.allCases, id: \.self) { mode in Text(mode.localizedName).tag(mode) }
                    }
                    Picker(LocalizationManager.animation, selection: $styling.selectedAnimation) {
                        ForEach(TextAnimation.allCases, id: \.self) { animation in
                            Text(animation.localizedName).tag(animation)
                        }
                    }
                    if state.selectedAnimation != .none {
                        Picker(LocalizationManager.intensity, selection: $styling.animationIntensity) {
                            Text("25%").tag(0.25); Text("50%").tag(0.5); Text("75%").tag(0.75); Text("90%").tag(0.9); Text("100%").tag(1.0)
                        }
                    }
                    Toggle(LocalizationManager.serifFont, isOn: $styling.useSerifFont)
                    Toggle(LocalizationManager.bold, isOn: $styling.isBold)
                    Toggle(LocalizationManager.italic, isOn: $styling.isItalicized)
                    Picker(LocalizationManager.letterSpacing, selection: $styling.kerning) {
                        ForEach([-10.0, -5.0, 0.0, 5.0, 10.0, 20.0, 30.0], id: \.self) { value in Text("\(Int(value))").tag(value) }
                    }
                    Button(LocalizationManager.done) { appearance = false }
                }
                .padding(12)
            }
            .frame(width: 560)
            .focusSection()
        }
        .padding(28)
        .padding(.horizontal, 28)
        .background(shellInk.ignoresSafeArea())
        .onExitCommand { appearance = false }
    }

    @MainActor
    private func loadPhoto() async {
        let selection = photoID
        guard backdrop == .photo else { return }
        photoUnavailable = false
        photo = TVStockPhoto.savedSelection(id: selection)
        do {
            if stock.isEmpty {
                let latest = try await TVStockPhoto.catalog()
                guard !Task.isCancelled, backdrop == .photo else { return }
                stock = latest
            }
            guard !Task.isCancelled else { return }
            if selection.isEmpty, let first = stock.first {
                photoID = first.id
                return
            }
            guard let item = stock.first(where: { $0.id == selection }) else {
                photoUnavailable = photo == nil
                return
            }
            if photo == nil {
                let decoded = try await item.loadImage()
                guard !Task.isCancelled, photoID == selection, backdrop == .photo else { return }
                item.saveSelection(decoded)
                photo = decoded
            }
        } catch {
            if !Task.isCancelled, backdrop == .photo, selection == photoID {
                photoUnavailable = photo == nil
            }
        }
    }

    private func toggleRemoteMode() {
        if clearing { clearing = false; return }
        if appearance { appearance = false; return }
        move(to: route.remoteToggle)
    }

    private func move(to mode: TVSignRoute, focus target: Target? = nil) {
        preferredTarget = target
        if route == mode { resetFocus(); return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { route = mode }
    }

    private func resetFocus() {
        focus = preferredTarget ?? (route == .display ? .display : .play)
        preferredTarget = nil
    }

    private func openVisit() {
        guard !activeVisit, actions != nil else { return }
        let now = debugNow ?? Date().timeIntervalSince1970
        let restored = TVSignRoute.restored(lastOpened: lastOpened, saved: savedRoute, now: now)
        activeVisit = true
        move(to: restored)
        lastOpened = now
        savedRoute = restored.rawValue
    }

    #if DEBUG
    private func applyFixture() {
        let args = ProcessInfo.processInfo.arguments
        func value(_ key: String) -> String? {
            guard let index = args.firstIndex(of: key), args.indices.contains(index + 1) else { return nil }
            return args[index + 1]
        }
        if let synthetic = value("--ss-text") {
            phrase.wrappedValue = synthetic
        }
        if let name = value("--tv-backdrop"), let option = TVSignBackdrop(rawValue: name) {
            backdrop = option
        }
        if let selection = value("--tv-photo") { photoID = selection }
        if let mode = value("--tv-last-mode"), let hours = value("--tv-hours-ago").flatMap(Double.init) {
            let now = Date().timeIntervalSince1970
            debugNow = now
            lastOpened = now - hours * 3600
            savedRoute = mode
        }
    }
    #else
    private func applyFixture() {}
    #endif
}
#endif
