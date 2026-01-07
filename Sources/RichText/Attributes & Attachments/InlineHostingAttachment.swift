//
//  InlineHostingAttachment.swift
//  TextAttachmentExperiment
//
//  Created by LiYanan2004 on 2025/3/27.
//

import SwiftUI
import Introspection

/// An attachment that hosts an inline SwiftUI view with other text fragments.
///
/// This serves as placeholder attachment to allow TextKit engine to correctly layout suroundding text.
///
/// When the underlying platform text view calls its layout function, it will report the origin of all attachments back to SwiftUI view via `Observation` framework.
public final class InlineHostingAttachment: NSTextAttachment, @unchecked Sendable, Identifiable {
    /// The SwiftUI view hosted by the attachment.
    public var view: AnyView
    /// The identity of the view.
    ///
    /// Typically, if your view has any state or is initialized with random stuffs,
    /// you will have to explicitly specify an identity to your view hierarchy.
    ///
    /// ```swift
    /// TextView {
    ///     RandomColorView()
    ///         .id("color")
    /// }
    /// ```
    ///
    /// By doing that, you will also get better performance since it helps reduce unnecessary re-layouts under the hood,
    /// so **it's recommended to provide explicit id for every single view!**
    ///
    /// If you don't provide an id explicitly, a random UUID will be created.
    /// Whenever ``TextView`` refreshes, your view will be recreated and refreshed (all states will be reset also).
    public var id: AnyHashable
    /// The replacement text of this view for both copy/paste and menu actions.
    ///
    /// For example, if you copy all text from this ``TextView``, you will get "Hello **World**" (or plain text "Hello World" based on the paste location.)
    ///
    /// ```swift
    /// TextView {
    ///     "Hello"
    ///     InlineView("**World**") {
    ///         GlobeGlyph()
    ///             .id("globe-glyph")
    ///     }
    /// }
    /// ```
    public var replacement: AttributedString?
    
    /// The vertical alignment of the attachment relative to the text.
    public enum VerticalAlignment: Int, Sendable, Codable {
        /// Aligns the bottom of the attachment with the text baseline. (plus descent adjustment)
        case baseline
        /// Aligns the center of the attachment with the center of the text.
        case center
        /// Aligns the bottom of the attachment with the bottom of the text line.
        case bottom
    }
    
    /// The alignment of the view.
    public var alignment: VerticalAlignment = .baseline
    
    var state: State
    @Observable
    final class State {
        @ObservationIgnored
        var size: CGSize {
            didSet {
                guard size != oldValue else { return }
                onSizeChange?()
            }
        }
        
        var origin: CGPoint?
        var onSizeChange: (() -> Void)?
        
        init(size: CGSize, origin: CGPoint? = nil) {
            self.size = size
            self.origin = origin
        }
    }

    @MainActor
    init<Content: View>(
        _ content: Content,
        id: AnyHashable? = nil,
        replacement: AttributedString?,
        alignment: VerticalAlignment = .baseline
    ) {
        self.view = AnyView(content)
        if let id {
            self.id = AnyHashable(id)
        } else {
            self.id = ViewIdentity.explicit(content) ?? AnyHashable(UUID())
        }
        self.alignment = alignment

        #if canImport(AppKit)
        let hostingView = NSHostingView(rootView: view)
        let initialSize = hostingView.intrinsicContentSize
        #elseif canImport(UIKit)
        let hostingController = UIHostingController(rootView: view)
        let initialSize = hostingController.view.intrinsicContentSize
        #else
        let initialSize = CGSize(width: 10, height: 10)
        #endif

        self.state = State(size: initialSize)
        super.init(data: nil, ofType: nil)
        
        self.replacement = replacement
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    var ascender: CGFloat?

    public override func attachmentBounds(
        for textContainer: NSTextContainer?,
        proposedLineFragment lineFrag: CGRect,
        glyphPosition position: CGPoint,
        characterIndex charIndex: Int
    ) -> CGRect {
        guard state.size != .zero else { return .zero }
        
        let font = _retriveFontFromSurroundingText(
            textContainer: textContainer,
            charIndex: charIndex
        )
        
        var origin = CGPoint.zero
        if let font {
            switch alignment {
            case .baseline:
                origin.y = _descentFactor(font) * state.size.height * -1
            case .center:
                let textMidY = (font.ascender + font.descender) / 2
                origin.y = textMidY - (state.size.height / 2)
            case .bottom:
                // Align image bottom to font descender
                origin.y = font.descender
            }
            
            ascender = state.size.height + origin.y
        }
        return CGRect(
            origin: origin,
            size: state.size
        )
    }
    
    private func _retriveFontFromSurroundingText(
        textContainer: NSTextContainer?,
        charIndex: Int
    ) -> PlatformFont? {
        let textContentManager = textContainer?
            .textLayoutManager?
            .textContentManager as? NSTextContentStorage
        let attributedString = textContentManager?.attributedString
        guard let attributedString else { return nil }
        
        let effectiveRange = 0 ..< attributedString.length
        
        let ranges = [
            (charIndex - 1 ..< charIndex), // previous character
            (charIndex + 1 ..< charIndex + 2) // next character
        ]
        if let range = ranges.first(where: {
            guard effectiveRange.contains($0) else { return false }
            
            let lastCharacter = attributedString
                .attributedSubstring(from: NSRange($0))
                .string.last
            guard let lastCharacter else {
                return false
            }
            
            return !lastCharacter.isNewline
        }) {
            return attributedString.attribute(
                .font,
                at: range.lowerBound,
                effectiveRange: nil
            ) as? PlatformFont
        }
        
        return nil
    }
    
    public override func image(
        forBounds imageBounds: CGRect,
        textContainer: NSTextContainer?,
        characterIndex charIndex: Int
    ) -> PlatformImage? {
        return nil
    }

    public override func viewProvider(
        for parentView: PlatformView?,
        location: any NSTextLocation,
        textContainer: NSTextContainer?
    ) -> NSTextAttachmentViewProvider? {
        return nil
    }
    
    @inlinable func _descentFactor(_ font: PlatformFont?) -> CGFloat {
        guard let font else {
            return 0.2 // reserve 20% as descent by default.
        }
        
        let lineHeight = abs(font.ascender) + abs(font.descender)
        return abs(font.descender) / lineHeight
    }
}

extension InlineHostingAttachment {
    static func == (lhs: InlineHostingAttachment, rhs: InlineHostingAttachment) -> Bool {
        lhs.id == rhs.id
    }
}
