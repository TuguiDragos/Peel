public enum TweakSections {
    public static func of(_ tweaks: [Tweak]) -> [[Tweak]] {
        var sections: [[Tweak]] = []
        var others: [Tweak] = []
        var index = tweaks.startIndex
        while index < tweaks.endIndex {
            let tweak = tweaks[index]
            let under = tweaks[(index + 1)...].prefix { $0.onlyWhile == tweak.id }
            if under.isEmpty {
                others.append(tweak)
            } else {
                if !others.isEmpty { sections.append(others) }
                others = []
                sections.append([tweak] + under)
            }
            index += 1 + under.count
        }
        if !others.isEmpty { sections.append(others) }
        return sections
    }
}
