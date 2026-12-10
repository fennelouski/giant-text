//
//  RichTextEditor.swift
//  Giant Text
//
//  Created by Nathan Fennel on 7/27/25.
//

import SwiftUI
#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
import UIKit
#endif

#if os(tvOS)
struct RichTextEditor: View {
    @Binding var attributedText: NSAttributedString
    @Binding var isFocused: Bool
    let colorScheme: ColorScheme
    let theme: ColorTheme
    @Binding var selectedAnimation: TextAnimation
    @Binding var animationIntensity: Double
    @Binding var isBold: Bool
    @Binding var isItalicized: Bool
    let useSerifFont: Bool
    let onClear: () -> Void
    let onDone: () -> Void
    let updateDocument: (NSAttributedString) -> Void
    let addToHistory: (NSAttributedString, NSAttributedString) -> Void

    var body: some View {
        VStack {
            // tvOS-compatible text editor
            TextField("", text: Binding(
                get: { attributedText.string },
                set: { newValue in
                    attributedText = NSAttributedString(string: newValue)
                }
            ))
            .font(useSerifFont ? .custom("Times New Roman", size: 48) : .system(size: 48, weight: .regular))
            .foregroundColor(theme.textColor(for: colorScheme))
            .multilineTextAlignment(.center)
            .textFieldStyle(PlainTextFieldStyle())
            .onSubmit {
                onDone()
            }
            
            // tvOS toolbar
            HStack {
                Button(action: {
                    selectedAnimation = selectedAnimation == .none ? .bloom : .none
                }) {
                    Image(systemName: selectedAnimation.icon)
                        .foregroundColor(.blue)
                }
                .accessibilityLabel(LocalizationManager.textAnimation)
                .accessibilityValue(selectedAnimation.localizedName)
                
                Button(action: {
                    // Toggle bold - simplified for tvOS
                    let mutableText = NSMutableAttributedString(attributedString: attributedText)
                    let font = UIFont.systemFont(ofSize: 16, weight: isBold ? .regular : .bold)
                    mutableText.addAttribute(.font, value: font, range: NSRange(location: 0, length: mutableText.length))
                    attributedText = mutableText
                    isBold.toggle()
                }) {
                    Image(systemName: "bold")
                        .foregroundColor(isBold ? .blue : theme.textColor(for: colorScheme))
                }
                .accessibilityLabel(LocalizationManager.bold)
                .accessibilityAddTraits(isBold ? .isSelected : [])

                Button(action: {
                    // Toggle italic - simplified for tvOS
                    let mutableText = NSMutableAttributedString(attributedString: attributedText)
                    let font = UIFont.italicSystemFont(ofSize: 16)
                    mutableText.addAttribute(.font, value: font, range: NSRange(location: 0, length: mutableText.length))
                    attributedText = mutableText
                    isItalicized.toggle()
                }) {
                    Image(systemName: "italic")
                        .foregroundColor(isItalicized ? .blue : theme.textColor(for: colorScheme))
                }
                .accessibilityLabel(LocalizationManager.italic)
                .accessibilityAddTraits(isItalicized ? .isSelected : [])
                
                Button(action: onClear) {
                    Image(systemName: "trash")
                        .foregroundColor(.red)
                }
                .accessibilityLabel(LocalizationManager.clearTextAccessibility)
                
                Spacer()
                
                Button(action: onDone) {
                    Label(LocalizationManager.done, systemImage: "checkmark")
                        .labelStyle(.iconOnly)
                }
                .foregroundColor(.blue)
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(colorScheme == .dark ? Color.gray.opacity(0.3) : Color.gray.opacity(0.1))
            )
        }
    }
}
#elseif os(iOS) || os(watchOS) || os(visionOS)
struct RichTextEditor: UIViewRepresentable {
    @Binding var attributedText: NSAttributedString
    @Binding var isFocused: Bool
    let colorScheme: ColorScheme
    let theme: ColorTheme
    @Binding var selectedAnimation: TextAnimation
    @Binding var animationIntensity: Double
    @Binding var isBold: Bool
    @Binding var isItalicized: Bool
    let useSerifFont: Bool
    let onClear: () -> Void
    let onDone: () -> Void
    let updateDocument: (NSAttributedString) -> Void
    let addToHistory: (NSAttributedString, NSAttributedString) -> Void

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.backgroundColor = .clear
        textView.textColor = UIColor(theme.textColor(for: colorScheme))
        
        // Disable autoresizing mask to prevent constraint conflicts
        textView.translatesAutoresizingMaskIntoConstraints = false
        
        // Create the appropriate font based on formatting state
        let largeFont = createFontForCurrentState()
        textView.font = largeFont
        
        // Center the text
        textView.textAlignment = .center
        
        textView.isScrollEnabled = true
        textView.isEditable = true
        
        // Add safe area insets to the text view
        textView.contentInset = UIEdgeInsets(
            top: 0,
            left: 0,
            bottom: 0,
            right: 0
        )
        
        // Use actual safe area insets with additional padding
        let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        let window = windowScene?.windows.first
        let safeAreaInsets = window?.safeAreaInsets ?? UIEdgeInsets.zero
        textView.textContainerInset = UIEdgeInsets(
            top: safeAreaInsets.top + 40, // Top safe area + extra padding
            left: safeAreaInsets.left + 30, // Left safe area + extra padding
            bottom: safeAreaInsets.bottom + 30, // Bottom safe area + extra padding
            right: safeAreaInsets.right + 30  // Right safe area + extra padding
        )
        
        // Convert attributed text to plain text for editing
        let plainText = attributedText.string
        textView.text = plainText
        textView.accessibilityIdentifier = "GiantTextEditor"
        textView.autocapitalizationType = .allCharacters
        
        // Set up input accessory view (visionOS has no input accessory views)
        #if !os(visionOS)
        textView.inputAccessoryView = context.coordinator.createInputAccessoryView()
        #endif

        // Store reference to text view in coordinator
        context.coordinator.textView = textView
        context.coordinator.updateAccessoryAppearance()
        
        return textView
    }
    
    private func createFontForCurrentState() -> UIFont {
        if useSerifFont {
            // Use system serif font to match the display font
            let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .body)
                .withDesign(.serif)?
                .withSymbolicTraits(getSymbolicTraits()) ?? UIFontDescriptor.preferredFontDescriptor(withTextStyle: .body)
            return UIFont(descriptor: descriptor, size: 48)
        } else {
            // Use system font
            let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .body)
                .withSymbolicTraits(getSymbolicTraits()) ?? UIFontDescriptor.preferredFontDescriptor(withTextStyle: .body)
            return UIFont(descriptor: descriptor, size: 48)
        }
    }

    private func getSymbolicTraits() -> UIFontDescriptor.SymbolicTraits {
        var traits: UIFontDescriptor.SymbolicTraits = []
        if isBold {
            traits.insert(.traitBold)
        }
        if isItalicized {
            traits.insert(.traitItalic)
        }
        return traits
    }
    
    func updateUIView(_ uiView: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self

        // UIKit owns the active composition. Never replace marked text while
        // the keyboard is constructing characters (for example, with an IME).
        if uiView.markedTextRange == nil && uiView.text != attributedText.string {
            let previousSelection = uiView.selectedRange
            uiView.text = attributedText.string
            let length = attributedText.length
            let start = min(previousSelection.location, length)
            uiView.selectedRange = NSRange(location: start, length: min(previousSelection.length, length - start))
        }

        let newFont = createFontForCurrentState()
        if uiView.font != newFont { uiView.font = newFont }

        let newColor = UIColor(theme.textColor(for: colorScheme))
        if uiView.textColor != newColor { uiView.textColor = newColor }

        if isFocused && !uiView.isFirstResponder {
            uiView.becomeFirstResponder()
        } else if !isFocused && uiView.isFirstResponder {
            uiView.resignFirstResponder()
        }

        coordinator.updateAccessoryAppearance()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, UITextViewDelegate {
        var parent: RichTextEditor
        weak var textView: UITextView?
        private weak var accessory: UIView?
        private weak var animationButton: UIButton?
        private weak var boldButton: UIButton?
        private weak var italicButton: UIButton?
        private var lastAppearance: AccessoryAppearance?

        private struct AccessoryAppearance: Equatable {
            var foreground: UIColor
            var background: UIColor
            var animation: TextAnimation
            var bold: Bool
            var italic: Bool
        }

        init(_ parent: RichTextEditor) {
            self.parent = parent
            super.init()
        }

        func textViewDidChange(_ textView: UITextView) {
            guard textView.markedTextRange == nil else { return }
            let entered = textView.text ?? ""
            let limited = String(entered.prefix(500))
            if limited != entered {
                let previousSelection = textView.selectedRange
                textView.text = limited
                let length = limited.utf16.count
                let start = min(previousSelection.location, length)
                textView.selectedRange = NSRange(location: start, length: min(previousSelection.length, length - start))
            }
            updateBinding(with: limited)
        }

        private func updateBinding(with text: String) {
            let attributed = NSAttributedString(
                string: text,
                attributes: [
                    .font: parent.createFontForCurrentState(),
                    .foregroundColor: UIColor(parent.theme.textColor(for: parent.colorScheme))
                ]
            )
            if !parent.attributedText.isEqual(to: attributed) {
                parent.attributedText = attributed
            }
        }

        func createInputAccessoryView() -> UIView {
            // Create a custom container view instead of using UIToolbar
            let containerView = UIView()
            containerView.backgroundColor = UIColor(parent.theme.backgroundColor(for: parent.colorScheme)).withAlphaComponent(0.95)
            // UIKit stretches an input accessory view to the input view's width,
            // so only the height here is meaningful.
            containerView.frame = CGRect(x: 0, y: 0, width: 320, height: 44)
            
            // Create a horizontal stack view for the buttons
            let stackView = UIStackView()
            stackView.axis = .horizontal
            stackView.distribution = .fill
            stackView.alignment = .center
            stackView.spacing = 8
            stackView.translatesAutoresizingMaskIntoConstraints = false
            
            // Create buttons
            let animationButton = createButton(
                imageName: "play.circle.fill",
                accessibilityKey: "text_animation",
                action: #selector(showAnimationMenu(_:)),
                tintColor: UIColor(parent.theme.textColor(for: parent.colorScheme))
            )

            animationButton.accessibilityValue = NSLocalizedString(parent.selectedAnimation.rawValue, comment: "Selected animation")

            let boldButton = createButton(
                imageName: "bold",
                accessibilityKey: "bold",
                action: #selector(toggleBold),
                tintColor: UIColor(parent.theme.textColor(for: parent.colorScheme))
            )

            let italicButton = createButton(
                imageName: "italic",
                accessibilityKey: "italic",
                action: #selector(toggleItalic),
                tintColor: UIColor(parent.theme.textColor(for: parent.colorScheme))
            )
            
            let clearButton = createButton(
                imageName: "trash",
                accessibilityKey: "clear_text_accessibility",
                action: #selector(clearText),
                tintColor: UIColor.red
            )
            
            let doneButton = createButton(
                imageName: "checkmark",
                accessibilityKey: "done_editing_accessibility",
                action: #selector(doneEditing),
                tintColor: UIColor.systemBlue
            )
            
            // Add buttons to stack view
            stackView.addArrangedSubview(animationButton)
            stackView.addArrangedSubview(boldButton)
            stackView.addArrangedSubview(italicButton)
            stackView.addArrangedSubview(UIView()) // Flexible space
            stackView.addArrangedSubview(clearButton)
            stackView.addArrangedSubview(UIView()) // Flexible space
            stackView.addArrangedSubview(doneButton)
            
            // Add stack view to container
            containerView.addSubview(stackView)
            
            // Set up constraints
            NSLayoutConstraint.activate([
                stackView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 16),
                stackView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -16),
                stackView.topAnchor.constraint(equalTo: containerView.topAnchor),
                stackView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor)
            ])
            
            accessory = containerView
            self.animationButton = animationButton
            self.boldButton = boldButton
            self.italicButton = italicButton
            return containerView
        }
        
        private func createButton(imageName: String, accessibilityKey: String, action: Selector, tintColor: UIColor) -> UIButton {
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: imageName), for: .normal)
            button.accessibilityLabel = NSLocalizedString(accessibilityKey, comment: "Editor control")
            button.accessibilityIdentifier = accessibilityKey
            button.tintColor = tintColor
            button.addTarget(self, action: action, for: .touchUpInside)
            button.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 44),
                button.heightAnchor.constraint(equalToConstant: 44)
            ])
            return button
        }

        func updateAccessoryAppearance() {
            #if !os(visionOS)
            let appearance = AccessoryAppearance(
                foreground: UIColor(parent.theme.textColor(for: parent.colorScheme)),
                background: UIColor(parent.theme.backgroundColor(for: parent.colorScheme)).withAlphaComponent(0.95),
                animation: parent.selectedAnimation,
                bold: parent.isBold,
                italic: parent.isItalicized
            )
            guard let accessory, lastAppearance != appearance else { return }
            lastAppearance = appearance
            accessory.backgroundColor = appearance.background
            animationButton?.tintColor = appearance.foreground
            animationButton?.accessibilityValue = NSLocalizedString(appearance.animation.rawValue, comment: "Selected animation")
            updateFormatButton(boldButton, symbol: "bold", selected: appearance.bold, foreground: appearance.foreground)
            updateFormatButton(italicButton, symbol: "italic", selected: appearance.italic, foreground: appearance.foreground)
            #endif
        }

        private func updateFormatButton(_ button: UIButton?, symbol: String, selected: Bool, foreground: UIColor) {
            guard let button else { return }
            button.tintColor = selected ? .systemBlue : foreground
            // Use a persistent toolbar; only button properties change.
            button.setImage(UIImage(systemName: selected ? "\(symbol).underline" : symbol) ?? UIImage(systemName: symbol), for: .normal)
            if selected { button.accessibilityTraits.insert(.selected) }
            else { button.accessibilityTraits.remove(.selected) }
        }

        @objc func showAnimationMenu(_ sender: UIButton) {
            let alertController = UIAlertController(
                title: NSLocalizedString("text_animation", comment: "Text animation menu title"),
                message: nil,
                preferredStyle: .actionSheet
            )
            
            for animation in TextAnimation.allCases {
                let action = UIAlertAction(
                    title: NSLocalizedString(animation.rawValue, comment: "Animation type"),
                    style: .default
                ) { _ in
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        parent.selectedAnimation = animation
                    }
                }
                alertController.addAction(action)
            }
            
            let cancelAction = UIAlertAction(
                title: NSLocalizedString("cancel", comment: "Cancel button"),
                style: .cancel
            )
            alertController.addAction(cancelAction)
            
            alertController.popoverPresentationController?.sourceView = sender
            alertController.popoverPresentationController?.sourceRect = sender.bounds

            // Present the alert controller
            if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
               let window = windowScene.windows.first {
                window.rootViewController?.present(alertController, animated: true)
            }
        }
        
        @objc func toggleBold() {
            parent.isBold.toggle()
            if let textView, textView.markedTextRange == nil { textViewDidChange(textView) }
            updateAccessoryAppearance()
        }

        @objc func toggleItalic() {
            parent.isItalicized.toggle()
            if let textView, textView.markedTextRange == nil { textViewDidChange(textView) }
            updateAccessoryAppearance()
        }

        @objc func clearText() {
            parent.onClear()
        }
        
        @objc func doneEditing() {
            if let textView, textView.markedTextRange != nil {
                textView.unmarkText()
                textViewDidChange(textView)
            }
            parent.onDone()
        }
    }
}
#endif 
