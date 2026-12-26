import Charts
import LumeCore
import SwiftUI

struct StatisticsView: View {
    @Environment(\.accent) private var accent
    @Environment(LibraryStore.self) private var library
    @State private var period = StatsPeriod.month

    var body: some View {
        let _ = library.revision
        let facts = Dictionary(library.facts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let stats = ListeningStats.compute(records: library.records, tracks: facts, period: period, now: .now, calendar: .current)
        ScrollView {
            VStack(spacing: 22) {
                Picker(L("Period"), selection: $period) {
                    Text(L("Week")).tag(StatsPeriod.week)
                    Text(L("Month")).tag(StatsPeriod.month)
                    Text(L("Year")).tag(StatsPeriod.year)
                    Text(L("All")).tag(StatsPeriod.all)
                }
                .pickerStyle(.segmented)
                if stats.seconds == 0 {
                    ContentUnavailableView(L("No Listening Yet"), systemImage: "chart.bar",
                                           description: Text(L("Your statistics appear after you play music.")))
                        .padding(.top, 60)
                } else {
                    recap(stats)
                    tiles(stats)
                    chart(L("By Day of Week"), labels: weekdays, values: stats.byWeekday)
                    chart(L("By Time of Day"), labels: (0..<24).map { "\($0)" }, values: stats.byHour)
                    ranking(L("Top Tracks"), stats.topTracks.prefix(50).compactMap { entry in
                        library.track(entry.id).map { ($0.title, $0.displayArtist, entry.plays) }
                    })
                    ranking(L("Top Artists"), stats.topArtists.prefix(10).map { ($0.name, "", $0.plays) })
                    ranking(L("Top Albums"), stats.topAlbums.prefix(10).map { ($0.name, "", $0.plays) })
                    ranking(L("Top Genres"), stats.topGenres.prefix(10).map { ($0.name, "", $0.plays) })
                }
            }
            .padding(20)
        }
        .navigationTitle("LUME Recap")
    }

    private var weekdays: [String] {
        var calendar = Calendar.current
        calendar.locale = Localizer.locale
        let symbols = calendar.shortWeekdaySymbols
        return Array(symbols[1...]) + [symbols[0]]
    }

    private func recap(_ stats: ListeningStats) -> some View {
        let busiest = max(stats.byHour.max() ?? 0, 1)
        var cards = [RecapCard(kicker: L("Minutes Listened"), value: "\(stats.minutes)", caption: Lf("%d plays", stats.plays),
                               color: Color(hex: "5B3FD6"), bars: stats.byHour.map { Float($0 / busiest) })]
        if let top = stats.topTracks.first, let track = library.track(top.id) {
            cards.append(RecapCard(kicker: L("Your Top Track"), value: track.title, caption: track.displayArtist, color: Color(hex: "B83260")))
        }
        if let artist = stats.topArtists.first {
            cards.append(RecapCard(kicker: L("Your Top Artist"), value: artist.name, caption: Lf("%d plays", artist.plays), color: Color(hex: "1C1C1E")))
        }
        return ScrollView(.horizontal) {
            HStack(spacing: 16) {
                ForEach(cards) { card in
                    VStack(spacing: 10) {
                        card
                        if let png = card.png {
                            ShareLink(item: png, preview: SharePreview("LUME Recap", image: png)) {
                                Label(L("Share PNG"), systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.glass)
                        }
                    }
                    .scrollTransition { view, phase in
                        view.scaleEffect(phase.isIdentity ? 1 : 0.9).rotation3DEffect(.degrees(phase.value * -12), axis: (0, 1, 0))
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
    }

    private func tiles(_ stats: ListeningStats) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            tile(L("Hours"), String(format: "%.1f", stats.seconds / 3600))
            tile(L("Plays"), "\(stats.plays)")
            tile(L("Current Streak"), Lf("%d days", stats.currentStreak))
            tile(L("Longest Streak"), Lf("%d days", stats.longestStreak))
        }
    }

    private func tile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Theme.secondaryText)
            Text(value).font(.title2.bold().monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }

    private func chart(_ title: String, labels: [String], values: [Double]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            Chart(Array(zip(labels, values)), id: \.0) { item in
                BarMark(x: .value("Label", item.0), y: .value(L("Minutes"), item.1 / 60))
                    .foregroundStyle(accent)
                    .cornerRadius(3)
            }
            .chartXAxis {
                AxisMarks(values: labels.count > 12 ? ["0", "6", "12", "18"] : labels) { AxisValueLabel() }
            }
            .frame(height: 150)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }

    @ViewBuilder private func ranking(_ title: String, _ rows: [(String, String, Int)]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.headline)
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    HStack(spacing: 12) {
                        Text("\(index + 1)").font(.headline.monospacedDigit()).foregroundStyle(Theme.secondaryText).frame(width: 28)
                        VStack(alignment: .leading) {
                            Text(row.0).lineLimit(1)
                            if !row.1.isEmpty { Text(row.1).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1) }
                        }
                        Spacer()
                        Text("\(row.2)×").monospacedDigit().foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        }
    }
}

/// A shareable 4:5 card; the same view is rendered to PNG.
struct RecapCard: View, Identifiable {
    let kicker: String
    let value: String
    let caption: String
    let color: Color
    /// Listening by hour of the day, drawn like a waveform.
    var bars: [Float] = []
    var id: String { kicker }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("LUME Recap").font(.footnote.weight(.semibold)).opacity(0.7)
            Spacer()
            if !bars.isEmpty {
                WaveformBars(peaks: bars, played: .white.opacity(0.9), rest: .white.opacity(0.9))
                    .frame(height: 90)
                Spacer()
            }
            Text(kicker).font(.headline).opacity(0.75)
            Text(value).font(.system(size: 44, weight: .bold).width(.expanded)).lineLimit(3).minimumScaleFactor(0.4)
            Text(caption).font(.subheadline.weight(.semibold)).opacity(0.75).lineLimit(2)
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(width: 270, height: 338, alignment: .leading)
        .background(color)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @MainActor var png: Image? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 4
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}
