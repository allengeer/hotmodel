import SwiftUI

struct MenuPanel: View {
    @EnvironmentObject var app:Coordinator
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label("HotModel",systemImage:"flame.fill").font(.headline)
                Spacer()
                Button { app.show("Preferences") } label: { Image(systemName:"gearshape") }.buttonStyle(.plain)
            }
            if app.state.root != nil {
                Text(app.checking ? "Checking for updates…" : app.state.lastCheck.map { "Checked " + $0.formatted(.relative(presentation:.named)) } ?? "No successful check yet").foregroundStyle(.secondary)
                Divider()
                if app.updates.isEmpty {
                    Text("No verified updates available").foregroundStyle(.secondary)
                    Button { app.show("Hot Today") } label: {
                        Label("Hot Today",systemImage:"flame.fill").foregroundStyle(.orange).font(.headline)
                    }.buttonStyle(.plain)
                    ForEach(app.today.prefix(3),id:\.repo) { pick in
                        Button { app.show("Hot Today") } label: {
                            Text(pick.repo).lineLimit(1).truncationMode(.middle)
                        }.buttonStyle(.link)
                    }
                    if app.loadingHot { Text("Finding trending models…") }
                    if !app.hotError.isEmpty { Text(app.hotError).font(.caption).lineLimit(2) }
                } else {
                    ScrollView {
                        ForEach(app.updates) { model in
                            HStack {
                                Text(model.release.repo).lineLimit(1)
                                Spacer()
                                UpdateButton(model:model)
                            }
                        }
                    }.frame(height:min(180,CGFloat(app.updates.count)*32))
                }
                TransferBar()
                Text("\(sizeLabel(app.available)) available").foregroundStyle(.secondary)
                Button("Check Now") { app.check() }.disabled(app.checking || !app.online)
            }
            if !app.message.isEmpty { Text(app.message).foregroundStyle(.orange).lineLimit(3) }
            Divider()
            ApplicationUpdateControls(updater:app.updater)
            Button("About HotModel") { AboutHotModel.show() }
            HStack {
                Button("Open HotModel") { app.show() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }.padding(16).frame(width:350)
    }
}

struct UpdateButton: View {
    @EnvironmentObject var app: Coordinator
    let model: Installed
    @State private var confirm = false
    var body: some View {
        Button("Update Now") { confirm = true }
            .confirmationDialog("Install \(model.release.repo) revision \(model.update?.revision.prefix(8) ?? "")?",isPresented:$confirm,titleVisibility:.visible) {
                if let release = model.update {
                    Button("Keep Both") { app.enqueue(release) }
                    Button("Replace Existing",role:.destructive) { app.enqueue(release,replacing:model.id) }
                }
                Button("Cancel",role:.cancel) {}
            }
    }
}

struct TransferBar: View {
    @EnvironmentObject var app:Coordinator
    var body: some View {
        if let job = app.state.jobs.first {
            VStack(alignment:.leading) {
                HStack {
                    Text(job.release.repo).lineLimit(1)
                    Spacer()
                    if app.progress != nil {
                        Button("Pause") { app.pause() }
                    } else {
                        Button("Resume") { app.runQueue() }
                        Button("Remove") {
                            app.state.jobs.removeFirst()
                            app.save()
                            app.paused = false
                            app.runQueue()
                        }
                    }
                }
                ProgressView(value:app.progress ?? 0)
                Text("\(app.state.jobs.count) queued · \(sizeLabel(job.release.bytes)) current transfer").font(.caption)
            }
        }
    }
}

struct ApplicationUpdateControls: View {
    @EnvironmentObject var app: Coordinator
    @ObservedObject var updater: AppUpdater
    @State private var confirm = false
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            if let release = updater.available {
                Button("Update HotModel to " + release.tag_name + "…") { confirm = true }
                    .disabled(updater.busy || app.progress != nil)
                    .confirmationDialog("Quit HotModel and open the verified installer?",isPresented:$confirm,titleVisibility:.visible) {
                        Button("Download and Install") { updater.install(app) }
                        Button("Cancel",role:.cancel) {}
                    }
                if app.progress != nil { Text("Pause model downloads to update HotModel.").font(.caption) }
            }
            Button("Check for App Updates…") { updater.check(manual:true) }.disabled(updater.busy)
            if !updater.status.isEmpty { Text(updater.status).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
