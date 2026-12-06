/// Picks where to send the user after they land on the blocked layout.
///
/// Coming from any layout other than `fallback`, they most likely wanted the
/// fallback (the layout that replaced the blocked one). Coming from the
/// fallback itself, they were trying to leave it (cycling with "Select next
/// source", or Ctrl-Space back to a recent layout), so sending them back would
/// trap them; move on to a neighbor of the blocked layout in `order` instead.
public func redirectTarget(blocked: String, previous: String?, fallback: String, order: [String]) -> String {
    guard previous == fallback else { return fallback }
    // The system has been seen to list an input source twice. With a repeat,
    // "the neighbor" could be the blocked layout itself or the fallback.
    var seen = Set<String>()
    let order = order.filter { seen.insert($0).inserted }
    guard order.count > 2, let i = order.firstIndex(of: blocked) else { return fallback }
    let next = order[(i + 1) % order.count]
    let prev = order[(i + order.count - 1) % order.count]
    return next != fallback ? next : prev
}
