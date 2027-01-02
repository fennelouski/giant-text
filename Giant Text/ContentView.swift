//
//  ContentView.swift
//  Giant Text
//
//  Created by Nathan Fennel on 7/27/25.
//

import SwiftUI
import SwiftData
#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
import UIKit
#endif
#if os(iOS)
import Translation
#endif
#if os(macOS)
import AppKit
#endif

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Query(sort: \TextDocument.lastModified, order: .reverse) private var documents: [TextDocument]
    
    @State private var state = ContentViewState()
    @State private var actions: ContentViewActions?
    #if os(iOS)
    @State private var translation = GiantSignTranslation()
    @State private var translationControlVisible = false
    #endif
    #if os(visionOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    init(state: ContentViewState = ContentViewState()) {
        _state = State(initialValue: state)
    }

    #if os(iOS) || os(visionOS)
    private var optionsDetents: Set<PresentationDetent> {
        #if DEBUG
        // Screenshot staging: pin the sheet open so the full theme grid is visible.
        if ProcessInfo.processInfo.arguments.contains("--ss-expand-theme") { return [.large] }
        #endif
        return [.medium, .large]
    }
    #endif
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Main content view
                #if os(iOS)
                MainContentView(
                    attributedText: $state.attributedText,
                    presentationText: translation.preview.map { NSAttributedString(string: $0.text) },
                    fontSize: $state.fontSize,
                    availableSize: geometry.size,
                    isEditing: $state.isEditing,
                    selectedAnimation: $state.selectedAnimation,
                    animationIntensity: $state.animationIntensity,
                    isClippingEnabled: $state.isClippingEnabled,
                    useSerifFont: state.useSerifFont,
                    kerning: state.kerning,
                    showingWelcomeView: state.showingWelcomeView,
                    deviceOrientation: state.deviceOrientation,
                    forceRecalculation: $state.forceRecalculation,
                    isBold: $state.isBold,
                    isItalicized: $state.isItalicized,
                    maxLines: state.maxLines,
                    theme: state.currentTheme(),
                    textRotation: state.textRotation,
                    updateDocument: { text in
                        actions?.updateDocument(attributedText: text)
                    },
                    addToHistory: { oldValue, newValue in
                        actions?.addToHistory(oldValue: oldValue, newValue: newValue)
                    }
                )
                #else
                MainContentView(
                    attributedText: $state.attributedText,
                    fontSize: $state.fontSize,
                    availableSize: geometry.size,
                    isEditing: $state.isEditing,
                    selectedAnimation: $state.selectedAnimation,
                    animationIntensity: $state.animationIntensity,
                    isClippingEnabled: $state.isClippingEnabled,
                    useSerifFont: state.useSerifFont,
                    kerning: state.kerning,
                    showingWelcomeView: state.showingWelcomeView,
                    forceRecalculation: $state.forceRecalculation,
                    isBold: $state.isBold,
                    isItalicized: $state.isItalicized,
                    maxLines: state.maxLines,
                    theme: state.currentTheme(),
                    textRotation: state.textRotation,
                    updateDocument: { text in
                        actions?.updateDocument(attributedText: text)
                    },
                    addToHistory: { oldValue, newValue in
                        actions?.addToHistory(oldValue: oldValue, newValue: newValue)
                    }
                )
                #endif
                
                // Portrait-only editing overlay for iPhone - REMOVED since device is always in portrait mode
                
                // Welcome view overlay (not shown on watchOS)
                #if !os(watchOS)
                if state.showingWelcomeView {
                    WelcomeView {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            state.showingWelcomeView = false
                        }
                    } onGetStarted: {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            state.showingWelcomeView = false
                        }
                        state.isEditing = true
                        UserDefaults.standard.set(true, forKey: "hasPressedGetStarted")
                    }
                    .allowsHitTesting(true)
                    .zIndex(1000)
                }
                #endif
            }
            .contentViewBackgroundModifiers(theme: state.currentTheme(), colorScheme: colorScheme)
            .contentViewOverlayModifiers(state: state, actions: actions ?? ContentViewActions(state: state, modelContext: modelContext, documents: documents))
            .contentViewModifiers(state: state, actions: actions ?? ContentViewActions(state: state, modelContext: modelContext, documents: documents))
            #if os(iOS)
            .overlay(alignment: .topLeading) {
                if !state.showingWelcomeView && (state.isEditing || translationControlVisible || translation.preview != nil || translation.busy) {
                    HStack(spacing: 8) {
                        if state.isEditing {
                            // The system owns clipboard access and availability.
                            PasteButton(payloadType: String.self) { strings in
                                actions?.replaceSignWithPastedText(strings)
                            }
                            .labelStyle(.titleAndIcon)
                            .controlSize(.large)
                            .tint(state.currentTheme().textColor(for: colorScheme))
                            .foregroundStyle(state.currentTheme().backgroundColor(for: colorScheme))
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("PasteSignButton")
                            .accessibilityHint("Replaces the sign with copied text. Undo restores the previous sign.")
                        }
                        translationToolbar
                        if !state.isEditing && translation.preview == nil && !translation.busy {
                            Button { translationControlVisible = false } label: {
                                Image(systemName: "xmark").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Hide translation control")
                        }
                    }
                    .padding()
                }
            }
            #endif
            .overlay(alignment: .topTrailing) {
                #if !os(visionOS)
                if state.isEditing && !state.showingWelcomeView {
                    overflowMenu
                    .buttonStyle(.bordered)
                    .padding()
                }
                #endif
            }
        }
        .contentViewPlatformModifiers(state: state, actions: actions ?? ContentViewActions(state: state, modelContext: modelContext, documents: documents))
        #if os(iOS)
        .translationTask(translation.configuration) { [request = translation.request] session in
            await translation.completeExplicit(session: session, for: request)
        }
        .onChange(of: state.attributedText) { _, value in translation.updateOriginal(value.string) }
        .onChange(of: state.isEditing) { _, editing in if editing { translation.restore() } }
        .onChange(of: translation.preview) { _, preview in
            if preview != nil { state.isEditing = false; translationControlVisible = true }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { translation.resume() }
            else if phase == .background { translation.suspend() }
        }
        .sheet(isPresented: $translation.showingPicker) {
            SignLanguagePicker(translation: translation)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert("Translation", isPresented: Binding(get: { translation.error != nil }, set: { if !$0 { translation.error = nil } })) {
            Button("OK", role: .cancel) { translation.error = nil }
        } message: { Text(translation.error ?? "") }
        #endif
        #if os(iOS)
        .statusBarHidden(!state.isEditing)
        .modifier(HomeIndicatorModifier(isEditing: state.isEditing))
        #endif
        .sheet(isPresented: $state.showingOptionsMenu) {
            OptionsMenuSheet(
                selectedAnimation: $state.selectedAnimation,
                animationIntensity: $state.animationIntensity,
                showingMarqueeTooltip: $state.showingMarqueeTooltip,
                isClippingEnabled: $state.isClippingEnabled,
                useSerifFont: $state.useSerifFont,
                kerning: $state.kerning,
                maxLines: $state.maxLines,
                selectedThemeId: $state.selectedThemeId,
                useRandomTheme: $state.useRandomTheme,
                appearanceMode: $state.appearanceMode,
                textRotation: $state.textRotation,
                onEdit: {
                    state.showingOptionsMenu = false
                    actions?.handleTapToEdit()
                },
                onClear: {
                    actions?.handleClearText()
                },
                onUndo: {
                    actions?.handleUndo()
                },
                canUndo: state.currentHistoryIndex > 0,
                currentTheme: state.currentTheme()
            )
            #if os(iOS) || os(visionOS)
            .presentationDetents(optionsDetents)
            .presentationDragIndicator(.visible)
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { actions?.flushEditingSave() }
        }
        .preferredColorScheme(state.appearanceMode.colorScheme)
        .sheet(isPresented: $state.showingHelp) {
            NavigationStack {
                ControlsHelpView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button { state.showingHelp = false } label: {
                                Label(LocalizationManager.close, systemImage: "xmark")
                                    .labelStyle(.iconOnly)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityIdentifier("CloseHelpButton")
                        }
                    }
            }
            #if os(macOS)
            .frame(minWidth: 360, idealWidth: 480, minHeight: 420)
            #endif
        }
        #if os(visionOS)
        .frame(minWidth: 640, minHeight: 420)
        .ornament(attachmentAnchor: .scene(.bottom)) {
            if !state.showingWelcomeView {
                HStack(spacing: 20) {
                    Button {
                        openWindow(id: "live-sign", value: UUID())
                    } label: {
                        Label("Open live display", systemImage: "rectangle.on.rectangle")
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .help("Open live display")
                    Button {
                        state.isEditing.toggle()
                    } label: {
                        Label(state.isEditing ? "Present text" : "Edit text", systemImage: state.isEditing ? "textformat.size" : "pencil")
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .help(state.isEditing ? "Present text" : "Edit text")
                    overflowMenu
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .glassBackgroundEffect(in: Capsule())
            }
        }
        #endif
        .alert("Couldn't Save Text", isPresented: Binding(
            get: { state.persistenceError != nil },
            set: { if !$0 { state.persistenceError = nil } }
        )) {
            Button("OK", role: .cancel) { state.persistenceError = nil }
        } message: {
            Text(state.persistenceError ?? "")
        }
        .onAppear {
            let actions = ContentViewActions(state: state, modelContext: modelContext, documents: documents)
            self.actions = actions
            actions.ensureDocumentExists()
            actions.loadDocument()
            #if DEBUG
            applyScreenshotArgumentsIfNeeded()
            #endif
            #if os(iOS)
            translation.updateOriginal(state.attributedText.string)
            #endif
        }
    }

    #if os(iOS)
    private var translationToolbar: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                if translation.busy { ProgressView().tint(state.currentTheme().backgroundColor(for: colorScheme)) }
                else { Text(GiantSignTranslation.flag(translation.preview?.target ?? translation.target)) }
                Text(translation.preview != nil ? "Original" : "Translate")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            // Exclusive gesture recognition means the long press cannot also translate.
            .gesture(LongPressGesture(minimumDuration: 0.45).exclusively(before: TapGesture()).onEnded { result in
                switch result {
                case .first: translation.showPicker()
                case .second: translation.toggle()
                }
            })
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(translation.preview != nil ? "Restore original sign" : "Translate to \(GiantSignTranslation.name(translation.target))")
            .accessibilityHint("Touch and hold to choose a language. Tap again to restore the original.")
            .accessibilityIdentifier("TranslateSignButton")
            .accessibilityAction { translation.toggle() }
            .accessibilityAction(named: Text("Choose language")) { translation.showPicker() }
            Divider().frame(height: 22).overlay(state.currentTheme().backgroundColor(for: colorScheme).opacity(0.65))
            Button { translation.showPicker() } label: {
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose translation language")
            .accessibilityIdentifier("TranslationLanguagePickerButton")
        }
        .foregroundStyle(state.currentTheme().backgroundColor(for: colorScheme))
        .background(state.currentTheme().textColor(for: colorScheme), in: Capsule())
    }
    #endif

    private var overflowMenu: some View {
        Menu {
            Button { state.isEditing.toggle() } label: {
                Label(state.isEditing ? LocalizationManager.done : LocalizationManager.editText, systemImage: state.isEditing ? "checkmark" : "pencil")
            }
            Button { actions?.handleUndo() } label: {
                Label(LocalizationManager.undo, systemImage: "arrow.uturn.backward")
            }
            .disabled(state.currentHistoryIndex <= 0)
            Button(role: .destructive) { actions?.handleClearText() } label: {
                Label(LocalizationManager.clearText, systemImage: "trash")
            }
            Divider()
            Button { state.showingOptionsMenu = true } label: {
                Label("Settings", systemImage: "slider.horizontal.3")
            }
            Button { state.showingHelp = true } label: {
                Label("Help", systemImage: "questionmark.circle")
            }
            .accessibilityIdentifier("HelpMenuItem")
        } label: {
            Label(LocalizationManager.options, systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
        }
        .help(LocalizationManager.options)
        .accessibilityIdentifier("OverflowMenu")
    }

    #if DEBUG
    /// Test-only hook used to stage deterministic App Store screenshots.
    private func applyScreenshotArgumentsIfNeeded() {
        let args = ProcessInfo.processInfo.arguments
        func value(after flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        guard args.contains(where: { $0.hasPrefix("--ss-") }) else { return }

        // Stop checkFirstLaunch() from re-showing the welcome overlay after this runs.
        UserDefaults.standard.set(true, forKey: "hasPressedGetStarted")
        UserDefaults.standard.set(Date(), forKey: "lastLaunchDate")

        state.showingWelcomeView = false
        state.isEditing = false
        if let text = value(after: "--ss-text") {
            let attributed = NSAttributedString(string: text)
            state.attributedText = attributed
            // Persist it too, so a later loadDocument() doesn't overwrite it.
            actions?.updateDocument(attributedText: attributed)
        }
        if let theme = value(after: "--ss-theme") {
            state.selectedThemeId = theme
        }
        if let animation = value(after: "--ss-animation"),
           let parsed = TextAnimation(rawValue: animation) {
            state.selectedAnimation = parsed
        }
        if args.contains("--ss-options") {
            state.showingOptionsMenu = true
        }
    }
    #endif
}

#Preview {
    ContentView()
        .modelContainer(for: TextDocument.self, inMemory: true)
}
