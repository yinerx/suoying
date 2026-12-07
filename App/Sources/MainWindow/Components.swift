import AppKit
import Charts
import SwiftUI
import SwitcherCore

// MARK: - 面板配色

/// 右侧面板里卡片与文字的颜色。卡片近乎不透明，保证在渐变底色上的文字对比度。
struct PanelStyleTokens {
    let dark: Bool
    let increasedContrast: Bool

    var cardFill: Color {
        dark ? Color(.sRGB, red: 0.125, green: 0.130, blue: 0.145, opacity: increasedContrast ? 1 : 0.94)
             : Color.white.opacity(increasedContrast ? 1 : 0.90)
    }

    var cardStroke: Color { Color.primary.opacity(increasedContrast ? 0.35 : (dark ? 0.10 : 0.06)) }
    var track: Color { Color.primary.opacity(dark ? 0.10 : 0.07) }
    var up: Color { dark ? Color(red: 0.40, green: 0.80, blue: 0.55) : Color(red: 0.13, green: 0.55, blue: 0.33) }
    var down: Color { dark ? Color(red: 0.98, green: 0.45, blue: 0.40) : Color(red: 0.78, green: 0.20, blue: 0.16) }
    var accent: Color { dark ? Theme.cinnabarHighlight : Theme.cinnabar }
}

struct TokensKey: EnvironmentKey {
    static let defaultValue = PanelStyleTokens(dark: false, increasedContrast: false)
}

extension EnvironmentValues {
    var panelTokens: PanelStyleTokens {
        get { self[TokensKey.self] }
        set { self[TokensKey.self] = newValue }
    }
}

/// 给面板内容注入配色。
struct PanelTokensModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.environment(\.panelTokens, PanelStyleTokens(dark: scheme == .dark, increasedContrast: contrast == .increased))
    }
}

// MARK: - 卡片

struct Card<Content: View>: View {
    var title: String?
    var trailing: String?
    @ViewBuilder var content: Content
    @Environment(\.panelTokens) private var tokens

    init(_ title: String? = nil, trailing: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if title != nil || trailing != nil {
                HStack {
                    if let title { Text(title).font(.system(size: 13, weight: .semibold)) }
                    Spacer()
                    if let trailing {
                        Text(trailing).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tokens.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tokens.cardStroke, lineWidth: 0.5))
    }
}

/// 顶部数字卡片：图标、标题、大数字、单位、下方一行说明（可带涨跌）。
struct KPICard: View {
    let symbol: String
    let title: String
    let value: String
    var unit: String = ""
    var change: Double?
    var note: String
    @Environment(\.panelTokens) private var tokens

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tokens.accent)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6).fill(tokens.accent.opacity(0.12)))
                    Text(title).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if !unit.isEmpty {
                        Text(unit).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 4) {
                    if let change { ChangeLabel(change: change) }
                    Text(note).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 涨跌：▲ 12.4% / ▼ 6.3%。
struct ChangeLabel: View {
    let change: Double
    @Environment(\.panelTokens) private var tokens

    var body: some View {
        let up = change >= 0
        Text("\(up ? "▲" : "▼") \(Formatters.percent(abs(change)))")
            .font(.system(size: 11, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(up ? tokens.up : tokens.down)
            .accessibilityLabel(up ? "上升 \(Formatters.percent(change))" : "下降 \(Formatters.percent(-change))")
    }
}

/// 页面标题行。
struct PageHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 22, weight: .bold))
                if let subtitle {
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .layoutPriority(-1)
            Spacer(minLength: 12)
            trailing.fixedSize()
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = EmptyView()
    }
}

/// 琥珀色提示条（暂停记录、热键失败）。
struct AmberBanner: View {
    let symbol: String
    let text: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.orange)
            Text(text).font(.system(size: 12))
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action).controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.16)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.orange.opacity(0.35), lineWidth: 0.5))
    }
}

// MARK: - 格式

enum Formatters {
    static func percent(_ value: Double, digits: Int = 1) -> String {
        String(format: "%.\(digits)f%%", value * 100)
    }

    static func count(_ value: Int) -> String { value.formatted() }

    static func monthDay(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.month, .day], from: date)
        return "\(c.month ?? 0)月\(c.day ?? 0)日"
    }

    static let weekdayNames = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    static func weekday(_ date: Date, calendar: Calendar) -> String {
        weekdayNames[(calendar.component(.weekday, from: date) + 5) % 7]
    }

    /// 「11月30日 至 12月6日」「12月7日 周一」「2026年12月」。
    static func periodTitle(_ period: StatsPeriod) -> String {
        let calendar = period.calendar
        switch period.kind {
        case .day:
            return "\(monthDay(period.start, calendar: calendar)) \(weekday(period.start, calendar: calendar))"
        case .week:
            let last = period.end.addingTimeInterval(-1)
            return "\(monthDay(period.start, calendar: calendar)) 至 \(monthDay(last, calendar: calendar))"
        case .month:
            let c = calendar.dateComponents([.year, .month], from: period.start)
            return "\(c.year ?? 0)年\(c.month ?? 0)月"
        }
    }

    static func relativePeriodName(_ period: StatsPeriod, now: Date = Date()) -> String {
        let current = StatsPeriod(kind: period.kind, containing: now, calendar: period.calendar)
        let previous = current.previous
        switch period.kind {
        case .day: return period == current ? "今天" : (period == previous ? "昨天" : "当天")
        case .week: return period == current ? "本周" : (period == previous ? "上周" : "当周")
        case .month: return period == current ? "本月" : (period == previous ? "上月" : "当月")
        }
    }

    static func previousName(_ kind: StatsPeriod.Kind) -> String {
        switch kind {
        case .day: return "昨天"
        case .week: return "上周"
        case .month: return "上月"
        }
    }
}

// MARK: - 颜色

/// 图表系列颜色：每个 App 用它图标的主色，没有明显主色（黑白图标）时从备用色里按顺序取。
@MainActor
enum SeriesColors {
    static let fallback: [Color] = [
        Color(red: 0.20, green: 0.22, blue: 0.27), Color(red: 0.36, green: 0.42, blue: 0.55),
        Color(red: 0.55, green: 0.47, blue: 0.62), Color(red: 0.42, green: 0.55, blue: 0.50),
    ]
    static let other = Color.gray.opacity(0.45)

    static func colors(for bundles: [String]) -> [String: Color] {
        var result: [String: Color] = [:]
        var fallbackIndex = 0
        var usedHues: [Double] = []
        for bundle in bundles {
            let tint = AppTintCache.shared.tint(for: bundle)
            if !tint.isNeutral {
                let accent = tint.accent
                let hue = accent.hsb.h
                // 和已用颜色色相太接近时换成图标里的第二主色。
                if usedHues.contains(where: { abs($0 - hue) < 0.03 || abs($0 - hue) > 0.97 }), tint.colors.count > 1 {
                    let second = tint.colors[1].hsb
                    let alt = RGB(h: second.h, s: max(second.s, 0.35), b: min(second.b, 0.82))
                    usedHues.append(second.h)
                    result[bundle] = alt.color
                } else {
                    usedHues.append(hue)
                    result[bundle] = accent.color
                }
            } else {
                result[bundle] = fallback[fallbackIndex % fallback.count]
                fallbackIndex += 1
            }
        }
        return result
    }
}

// MARK: - App 图标

struct AppIconView: View {
    let bundleID: String
    var size: CGFloat = 20

    var body: some View {
        Image(nsImage: AppTintCache.shared.icon(for: bundleID))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// 一行带进度条的 App：图标、名称、次数、占比、涨跌。
struct RankRow: View {
    let rank: Int?
    let app: AppCount
    let color: Color
    let maxCount: Int
    var showChange = true
    var action: (() -> Void)?
    @Environment(\.panelTokens) private var tokens
    @State private var hovering = false

    var body: some View {
        Button { action?() } label: {
            HStack(spacing: 10) {
                if let rank {
                    Text("\(rank)").font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 14)
                }
                AppIconView(bundleID: app.bundleID, size: 22)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(app.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Spacer()
                        Text(app.count.formatted()).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        Text("次").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(tokens.track)
                            Capsule().fill(color)
                                .frame(width: max(3, proxy.size.width * CGFloat(app.count) / CGFloat(max(maxCount, 1))))
                        }
                    }
                    .frame(height: 4)
                }
                Text(Formatters.percent(app.share))
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 46, alignment: .trailing)
                if showChange {
                    Group {
                        if let change = app.change { ChangeLabel(change: change) }
                        else { Text("新").font(.system(size: 11, weight: .semibold)).foregroundStyle(tokens.up) }
                    }
                    .frame(width: 62, alignment: .trailing)
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(hovering && action != nil ? Color.primary.opacity(0.05) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(app.name)，\(app.count) 次，占 \(Formatters.percent(app.share))")
    }
}

// MARK: - 图表

/// 按 App 堆叠的柱状图。天视图 24 根（小时），周视图 7 根，月视图每天一根（周末色浅）。
struct StackedBarChart: View {
    struct Segment: Identifiable {
        let bucket: Int
        let series: String
        let count: Int
        var id: String { "\(bucket)-\(series)" }
    }

    let report: StatsReport
    let series: [String]
    let colors: [String: Color]
    let names: [String: String]
    var onSelectBucket: ((StatsBucket) -> Void)?
    @State private var hovered: Int?
    @Environment(\.panelTokens) private var tokens

    private static let otherKey = "__other__"

    private var segments: [Segment] {
        var result: [Segment] = []
        let set = Set(series)
        for bucket in report.buckets {
            var other = 0
            for (bundle, count) in bucket.perApp {
                if set.contains(bundle) { result.append(Segment(bucket: bucket.index, series: bundle, count: count)) }
                else { other += count }
            }
            if other > 0 { result.append(Segment(bucket: bucket.index, series: Self.otherKey, count: other)) }
        }
        let order = Dictionary(uniqueKeysWithValues: (series + [Self.otherKey]).enumerated().map { ($1, $0) })
        return result.sorted { (order[$0.series] ?? 99) < (order[$1.series] ?? 99) }
    }

    private var busiest: Int? { report.period.kind == .day ? nil : report.busiestBucket?.index }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            legend
            Chart {
                ForEach(segments) { segment in
                    BarMark(
                        x: .value("时段", label(segment.bucket)),
                        y: .value("次数", segment.count),
                        width: .ratio(report.period.kind == .month ? 0.7 : 0.6)
                    )
                    .foregroundStyle(color(for: segment.series))
                    .opacity(opacity(for: segment.bucket))
                    .cornerRadius(2)
                }
                if hovered == nil, let busiest, let bucket = report.buckets.first(where: { $0.index == busiest }) {
                    PointMark(x: .value("时段", label(busiest)), y: .value("次数", bucket.total))
                        .opacity(0)
                        .annotation(position: .top, spacing: 4) {
                            Text("最忙 · \(bucket.total.formatted()) 次")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.black.opacity(0.78)))
                        }
                }
                if let hovered, let bucket = report.buckets.first(where: { $0.index == hovered }) {
                    RuleMark(x: .value("时段", label(hovered)))
                        .foregroundStyle(Color.primary.opacity(0.12))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                        .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            tooltip(bucket)
                        }
                }
            }
            .chartXScale(domain: report.buckets.map { label($0.index) })
            .chartXAxis {
                // 分类坐标不能只给部分刻度，所以全部给出，只给需要的刻度写字。
                AxisMarks(values: report.buckets.map { label($0.index) }) { value in
                    let text = value.as(String.self) ?? ""
                    AxisValueLabel {
                        Text(shownTicks.contains(text) ? text : "")
                            .font(.system(size: 10, weight: text == busiest.map(label) ? .bold : .regular))
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine().foregroundStyle(tokens.track)
                    AxisValueLabel().font(.system(size: 10))
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                hovered = bucket(at: location, proxy: proxy, geometry: geometry)
                            case .ended:
                                hovered = nil
                            }
                        }
                        .onTapGesture { location in
                            guard let index = bucket(at: location, proxy: proxy, geometry: geometry),
                                  let bucket = report.buckets.first(where: { $0.index == index }) else { return }
                            onSelectBucket?(bucket)
                        }
                }
            }
            .accessibilityChartDescriptor(self)
        }
    }

    private func bucket(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> Int? {
        guard let plot = proxy.plotFrame else { return nil }
        let x = location.x - geometry[plot].origin.x
        guard let value: String = proxy.value(atX: x) else { return nil }
        return report.buckets.firstIndex { label($0.index) == value }
    }

    private var shownTicks: Set<String> { Set(xTicks.map(label)) }

    private var xTicks: [Int] {
        switch report.period.kind {
        case .day: return Array(stride(from: 0, to: 24, by: 3))
        case .week: return Array(0..<report.buckets.count)
        case .month: return report.buckets.map(\.index).filter { $0 == 0 || ($0 + 1) % 5 == 0 }
        }
    }

    private func label(_ index: Int) -> String {
        guard report.buckets.indices.contains(index) else { return "" }
        let calendar = report.period.calendar
        switch report.period.kind {
        case .day: return "\(index)"
        case .week: return Formatters.weekday(report.buckets[index].start, calendar: calendar)
        case .month: return "\(calendar.component(.day, from: report.buckets[index].start))"
        }
    }

    private func opacity(for bucket: Int) -> Double {
        if let hovered, hovered != bucket { return 0.55 }
        guard report.period.kind == .month, report.buckets.indices.contains(bucket) else { return 1 }
        let weekday = report.period.calendar.component(.weekday, from: report.buckets[bucket].start)
        return (weekday == 1 || weekday == 7) ? 0.55 : 1
    }

    private func color(for series: String) -> Color {
        series == Self.otherKey ? SeriesColors.other : (colors[series] ?? SeriesColors.other)
    }

    private func tooltip(_ bucket: StatsBucket) -> some View {
        let calendar = report.period.calendar
        let title: String
        switch report.period.kind {
        case .day: title = String(format: "%02d:00 至 %02d:00", bucket.index, bucket.index + 1)
        default: title = "\(Formatters.monthDay(bucket.start, calendar: calendar)) \(Formatters.weekday(bucket.start, calendar: calendar))"
        }
        let top = bucket.perApp.sorted { $0.value > $1.value }.prefix(3)
        return VStack(alignment: .leading, spacing: 3) {
            Text("\(title) · \(bucket.total.formatted()) 次").font(.system(size: 11, weight: .semibold))
            ForEach(Array(top), id: \.key) { item in
                HStack(spacing: 5) {
                    Circle().fill(color(for: series.contains(item.key) ? item.key : Self.otherKey)).frame(width: 6, height: 6)
                    Text(names[item.key] ?? item.key).font(.system(size: 10))
                    Spacer(minLength: 8)
                    Text(item.value.formatted()).font(.system(size: 10)).monospacedDigit()
                }
            }
            if report.period.kind != .day, onSelectBucket != nil {
                Text("点击查看这一天").font(.system(size: 9)).foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .frame(width: 170)
        .background(RoundedRectangle(cornerRadius: 8).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
    }

    private var legend: some View {
        HStack(spacing: 10) {
            ForEach(series, id: \.self) { bundle in
                HStack(spacing: 4) {
                    Circle().fill(color(for: bundle)).frame(width: 7, height: 7)
                    Text(names[bundle] ?? bundle).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if report.buckets.contains(where: { $0.perApp.keys.contains { !series.contains($0) } }) {
                HStack(spacing: 4) {
                    Circle().fill(SeriesColors.other).frame(width: 7, height: 7)
                    Text("其他").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

extension StackedBarChart: AXChartDescriptorRepresentable {
    func makeChartDescriptor() -> AXChartDescriptor {
        let labels = report.buckets.map { label($0.index) }
        let xAxis = AXCategoricalDataAxisDescriptor(title: "时段", categoryOrder: labels)
        let maxValue = Double(report.buckets.map(\.total).max() ?? 0)
        let yAxis = AXNumericDataAxisDescriptor(title: "切换次数", range: 0...max(maxValue, 1), gridlinePositions: []) { "\(Int($0)) 次" }
        let series = AXDataSeriesDescriptor(name: "切换次数", isContinuous: false, dataPoints: report.buckets.map {
            AXDataPoint(x: label($0.index), y: Double($0.total))
        })
        return AXChartDescriptor(title: "切换次数", summary: nil, xAxis: xAxis, yAxis: yAxis, additionalAxes: [], series: [series])
    }
}

/// 简单柱状图（单色），App 详情的每日趋势与 24 小时分布用。最高一根用实色，其余浅色。
struct SimpleBarChart: View {
    let values: [Int]
    let labels: [String]
    let color: Color
    var tickEvery = 1
    @State private var hovered: Int?
    @Environment(\.panelTokens) private var tokens

    var body: some View {
        let peak = values.indices.max { values[$0] < values[$1] }
        Chart {
            ForEach(Array(values.enumerated()), id: \.offset) { item in
                BarMark(x: .value("时段", labels[item.offset]), y: .value("次数", item.element), width: .ratio(0.62))
                    .foregroundStyle(color.opacity(item.offset == peak && item.element > 0 ? 1 : (hovered == item.offset ? 0.7 : 0.35)))
                    .cornerRadius(3)
                    .annotation(position: .top, spacing: 2) {
                        if hovered == item.offset {
                            Text("\(labels[item.offset]) · \(item.element) 次")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .background(Capsule().fill(.regularMaterial))
                        }
                    }
            }
        }
        .chartXScale(domain: labels)
        .chartXAxis {
            AxisMarks(values: labels) { value in
                let text = value.as(String.self) ?? ""
                let shown = (labels.firstIndex(of: text) ?? 1) % tickEvery == 0
                AxisValueLabel {
                    Text(shown ? text : "").font(.system(size: 10, weight: text == peak.map { labels[$0] } ? .bold : .regular))
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                AxisGridLine().foregroundStyle(tokens.track)
                AxisValueLabel().font(.system(size: 10))
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        guard case .active(let location) = phase, let plot = proxy.plotFrame,
                              let value: String = proxy.value(atX: location.x - geometry[plot].origin.x) else {
                            hovered = nil
                            return
                        }
                        hovered = labels.firstIndex(of: value)
                    }
            }
        }
    }
}

/// 环形分布图（触发方式）。
struct DonutChart: View {
    struct Slice: Identifiable {
        let label: String
        let count: Int
        let color: Color
        var id: String { label }
    }

    let slices: [Slice]
    let centerValue: String
    let centerLabel: String

    var body: some View {
        let total = max(slices.reduce(0) { $0 + $1.count }, 1)
        HStack(spacing: 16) {
            Chart(slices) { slice in
                SectorMark(angle: .value("次数", slice.count), innerRadius: .ratio(0.66), angularInset: 1.5)
                    .foregroundStyle(slice.color)
                    .cornerRadius(2)
            }
            .chartBackground { _ in
                VStack(spacing: 0) {
                    Text(centerValue).font(.system(size: 17, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(centerLabel).font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 104, height: 104)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(slices) { slice in
                    HStack(spacing: 6) {
                        Circle().fill(slice.color).frame(width: 7, height: 7)
                        Text(slice.label).font(.system(size: 12)).lineLimit(1).fixedSize()
                        Spacer(minLength: 6)
                        Text(slice.count.formatted()).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        Text(Formatters.percent(Double(slice.count) / Double(total)))
                            .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }
                }
            }
        }
    }
}

/// 一行分布：色点、名称、次数、占比（确认方式、触发方式小结）。
struct BreakdownRow: View {
    let color: Color
    let label: String
    let count: Int
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.system(size: 12))
            Spacer()
            Text(count.formatted()).font(.system(size: 12, weight: .semibold)).monospacedDigit()
            Text(Formatters.percent(total > 0 ? Double(count) / Double(total) : 0))
                .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                .frame(width: 48, alignment: .trailing)
        }
    }
}

/// 高峰时段热力图：周一至周日 × 0 至 23 时，朱砂色深浅。
struct HeatmapView: View {
    let heat: [[Int]]
    @State private var hovered: (Int, Int)?
    @Environment(\.panelTokens) private var tokens

    var body: some View {
        let maxValue = max(heat.flatMap { $0 }.max() ?? 0, 1)
        VStack(alignment: .leading, spacing: 3) {
            ForEach(0..<7, id: \.self) { row in
                HStack(spacing: 3) {
                    Text(Formatters.weekdayNames[row]).font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 26, alignment: .leading)
                    ForEach(0..<24, id: \.self) { hour in
                        let value = heat[row][hour]
                        RoundedRectangle(cornerRadius: 2)
                            .fill(value == 0 ? tokens.track : tokens.accent.opacity(0.18 + 0.82 * Double(value) / Double(maxValue)))
                            .frame(height: 12)
                            .onHover { inside in hovered = inside ? (row, hour) : nil }
                            .help("\(Formatters.weekdayNames[row]) \(hour):00 至 \(hour + 1):00 · \(value) 次")
                    }
                }
            }
            HStack(spacing: 3) {
                Spacer().frame(width: 26)
                ForEach(0..<24, id: \.self) { hour in
                    Text(hour % 3 == 0 ? "\(hour)" : "").font(.system(size: 8)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("高峰时段热力图")
    }
}

/// 两个 App 图标叠在一起。
struct PairIcons: View {
    let first: String
    let second: String

    var body: some View {
        ZStack(alignment: .leading) {
            AppIconView(bundleID: first, size: 20)
            AppIconView(bundleID: second, size: 20).offset(x: 12)
        }
        .frame(width: 34, alignment: .leading)
    }
}

/// 空状态。
struct EmptyStatsView: View {
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.bar.xaxis").font(.system(size: 26)).foregroundStyle(.secondary)
            Text(text).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 120)
    }
}
