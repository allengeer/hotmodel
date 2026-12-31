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
        ],pick:"Example/Atlas-7B",pickDate:.now,pickReason:"Trending on Hugging Face"))
    }

    func getSnapshot(in context: Context, completion: @escaping (LibraryEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : LibraryEntry(snapshot: Snapshot.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LibraryEntry>) -> Void) {
        let entry = LibraryEntry(snapshot: Snapshot.read())
        completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(900))))
    }
}

private struct FeaturedModel:View {
    let repo:String
    let reason:String?
    let type:String?
    let likes:Int?
    let large:Bool
    let small:Bool
    let updates:Int
    let models:[Snapshot.Entry]
    let mint = Color(red:0.53,green:0.91,blue:0.82)
    let coral = Color(red:1,green:0.49,blue:0.29)
    var body:some View {
        let evidence = reason?.replacingOccurrences(of:"Hugging Face trend score",with:"Hub trend") ?? "Explore today’s pick"
        let pieces = repo.split(separator:"/")
        VStack(alignment:.leading,spacing:large ? 9 : 4) {
            HStack {
                Label { Text("HOT TODAY") } icon: { Image("WidgetMark").resizable().scaledToFit().frame(width:17,height:17) }.tracking(1.2).font(.caption.bold()).foregroundStyle(coral)
                Spacer(minLength:2)
                if !small, let type { Text(type).font(.caption2).lineLimit(1).foregroundStyle(mint) }
                if !small, let likes { Label(likes.formatted(.number.notation(.compactName)),systemImage:"heart.fill").font(.caption2) }
                if updates > 0 {
                    Label("\(updates)",systemImage:"arrow.down.circle.fill").font(.caption.bold()).foregroundStyle(mint)
                        .accessibilityLabel("\(updates) updates")
                }
            }
            Spacer(minLength:0)
            HStack(spacing:4) {
                VStack(alignment:.leading,spacing:4) {
                    if pieces.count > 1 {
                        Text(String(pieces[0])).foregroundStyle(mint).font(.caption.weight(.medium)).lineLimit(1)
                    }
                    Text(String(pieces.last ?? "")).font(.system(size:large ? 29 : small ? 20 : 24,weight:.bold,design:.rounded))
                        .lineLimit(2).minimumScaleFactor(0.62).truncationMode(.middle)
                        .fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:0)
                if !small {
                    Image("WidgetMark",bundle:.main).resizable().scaledToFit().frame(width:large ? 74 : 51)
                        .shadow(color:coral.opacity(0.35),radius:12).accessibilityHidden(true)
                }
            }
            Spacer(minLength:0)
            HStack(spacing:5) {
                Text(evidence)
                    .font(.caption.weight(.semibold)).lineLimit(large ? 3 : 2).minimumScaleFactor(0.84)
                Spacer(minLength:0)
                Image(systemName:"arrow.up.right.circle.fill").font(.title3)
            }.foregroundStyle(mint)
            if large {
                HStack {
                    Link("Images",destination:URL(string:"\(Snapshot.scheme)://images")!)
                    Link("Video",destination:URL(string:"\(Snapshot.scheme)://video")!)
                    Link("For your models",destination:URL(string:"\(Snapshot.scheme)://loras")!)
                }.font(.caption.bold()).foregroundStyle(.black).padding(6).background(.yellow,in:Capsule())
                Divider().overlay(mint.opacity(0.35))
                HStack {
                    Text("LIBRARY").tracking(1)
                    Spacer()
                    Text("\(models.count) models")
                }.font(.caption.bold()).foregroundStyle(mint)
                ForEach(Array(models.prefix(3).indices),id:\.self) { i in
                    HStack {
                        Text(models[i].name).truncationMode(.middle)
                        Spacer()
                        Text(models[i].version).monospaced().foregroundStyle(.secondary)
                        Text(models[i].status).foregroundStyle(models[i].status == "Update available" ? coral : mint)
                    }.font(.caption).lineLimit(1)
                }
            }
        }
        .foregroundStyle(.white)
        .widgetURL(URL(string:"\(Snapshot.scheme)://today"))
        .containerBackground(for:.widget) {
            ZStack {
                LinearGradient(colors:[Color(red:0.04,green:0.13,blue:0.16),Color(red:0.02,green:0.31,blue:0.29)],startPoint:.leading,endPoint:.bottomTrailing)
                GeometryReader { geo in
                    let center = CGPoint(x:geo.size.width - (small ? 4 : large ? 53 : 40),y:large ? 85 : geo.size.height/2)
                    ForEach(0..<9,id:\.self) { i in
                        let d = CGFloat(76 + i*17)
                        Circle().stroke(mint.opacity(0.22 - Double(i)*0.022),lineWidth:1)
                            .frame(width:d,height:d).position(center)
                    }
                }
            }.clipped()
        }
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
        let pick = snapshot?.pickDate.map { Calendar.current.isDateInToday($0) } == true ? snapshot?.pick : nil
        let mint = Color(red:0.53,green:0.91,blue:0.82)
        let ember = Color(red:1,green:0.53,blue:0.34)
        if let pick {
            FeaturedModel(repo:pick,reason:small ? snapshot?.compactReason ?? snapshot?.pickReason : snapshot?.pickReason,type:snapshot?.pickType,likes:snapshot?.likes,large:family == .systemLarge,small:small,updates:count,models:models)
        } else {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Label { Text("HotModel") } icon: { Image("WidgetMark").resizable().scaledToFit().frame(width:19,height:19) }.font(.headline).foregroundStyle(ember)
                Spacer(minLength:0)
                if !small, let checked = snapshot?.refreshed {
                    Text(checked,style:.relative).font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(count > 0 ? "\(count) update\(count == 1 ? "" : "s")" : "\(models.count) model\(models.count == 1 ? "" : "s")")
                .font(small ? .title2.bold() : .headline).foregroundStyle(count > 0 ? ember : mint)
            Group {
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
            if models.isEmpty {
                Text("Open HotModel to get started").font(.caption)
            } else if small, let first = models.first {
                Text(first.version).font(.caption.monospaced())
                Text(first.status).font(.caption)
            }
        }
        .foregroundStyle(.white)
        .widgetURL(URL(string:"\(Snapshot.scheme)://library"))
        .containerBackground(for:.widget) {
            LinearGradient(colors:[Color(red:0.06,green:0.18,blue:0.2),Color(red:0.02,green:0.29,blue:0.28)],startPoint:.topLeading,endPoint:.bottomTrailing)
        }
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
