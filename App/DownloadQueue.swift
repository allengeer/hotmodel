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
                                Text(job.release.repo).font(.headline).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(sizeLabel(job.release.bytes))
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
                        }.padding(.vertical,7)
                    }
                }
                Text("Removing a job leaves any partial files on disk.").font(.caption).foregroundStyle(.secondary)
            }.padding()
        }
    }
}

extension Coordinator {
    func removeJob(_ id:UUID) {
        guard let i = state.jobs.firstIndex(where:{ $0.id == id }), i > 0 || progress == nil else { return }
        state.jobs.remove(at:i)
        if state.jobs.isEmpty { paused = false }
        save()
        if !paused { runQueue() }
    }
}
