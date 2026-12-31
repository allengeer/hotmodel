import SwiftUI

struct ModelDetails: View {
    @EnvironmentObject var app:Coordinator
    let key:String
    let profile:ModelProfile?
    let expanded:Bool
    var local = false
    var hot = false
    @State private var excerpt:String?
    private var stars:Int { app.state.rating(key) }

    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            if let profile {
                Text(profile.summary).foregroundStyle(.secondary).lineLimit(2)
                HStack(spacing:12) {
                    if let flow = profile.flow {
                        Text(flow).fontWeight(.medium).padding(.horizontal,7).padding(.vertical,3)
                            .background(.teal.opacity(0.12),in:Capsule())
                            .help("Typical inputs and outputs for the published task")
                    }
                    if let platform = profile.platform {
                        Label(platform,systemImage:"cpu").help("Runtime family, compatibility depends on the variant")
                    }
                }
            }
            ViewThatFits(in:.horizontal) {
                HStack(spacing:12) { popularity; Spacer(); rating; card }
                VStack(alignment:.leading) { popularity; HStack { rating; Spacer(); card } }
            }
            if expanded, let excerpt {
                Text(excerpt).font(.callout).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
            }
        }.font(.caption)
        .task(id:expanded ? key : "") {
            guard profile?.civitID == nil, expanded, !local, excerpt == nil else { return }
            let value = try? await CardExcerpt.load(key)
            if !Task.isCancelled { excerpt = value }
        }
    }

    @ViewBuilder var popularity:some View {
        if let profile {
            HStack(spacing:12) {
                if let downloads = profile.downloads {
                    Label(downloads.formatted(.number.notation(.compactName)),systemImage:"arrow.down.circle")
                        .help(profile.civitID == nil ? "\(downloads.formatted()) Hub downloads in the last 30 days" : "\(downloads.formatted()) Civitai downloads")
                }
                if !hot, let likes = profile.likes {
                    Label(likes.formatted(.number.notation(.compactName)),systemImage:"heart")
                        .help(profile.civitID == nil ? "\(likes.formatted()) Hugging Face likes" : "\(likes.formatted()) Civitai thumbs up")
                }
                if let trend = profile.trendingScore, trend > 0 {
                    Label(trend.formatted(.number.precision(.fractionLength(0...1))),systemImage:"chart.line.uptrend.xyaxis")
                        .help("Hugging Face trend score")
                }
            }.monospacedDigit().fixedSize()
        }
    }
    var rating:some View {
        HStack(spacing:2) {
            Text("My rating").foregroundStyle(.secondary)
            ForEach(1...5,id:\.self) { value in
                Button {
                    app.state.rate(key,stars:stars == value ? 0 : value)
                } label: {
                    Image(systemName:value <= stars ? "star.fill" : "star")
                        .foregroundStyle(value <= stars ? Color.orange : Color.secondary)
                        .frame(width:15,height:18)
                }.buttonStyle(.plain).help(stars == value ? "Clear rating" : "Rate \(value) out of 5")
                .accessibilityLabel(stars == value ? "Clear rating" : "Rate \(value) out of 5")
            }
        }.fixedSize()
    }
    @ViewBuilder var card:some View {
        if let id = profile?.civitID {
            Link("Civitai ↗",destination:URL(string:"https://civitai.com/models/\(id)")!)
        } else if !local, (try? Catalog.api(key)) != nil {
            Link(destination:URL(string:"https://huggingface.co")!.appending(path:key)) {
                Label("Model card",systemImage:"arrow.up.right.square")
            }.fixedSize()
        }
    }
}
