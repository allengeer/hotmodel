import SwiftUI
import WidgetKit

private struct LibraryEntry: TimelineEntry {
    let date = Date()
    let snapshot: Snapshot?
}

private struct LibraryProvider: TimelineProvider {
    func placeholder(in context: Context) -> LibraryEntry {
        LibraryEntry(snapshot: Snapshot(refreshed: .now, entries: [
            .init(name: "Library model", version: "1.0", status: "Current")
        ]))
    }

    func getSnapshot(in context: Context, completion: @escaping (LibraryEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : LibraryEntry(snapshot: Snapshot.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LibraryEntry>) -> Void) {
        let entry = LibraryEntry(snapshot: Snapshot.read())
        completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(900))))
    }
}

private struct LibraryView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: Snapshot?

    var body: some View {
        let models = snapshot?.entries ?? []
        let limit = family == .systemLarge ? 8 : 3
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("HotModel", systemImage: "cube.fill").font(.headline)
                Spacer()
                if let checked = snapshot?.refreshed {
                    Text(checked, style: .relative).font(.caption).foregroundStyle(.secondary)
                        .accessibilityLabel("Last refresh \(checked.formatted())")
                }
            }
            Divider()
            if models.isEmpty {
                Spacer()
                Text(snapshot == nil ? "Open HotModel to get started." : "Your model library is empty.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(Array(models.prefix(limit).indices), id: \.self) { index in
                let item = models[index]
                HStack(spacing: 6) {
                    Text(item.name).fontWeight(.medium).truncationMode(.middle)
                    Text(item.version).font(.caption.monospaced()).foregroundStyle(.secondary)
                        .frame(maxWidth: 66, alignment: .leading)
                    Spacer(minLength: 0)
                    Text(item.status).font(.caption.bold()).layoutPriority(1)
                        .foregroundStyle(item.status == "Update available" ? Color.orange : Color.secondary)
                }.font(.subheadline).lineLimit(1)
            }
            Spacer(minLength: 0)
            if models.count > limit {
                Text("+\(models.count - limit) more in HotModel").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(colors: [.teal.opacity(0.13), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

@main
struct HotModelWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HotModelWidget", provider: LibraryProvider()) { entry in
            LibraryView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("Model library")
        .description("Check installed versions and available updates.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}
