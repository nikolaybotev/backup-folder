import Foundation

/// Lexical path containment for presenter callbacks (no filesystem access).
enum WatchPathGate {
    enum SubitemMoveEffect: Equatable {
        case recheck
        case leave(dropOldClaim: Bool)
    }

  private static func stripPrivatePrefix(_ path: String) -> String {
    if path.hasPrefix("/private") {
      return String(path.dropFirst("/private".count))
    }
    return path
  }

  private static func dropTrailingSlash(_ path: String) -> String {
    if path == "/" { return "/" }
    var p = path
    while p.count > 1, p.hasSuffix("/") {
      p.removeLast()
    }
    return p
  }

  /// Collapses an absolute path string; returns nil when the input is not absolute.
  private static func collapseAbsolute(_ path: String) -> String? {
    let trimmed = dropTrailingSlash(path)
    guard trimmed.hasPrefix("/") else { return nil }

    if trimmed == "/" { return "/" }

    var components = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    if components.first == "" {
      components.removeFirst()
    }

    var stack: [String] = []
    for comp in components {
      if comp.isEmpty || comp == "." { continue }
      if comp == ".." {
        if !stack.isEmpty { stack.removeLast() }
        continue
      }
      stack.append(comp)
    }

    if stack.isEmpty { return "/" }
    return "/" + stack.joined(separator: "/")
  }

  private static func strippedWatchSpellings(_ watchSpellings: [String]) -> [String] {
    var seen = Set<String>()
    var out: [String] = []
    for spelling in watchSpellings {
      let trimmed = dropTrailingSlash(spelling)
      guard let collapsed = collapseAbsolute(trimmed) else { continue }
      let stripped = stripPrivatePrefix(collapsed)
      if seen.insert(stripped).inserted {
        out.append(stripped)
      }
    }
    return out
  }

  private static func strippedCandidate(_ path: String) -> String? {
    let trimmed = dropTrailingSlash(path)
    guard let collapsed = collapseAbsolute(trimmed) else { return nil }
    return stripPrivatePrefix(collapsed)
  }

  /// True when the path is lexically inside any of the watch spellings.
  static func isLexicallyInside(_ path: String, watchSpellings: [String]) -> Bool {
    guard let candidate = strippedCandidate(path) else { return false }
    let spellings = strippedWatchSpellings(watchSpellings)
    for spelling in spellings {
      if spelling == "/" { return true }
      if candidate == spelling { return true }
      if candidate.hasPrefix(spelling + "/") { return true }
    }
    return false
  }

  static func subitemMoveEffect(
    oldPath: String,
    newPath: String,
    watchSpellings: [String]
  ) -> SubitemMoveEffect {
    let oldInside = isLexicallyInside(oldPath, watchSpellings: watchSpellings)
    guard isLexicallyInside(newPath, watchSpellings: watchSpellings) else {
      return .leave(dropOldClaim: oldInside)
    }
    return .recheck
  }
}