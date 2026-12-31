import SwiftUI

struct MenuPanel: View {
    @EnvironmentObject var app:Coordinator
    var body: some View {
        Button("Open HotModel") { app.show() }.keyboardShortcut("o")
        if app.state.root != nil {
            Button("Discover…") { app.show("Discover") }
            Button("LoRA Stacks…") { app.show("LoRA Stacks") }
            Divider()
            Menu("Hot Today") {
                ForEach(HotCategory.allCases,id:\.self) { category in
                    Button(category.rawValue) { app.hotCategory = category; app.show("Hot Today") }
                }
            }
            ForEach(app.today.prefix(3),id:\.repo) { pick in
                let type = pick.profile?.pipeline_tag ?? "Text"
                let likes = pick.profile?.likes.map { "   ♥ " + $0.formatted(.number.notation(.compactName)) } ?? ""
                Button("\(pick.repo) · \(type)\(likes)") { app.hotCategory = .text; app.show("Hot Today") }
            }
            Divider()
            Button("Model Updates (\(app.updates.count))") { app.show("Updates") }
            Button(app.checking ? "Checking…" : "Check Models Now") { app.check() }.disabled(app.checking || !app.online)
            Button("Downloads (\(app.state.jobs.count))") { app.show("Downloads") }
            if let job = app.state.jobs.first {
                if app.progress != nil { Button("Pause Download") { app.pause() } }
                else {
                    Button("Resume Download") { app.runQueue() }
                    Button("Remove from Queue") { app.removeJob(job.id) }
                }
            }
            Text("\(sizeLabel(app.available)) available")
        }
        Divider()
        Button("Settings…") { app.show("Preferences") }.keyboardShortcut(",")
        UpdateMenu(updater:app.updater) { app.show("Preferences") }
        Button("About HotModel") { AboutHotModel.show() }
        Divider()
        Button("Quit HotModel") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

private struct UpdateMenu:View {
    @ObservedObject var updater:AppUpdater
    let show:()->Void
    var body:some View {
        if let release = updater.available {
            Button("Update HotModel to " + release.tag_name + "…",action:show)
        } else {
            Button("Check for App Updates…") { show(); updater.check(manual:true) }.disabled(updater.busy)
        }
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
                    Text(job.release.displayName).lineLimit(1)
                    Spacer()
                    if app.progress != nil {
                        Button("Pause") { app.pause() }
                    } else {
                        Button("Resume") { app.runQueue() }
                        Button("Remove") { app.removeJob(job.id) }
                    }
                }
                ProgressView(value:app.progress ?? 0)
                Button("View queue · \(app.state.jobs.count) downloads · \(sizeLabel(job.release.bytes)) current transfer") {
                    app.show("Downloads")
                }.buttonStyle(.plain).font(.caption).foregroundStyle(.teal)
            }.buttonStyle(BrandButton()).tint(.teal)
        }
    }
}

struct ApplicationUpdateControls: View {
    @EnvironmentObject var app: Coordinator
    @ObservedObject var updater: AppUpdater
    @State private var confirm = false
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            if updater.usesHomebrew && updater.available != nil {
                Text("brew update && brew upgrade --cask allengeer/brews/hotmodel").textSelection(.enabled)
            } else if let release = updater.available {
                Button("Update HotModel to " + release.tag_name + "…") { confirm = true }
                    .disabled(updater.busy || app.progress != nil)
                    .confirmationDialog("Download the verified update and restart HotModel?",isPresented:$confirm,titleVisibility:.visible) {
                        Button("Update and Restart") { updater.install(app) }
                        Button("Cancel",role:.cancel) {}
                    }
                if app.progress != nil { Text("Pause model downloads to update HotModel.").font(.caption) }
            }
            Button("Check for App Updates…") { updater.check(manual:true) }.disabled(updater.busy)
            if !updater.status.isEmpty { Text(updater.status).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
