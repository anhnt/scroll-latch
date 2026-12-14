// scroll-latch: stop a free-spinning mouse wheel from scrolling whatever the
// pointer moves onto. A wheel "burst" (events less than `gap` seconds apart) is
// latched to the point and window where it started:
//  - pointer still over that window: the event is delivered at the start point,
//    so the original pane (editor, tree...) keeps scrolling, like a trackpad.
//  - pointer over another window: the event is dropped. macOS routes wheel events
//    between windows by the real cursor position, so they can't be redirected.
//
// Usage: scroll-latch [gap-seconds]   (default 0.3)
//        scroll-latch --selftest
import ApplicationServices

struct Latch {
    var gap: Double
    var origin = CGPoint.zero
    var window: Int? = nil
    var last = -Double.infinity

    // Where a wheel event at pointer `p`, time `t` should be delivered; nil = drop it.
    mutating func target(for p: CGPoint, time t: Double, windowAt: (CGPoint) -> Int?) -> CGPoint? {
        if t - last > gap { origin = p; window = windowAt(p) }  // new burst starts here
        last = t  // dropped events extend the burst too, so the whole spin tail is handled
        if p != origin && windowAt(p) != window { return nil }
        return origin
    }
}

// Window number of the frontmost normal (layer 0) window under p. ~1 ms, so it
// only runs when the pointer has moved during a burst.
func windowNumber(at p: CGPoint) -> Int? {
    let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else { return nil }
    for w in list where (w[kCGWindowLayer as String] as? Int) == 0
        && ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0 {
        guard let b = w[kCGWindowBounds as String] as? NSDictionary,
              let r = CGRect(dictionaryRepresentation: b), r.contains(p) else { continue }
        return w[kCGWindowNumber as String] as? Int
    }
    return nil
}

if CommandLine.arguments.contains("--selftest") {
    // Window 1 spans x 0..<300 (editor at x 50, tree at x 250), window 2 is x 300..<600.
    let win: (CGPoint) -> Int? = { $0.x < 300 ? 1 : $0.x < 600 ? 2 : nil }
    var l = Latch(gap: 0.3)
    let editor = CGPoint(x: 50, y: 50), tree = CGPoint(x: 250, y: 50), other = CGPoint(x: 400, y: 50)
    precondition(l.target(for: editor, time: 0, windowAt: win) == editor, "burst starts at pointer")
    precondition(l.target(for: tree, time: 0.1, windowAt: win) == editor, "same window: redirected to start point")
    precondition(l.target(for: other, time: 0.2, windowAt: win) == nil, "other window: dropped")
    precondition(l.target(for: other, time: 0.45, windowAt: win) == nil, "gap counts from last event")
    precondition(l.target(for: other, time: 1.0, windowAt: win) == other, "fresh burst in other window passes")
    print("selftest ok")
    exit(0)
}

setvbuf(stdout, nil, _IOLBF, 0)  // launchd gives a file, not a tty: flush status lines to the log
let gap = CommandLine.arguments.dropFirst().first.flatMap(Double.init) ?? 0.3
var latch = Latch(gap: gap)
var tap: CFMachPort?

// Modifying events needs Accessibility. Prompt once, then idle instead of exiting,
// so launchd doesn't restart-loop and re-prompt. AXIsProcessTrusted caches its
// answer per process, so after granting, the agent must be restarted.
let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
if !AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) {
    print("no Accessibility permission. Grant it, then: launchctl kickstart -k gui/$(id -u)/local.scroll-latch")
    while true { pause() }
}

let callback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    // Trackpad / Magic Mouse gestures carry phases and macOS already latches them.
    if event.getIntegerValueField(.scrollWheelEventScrollPhase) != 0
        || event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0 {
        return Unmanaged.passUnretained(event)
    }
    // Own clock, not event.timestamp: that is mach ticks on Apple Silicon (not ns,
    // so a 0.3 s gap became ~12 s) and 0 on synthetic events (burst never ended).
    let now = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9
    guard let p = latch.target(for: event.location, time: now, windowAt: windowNumber) else { return nil }
    event.location = p
    return Unmanaged.passUnretained(event)
}

tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                        eventsOfInterest: CGEventMask(1 << CGEventType.scrollWheel.rawValue),
                        callback: callback, userInfo: nil)
guard let tap else { print("could not create event tap"); exit(1) }
CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
CGEvent.tapEnable(tap: tap, enable: true)
print("scroll-latch running, gap \(gap)s")
CFRunLoopRun()
