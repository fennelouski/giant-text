//
//  AnimatedTextDisplay.swift
//  Giant Text
//
//  Created by Nathan Fennel on 7/27/25.
//

import SwiftUI

struct AnimatedTextDisplay: View {
    let attributedText: NSAttributedString
    let colorScheme: ColorScheme
    let theme: ColorTheme
    let animation: TextAnimation
    let intensity: Double
    let isClippingEnabled: Bool
    let useSerifFont: Bool
    let kerning: Double
    let isBold: Bool
    let isItalicized: Bool
    var onFit: (CGFloat) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var resolved: (SignLayoutInput, SignLayout)?
    // Above this size a sign still displays normally, but does not schedule
    // a separate set of main-thread animations for every character.
    private let animationCharacterLimit = 120

    private var canAnimate: Bool {
        animation != .none && !reduceMotion && intensity > 0
            && attributedText.string.utf16.count <= animationCharacterLimit
    }
    @State private var characterAnimations: [CharacterAnimation] = []
    @State private var animationTimer: Timer?
    @State private var jitterTimers: [Timer] = []
    @State private var isAnimationActive: Bool = false
    
    var body: some View {
        GeometryReader { geometry in
            let moving = canAnimate
            let input = SignLayoutInput(
                text: attributedText.string, viewport: geometry.size, serif: useSerifFont,
                bold: isBold, italic: isItalicized, tracking: kerning, animated: moving
            )
            let layout = resolved.flatMap { $0.0 == input ? $0.1 : nil }
            let size = layout?.size ?? max(1, min(geometry.size.width, geometry.size.height) * 0.75)
            let tracking = kerning * size / 72
            let font = Font(SignLayout.font(size: size, serif: useSerifFont, bold: isBold, italic: isItalicized))
            Group {
              if let layout {
                VStack(spacing: size * 0.10) {
                  ForEach(layout.lines.indices, id: \.self) { row in
                    let value = layout.lines[row]
                    if moving {
                        let characters = Array(value)
                        let offset = layout.lines.prefix(row).reduce(0) { $0 + $1.count }
                        HStack(spacing: tracking) {
                            ForEach(characters.indices, id: \.self) { column in
                                let index = offset + column
                                Text(String(characters[column]))
                                    .scaleEffect(effect(index).scale)
                                    .offset(effect(index).offset)
                                    .rotationEffect(.degrees(effect(index).rotation))
                                    .fixedSize()
                            }
                        }
                    } else {
                        // Shape the whole line: ligatures, joining scripts, and bidirectional
                        // text are not preserved by an HStack of individual characters.
                        Text(value)
                            .kerning(tracking)
                            .lineLimit(1)
                            .fixedSize()
                    }
                  }
                }
              } else {
                // The system can wrap a single Text immediately while the
                // worker is running. Never show a previous sign for a new input.
                Text(input.text)
                    .kerning(tracking)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.001)
                    .padding(.horizontal, geometry.size.width * 0.035)
                    .padding(.vertical, geometry.size.height * 0.045)
              }
            }
            .font(font)
            #if os(watchOS)
            .foregroundStyle(.white)
            #else
            .foregroundStyle(theme.textColor(for: colorScheme))
            #endif
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped(antialiased: isClippingEnabled)
            .allowsHitTesting(false)
            .task(id: input) {
                guard resolved?.0 != input else { return }
                // Coalesce rapid edits and resize events before starting work.
                do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
                guard let fitted = await SignLayout.refine(input), !Task.isCancelled else { return }
                resolved = (input, fitted)
                onFit(fitted.size)
            }
        }
        .onAppear { setupCharacterAnimations() }
        .onChange(of: reduceMotion) { _, _ in setupCharacterAnimations() }
        .onChange(of: animation) { _, _ in 
            // Immediately reset and restart animation
            DispatchQueue.main.async {
                setupCharacterAnimations()
            }
        }
        .onChange(of: intensity) { _, _ in 
            // Immediately reset and restart animation with new intensity
            DispatchQueue.main.async {
                setupCharacterAnimations()
            }
        }
        .onChange(of: attributedText) { _, _ in setupCharacterAnimations() }
        .onChange(of: useSerifFont) { _, _ in setupCharacterAnimations() }
        .onChange(of: kerning) { _, _ in
            // Kerning changes don't require animation reset, just view update
        }
        .onDisappear {
            animationTimer?.invalidate()
            animationTimer = nil
            for timer in jitterTimers {
                timer.invalidate()
            }
            jitterTimers.removeAll()
            isAnimationActive = false
        }
    }
    
    private func effect(_ index: Int) -> CharacterAnimation {
        characterAnimations.indices.contains(index) ? characterAnimations[index] : CharacterAnimation()
    }

    private func setupCharacterAnimations() {
        // Immediately stop any existing animations and reset state
        animationTimer?.invalidate()
        animationTimer = nil

        // Invalidate all jitter timers
        for timer in jitterTimers {
            timer.invalidate()
        }
        jitterTimers.removeAll()

        isAnimationActive = false

        guard canAnimate else {
            characterAnimations = []
            return
        }
        characterAnimations = Array(repeating: CharacterAnimation(), count: attributedText.string.count)

        // Start new animation based on current settings
        switch animation {
        case .none:
            // No animation timers needed - characters remain at default state (scale: 1.0, offset: .zero, rotation: 0)
            break
        case .ripple:
            startIndividualRippleAnimation()
        case .jitter:
            startIndividualJitterAnimation()
        case .bloom:
            startIndividualBloomAnimation()
        }
    }
    
    // MARK: - Individual Letter Bloom Animation
    private func startIndividualBloomAnimation() {
        let scaleUpDuration: TimeInterval = 0.6
        let holdDuration: TimeInterval = 0.035
        let scaleDownDuration: TimeInterval = 0.5
        let stagger: TimeInterval = 0.05
        let totalLetters = characterAnimations.count
        let totalCycleDuration = (stagger * Double(max(0, totalLetters-1))) + scaleUpDuration + holdDuration + scaleDownDuration + 0.5
        isAnimationActive = true
        
        func animateCycle() {
            guard isAnimationActive else { return }
            for i in 0..<totalLetters {
                let startDelay = stagger * Double(i)
                DispatchQueue.main.asyncAfter(deadline: .now() + startDelay) {
                    guard isAnimationActive, characterAnimations.indices.contains(i) else { return }
                    // Scale up
                    withAnimation(.easeInOut(duration: scaleUpDuration)) {
                        characterAnimations[i].scale = 1.3
                    }
                    // Hold
                    DispatchQueue.main.asyncAfter(deadline: .now() + scaleUpDuration) {
                        guard isAnimationActive else { return }
                        // Hold for holdDuration, then scale down
                        DispatchQueue.main.asyncAfter(deadline: .now() + holdDuration) {
                            guard isAnimationActive, characterAnimations.indices.contains(i) else { return }
                            withAnimation(.easeInOut(duration: scaleDownDuration)) {
                                characterAnimations[i].scale = 1.0
                            }
                        }
                    }
                }
            }
            // Schedule next cycle
            animationTimer = Timer.scheduledTimer(withTimeInterval: totalCycleDuration, repeats: false) { _ in
                if isAnimationActive {
                    animateCycle()
                }
            }
        }
        animateCycle()
    }
    
    private func startIndividualJitterAnimation() {
        let jitterDuration: ()->TimeInterval = { .random(in: 0.025...0.05) / intensity }
        let coolOffDuration = 2.0
        let totalCycleDuration = 3.0 + coolOffDuration // 3 seconds of jittering + 2 seconds cool-off

        isAnimationActive = true

        func startIndividualJitterCycle() {
            guard isAnimationActive else { return }

            // Start with current intensity and ease in
            var currentIntensity: Double = 0.0
            let fullJitterDuration = 2.0
            let easeOutDuration = 0.5

            // Ease in phase
            let easeInTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { timer in
                guard isAnimationActive else {
                    timer.invalidate()
                    return
                }

                currentIntensity += 0.1
                if currentIntensity >= intensity {
                    currentIntensity = intensity
                    timer.invalidate()

                    // Full jitter phase - animate each character individually
                    let fullJitterTimer = Timer.scheduledTimer(
                        withTimeInterval: jitterDuration(),
                        repeats: true
                    ) { jitterTimer in
                        guard isAnimationActive else {
                            jitterTimer.invalidate()
                            return
                        }

                        let currentMaxOffset = CGFloat(currentIntensity * 8)

                        // Update each character's animation individually
                        for index in characterAnimations.indices {
                            withAnimation(.easeInOut(duration: jitterDuration())) {
                                characterAnimations[index].offset = CGSize(
                                    width: CGFloat.random(in: -currentMaxOffset...currentMaxOffset),
                                    height: CGFloat.random(in: -currentMaxOffset...currentMaxOffset)
                                )
                                characterAnimations[index].rotation = Double.random(in: -15...15)
                            }
                        }
                    }
                    jitterTimers.append(fullJitterTimer)

                    // Stop full jitter after duration
                    DispatchQueue.main.asyncAfter(deadline: .now() + fullJitterDuration) {
                        guard isAnimationActive else { return }
                        fullJitterTimer.invalidate()

                        // Ease out phase
                        let easeOutTimer = Timer.scheduledTimer(
                            withTimeInterval: 0.005,
                            repeats: true
                        ) { easeOutTimer in
                            guard isAnimationActive else {
                                easeOutTimer.invalidate()
                                return
                            }

                            currentIntensity -= 0.1
                            if currentIntensity <= 0 {
                                currentIntensity = 0
                                easeOutTimer.invalidate()

                                // Reset all characters to normal position
                                withAnimation(.easeInOut(duration: 0.1)) {
                                    for index in characterAnimations.indices {
                                        characterAnimations[index].offset = .zero
                                        characterAnimations[index].rotation = 0
                                    }
                                }
                            }
                        }
                        jitterTimers.append(easeOutTimer)

                        // Stop ease out after duration
                        DispatchQueue.main.asyncAfter(
                            deadline: .now() + easeOutDuration
                        ) {
                            guard isAnimationActive else { return }
                            easeOutTimer.invalidate()
                        }
                    }
                }
            }
            jitterTimers.append(easeInTimer)

            // Schedule next cycle after cool-off period
            animationTimer = Timer.scheduledTimer(withTimeInterval: totalCycleDuration, repeats: false) { _ in
                if isAnimationActive {
                    startIndividualJitterCycle()
                }
            }
        }

        startIndividualJitterCycle()
    }
    
    private func startIndividualRippleAnimation() {
        let jumpUpDuration: TimeInterval = 0.3
        let jumpDownDuration: TimeInterval = 0.25
        let stagger: TimeInterval = 0.05
        let totalLetters = characterAnimations.count
        let totalCycleDuration = (stagger * Double(max(0, totalLetters-1))) + jumpUpDuration + jumpDownDuration + 1.0
        isAnimationActive = true
        
        func animateCycle() {
            guard isAnimationActive else { return }
            for i in 0..<totalLetters {
                let startDelay = stagger * Double(i)
                DispatchQueue.main.asyncAfter(deadline: .now() + startDelay) {
                    guard isAnimationActive, characterAnimations.indices.contains(i) else { return }
                    // Jump up
                    withAnimation(.easeOut(duration: jumpUpDuration)) {
                        characterAnimations[i].offset = CGSize(
                            width: 0,
                            height: -intensity * 20
                        )
                    }
                    // Hold, then jump down
                    DispatchQueue.main.asyncAfter(deadline: .now() + jumpUpDuration) {
                        guard isAnimationActive, characterAnimations.indices.contains(i) else { return }
                        withAnimation(.easeIn(duration: jumpDownDuration)) {
                            characterAnimations[i].offset = .zero
                        }
                    }
                }
            }
            // Schedule next cycle
            animationTimer = Timer.scheduledTimer(withTimeInterval: totalCycleDuration, repeats: false) { _ in
                if isAnimationActive {
                    animateCycle()
                }
            }
        }
        animateCycle()
    }
} 
