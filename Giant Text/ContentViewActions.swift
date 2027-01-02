//
//  ContentViewActions.swift
//  Giant Text
//
//  Created by Nathan Fennel on 7/27/25.
//

import SwiftUI
import SwiftData
#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
import UIKit
#endif
#if os(iOS) || os(watchOS) || os(visionOS)
import WidgetKit
#endif

class ContentViewActions {
    private let state: ContentViewState
    private let modelContext: ModelContext
    private var documents: [TextDocument]
    private var pendingDocumentSave: Task<Void, Never>?
    private var lastSavedText: NSAttributedString?
    
    init(state: ContentViewState, modelContext: ModelContext, documents: [TextDocument]) {
        self.state = state
        self.modelContext = modelContext
        self.documents = documents
    }
    
    // MARK: - Document Management
    func ensureDocumentExists() {
        guard documents.isEmpty else { return }
        do {
            documents = try modelContext.fetch(FetchDescriptor<TextDocument>(
                sortBy: [SortDescriptor(\.lastModified, order: .reverse)]
            ))
            if documents.isEmpty {
                let newDocument = TextDocument()
                modelContext.insert(newDocument)
                documents = [newDocument]
                try modelContext.save()
            }
        } catch {
            state.persistenceError = error.localizedDescription
        }
    }
    
    func loadDocument() {
        guard let document = documents.first else { return }
        if let data = document.richTextData {
            state.attributedText = (try? NSAttributedString(data: data, options: [:], documentAttributes: nil)) ?? NSAttributedString(string: document.text)
        } else {
            state.attributedText = NSAttributedString(string: document.text)
        }
        lastSavedText = state.attributedText
        // Initialize history with current text
        state.textHistory = [state.attributedText]
        state.currentHistoryIndex = 0
        
        // Save text for widget
        saveTextForWidget(attributedText: state.attributedText)
    }
    
    func scheduleEditingSave() {
        pendingDocumentSave?.cancel()
        pendingDocumentSave = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            self.updateDocument(attributedText: self.state.attributedText)
        }
    }

    func flushEditingSave() {
        updateDocument(attributedText: state.attributedText)
    }

    func updateDocument(attributedText: NSAttributedString) {
        pendingDocumentSave?.cancel()
        pendingDocumentSave = nil
        guard let document = documents.first, lastSavedText?.isEqual(to: attributedText) != true else { return }
        document.text = attributedText.string
        document.richTextData = try? attributedText.data(from: NSRange(location: 0, length: attributedText.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        document.lastModified = Date()
        do {
            try modelContext.save()
            lastSavedText = attributedText
            state.persistenceError = nil
        } catch {
            state.persistenceError = error.localizedDescription
        }
        
        // Save text for widget
        saveTextForWidget(attributedText: attributedText)
    }
    
    // MARK: - History Management
    func addToHistory(oldValue: NSAttributedString, newValue: NSAttributedString) {
        // Don't add to history if it's the same value (compare both text and attributes)
        guard !oldValue.isEqual(to: newValue) else { return }

        // Editor callbacks and SwiftUI can report the same change. Undo also
        // changes the binding, but already points at its history entry.
        if state.textHistory.indices.contains(state.currentHistoryIndex),
           state.textHistory[state.currentHistoryIndex].isEqual(to: newValue) {
            return
        }
        if state.textHistory.isEmpty {
            state.textHistory = [oldValue]
            state.currentHistoryIndex = 0
        }

        // Remove any history after current index (for redo functionality)
        if state.currentHistoryIndex < state.textHistory.count - 1 {
            state.textHistory.removeSubrange((state.currentHistoryIndex + 1)...)
        }

        state.textHistory.append(newValue)
        state.currentHistoryIndex = state.textHistory.count - 1

        // Limit history size to prevent memory issues
        if state.textHistory.count > 50 {
            state.textHistory.removeFirst()
            state.currentHistoryIndex -= 1
        }
    }
    
    func undoLastChange() {
        guard state.currentHistoryIndex > 0 else { return }

        state.currentHistoryIndex -= 1
        let previousText = state.textHistory[state.currentHistoryIndex]
        state.attributedText = previousText

        // Extract formatting state from attributed string
        #if os(iOS) || os(tvOS) || os(visionOS)
        if previousText.length > 0 {
            let attributes = previousText.attributes(at: 0, effectiveRange: nil)
            if let font = attributes[.font] as? UIFont {
                let traits = font.fontDescriptor.symbolicTraits
                state.isBold = traits.contains(.traitBold)
                state.isItalicized = traits.contains(.traitItalic)
            }
        }
        #endif

        updateDocument(attributedText: previousText)
    }
    
    // MARK: - UI Actions
    #if os(iOS)
    /// A native PasteButton supplies already-authorized text. Replace the whole
    /// sign, not an arbitrary caret selection, and record a single undo step.
    func replaceSignWithPastedText(_ strings: [String]) {
        let text = strings.joined(separator: "\n")
        guard !text.isEmpty, text != state.attributedText.string else { return }
        let oldText = state.attributedText
        let newText = NSAttributedString(string: text)
        state.attributedText = newText
        addToHistory(oldValue: oldText, newValue: newText)
        updateDocument(attributedText: newText)
    }
    #endif

    func handleTapToEdit() {
        state.isEditing.toggle()
    }
    
    func handleEscapeKey() {
        // Close any open menus or stop editing
        state.showingHelp = false
        state.showingOptionsMenu = false
        state.isEditing = false
    }
    
    func handleClearText() {
        let oldText = state.attributedText
        state.attributedText = NSAttributedString(string: "")
        updateDocument(attributedText: state.attributedText)
        addToHistory(oldValue: oldText, newValue: state.attributedText)
        state.showingOptionsMenu = false

        // Enter editing mode immediately after clearing so user can start typing
        state.isEditing = true
    }
    
    func handleUndo() {
        undoLastChange()
        state.showingOptionsMenu = false
    }
    
    func handleEditFromMenu() {
        state.showingOptionsMenu = false
        handleTapToEdit()
    }
    
    // MARK: - First Launch Logic
    func checkFirstLaunch() {
        #if !os(watchOS)
        let hasPressedGetStarted = UserDefaults.standard.bool(forKey: "hasPressedGetStarted")
        let lastLaunchDate = UserDefaults.standard.object(forKey: "lastLaunchDate") as? Date ?? Date.distantPast
        
        let thirtyDaysAgo = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date.distantPast
        let hasLaunchedRecently = lastLaunchDate > thirtyDaysAgo
        
        // Show welcome screen if user hasn't pressed "Get Started" OR hasn't launched in 30 days
        if !hasPressedGetStarted || !hasLaunchedRecently {
            state.showingWelcomeView = true
        }
        
        // Update last launch date
        UserDefaults.standard.set(Date(), forKey: "lastLaunchDate")
        #endif
    }
    
    // MARK: - Orientation Management
    #if os(iOS)
    func handleOrientationChange(oldOrientation: UIDeviceOrientation, newOrientation: UIDeviceOrientation) {
        // Only trigger recalculation for meaningful orientation changes
        let meaningfulOrientations: [UIDeviceOrientation] = [.portrait, .portraitUpsideDown, .landscapeLeft, .landscapeRight]

        if meaningfulOrientations.contains(oldOrientation) && meaningfulOrientations.contains(newOrientation) {
            // Use a delay to ensure all UI updates have completed after rotation
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                Task { @MainActor in
                    self.state.forceRecalculation = true
                }
            }
        }
    }
    #endif
    
    // MARK: - Welcome View Actions
    func dismissWelcomeView() {
        state.showingWelcomeView = false
    }
    
    func handleGetStarted() {
        state.showingWelcomeView = false
        state.isEditing = true
        UserDefaults.standard.set(true, forKey: "hasPressedGetStarted")
    }
    
    // MARK: - Widget Support
    func saveTextForWidget(attributedText: NSAttributedString) {
        // Use shared UserDefaults for widget communication
        let sharedDefaults = UserDefaults(suiteName: "group.com.fennel.Giant-Text")

        // Save as attributed string data for rich text support
        if let textData = try? NSKeyedArchiver.archivedData(withRootObject: attributedText, requiringSecureCoding: false) {
            sharedDefaults?.set(textData, forKey: "currentTextData")
        }

        // Also save as plain text as fallback
        sharedDefaults?.set(attributedText.string, forKey: "currentText")

        // Save font size for widget
        sharedDefaults?.set(state.fontSize, forKey: "fontSize")

        // Save formatting preferences
        sharedDefaults?.set(state.useSerifFont, forKey: "useSerifFont")
        sharedDefaults?.set(state.isBold, forKey: "isBold")
        sharedDefaults?.set(state.isItalicized, forKey: "isItalicized")

        // Trigger widget update
        #if os(iOS) || os(watchOS)
        WidgetCenter.shared.reloadAllTimelines()
        #elseif os(visionOS)
        // WidgetKit only reaches visionOS in 26.0; the app deploys back further.
        if #available(visionOS 26.0, *) {
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
    }
} 
