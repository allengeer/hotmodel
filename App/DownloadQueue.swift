import SwiftUI

struct DownloadQueue:View {
    @EnvironmentObject var app:Coordinator
    var body:some View {
        if app.state.jobs.isEmpty {
            ContentUnavailableView("No downloads queued",systemImage:"arrow.down.circle",description:Text("Choose a model in Discover or download a LoRA stack."))
        } else {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text("Downloads (\(app.state.jobs.count))").font(.title2.bold())
                    Spacer()
                    if app.progress != nil {
                        Button(app.paused ? "Pausing…" : "Pause queue") { app.pause() }.disabled(app.paused)
                    } else {
                        Button("Resume queue") { app.runQueue() }.disabled(!app.online)
                    }
                }
                List {
                    ForEach(Array(app.state.jobs.enumerated()),id:\.element.id) { index,job in
                        VStack(alignment:.leading,spacing:6) {
                            HStack {
                                Text("\(index+1)").monospacedDigit().foregroundStyle(.secondary)
                                Text(job.release.displayName).font(.headline).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(sizeLabel(job.release.bytes))
                                Button("Move up",systemImage:"arrow.up") { app.moveJob(job.id,offset:-1) }
                                    .labelStyle(.iconOnly).help("Move up").disabled(index <= (app.progress == nil ? 0 : 1))
                                Button("Move down",systemImage:"arrow.down") { app.moveJob(job.id,offset:1) }
                                    .labelStyle(.iconOnly).help("Move down").disabled(index + 1 == app.state.jobs.count || (index == 0 && app.progress != nil))
                                Button("Remove") { app.removeJob(job.id) }
                                    .disabled(index == 0 && app.progress != nil)
                                    .help("Pause an active transfer before removing it")
                            }
                            Text("\(job.release.format) · \(job.release.variant) · \(job.release.civit == nil ? "Hugging Face" : "Civitai")")
                                .font(.caption).lineLimit(2)
                            if index == 0, let progress = app.progress {
                                ProgressView(value:progress) { Text(app.paused ? "Pausing…" : "Downloading") } currentValueLabel: {
                                    Text(progress.formatted(.percent.precision(.fractionLength(1))))
                                }
                            } else {
                                Text(index == 0 && app.paused ? "Paused" : "Waiting").foregroundStyle(.secondary)
                            }
                        }.padding(10).background(index == 0 ? Color.yellow.opacity(0.14) : Color.teal.opacity(0.07),in:RoundedRectangle(cornerRadius:12))
                    }
                }
                Text("Removing a job leaves any partial files on disk.").font(.caption).foregroundStyle(.secondary)
            }.padding().buttonStyle(BrandButton()).tint(.teal)
        }
    }
}

extension Coordinator {
    func moveJob(_ id:UUID,offset:Int) {
        guard offset == 1 || offset == -1, let index = state.jobs.firstIndex(where:{ $0.id == id }) else { return }
        let target = index + offset
        guard state.jobs.indices.contains(target), progress == nil || min(index,target) > 0 else { return }
        state.jobs.swapAt(index,target)
        save()
    }

    func removeJob(_ id:UUID) {
        guard let i = state.jobs.firstIndex(where:{ $0.id == id }), i > 0 || progress == nil else { return }
        state.jobs.remove(at:i)
        if state.jobs.isEmpty { paused = false }
        save()
        if !paused { runQueue() }
    }
}
