import SwiftUI

enum GroupMode:String,CaseIterable {
    case flat = "List", creator = "Creator", type = "Model type"
}

struct BrowseLayout:View {
    @Binding var mode:GroupMode
    @Binding var compact:Bool
    var body:some View {
        Picker("Group by",selection:$mode) {
            ForEach(GroupMode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
        }.frame(maxWidth:195)
        Spacer()
        Picker("Row detail",selection:$compact) {
            Text("Compact").tag(true)
            Text("Expanded").tag(false)
        }.labelsHidden().pickerStyle(.segmented).frame(width:195)
    }
}

struct ModelBranches<Element,Content:View>:View {
    let rows:[Element]
    let mode:GroupMode
    let key:(Element)->String
    @ViewBuilder let branch:([Element])->Content
    @State private var collapsed = Set<String>()
    var body:some View {
        if mode == .flat {
            branch(rows)
        } else {
            let groups = Dictionary(grouping:rows,by:key)
            ForEach(groups.keys.sorted(),id:\.self) { title in
                let children = groups[title] ?? []
                Button {
                    if !collapsed.insert(title).inserted { collapsed.remove(title) }
                } label: {
                    HStack {
                        Image(systemName:collapsed.contains(title) ? "chevron.right" : "chevron.down").frame(width:14)
                        Image(systemName:mode == .creator ? "person.crop.circle" : "square.stack.3d.up")
                        Text(title).lineLimit(1)
                        Spacer()
                        Text("\(children.count)").monospacedDigit()
                    }.font(.callout.bold()).padding(9).contentShape(Rectangle())
                }.buttonStyle(.plain).background(.teal.opacity(0.16),in:RoundedRectangle(cornerRadius:9))
                if !collapsed.contains(title) { branch(children).padding(.leading,14) }
            }
        }
    }
}

extension View {
    func modelFrame(highlight:Bool = false) -> some View {
        let color = highlight ? Color.yellow : Color.teal
        return self.padding(11).background(color.opacity(highlight ? 0.10 : 0.065),in:RoundedRectangle(cornerRadius:13))
            .background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).stroke(color.opacity(0.25)))
    }
}
