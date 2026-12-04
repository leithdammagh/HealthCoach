import SwiftUI
import Charts

/// Standard detail page: scrolling column of panels on the app backdrop.
struct Screen<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) { content }.padding()
        }
        .background(Theme.backdrop.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Large headline figure at the top of a detail page.
struct Hero: View {
    let symbol: String
    let color: Color
    let value: String
    let unit: String
    let caption: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title2).foregroundStyle(color)
                .frame(width: 52, height: 52)
                .background(color.opacity(0.15), in: Circle())
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(.system(size: 54, weight: .bold, design: .rounded))
                Text(unit).font(.title3.weight(.semibold)).foregroundStyle(.secondary)
            }
            .minimumScaleFactor(0.6).lineLimit(1)
            Text(caption).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22).padding(.horizontal)
        .panel()
    }
}

struct Stat: Identifiable {
    let id = UUID()
    let label: String
    let value: String
    init(_ label: String, _ value: String) { self.label = label; self.value = value }
}

struct StatGrid: View {
    let stats: [Stat]
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(stats) { stat in
                VStack(alignment: .leading, spacing: 4) {
                    Text(stat.label).font(.caption).foregroundStyle(.secondary)
                    Text(stat.value).font(.system(.title3, design: .rounded).bold()).minimumScaleFactor(0.6).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .panel(radius: 16)
            }
        }
    }
}

/// Full-width action button.
struct BigButton: View {
    let title: String
    let symbol: String
    var color: Color = Theme.accent
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(disabled ? Color.secondary : Color.black)
                .background(disabled ? Color.white.opacity(0.08) : color, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

struct AdviceCard: View {
    var title = "What to do"
    let items: [String]
    var body: some View {
        if !items.isEmpty {
            Card(title: title, symbol: "lightbulb.fill") {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(i + 1)").font(.caption.bold()).foregroundStyle(.black)
                            .frame(width: 22, height: 22).background(Theme.accent, in: Circle())
                        Text(item).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

struct Footnote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
    }
}

struct Row: View {
    let label: String
    let value: String
    init(_ label: String, _ value: String) { self.label = label; self.value = value }
    var body: some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.semibold).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}

struct TrendChart: View {
    let data: [DayTotal]
    let color: Color
    var body: some View {
        Chart(data) { item in
            BarMark(x: .value("Day", item.day, unit: .day), y: .value("Value", item.value))
                .foregroundStyle(color.gradient)
                .cornerRadius(5)
        }
        .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
        .frame(height: 140)
    }
}

struct SeriesChart: View {
    let data: [Sample]
    let color: Color
    var bars = false
    var body: some View {
        Chart(data) { s in
            if bars {
                BarMark(x: .value("Time", s.time, unit: .minute), y: .value("Value", s.value), width: .fixed(6))
                    .foregroundStyle(color.gradient)
            } else {
                AreaMark(x: .value("Time", s.time), y: .value("Value", s.value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color.opacity(0.18))
                LineMark(x: .value("Time", s.time), y: .value("Value", s.value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(height: 180)
    }
}

struct DayPicker: View {
    @Binding var day: Date
    var body: some View {
        HStack {
            Button { day = day.addingDays(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            Spacer()
            Text(day.isSameDay(Date()) ? "Today" : day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))).font(.headline)
            Spacer()
            Button { day = day.addingDays(1) } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .disabled(day.isSameDay(Date()))
        }
        .padding(.horizontal, 6)
        .panel(radius: 16)
    }
}

extension BandData {
    func week(_ metric: (Date) -> Int?) -> [DayTotal] {
        (0..<7).reversed().map { offset in
            let day = Date().addingDays(-offset).dayStart
            return DayTotal(day: day, value: metric(day) ?? 0)
        }
    }

    func samples(_ series: [(Date, Int)]) -> [Sample] { series.map { Sample(time: $0.0, value: $0.1) } }
}
