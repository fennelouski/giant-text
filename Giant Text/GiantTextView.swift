//
//  GiantTextView.swift
//  Giant Text
//
//  Created by Nathan Fennel on 7/27/25.
//

import SwiftUI
#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
import UIKit
#endif

struct GiantTextView: View {
    @Binding var attributedText: NSAttributedString
    @Binding var fontSize: CGFloat
    let availableSize: CGSize
    @Binding var isEditing: Bool
    @Binding var selectedAnimation: TextAnimation
    @Binding var animationIntensity: Double
    @Binding var isClippingEnabled: Bool
    let useSerifFont: Bool
    let kerning: Double
    let showingWelcomeView: Bool
    #if os(iOS)
    let deviceOrientation: UIDeviceOrientation
    #endif
    @Binding var forceRecalculation: Bool
    @Binding var isBold: Bool
    @Binding var isItalicized: Bool
    let maxLines: Int
    let theme: ColorTheme
    let updateDocument: (NSAttributedString) -> Void
    let addToHistory: (NSAttributedString, NSAttributedString) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var isTextFieldFocused: Bool = false
    @State private var selectedRange: NSRange = NSRange(location: 0, length: 0)
    var body: some View {
        ZStack {
            // Background
            #if os(watchOS)
            Rectangle()
                .fill(Color.black) // Always dark mode on watch
            #else
            Rectangle()
                .fill(theme.backgroundColor(for: colorScheme))
            #endif
            
            if isEditing {
                // Rich text editing mode
                #if os(iOS) || os(tvOS) || os(visionOS)
                RichTextEditor(
                    attributedText: $attributedText,
                    selectedRange: $selectedRange,
                    isFocused: Binding(
                        get: { isTextFieldFocused },
                        set: { isTextFieldFocused = $0 }
                    ),
                    colorScheme: colorScheme,
                    theme: theme,
                    selectedAnimation: $selectedAnimation,
                    animationIntensity: $animationIntensity,
                    isBold: $isBold,
                    isItalicized: $isItalicized,
                    useSerifFont: useSerifFont,
                    onClear: { [self] in
                        let oldText = attributedText
                        attributedText = NSAttributedString(string: "")
                        updateDocument(attributedText)
                        addToHistory(oldText, attributedText)
                    },
                    onDone: {
                        isEditing = false
                        isTextFieldFocused = false
                    },
                    updateDocument: updateDocument,
                    addToHistory: addToHistory
                )
                .onChange(of: selectedRange) { _, _ in
                    // No longer need to update formatting state here
                }
                .onAppear {
                    // Only focus the text field if we're not showing the welcome screen
                    if !showingWelcomeView {
                        isTextFieldFocused = true
                    } else {
                        // Ensure text field is not focused when welcome screen is showing
                        isTextFieldFocused = false
                    }
                }
                #if os(visionOS)
                .overlay(alignment: .bottomTrailing) {
                    Button {
                        isEditing = false
                        isTextFieldFocused = false
                    } label: {
                        Label(LocalizationManager.done, systemImage: "checkmark")
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                            .font(.headline)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(24)
                    .accessibilityIdentifier("VisionDoneButton")
                }
                #endif
                #elseif os(macOS)
                TextEditor(text: Binding(
                    get: { attributedText.string },
                    set: { newValue in
                        attributedText = NSAttributedString(string: newValue)
                        updateDocument(attributedText)
                        addToHistory(attributedText, attributedText)
                    }
                ))
                .font(useSerifFont ? .custom("Times New Roman", size: 48) : .system(size: 48, weight: .regular, design: .default))
                .foregroundColor(theme.textColor(for: colorScheme))
                .multilineTextAlignment(.center)
                .onSubmit {
                    isEditing = false
                }
                #endif
            } else {
                // Text display mode with animations
                AnimatedTextDisplay(
                    attributedText: attributedText,
                    colorScheme: colorScheme,
                    theme: theme,
                    animation: selectedAnimation,
                    intensity: animationIntensity,
                    isClippingEnabled: isClippingEnabled,
                    useSerifFont: useSerifFont,
                    kerning: kerning,
                    isBold: isBold,
                    isItalicized: isItalicized,
                    onFit: { size in
                        if abs(fontSize - size) > 0.5 { fontSize = size }
                    }
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(LocalizationManager.giantTextDisplay)
                .accessibilityValue(attributedText.string)

                // Show "no text" label when there's no text in presentation mode
                if attributedText.string.isEmpty {
                    VStack {
                        HStack {
                            Spacer()
                            Text("No text")
                                .font(.system(size: 28, weight: .medium))
                                .foregroundColor(theme.textColor(for: colorScheme).opacity(0.3))
                                .padding(64)
                        }
                        Spacer()
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 1) {
            if !isEditing {
                // Handle single tap to edit directly
                isEditing.toggle()
            }
        }
        .onTapGesture(count: 2) {
            if !isEditing {
                // Handle double tap to edit directly
                isEditing.toggle()
            }
        }
        .onChange(of: forceRecalculation) { _, pending in
            if pending { forceRecalculation = false }
        }
        .onChange(of: isEditing) { _, newValue in
            if !newValue {
                isTextFieldFocused = false
            }
        }
        .onChange(of: showingWelcomeView) { _, newValue in
            if newValue {
                // Unfocus text field when welcome screen appears
                isTextFieldFocused = false
                isEditing = false
            }
        }
    }
}
