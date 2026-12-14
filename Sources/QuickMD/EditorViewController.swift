import AppKit

/// The writing surface: a live-styled markdown text view in a centred
/// column. Draws no background of its own; the window's shows through.
final class EditorViewController: NSViewController, NSTextViewDelegate, NSTextStorageDelegate, NSLayoutManagerDelegate {
    let textView: MarkdownTextView
    private let scrollView: NSScrollView
    private let emptyStarter = EmptyStarterView()
    private let frontMatterBanner = FrontMatterBanner()
    private var pendingEdit: NSRange?
    private var settingsObserver: Any?
    private var typewriterWork: DispatchWorkItem?
    private var bannerTop: NSLayoutConstraint?
    private var scrollTopToBanner: NSLayoutConstraint?
    private var scrollTopToSafe: NSLayoutConstraint?
    /// Set by the window so empty-state templates create a real document change.
    var onEmptyStarter: ((Starter) -> Void)?
    /// Called when the note's text changes, so the window can refresh its subtitle.
    var onStatsNeedUpdate: (() -> Void)?

    /// While a live change plays in, the text it's heading for.
    var currentText: String { playback?.target ?? textView.string }

    override init(nibName: NSNib.Name?, bundle: Bundle?) {
        scrollView = NSScrollView()
        let storage = NSTextStorage()
        let layoutManager = HorizontalRuleLayoutManager()
        // Lays out only what's on screen: typing in a long note stays
        // as quick as in a short one.
        layoutManager.allowsNonContiguousLayout = true
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)
        textView = MarkdownTextView(frame: .zero, textContainer: container)
        super.init(nibName: nil, bundle: nil)
        layoutManager.delegate = self
        layoutManager.imageForLine = { [weak self] line, target in
            guard let self, self.isReading, NSIntersectionRange(self.activeLine, line).length == 0 else { return nil }
            return self.localImage(target)
        }
        layoutManager.tableIsRendered = { [weak self] block in
            guard let self, self.isReading else { return false }
            return self.activeTable.map { NSIntersectionRange($0, block).length == 0 } ?? true
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
        playback?.timer?.invalidate()
        typewriterWork?.cancel()
    }

    override func loadView() {
        let root = NSView()

        // An overlay scroller, as everywhere on the Mac: hidden at rest,
        // shown while scrolling, so the page stays quiet.
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.autohidesScrollers = true
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.contentView.drawsBackground = false
        scrollView.contentView.postsBoundsChangedNotifications = true  // remembered per note
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.documentView = textView
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.delegate = self
        textView.setAccessibilityLabel(L("Note text"))
        textView.textStorage?.delegate = self

        emptyStarter.translatesAutoresizingMaskIntoConstraints = false
        emptyStarter.isHidden = true
        emptyStarter.onPick = { [weak self] starter in self?.onEmptyStarter?(starter) }

        frontMatterBanner.isHidden = true
        frontMatterBanner.onReveal = { [weak self] in self?.revealFrontMatter() }

        root.addSubview(frontMatterBanner)
        root.addSubview(scrollView)
        root.addSubview(emptyStarter)
        let bannerTop = frontMatterBanner.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor)
        let scrollTopToBanner = scrollView.topAnchor.constraint(equalTo: frontMatterBanner.bottomAnchor)
        let scrollTopToSafe = scrollView.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor)
        self.bannerTop = bannerTop
        self.scrollTopToBanner = scrollTopToBanner
        self.scrollTopToSafe = scrollTopToSafe
        scrollTopToBanner.isActive = false
        NSLayoutConstraint.activate([
            bannerTop,
            frontMatterBanner.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            frontMatterBanner.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            // Below the title bar, so text never scrolls under the title.
            scrollTopToSafe,
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            emptyStarter.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
            emptyStarter.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            emptyStarter.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            emptyStarter.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root

        settingsObserver = NotificationCenter.default.addObserver(
            forName: .editorSettingsChanged, object: nil, queue: .main
        ) { [weak self] _ in self?.applySettings() }
        applySettings()
        updateEmptyStarter()
        refreshFrontMatterBanner()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        updateColumn()
        if Settings.typewriterScrolling { scheduleTypewriterScroll() }
    }

    // MARK: Text

    func load(_ text: String, preferVisibleAt: Int? = nil) {
        finishPlayback()
        imageCache.removeAll()  // a reload may come with new pictures
        guard text != textView.string else {
            updateEmptyStarter()
            onStatsNeedUpdate?()
            return
        }
        let selection = textView.selectedRange()
        textView.string = text
        pendingEdit = nil
        restyleForDisplay(preferVisibleAt: preferVisibleAt)
        let length = (text as NSString).length
        textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
        textView.undoManager?.removeAllActions()
        updateEmptyStarter()
        refreshFrontMatterBanner()
        onStatsNeedUpdate?()
        applyFocusDim()
        scheduleTypewriterScroll()
    }

    /// Whether the empty-state chips should show. The window sets this
    /// for untitled, unsaved blanks only.
    var showsEmptyStarter = false {
        didSet { updateEmptyStarter() }
    }

    private func updateEmptyStarter() {
        let show = showsEmptyStarter && textView.string.isEmpty
        emptyStarter.isHidden = !show
        emptyStarter.apply(theme: Settings.theme)
    }

    /// Properties strip for YAML front matter; hidden when there is none.
    func refreshFrontMatterBanner() {
        let fields = FrontMatter.fields(in: currentText)
        let show = !fields.isEmpty && !showsEmptyStarter
        frontMatterBanner.isHidden = !show
        // The constraints only make sense while the scroll view is still under the banner's parent.
        if scrollView.superview != nil, scrollView.superview === frontMatterBanner.superview {
            scrollTopToBanner?.isActive = show
            scrollTopToSafe?.isActive = !show
        }
        if show {
            frontMatterBanner.show(fields: fields, theme: Settings.theme)
        }
    }

    private func revealFrontMatter() {
        guard let end = MarkdownHTML.frontMatterEnd(currentText.components(separatedBy: "\n")) else { return }
        // Select the opening fence so the YAML is obvious in the note.
        let firstLine = (currentText as NSString).lineRange(for: NSRange(location: 0, length: 0))
        textView.window?.makeFirstResponder(textView)
        textView.setSelectedRange(firstLine)
        textView.scrollRangeToVisible(firstLine)
        _ = end
    }

    /// Caret and first visible character, for reopening the note there.
    var position: Positions.Position {
        let caret = textView.selectedRange().location
        guard let layout = textView.layoutManager, let container = textView.textContainer else {
            return .init(caret: caret, top: 0)
        }
        var point = scrollView.contentView.bounds.origin
        point.y -= textView.textContainerOrigin.y
        let glyph = layout.glyphIndex(for: point, in: container)
        return .init(caret: caret, top: layout.characterIndexForGlyph(at: glyph))
    }

    func restore(_ position: Positions.Position) {
        let length = (textView.string as NSString).length
        guard length > 0 else { return }
        textView.setSelectedRange(NSRange(location: min(position.caret, length), length: 0))
        guard let layout = textView.layoutManager else { return }
        let top = min(position.top, length - 1)
        layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: top + 1))
        let glyph = layout.glyphIndexForCharacter(at: top)
        let y = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + textView.textContainerOrigin.y
        textView.scroll(NSPoint(x: 0, y: y))
    }

    // MARK: Live writing

    /// A change written by another app, typing itself in.
    private struct Playback {
        let target: String
        let start: Int
        let inserted: NSString
        var typed = 0
        var timer: Timer?
    }
    private var playback: Playback?
    private var glowFade: Timer?
    /// Where the glow is drawn, so clearing it leaves the Find highlight alone.
    private var glowRange: NSRange?

    /// Shows `text` arriving as if typed: what changed is taken out,
    /// the new part runs in from the first changed character, the view
    /// follows it, and what arrived glows, then fades. Typing is held
    /// off until it's done, three seconds at most.
    func play(_ text: String) {
        finishPlayback()
        chunkWork?.cancel()
        chunkWork = nil
        styledUpTo = 0
        guard let storage = textView.textStorage, text != textView.string else { return }
        let old = textView.string as NSString, new = text as NSString
        let shorter = min(old.length, new.length)
        var prefix = 0
        while prefix < shorter, old.character(at: prefix) == new.character(at: prefix) { prefix += 1 }
        var suffix = 0
        while suffix < shorter - prefix,
              old.character(at: old.length - 1 - suffix) == new.character(at: new.length - 1 - suffix) { suffix += 1 }
        // Never split a surrogate pair.
        if prefix > 0, UTF16.isLeadSurrogate(new.character(at: prefix - 1)) { prefix -= 1 }
        if suffix > 0, UTF16.isTrailSurrogate(new.character(at: new.length - suffix)) { suffix -= 1 }

        clearGlow()
        storage.replaceCharacters(in: NSRange(location: prefix, length: old.length - prefix - suffix), with: "")
        restyle(edited: NSRange(location: prefix, length: 0))
        let inserted = new.substring(with: NSRange(location: prefix, length: new.length - prefix - suffix)) as NSString
        playback = Playback(target: text, start: prefix, inserted: inserted)
        textView.isEditable = false
        guard inserted.length > 0, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return finishPlayback() }
        // 60 frames a second: slow enough to read along (180 characters a
        // second), but never longer than three seconds.
        let perTick = max(3, Int((Double(inserted.length) / 180).rounded(.up)))
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            // A window closed mid-playback must not leave the timer ticking.
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                self.typeNext(perTick)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        playback?.timer = timer
    }

    private func typeNext(_ count: Int) {
        guard var p = playback, let storage = textView.textStorage else { return }
        var end = min(p.typed + count, p.inserted.length)
        if end < p.inserted.length { end = NSMaxRange(p.inserted.rangeOfComposedCharacterSequence(at: end)) }
        let chunk = p.inserted.substring(with: NSRange(location: p.typed, length: end - p.typed))
        let at = p.start + p.typed
        storage.replaceCharacters(in: NSRange(location: at, length: 0), with: chunk)
        p.typed = end
        playback = p
        let arrived = NSRange(location: at, length: end - (at - p.start))
        restyle(edited: arrived)
        if Settings.highlightExternalChanges {
            textView.layoutManager?.addTemporaryAttribute(.backgroundColor, value: glowColor(1), forCharacterRange: arrived)
            glowRange = NSRange(location: p.start, length: p.typed)
        }
        let caret = NSRange(location: p.start + p.typed, length: 0)
        textView.setSelectedRange(caret)
        textView.scrollRangeToVisible(caret)
        if p.typed >= p.inserted.length { finishPlayback() }
    }

    /// Ends a playback at once, with the whole change in place.
    private func finishPlayback() {
        guard let p = playback else { return }
        p.timer?.invalidate()
        playback = nil
        if textView.string != p.target, let storage = textView.textStorage {
            let rest = NSRange(location: p.start + p.typed, length: 0)
            storage.replaceCharacters(in: rest, with: p.inserted.substring(from: p.typed))
            restyle(edited: NSRange(location: p.start, length: p.inserted.length))
        }
        textView.isEditable = true
        // The storage changed under the text view; old undo steps point at the wrong places.
        textView.undoManager?.removeAllActions()
        // Chunked styling resumes over a big note; small ones are done.
        if (textView.string as NSString).length > Self.progressiveLimit, styledUpTo < (textView.string as NSString).length {
            scheduleChunk()
        } else {
            styledUpTo = (textView.string as NSString).length
        }
        fadeGlow(NSRange(location: p.start, length: p.inserted.length))
        // VoiceOver: sighted users get the glow; announce the same change.
        NSAccessibility.post(
            element: textView,
            notification: .announcementRequested,
            userInfo: [
                .announcement: L("Note updated from disk"),
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ]
        )
    }

    private func glowColor(_ strength: CGFloat) -> NSColor {
        NSColor.controlAccentColor.withAlphaComponent((Settings.theme == .dark ? 0.30 : 0.20) * strength)
    }

    /// The arrived text keeps its glow a moment, then lets it go.
    private func fadeGlow(_ range: NSRange) {
        guard range.length > 0, let layoutManager = textView.layoutManager else { return }
        // Setting off, or Reduce Motion: leave no fading highlight behind.
        guard Settings.highlightExternalChanges,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { clearGlow(); return }
        glowFade?.invalidate()
        glowRange = range
        var step = 0
        let steps = 60  // two seconds
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                step += 1
                // Hold for the first half, then fade.
                let strength = step < steps / 2 ? 1 : CGFloat(steps - step) / CGFloat(steps / 2)
                let length = (self.textView.string as NSString).length
                let r = NSIntersectionRange(range, NSRange(location: 0, length: length))
                if step >= steps || r.length == 0 {
                    self.clearGlow()
                } else {
                    layoutManager.addTemporaryAttribute(.backgroundColor, value: self.glowColor(strength), forCharacterRange: r)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        glowFade = timer
    }

    private func clearGlow() {
        glowFade?.invalidate()
        glowFade = nil
        guard let range = glowRange, let layoutManager = textView.layoutManager else { return }
        glowRange = nil
        let length = (textView.string as NSString).length
        let r = NSIntersectionRange(range, NSRange(location: 0, length: length))
        if r.length > 0 { layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: r) }
    }

    /// Reading mode (the default): tokens hidden, except on the line
    /// the caret is in, so they can still be edited. Writing mode:
    /// tokens always shown. Both are editable.
    var isReading = true {
        didSet {
            guard isReading != oldValue else { return }
            applyMode()
        }
    }

    func applyMode() {
        guard let layoutManager = textView.layoutManager else { return }
        let all = NSRange(location: 0, length: (textView.string as NSString).length)
        refresh(all, layoutManager)
        textView.needsDisplay = true
    }

    private func refresh(_ range: NSRange, _ layoutManager: NSLayoutManager) {
        layoutManager.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
        layoutManager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
    }

    /// The line the caret is in: its tokens stay visible in reading mode.
    private var activeLine = NSRange(location: 0, length: 0)

    /// Local pictures by resolved path; nil when a file didn't load.
    private var imageCache: [String: NSImage?] = [:]

    /// A local image: an absolute path, `file:` URL or path relative to
    /// the note. Remote images stay links (nothing is fetched).
    private func localImage(_ target: String) -> NSImage? {
        let decoded = target.removingPercentEncoding ?? target
        let url: URL
        if decoded.hasPrefix("file://"), let u = URL(string: target) {
            url = u
        } else if decoded.hasPrefix("/") {
            url = URL(fileURLWithPath: decoded)
        } else if decoded.hasPrefix("~/") {
            url = URL(fileURLWithPath: (decoded as NSString).expandingTildeInPath)
        } else if !decoded.contains("://"), let base = textView.baseURL {
            url = base.appendingPathComponent(decoded)
        } else {
            return nil
        }
        let key = url.standardizedFileURL.path
        if let cached = imageCache[key] { return cached }
        // Drawn on the main thread while scrolling: a huge file would stall typing.
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        let image = bytes > 0 && bytes <= Self.imageByteLimit ? NSImage(contentsOf: url) : nil
        imageCache[key] = image
        return image
    }

    private static let imageByteLimit = 25_000_000

    /// Pictures that didn't load get another try (a folder was just
    /// granted, a file was added); a window coming forward calls this.
    func retryMissingImages() {
        let missing = imageCache.filter { $0.value == nil }
        guard !missing.isEmpty else { return }
        missing.keys.forEach { imageCache.removeValue(forKey: $0) }
        applyMode()
    }

    /// The table the caret is in: shown as source, not as a grid.
    private var activeTable: NSRange?

    private func updateActiveLine() {
        applyFocusDim()
        scheduleTypewriterScroll()
        guard isReading, let layoutManager = textView.layoutManager else { return }
        let ns = textView.string as NSString
        let caret = min(textView.selectedRange().location, ns.length)
        let line = ns.lineRange(for: NSRange(location: caret, length: 0))
        var table: NSRange?
        if let storage = textView.textStorage, line.location < storage.length {
            var block = NSRange()
            if storage.attribute(.qmTable, at: line.location, longestEffectiveRange: &block, in: NSRange(location: 0, length: storage.length)) != nil {
                table = block
            }
        }
        if table != activeTable {
            let old = activeTable
            activeTable = table
            for r in [old, table].compactMap({ $0 }) {
                let clipped = NSIntersectionRange(r, NSRange(location: 0, length: ns.length))
                if clipped.length > 0 { refresh(clipped, layoutManager) }
            }
            textView.needsDisplay = true
        }
        guard line != activeLine else { return }
        let old = NSIntersectionRange(activeLine, NSRange(location: 0, length: ns.length))
        activeLine = line
        if old.length > 0 { refresh(old, layoutManager) }
        refresh(line, layoutManager)
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager, shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
        lineFragmentUsedRect: UnsafeMutablePointer<NSRect>, baselineOffset: UnsafeMutablePointer<CGFloat>,
        in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange
    ) -> Bool {
        guard isReading, let storage = layoutManager.textStorage else { return false }
        let at = layoutManager.characterIndexForGlyph(at: glyphRange.location)
        // A table drawn as a grid: its first row makes room for the
        // whole grid, the other rows fold away.
        if let grids = layoutManager as? HorizontalRuleLayoutManager, let block = grids.renderedTable(at: at) {
            var height: CGFloat = 0
            if (storage.string as NSString).lineRange(for: NSRange(location: at, length: 0)).location == block.location,
               let grid = grids.grid(for: block, available: grids.gridWidth(forFragmentWidth: lineFragmentRect.pointee.width)) {
                height = grid.height + 2 * TableGrid.margin
            }
            lineFragmentRect.pointee.size.height = height
            lineFragmentUsedRect.pointee.size.height = height
            baselineOffset.pointee = 0
            return true
        }
        if let grids = layoutManager as? HorizontalRuleLayoutManager, let (_, image) = grids.renderedImage(at: at) {
            let size = HorizontalRuleLayoutManager.imageSize(image, available: grids.gridWidth(forFragmentWidth: lineFragmentRect.pointee.width))
            let height = size.height + 2 * HorizontalRuleLayoutManager.imageMargin
            lineFragmentRect.pointee.size.height = height
            lineFragmentUsedRect.pointee.size.height = height
            baselineOffset.pointee = 0
            return true
        }
        guard at < storage.length, !NSLocationInRange(at, activeLine) else { return false }
        if storage.attribute(.qmTableDelimiter, at: at, effectiveRange: nil) != nil {
            lineFragmentRect.pointee.size.height = 1
            lineFragmentUsedRect.pointee.size.height = 1
            baselineOffset.pointee = 0
            return true
        }
        // A paragraph that starts with hidden glyphs (a heading's `## `):
        // TextKit hangs them on the line before, so the visible line no
        // longer starts the paragraph and loses its space above. Put it back.
        let ns = storage.string as NSString
        let start = ns.lineRange(for: NSRange(location: at, length: 0)).location
        guard start < at,
              (start..<at).allSatisfy({ storage.attribute(.qmSyntax, at: $0, effectiveRange: nil) != nil }),
              let before = (storage.attribute(.paragraphStyle, at: at, effectiveRange: nil) as? NSParagraphStyle)?
                .paragraphSpacingBefore, before > 0 else { return false }
        lineFragmentRect.pointee.size.height += before
        lineFragmentUsedRect.pointee.size.height += before
        baselineOffset.pointee += before
        return true
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
        characterIndexes charIndexes: UnsafePointer<Int>, font aFont: NSFont, forGlyphRange glyphRange: NSRange
    ) -> Int {
        guard isReading, let storage = layoutManager.textStorage else { return 0 }
        var changed = false
        var out = [NSLayoutManager.GlyphProperty](repeating: [], count: glyphRange.length)
        var glyphOut = [CGGlyph](UnsafeBufferPointer(start: glyphs, count: glyphRange.length))
        var bullet: UniChar = 0x2022
        var bulletGlyph: CGGlyph = 0
        let hasBullet = CTFontGetGlyphsForCharacters(aFont, &bullet, &bulletGlyph, 1)
        let grids = layoutManager as? HorizontalRuleLayoutManager
        var table: NSRange?
        var notTable = -1
        for i in 0..<glyphRange.length {
            out[i] = props[i]
            let at = charIndexes[i]
            // An image line drawn as its picture hides its source text.
            if let grids, storage.attribute(.qmImage, at: at, effectiveRange: nil) != nil, grids.renderedImage(at: at) != nil {
                if !props[i].contains(.controlCharacter) { out[i] = .null; changed = true }
                continue
            }
            // A table drawn as a grid hides its source text.
            if let grids, at != notTable, storage.attribute(.qmTable, at: at, effectiveRange: nil) != nil {
                if table.map({ !NSLocationInRange(at, $0) }) ?? true { table = grids.renderedTable(at: at) }
                if let table, NSLocationInRange(at, table) {
                    if !props[i].contains(.controlCharacter) { out[i] = .null; changed = true }
                    continue
                }
                notTable = at
            }
            if !NSLocationInRange(at, activeLine), storage.attribute(.qmTaskBullet, at: at, effectiveRange: nil) != nil {
                out[i] = .controlCharacter
                changed = true
                continue
            }
            if !NSLocationInRange(at, activeLine), storage.attribute(.qmSyntax, at: at, effectiveRange: nil) != nil {
                out[i] = .null
                changed = true
            } else if hasBullet, !NSLocationInRange(at, activeLine), storage.attribute(.qmKeepSyntax, at: at, effectiveRange: nil) != nil,
                      let c = (storage.string as NSString).substring(with: NSRange(location: at, length: 1)).utf16.first,
                      c == 0x2D || c == 0x2A || c == 0x2B {
                glyphOut[i] = bulletGlyph
                changed = true
            }
        }
        guard changed else { return 0 }
        out.withUnsafeBufferPointer { props in glyphOut.withUnsafeBufferPointer {
            layoutManager.setGlyphs($0.baseAddress!, properties: props.baseAddress!, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
        } }
        return glyphRange.length
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction,
        forControlCharacterAt charIndex: Int
    ) -> NSLayoutManager.ControlCharacterAction {
        guard let storage = layoutManager.textStorage, charIndex < storage.length,
              storage.attribute(.qmTaskBullet, at: charIndex, effectiveRange: nil) != nil else { return action }
        return .zeroAdvancement
    }

    /// Fence starts kept between keystrokes, so a large note's blocks
    /// don't rescan on every key. A full restyle (load, settings) resets it.
    private let fenceIndex = FenceIndex()

    /// Above this many characters styling runs in chunks: the opening
    /// screen is styled at once, the rest fills in while the note is
    /// being read. Below it, a full restyle is quick enough.
    private static let progressiveLimit = 150_000
    private static let chunkSize = 80_000
    /// Past this (UTF-16 units ≈ a 5 MB file), the note keeps its source
    /// look: markdown styling a note that big costs more than it gives.
    static let plainTextLimit = 2_500_000
    /// Where chunk styling has reached; `length` when fully styled.
    private var styledUpTo = 0
    private var chunkWork: DispatchWorkItem?
    /// The note is past the plain-text limit: no markdown styling.
    private(set) var isUsingPlainText = false
    /// View › Style Large File: style anyway past `plainTextLimit`.
    var forceMarkdownStyle = false

    /// Styles the note for display: small notes at once, big ones in
    /// chunks that keep the opening screen quick, huge ones as plain text.
    /// Progressive mode extends the first chunk through the visible range
    /// (or `preferVisibleAt` when restoring a saved scroll) so what you
    /// see is styled before the rest of a long note fills in.
    func restyleForDisplay(preferVisibleAt: Int? = nil) {
        chunkWork?.cancel()
        chunkWork = nil
        guard let storage = textView.textStorage else { return }
        let ns = storage.string as NSString
        let length = ns.length
        if !forceMarkdownStyle, length > Self.plainTextLimit {
            isUsingPlainText = true
            styledUpTo = length
            applyPlainTextLook(storage)
            applyFocusDim()
            onStatsNeedUpdate?()
            return
        }
        isUsingPlainText = false
        guard length > Self.progressiveLimit else {
            styledUpTo = length
            restyle()
            onStatsNeedUpdate?()
            return
        }
        // Cover the viewport in the first chunk (line-aligned), then walk
        // the rest. `preferVisibleAt` is the saved top when reopening.
        styledUpTo = 0
        let visibleStart = preferVisibleAt ?? position.top
        if visibleStart > 0, visibleStart < length {
            let targetEnd = min(visibleStart + Self.chunkSize, length)
            let firstEnd = NSMaxRange(ns.lineRange(for: NSRange(location: max(0, targetEnd - 1), length: 0)))
            restyle(chunk: NSRange(location: 0, length: firstEnd))
            styledUpTo = firstEnd
        }
        styleNextChunk()
        scheduleChunk()
        applyFocusDim()
        onStatsNeedUpdate?()
    }

    /// One chunk of a progressive restyle, ending on a blank line where
    /// one is near so a table or quote block isn't cut in half. Fences
    /// may straddle the edge: their membership comes from the global
    /// fence list, and contiguous attributes draw one panel anyway.
    private func styleNextChunk() {
        guard let storage = textView.textStorage else { return }
        let ns = storage.string as NSString
        let length = ns.length
        guard styledUpTo < length else { styledUpTo = length; return }
        var end = min(styledUpTo + Self.chunkSize, length)
        var hunt = end
        for _ in 0..<40 where hunt < length {
            let line = ns.lineRange(for: NSRange(location: hunt, length: 0))
            var i = line.location
            while i < NSMaxRange(line),
                  ns.character(at: i) == 0x20 || ns.character(at: i) == 0x09
                  || ns.character(at: i) == 0x0A || ns.character(at: i) == 0x0D { i += 1 }
            hunt = NSMaxRange(line)
            end = NSMaxRange(line)
            if i == NSMaxRange(line) { break }  // a blank line: a clean edge
        }
        restyle(chunk: NSRange(location: styledUpTo, length: end - styledUpTo))
        styledUpTo = end
    }

    private func scheduleChunk() {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.styleNextChunk()
            if self.styledUpTo < (self.textView.string as NSString).length {
                self.scheduleChunk()
            } else {
                self.chunkWork = nil
            }
        }
        chunkWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: work)
    }

    /// The huge-note look: the body font and colour, nothing else.
    private func applyPlainTextLook(_ storage: NSTextStorage) {
        let palette = Palette.for(Settings.theme, style: Settings.resolvedPaletteStyle)
        storage.setAttributes(
            [.font: textView.font ?? .systemFont(ofSize: Settings.fontSize), .foregroundColor: palette.text],
            range: NSRange(location: 0, length: (storage.string as NSString).length)
        )
    }

    private func restyle(edited: NSRange? = nil, chunk: NSRange? = nil) {
        guard let storage = textView.textStorage else { return }
        guard !isUsingPlainText else {
            applyPlainTextLook(storage)
            applyFocusDim()
            return
        }
        MarkdownStyler.restyle(
            storage, size: Settings.fontSize, theme: Settings.theme,
            edited: edited, chunk: chunk, fenceIndex: fenceIndex,
            typography: Settings.typographyStyle, paletteStyle: Settings.resolvedPaletteStyle
        )
        applyFocusDim()
    }

    func textStorage(
        _ textStorage: NSTextStorage,
        didProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters) else { return }
        if let earlier = pendingEdit {
            let start = min(earlier.location, editedRange.location)
            let earlierEnd = NSMaxRange(earlier) + (editedRange.location <= NSMaxRange(earlier) ? delta : 0)
            let end = max(earlierEnd, NSMaxRange(editedRange))
            pendingEdit = NSRange(location: start, length: max(0, end - start))
        } else {
            pendingEdit = editedRange
        }
    }

    func textDidChange(_ notification: Notification) {
        // Mid-composition the input method's underline must survive;
        // the edit stays pending until it's committed.
        if !textView.hasMarkedText(), let edited = pendingEdit {
            pendingEdit = nil
            restyle(edited: edited)
        }
        updateEmptyStarter()
        refreshFrontMatterBanner()
        onStatsNeedUpdate?()
        scheduleTypewriterScroll()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        updateActiveLine()
    }

    /// Line breaks stay `\n` in the editor (the document converts on
    /// save), so pasted CRLF text is normalised on the way in.
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        guard let text, text.utf8.contains(0x0D) else { return true }
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        DispatchQueue.main.async { textView.insertText(normalized, replacementRange: range) }
        return false
    }

    /// In a new document made from a template, selects the title so
    /// typing replaces it.
    func placeCaretAtFirstBlank() {
        let ns = textView.string as NSString
        var location = 0
        while location < ns.length {
            let line = ns.lineRange(for: NSRange(location: location, length: 0))
            let text = ns.substring(with: line)
            if text.hasPrefix("# ") {
                let title = text.dropFirst(2).trimmingCharacters(in: .newlines)
                textView.setSelectedRange(NSRange(location: line.location + 2, length: (title as NSString).length))
                textView.scrollRangeToVisible(textView.selectedRange())
                return
            }
            location = NSMaxRange(line)
        }
    }

    // MARK: Appearance

    private func applySettings() {
        let theme = Settings.theme
        let typography = Settings.typographyStyle
        let paletteStyle = Settings.resolvedPaletteStyle
        let palette = Palette.for(theme, style: paletteStyle)
        let font = MarkdownStyler.bodyFont(size: Settings.fontSize, style: typography)
        let styleChanged = appliedStyle?.size != Settings.fontSize
            || appliedStyle?.theme != theme
            || appliedStyle?.typography != typography
            || appliedStyle?.paletteStyle != paletteStyle
        appliedStyle = (Settings.fontSize, theme, typography, paletteStyle)
        view.appearance = NSAppearance(named: theme.appearanceName)
        refreshFrontMatterBanner()
        textView.insertionPointColor = palette.cursor
        textView.selectedTextAttributes = [.backgroundColor: palette.selection]
        if let layoutManager = textView.layoutManager as? HorizontalRuleLayoutManager {
            layoutManager.ruleColor = palette.divider
            layoutManager.codeBlockColor = palette.codeBackground
            layoutManager.panelBorderColor = palette.divider
            layoutManager.panelFillColor = palette.codeBackground
            layoutManager.checkboxColor = palette.text.withAlphaComponent(0.45)
            layoutManager.checkboxAccent = palette.cursor
            layoutManager.chipColors = [palette.codeBackground, palette.highlight, palette.tagBackground]
            layoutManager.calloutWash = theme == .dark ? 0.10 : 0.07
            layoutManager.tableBodyFont = Design.monoFont(size: (Settings.fontSize * Design.codeScale).rounded())
        }
        textView.font = font
        updateEmptyStarter()
        // When the empty-state chips are up the placeholder stays blank;
        // otherwise a quiet line still points at `/` for blocks.
        let hintText = emptyStarter.isHidden
            ? L("Start writing. Type / to insert a block.")
            : ""
        let hint = NSAttributedString(string: hintText, attributes: [
            .font: font, .foregroundColor: palette.text.withAlphaComponent(0.68),
            .paragraphStyle: MarkdownStyler.bodyParagraph(font: font),
        ])
        if textView.responds(to: NSSelectorFromString("setPlaceholderAttributedString:")) {
            textView.setValue(hint, forKey: "placeholderAttributedString")
        }
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: palette.text,
            .paragraphStyle: MarkdownStyler.bodyParagraph(font: font),
        ]
        if styleChanged { restyleForDisplay() }
        // Theme/size changes rebuild colours; always re-dim so focus mode
        // never keeps a stale temporary colour on plain-text notes.
        applyFocusDim()
        updateColumn()
        scheduleTypewriterScroll()
        onStatsNeedUpdate?()
        textView.needsDisplay = true
    }

    /// Size and theme, the only settings that change the text's attributes.
    private var appliedStyle: (size: CGFloat, theme: Theme, typography: TypographyStyle, paletteStyle: PaletteStyle)?
    private var focusParagraph = NSRange(location: NSNotFound, length: 0)

    // MARK: Focus mode

    /// Soften runs outside the caret's paragraph with temporary colours
    /// so a restyle can undo them without rewriting the storage.
    private func applyFocusDim() {
        guard let layoutManager = textView.layoutManager, let storage = textView.textStorage else { return }
        let all = NSRange(location: 0, length: storage.length)
        if all.length > 0 {
            layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
        }
        guard Settings.focusMode, storage.length > 0 else {
            focusParagraph = NSRange(location: NSNotFound, length: 0)
            return
        }
        let ns = storage.string as NSString
        let caret = min(textView.selectedRange().location, ns.length)
        let paragraph = ns.paragraphRange(for: NSRange(location: caret, length: 0))
        focusParagraph = paragraph
        var index = 0
        while index < storage.length {
            var effective = NSRange()
            let color = storage.attribute(.foregroundColor, at: index, effectiveRange: &effective) as? NSColor
            let next = NSMaxRange(effective)
            defer { index = next }
            guard let color, effective.length > 0 else { continue }
            let before = NSRange(location: effective.location, length: max(0, paragraph.location - effective.location))
            let afterStart = NSMaxRange(paragraph)
            let after = NSRange(location: afterStart, length: max(0, next - afterStart))
            for piece in [before, after] where piece.length > 0 && NSIntersectionRange(piece, effective).length > 0 {
                let clipped = NSIntersectionRange(piece, effective)
                guard clipped.length > 0 else { continue }
                let dimmed = color.withAlphaComponent(max(0.12, color.alphaComponent * Design.focusDim))
                layoutManager.addTemporaryAttribute(.foregroundColor, value: dimmed, forCharacterRange: clipped)
            }
        }
        textView.needsDisplay = true
    }

    // MARK: Typewriter scrolling

    private func scheduleTypewriterScroll() {
        typewriterWork?.cancel()
        guard Settings.typewriterScrolling,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let work = DispatchWorkItem { [weak self] in self?.centerCaret() }
        typewriterWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: work)
    }

    private func centerCaret() {
        guard Settings.typewriterScrolling,
              let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return }
        let length = (textView.string as NSString).length
        let caret = min(textView.selectedRange().location, max(0, length))
        let glyph = length == 0 ? 0 : layoutManager.glyphIndexForCharacter(at: min(caret, length - 1))
        layoutManager.ensureLayout(for: container)
        let rect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 0), in: container)
        let origin = textView.textContainerOrigin
        let caretY = rect.midY + origin.y
        let visible = scrollView.contentView.bounds
        let target = caretY - visible.height * Design.typewriterAnchor
        let maxY = max(0, textView.bounds.height - visible.height)
        let y = min(max(0, target), maxY)
        guard abs(y - visible.origin.y) > 0.5 else { return }
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// The text keeps to `Design.measure` characters; extra width
    /// becomes equal margins either side. Typewriter mode adds bottom
    /// overscroll so the last lines can sit mid-window.
    private func updateColumn() {
        let width = scrollView.contentView.bounds.width
        let height = scrollView.contentView.bounds.height
        let minimum: CGFloat = 32
        let inset = max(minimum, ((width - Design.columnWidth(size: Settings.fontSize, style: Settings.typographyStyle)) / 2).rounded(.down))
        let size = NSSize(width: inset, height: Design.verticalInset)
        if textView.textContainerInset != size { textView.textContainerInset = size }
        let bottom: CGFloat = Settings.typewriterScrolling ? max(0, (height * (1 - Design.typewriterAnchor)).rounded()) : 0
        let insets = NSEdgeInsets(top: 0, left: 0, bottom: bottom, right: 0)
        if scrollView.contentInsets.bottom != insets.bottom || scrollView.contentInsets.top != insets.top {
            scrollView.contentInsets = insets
            scrollView.scrollerInsets = insets
        }
    }
}
