import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Floating glass A–Z side index capsule for quickly jumping to a letter in
/// alphabetically sorted song lists.
struct AlphabetIndexBar: View {
    let letters: [String]
    let onSelect: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var activeIndex: Int?
    @State private var activeLetter: String?
    @State private var isScrubbing = false
    #if os(iOS)
    @State private var feedback = UISelectionFeedbackGenerator()
    #endif

    private let capsuleWidth: CGFloat = 22
    private let hitWidth: CGFloat = 34
    private let capsuleVerticalPadding: CGFloat = 7
    private let coordinateSpaceName = "alphabetIndexCapsule"

    var body: some View {
        GeometryReader { geometry in
            let maxCapsuleHeight = max(96, geometry.size.height - 16)
            let rawItemHeight = (maxCapsuleHeight - capsuleVerticalPadding * 2) / CGFloat(max(1, letters.count))
            let itemHeight = min(15.5, max(10.5, rawItemHeight))
            let fontSize: CGFloat = itemHeight >= 14 ? 10.5 : (itemHeight >= 12 ? 9.5 : 8.5)
            let capsuleHeight = CGFloat(letters.count) * itemHeight + capsuleVerticalPadding * 2
            let capsuleTopY = max(0, (geometry.size.height - capsuleHeight) * 0.5)

            VStack(spacing: 0) {
                ForEach(Array(letters.enumerated()), id: \.element) { _, letter in
                    let isSelected = activeLetter == letter
                    Text(letter)
                        .font(.system(size: fontSize, weight: isSelected ? .bold : .semibold, design: .rounded))
                        .foregroundStyle(isSelected ? Theme.accent : Color.primary.opacity(colorScheme == .dark ? 0.78 : 0.72))
                        .frame(width: capsuleWidth, height: itemHeight)
                        .scaleEffect(isSelected ? 1.18 : 1.0)
                }
            }
            .padding(.vertical, capsuleVerticalPadding)
            .frame(width: capsuleWidth)
            .compatGlass(interactive: true, in: Capsule())
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.14 : 0.06), radius: 4, y: 1)
            .frame(width: hitWidth, height: capsuleHeight, alignment: .trailing)
            .contentShape(Rectangle())
            .coordinateSpace(name: coordinateSpaceName)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpaceName))
                    .onChanged { value in
                        handleScrub(y: value.location.y, itemHeight: itemHeight)
                    }
                    .onEnded { _ in
                        activeIndex = nil
                        isScrubbing = false
                        withAnimation(.easeOut(duration: 0.18)) {
                            activeLetter = nil
                        }
                    }
            )
            .frame(width: hitWidth, height: geometry.size.height, alignment: .trailing)
            .overlay(alignment: .topTrailing) {
                if isScrubbing, let letter = activeLetter, let index = activeIndex {
                    let letterCenterY = capsuleTopY
                        + capsuleVerticalPadding
                        + (CGFloat(index) + 0.5) * itemHeight
                    let clampedY = min(max(32, letterCenterY), max(32, geometry.size.height - 32))

                    Text(letter)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .frame(width: 48, height: 48)
                        .compatGlass(in: Circle())
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.22 : 0.10), radius: 6, y: 2)
                        .offset(x: -(hitWidth + 12), y: clampedY - 24)
                        .allowsHitTesting(false)
                        .transition(.scale(scale: 0.78).combined(with: .opacity))
                }
            }
        }
        .frame(width: hitWidth)
        .opacity(isScrubbing ? 1.0 : 0.88)
        .animation(.easeOut(duration: 0.14), value: isScrubbing)
        .onDisappear {
            activeIndex = nil
            activeLetter = nil
            isScrubbing = false
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("字母索引")
        .accessibilityIdentifier("alphabetIndexBar")
    }

    private func handleScrub(y: CGFloat, itemHeight: CGFloat) {
        guard !letters.isEmpty, itemHeight > 0 else { return }
        let raw = Int(floor((y - capsuleVerticalPadding) / itemHeight))
        let clamped = min(max(0, raw), letters.count - 1)
        let letter = letters[clamped]
        if activeIndex != clamped || activeLetter != letter {
            activeIndex = clamped
            #if os(iOS)
            if !isScrubbing {
                feedback.prepare()
            }
            feedback.selectionChanged()
            #endif
            isScrubbing = true
            activeLetter = letter
            onSelect(letter)
        }
    }
}
