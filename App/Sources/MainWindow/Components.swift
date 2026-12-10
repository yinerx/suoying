import AppKit
import Charts
import SwiftUI
import SwitcherCore

// MARK: - 面板配色

/// 右侧面板里卡片与文字的颜色（宣纸与朱砂，色值见 `PaperPalette.swift`）。
/// 卡片近乎不透明，保证在宣纸底与 App 主色晕染上的文字对比度；「增强对比度」「减少透明度」时卡片完全不透明。
struct PanelStyleTokens {
    let dark: Bool
    let increasedContrast: Bool
    var reduceTransparency = false

    private var solid: Bool { increasedContrast || reduceTransparency }

    var cardFill: Color {
        let base = dark ? Theme.inkCard : Theme.paperCard
        return base.color.opacity(solid ? 1 : (dark ? 0.92 : 0.86))
    }

    var cardStroke: Color {
        if increasedContrast { return Color.primary.opacity(0.35) }
        return dark ? Color.white.opacity(0.09) : Theme.paperHairline.color.opacity(0.09)
    }

    var cardStrokeWidth: CGFloat { increasedContrast ? 1 : 0.75 }
    var cardShadow: Color { Color.black.opacity(dark ? 0.22 : 0.04) }
    /// 卡片里再分一组的底（① 每对 App 一组）。
    var groupFill: Color { dark ? Color.white.opacity(0.05) : Theme.paperRecessed.color.opacity(solid ? 1 : 0.58) }
    var groupStroke: Color { dark ? Color.white.opacity(0.06) : Theme.paperHairline.color.opacity(0.065) }
    var track: Color { dark ? Color.white.opacity(0.10) : Theme.paperHairline.color.opacity(0.07) }

    var primaryText: Color { dark ? Color.white.opacity(0.92) : Theme.paperInk.color }
    var secondaryText: Color { dark ? Color.white.opacity(increasedContrast ? 0.82 : 0.68) : softInk(increasedContrast ? 0.84 : 0.68) }
    var tertiaryText: Color { dark ? Color.white.opacity(increasedContrast ? 0.70 : 0.46) : softInk(increasedContrast ? 0.72 : 0.46) }

    var up: Color { dark ? Color(red: 0.40, green: 0.80, blue: 0.55) : Color(red: 0.13, green: 0.55, blue: 0.33) }
    var down: Color { dark ? Color(red: 0.98, green: 0.45, blue: 0.40) : Color(red: 0.78, green: 0.20, blue: 0.16) }
    var accent: Color { dark ? Theme.cinnabarHighlight : Theme.cinnabar }

    private func softInk(_ opacity: Double) -> Color { Theme.paperInkSoft.color.opacity(opacity) }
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

/// 给面板内容注入配色：卡片令牌，以及三级墨色文字（`.secondary` / `.tertiary` 落到宣纸的墨色上）。
struct PanelTokensModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let tokens = PanelStyleTokens(
            dark: scheme == .dark, increasedContrast: contrast == .increased, reduceTransparency: reduceTransparency
        )
        content
            .environment(\.panelTokens, tokens)
            .foregroundStyle(tokens.primaryText, tokens.secondaryText, tokens.tertiaryText)
    }
}

// MARK: - 卡片

struct Card<Content: View>: View {
    var title: String?
    var trailing: String?
    /// 并排的卡片要等高时打开（外层再配 `.fixedSize(horizontal: false, vertical: true)`）。
    var fillsHeight = false
    @ViewBuilder var content: Content
    @Environment(\.panelTokens) private var tokens

    init(_ title: String? = nil, trailing: String? = nil, fillsHeight: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = trailing
        self.fillsHeight = fillsHeight
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 11) {
            if title != nil || trailing != nil {
                HStack(spacing: 12) {
                    if let title { Text(title).font(.system(size: 13.5, weight: .bold)) }
                    Spacer(minLength: 8)
                    if let trailing {
                        Text(trailing).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }
            }
            content
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
        .background(shape.fill(tokens.cardFill).shadow(color: tokens.cardShadow, radius: 5, y: 1))
        .overlay(shape.strokeBorder(tokens.cardStroke, lineWidth: tokens.cardStrokeWidth))
    }
}

/// 细横条：底轨 + 按比例的实色段（停留时长、分方向切换次数）。至少画 3pt，0 时只有底轨。
struct ProportionBar: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = 6
    @Environment(\.panelTokens) private var tokens

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(tokens.track)
                if fraction > 0 {
                    Capsule().fill(color).frame(width: max(3, proxy.size.width * CGFloat(min(fraction, 1))))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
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
                ForEach(segments) { segment in barMark(segment) }
                busiestMark
                hoverMark
            }
            .chartXScale(domain: report.buckets.map { label($0.index) })
            .chartXAxis { xAxis }
            .chartYAxis { PanelChartAxes.leadingCounts(tokens) }
            .chartOverlay { proxy in hoverLayer(proxy) }
            .accessibilityChartDescriptor(self)
        }
    }

    private func barMark(_ segment: Segment) -> some ChartContent {
        BarMark(
            x: .value("时段", label(segment.bucket)),
            y: .value("次数", segment.count),
            width: .ratio(report.period.kind == .month ? 0.7 : 0.6)
        )
        .foregroundStyle(color(for: segment.series))
        .opacity(opacity(for: segment.bucket))
        .cornerRadius(2)
    }

    /// 没有悬停时，在最忙的一根上方标「最忙 · N 次」。
    @ChartContentBuilder private var busiestMark: some ChartContent {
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
    }

    @ChartContentBuilder private var hoverMark: some ChartContent {
        if let hovered, let bucket = report.buckets.first(where: { $0.index == hovered }) {
            RuleMark(x: .value("时段", label(hovered)))
                .foregroundStyle(Color.primary.opacity(0.12))
                .lineStyle(StrokeStyle(lineWidth: 1))
                .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    tooltip(bucket)
                }
        }
    }

    /// 分类坐标不能只给部分刻度，所以全部给出，只给需要的刻度写字。
    private var xAxis: some AxisContent {
        AxisMarks(values: report.buckets.map { label($0.index) }) { value in
            let text = value.as(String.self) ?? ""
            AxisValueLabel { tickLabel(text) }
        }
    }

    private func tickLabel(_ text: String) -> some View {
        let isBusiest = text == busiest.map(label)
        return Text(shownTicks.contains(text) ? text : "")
            .font(.system(size: 10, weight: isBusiest ? .bold : .regular))
    }

    private func hoverLayer(_ proxy: ChartProxy) -> some View {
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
                .onTapGesture { location in select(at: location, proxy: proxy, geometry: geometry) }
        }
    }

    private func select(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) {
        guard let index = bucket(at: location, proxy: proxy, geometry: geometry),
              let bucket = report.buckets.first(where: { $0.index == index }) else { return }
        onSelectBucket?(bucket)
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

    private var peak: Int? { values.indices.max { values[$0] < values[$1] } }

    var body: some View {
        Chart {
            ForEach(Array(values.enumerated()), id: \.offset) { item in barMark(item.offset, item.element) }
        }
        .chartXScale(domain: labels)
        .chartXAxis {
            AxisMarks(values: labels) { value in
                AxisValueLabel { tickLabel(value.as(String.self) ?? "") }
            }
        }
        .chartYAxis { PanelChartAxes.leadingCounts(tokens) }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in hovered = index(for: phase, proxy: proxy, geometry: geometry) }
            }
        }
    }

    private func barMark(_ index: Int, _ value: Int) -> some ChartContent {
        BarMark(x: .value("时段", labels[index]), y: .value("次数", value), width: .ratio(0.62))
            .foregroundStyle(color.opacity(barOpacity(index, value)))
            .cornerRadius(3)
            .annotation(position: .top, spacing: 2) {
                if hovered == index {
                    Text("\(labels[index]) · \(value) 次")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Capsule().fill(.regularMaterial))
                }
            }
    }

    /// 最高一根实色，悬停的一根稍深，其余浅色。
    private func barOpacity(_ index: Int, _ value: Int) -> Double {
        if index == peak, value > 0 { return 1 }
        return hovered == index ? 0.7 : 0.35
    }

    private func tickLabel(_ text: String) -> some View {
        let shown = (labels.firstIndex(of: text) ?? 1) % tickEvery == 0
        let isPeak = text == peak.map { labels[$0] }
        return Text(shown ? text : "").font(.system(size: 10, weight: isPeak ? .bold : .regular))
    }

    private func index(for phase: HoverPhase, proxy: ChartProxy, geometry: GeometryProxy) -> Int? {
        guard case .active(let location) = phase, let plot = proxy.plotFrame,
              let value: String = proxy.value(atX: location.x - geometry[plot].origin.x) else { return nil }
        return labels.firstIndex(of: value)
    }
}

/// 图表共用的纵轴：左侧刻度数字 + 很淡的网格线。
enum PanelChartAxes {
    static func leadingCounts(_ tokens: PanelStyleTokens) -> some AxisContent {
        AxisMarks(position: .leading) { _ in
            AxisGridLine().foregroundStyle(tokens.track)
            AxisValueLabel().font(.system(size: 10))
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
