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
        let small = family == .systemSmall
        let limit = family == .systemLarge ? 8 : 2
        let models = (snapshot?.entries ?? []).sorted { $0.status == "Update available" && $1.status != "Update available" }
        let count = models.filter { $0.status == "Update available" }.count
        let pick = snapshot?.pickDate.map { Calendar.current.isDateInToday($0) } == true && count == 0 ? snapshot?.pick : nil
        let mint = Color(red:0.53,green:0.91,blue:0.82)
        let ember = Color(red:1,green:0.53,blue:0.34)
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Label("HotModel",systemImage:"flame.fill").font(.headline).foregroundStyle(ember)
                Spacer(minLength:0)
                if !small, let checked = snapshot?.refreshed {
                    Text(checked,style:.relative).font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(count > 0 ? "\(count) update\(count == 1 ? "" : "s")" : "\(models.count) model\(models.count == 1 ? "" : "s")")
                .font(small ? .title2.bold() : .headline).foregroundStyle(count > 0 ? ember : mint)
            if !small || pick == nil {
                ForEach(Array(models.prefix(small ? 1 : limit).indices),id:\.self) { i in
                    let item = models[i]
                    HStack(spacing:5) {
                        Text(item.name.split(separator:"/").last.map(String.init) ?? item.name)
                            .truncationMode(.middle)
                        if !small {
                            Text(item.version).font(.caption.monospaced()).foregroundStyle(.secondary)
                            Spacer(minLength:0)
                            Text(item.status).foregroundStyle(item.status == "Update available" ? ember : mint).layoutPriority(1)
                        }
                    }.lineLimit(1).font(.caption)
                }
            }
            Spacer(minLength:0)
            if let pick {
                Divider()
                VStack(alignment:.leading,spacing:2) {
                    Text("HOT TODAY ↗").font(.caption2.bold()).tracking(1).foregroundStyle(ember)
                    Text(pick).font(.caption.bold()).lineLimit(small ? 2 : 1).truncationMode(.middle)
                }
            } else if models.isEmpty {
                Text("Open HotModel to get started").font(.caption)
            } else if small, let first = models.first {
                Text(first.version).font(.caption.monospaced())
                Text(first.status).font(.caption)
            }
        }
        .foregroundStyle(.white)
        .widgetURL(URL(string:pick == nil ? "hotmodel://library" : "hotmodel://today"))
        .containerBackground(for:.widget) {
            LinearGradient(colors:[Color(red:0.06,green:0.18,blue:0.2),Color(red:0.02,green:0.29,blue:0.28)],startPoint:.topLeading,endPoint:.bottomTrailing)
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
        .description("See installed versions, updates and today’s trending pick.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
