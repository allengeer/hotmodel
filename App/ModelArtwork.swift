import SwiftUI
import ImageIO

struct BrandButton:ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.callout.weight(.semibold))
            .foregroundStyle(.white).padding(.horizontal,10).frame(minHeight:29)
            .background(Color(red:0.02,green:0.39,blue:0.36),in:RoundedRectangle(cornerRadius:8))
            .shadow(color:.black.opacity(configuration.isPressed ? 0 : 0.18),radius:3,y:2)
            .opacity(enabled ? (configuration.isPressed ? 0.76 : 1) : 0.48)
    }
}

private enum ArtworkSource {
    static let cache = NSCache<NSString,NSImage>()
    static func image(file:CivitFile?,path:String) async -> NSImage? {
        let key = (file.map { "version-\($0.versionID)" } ?? path) as NSString
        if let cached = cache.object(forKey:key) { return cached }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                       kCGImageSourceCreateThumbnailWithTransform:true,
                       kCGImageSourceThumbnailMaxPixelSize:400] as CFDictionary
        func thumbnail(_ source:CGImageSource?) -> NSImage? {
            guard let source, let image = CGImageSourceCreateThumbnailAtIndex(source,0,options) else { return nil }
            let result = NSImage(cgImage:image,size:.zero)
            cache.countLimit = 120
            cache.setObject(result,forKey:key)
            return result
        }
        if path.hasPrefix("/") {
            let stem = URL(fileURLWithPath:path).deletingPathExtension()
            for ext in ["preview.png","preview.jpg","png","jpg","jpeg","webp"] {
                let url = stem.appendingPathExtension(ext)
                if FileManager.default.fileExists(atPath:url.path),
                   let image = thumbnail(CGImageSourceCreateWithURL(url as CFURL,nil)) { return image }
            }
        }
        guard let file, !Task.isCancelled else { return nil }
        struct Metadata:Decodable { let images:[Civitai.Version.Sample]? }
        let endpoint = URL(string:"https://civitai.com/api/v1/model-versions/\(file.versionID)")!
        guard let (data,_) = try? await URLSession.shared.data(from:endpoint),
              let metadata = try? JSONDecoder().decode(Metadata.self,from:data),
              let url = metadata.images?.compactMap(\.thumbnail).first,
              !Task.isCancelled, let (bytes,_) = try? await URLSession.shared.data(from:url) else { return nil }
        return thumbnail(CGImageSourceCreateWithData(bytes as CFData,nil))
    }
}

struct ModelArtwork:View {
    let file:CivitFile?
    var path = ""
    var side:CGFloat = 62
    @State private var image:NSImage?
    var body:some View {
        ZStack {
            Color.teal.opacity(0.12)
            if let image {
                Image(nsImage:image).resizable().scaledToFill()
            } else {
                Image(systemName:"photo.on.rectangle.angled").font(.title2).foregroundStyle(.secondary)
            }
        }.frame(width:side,height:side).clipShape(RoundedRectangle(cornerRadius:10))
            .accessibilityHidden(true)
            .task(id:(file?.digest ?? "") + path) {
                image = nil
                let result = await ArtworkSource.image(file:file,path:path)
                if !Task.isCancelled { image = result }
            }
    }
}

struct LibraryComparison:View {
    @Environment(\.dismiss) private var dismiss
    let rows:[ModelEntry]
    var body:some View {
        VStack(spacing:16) {
            HStack {
                Text("Compare models").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(BrandButton()).keyboardShortcut(.cancelAction)
            }
            ScrollView([.horizontal,.vertical]) {
                Grid(alignment:.leading,horizontalSpacing:20,verticalSpacing:12) {
                    GridRow {
                        Text("Model")
                        ForEach(rows) { row in
                            VStack(alignment:.leading,spacing:8) {
                                if row.item.format == "LoRA" {
                                    ModelArtwork(file:row.managed?.release.civit,path:row.item.parts.first ?? row.item.path,side:120)
                                }
                                Text(row.displayName).font(.headline).textSelection(.enabled)
                            }.frame(width:160,alignment:.leading)
                        }
                    }
                    Divider()
                    field("Source") { $0.item.provider }
                    field("Format") { $0.item.format }
                    field("Version") { $0.managed?.release.variant }
                    field("Base") { $0.managed?.release.civit?.base }
                    field("Category") { $0.managed?.release.civit?.category }
                    field("Size") { $0.item.bytes.map(sizeLabel) }
                    field("Last used") { $0.item.lastUsed?.formatted(date:.abbreviated,time:.omitted) }
                    field("Days active / 30") { $0.frequency.map(String.init) }
                    field("My rating") { $0.rating > 0 ? "\($0.rating) / 5" : nil }
                    field("Downloads") { $0.profile?.downloads?.formatted() }
                    field("Likes") { $0.profile?.likes?.formatted() }
                }.padding(12)
            }
        }.padding(20).frame(width:rows.count > 2 ? 720 : 550,height:510)
    }

    func field(_ title:String,value:@escaping (ModelEntry)->String?) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            ForEach(rows) { row in
                Text(value(row) ?? "—").frame(width:160,alignment:.leading).textSelection(.enabled)
            }
        }
    }
}
