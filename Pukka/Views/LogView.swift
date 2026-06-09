import SwiftUI

// LogView is the History tab. The redesign restructures content organization
// and pulls navigation chrome out of the content area:
//
// Information architecture (per WWDC25 "Design foundations"):
//   - Records are grouped by relative time period (Today / Yesterday / This
//     Week / This Month / Earlier). Per the video's content-organization
//     section, large lists become scannable when grouped by time, progress,
//     or pattern.
//   - The verdict filter moved out of an in-list segmented control and into
//     a toolbar Menu. The filter is metadata about the view, not part of
//     the content — the toolbar is where it belongs.
//   - Search lives in the toolbar via `.searchable(...)`. iOS 26 surfaces it
//     as a glass search field that floats with the toolbar.
//
// Visual design (per WWDC25 Liquid Glass):
//   - Standard `List(.insetGrouped)` — the system already handles glass
//     materials, separators, and scroll edge effects on iOS 26. Adding our
//     own glass on top of a system list is the kind of "unnecessary
//     decoration" the video explicitly warns against.

struct LogView: View {
    @Environment(ScanStore.self) private var store
    @State private var query = ""
    @State private var filter: VerdictFilter = .all

    enum VerdictFilter: String, CaseIterable, Identifiable {
        case all, genuine, counterfeit, inconclusive
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .all:          return "All"
            case .genuine:      return "Genuine"
            case .counterfeit:  return "Counterfeit"
            case .inconclusive: return "Inconclusive"
            }
        }
        var systemImage: String {
            switch self {
            case .all:          return "line.3.horizontal.decrease.circle"
            case .genuine:      return "checkmark.seal.fill"
            case .counterfeit:  return "xmark.seal.fill"
            case .inconclusive: return "questionmark.seal.fill"
            }
        }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("History")
                .searchable(text: $query, prompt: "Search by model or brand")
                .toolbar {
                    if !store.records.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            filterMenu
                        }
                    }
                }
                .navigationDestination(for: ScanRecord.self) { record in
                    LogDetailView(record: record)
                }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if store.records.isEmpty {
            ContentUnavailableView {
                Label("No scans yet", systemImage: "tray")
            } description: {
                Text("Your scan history will live here.")
            }
        } else if filteredRecords.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            List {
                ForEach(groupedRecords, id: \.title) { group in
                    Section {
                        ForEach(group.records) { record in
                            NavigationLink(value: record) {
                                ScanRowView(record: record)
                            }
                            .listRowInsets(.init(top: 6, leading: 16, bottom: 6, trailing: 16))
                            .swipeActions {
                                Button(role: .destructive) {
                                    store.delete(record)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    } header: {
                        Text(group.title)
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .textCase(nil)
                    }
                }
            }
            .listStyle(.insetGrouped)
            // Soft scroll edge so list content fades behind the floating
            // toolbar / search field rather than colliding with it.
            .scrollEdgeEffectStyle(.soft, for: .top)
        }
    }

    // MARK: - Filter menu

    /// Toolbar Menu that picks a verdict filter. Picker inside a Menu gives
    /// us the system's checkmark-on-selected behavior for free, and reads
    /// as a single dropdown control rather than four buttons.
    private var filterMenu: some View {
        Menu {
            Picker("Filter", selection: $filter) {
                ForEach(VerdictFilter.allCases) { f in
                    Label(f.displayName, systemImage: f.systemImage).tag(f)
                }
            }
        } label: {
            Image(systemName: filter == .all
                  ? "line.3.horizontal.decrease.circle"
                  : "line.3.horizontal.decrease.circle.fill")
                .accessibilityLabel("Filter: \(filter.displayName)")
        }
    }

    // MARK: - Filtering & grouping

    private var filteredRecords: [ScanRecord] {
        store.records.filter { record in
            let matchesFilter: Bool = {
                switch filter {
                case .all:          return true
                case .genuine:      return record.result.verdict == .genuine
                case .counterfeit:  return record.result.verdict == .counterfeit
                case .inconclusive: return record.result.verdict == .inconclusive
                }
            }()
            guard matchesFilter else { return false }
            guard !query.isEmpty else { return true }
            let haystack = [
                record.result.detectedModel,
                record.result.detectedBrand,
                record.result.notes
            ]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()
            return haystack.contains(query.lowercased())
        }
    }

    /// Bucket the filtered records into time-based sections. Empty buckets
    /// are dropped so we never render a "Yesterday" header with nothing
    /// under it.
    private var groupedRecords: [(title: String, records: [ScanRecord])] {
        let calendar = Calendar.current
        let now = Date.now
        let buckets: [(String, (Date) -> Bool)] = [
            ("Today",       { calendar.isDateInToday($0) }),
            ("Yesterday",   { calendar.isDateInYesterday($0) }),
            ("This Week",   { calendar.isDate($0, equalTo: now, toGranularity: .weekOfYear) }),
            ("This Month",  { calendar.isDate($0, equalTo: now, toGranularity: .month) }),
            ("Earlier",     { _ in true })
        ]

        var remaining = filteredRecords
        var groups: [(title: String, records: [ScanRecord])] = []
        for (title, predicate) in buckets {
            let matched = remaining.filter { predicate($0.timestamp) }
            remaining.removeAll { record in matched.contains(where: { $0.id == record.id }) }
            if !matched.isEmpty {
                groups.append((title: title, records: matched))
            }
        }
        return groups
    }
}

// MARK: - Detail

// LogDetailView shows a single scan in full. Hero panel is now a tinted
// Liquid Glass surface — same idea as the old colored card, but drawn with
// glass so it sits cleanly on the system grouped background underneath.
struct LogDetailView: View {
    let record: ScanRecord

    private var hasReadings: Bool {
        SensorReadingsView.hasReadings(
            weightGrams: record.result.weightGrams,
            spectralBands: record.result.spectralBands,
            materialSpectra: record.result.materialSpectra
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                hero
                details
                if hasReadings {
                    SensorReadingsView(
                        weightGrams: record.result.weightGrams,
                        spectralBands: record.result.spectralBands,
                        materialSpectra: record.result.materialSpectra
                    )
                }
            }
            .padding(20)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(record.result.verdict.displayName)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Pieces

    private var hero: some View {
        VStack(spacing: 14) {
            Image(systemName: record.result.verdict.symbolName)
                .font(.system(size: 72, weight: .bold))
                .foregroundStyle(record.result.verdict.color)
                .shadow(color: record.result.verdict.color.opacity(0.35), radius: 16, y: 8)

            VStack(spacing: 4) {
                Text(record.result.verdict.heroHeadline)
                    .font(.pukkaDisplay(.largeTitle))
                Text("\(Int(record.result.confidence * 100))% confidence")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 32)
        .frame(maxWidth: .infinity)
        // Tinted glass per verdict — keeps the verdict color present without
        // resorting to a saturated gradient fill that fights the system
        // background underneath.
        .glassCard(radius: PukkaTheme.Radius.large, tint: record.result.verdict.color)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let brand = record.result.detectedBrand {
                DetailRow(label: "Brand", value: brand, systemImage: "tag.fill")
            }
            if let model = record.result.detectedModel {
                DetailRow(label: "Model", value: model, systemImage: "shoeprints.fill")
            }
            DetailRow(
                label: "Scanned",
                value: record.timestamp.formatted(date: .long, time: .shortened),
                systemImage: "calendar"
            )
            if let notes = record.result.notes {
                Divider()
                DetailRow(label: "Notes", value: notes, systemImage: "text.alignleft")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: PukkaTheme.Radius.medium)
    }
}

// MARK: - DetailRow

// Shared between LogDetailView and ScanFlowView's expanded result panel.
struct DetailRow: View {
    let label: String
    let value: String
    let systemImage: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(PukkaTheme.accent)
                .frame(width: 20, alignment: .center)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(.subheadline, design: .rounded, weight: .medium))
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}
