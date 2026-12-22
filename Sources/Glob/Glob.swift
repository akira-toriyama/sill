// Glob — the `*` / `?` match behind the family's filters on bundle ids, window
// titles and input sources.
//
// Mechanism only. The app owns the list of patterns and what the list means: a
// `!` prefix that excludes, or whether an empty list matches everything.

/// True when `pattern` matches the whole of `text`, ignoring case.
///
/// `*` matches any run of characters, including none. `?` matches exactly one.
/// Every other character matches itself, and there is no escape, so a pattern
/// cannot ask for a literal `*` or `?`.
public func globMatch(_ text: String, pattern: String) -> Bool {
    let t = Array(text.lowercased())
    let p = Array(pattern.lowercased())
    var ti = 0
    var pi = 0
    // Only the latest `*` is ever retried, which bounds the work at
    // text × pattern. Recursion over every `*` is exponential on `*a*a*a*b`.
    var star: (pi: Int, ti: Int)?
    while ti < t.count {
        // `*` comes before the literal comparison: a `*` in `text` equals the
        // one in `pattern`, and would use it up as an ordinary character.
        if pi < p.count, p[pi] == "*" {
            star = (pi, ti)
            pi += 1
        } else if pi < p.count, p[pi] == "?" || p[pi] == t[ti] {
            pi += 1
            ti += 1
        } else if let last = star {
            star = (last.pi, last.ti + 1)
            pi = last.pi + 1
            ti = last.ti + 1
        } else {
            return false
        }
    }
    return p[pi...].allSatisfy { $0 == "*" }
}
