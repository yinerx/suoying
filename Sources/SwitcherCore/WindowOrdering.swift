/// 最近使用（MRU）列表：最近聚焦的窗口在最前。
public struct MRUList<ID: Hashable>: Equatable {
    public private(set) var items: [ID] = []
    public let capacity: Int

    public init(capacity: Int = 256) {
        self.capacity = max(1, capacity)
    }

    public mutating func touch(_ id: ID) {
        items.removeAll { $0 == id }
        items.insert(id, at: 0)
        if items.count > capacity { items.removeLast(items.count - capacity) }
    }

    public mutating func remove(_ id: ID) {
        items.removeAll { $0 == id }
    }

    /// 窗口消失后清掉它，避免列表无限增长。
    public mutating func retain(only alive: Set<ID>) {
        items.removeAll { !alive.contains($0) }
    }

    /// id -> 名次（0 = 最近）。
    public func ranks() -> [ID: Int] {
        Dictionary(uniqueKeysWithValues: items.enumerated().map { ($1, $0) })
    }
}

/// 切换器的排序规则（按方案 2.1：切换器要 MRU 顺序，z-order 只做补充）：
/// 1. 未最小化的窗口在前，最小化的在后；
/// 2. 同一组内，在 MRU 里出现过的按最近程度排；
/// 3. 没出现过的按 CG z-order（前到后）；
/// 4. 再相同就保持输入顺序（稳定）。
public enum WindowOrdering {
    struct SortKey: Comparable {
        let minimizedGroup: Int
        let mruRank: Int
        let zIndex: Int
        let inputIndex: Int

        static func < (lhs: SortKey, rhs: SortKey) -> Bool {
            (lhs.minimizedGroup, lhs.mruRank, lhs.zIndex, lhs.inputIndex)
                < (rhs.minimizedGroup, rhs.mruRank, rhs.zIndex, rhs.inputIndex)
        }
    }

    public static func sort(
        _ windows: [WindowCandidate], mru: MRUList<WindowIdentity>
    ) -> [WindowCandidate] {
        let ranks = mru.ranks()
        return windows.enumerated()
            .map { (key: key(for: $1, at: $0, ranks: ranks), window: $1) }
            .sorted { $0.key < $1.key }
            .map(\.window)
    }

    static func key(
        for window: WindowCandidate, at index: Int, ranks: [WindowIdentity: Int]
    ) -> SortKey {
        SortKey(
            minimizedGroup: window.isMinimized ? 1 : 0,
            mruRank: ranks[window.identity] ?? Int.max,
            zIndex: window.server?.zIndex ?? Int.max,
            inputIndex: index
        )
    }
}

/// 把枚举结果变成面板要显示的列表：配对 → 过滤 → 补上其他 Space 的全屏窗口 → 排序。
public enum WindowListBuilder {
    public static func build(
        probes: [AXWindowProbe],
        apps: [AppDescriptor],
        servers: [ServerWindow],
        options: FilterOptions,
        mru: MRUList<WindowIdentity>,
        remembered: [UInt32: WindowIdentity] = [:]
    ) -> [WindowCandidate] {
        let matches = WindowMatcher.match(probes: probes, servers: servers)
        let candidates = combine(probes: probes, apps: apps, matches: matches)
        let fullScreen = FullScreenWindows.candidates(
            servers: servers, apps: apps,
            matchedWindowIDs: Set(matches.values.map(\.windowID)),
            knownProbeIDs: Set(probes.map(\.identity)),
            remembered: remembered, options: options
        )
        return WindowOrdering.sort(WindowFilter.apply(candidates, options: options) + fullScreen, mru: mru)
    }

    public static func combine(
        probes: [AXWindowProbe], apps: [AppDescriptor], servers: [ServerWindow]
    ) -> [WindowCandidate] {
        combine(probes: probes, apps: apps, matches: WindowMatcher.match(probes: probes, servers: servers))
    }

    static func combine(
        probes: [AXWindowProbe], apps: [AppDescriptor], matches: [WindowIdentity: ServerWindow]
    ) -> [WindowCandidate] {
        let appsByPID = Dictionary(apps.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        return probes.compactMap { probe in
            guard let app = appsByPID[probe.identity.pid] else { return nil }
            return WindowCandidate(probe: probe, app: app, server: matches[probe.identity])
        }
    }
}
