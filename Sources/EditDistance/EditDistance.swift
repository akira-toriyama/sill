// EditDistance — the one distance behind sill's did-you-mean hints.
//
// `CLIKit` (flags and domains) and `Palette` (theme names) both measure with it,
// and neither depends on the other, so it is a module of its own. `package`
// access, because no app calls it: an app gets a hint from `resolve` or
// `suggest`. How close is close enough is the caller's to decide.

/// Classic Levenshtein edit distance. Flags and names are short, so the two-row
/// DP is plenty.
package func levenshtein(_ lhs: String, _ rhs: String) -> Int {
    let a = Array(lhs), b = Array(rhs)
    if a.isEmpty { return b.count }
    if b.isEmpty { return a.count }
    var prev = Array(0...b.count)
    var cur = [Int](repeating: 0, count: b.count + 1)
    for i in 1...a.count {
        cur[0] = i
        for j in 1...b.count {
            let cost = a[i - 1] == b[j - 1] ? 0 : 1
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
        }
        swap(&prev, &cur)
    }
    return prev[b.count]
}
