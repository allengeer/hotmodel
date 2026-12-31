import SwiftUI
import ServiceManagement

struct Preferences: View {
    @EnvironmentObject var app: Coordinator
    @State private var civitKey = ""
    @State private var token = ""
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var confirm = false
    var body: some View {
        Form {
            Section("HotModel") {
                Button("About HotModel") { AboutHotModel.show() }
                ApplicationUpdateControls(updater:app.updater)
            }
            Section("Background service") {
                Toggle("Launch at login",isOn:$login).onChange(of:login) { _,value in app.setLogin(value) }
                Stepper("Check every \(app.state.hours) hours",value:$app.state.hours,in:1...720)
                Toggle("Download verified updates automatically",isOn:$app.state.automatic)
                Toggle("Replace previous versions automatically",isOn:Binding(get:{ app.state.replace },set:{
                    if $0 { confirm = true } else { app.state.replace = false }
                })).disabled(!app.state.automatic)
                    .confirmationDialog("Replace previous versions after verification?",isPresented:$confirm,titleVisibility:.visible) {
                        Button("Enable Replacement",role:.destructive) { app.state.replace = true }
                    }
            }
            Section("Discovery") { ModelFilters() }
            Section("Storage") {
                Stepper("Flag models after \(app.state.days) days without recorded use",value:$app.state.days,in:1...3650)
                if let root = app.state.root {
                    LabeledContent("Library",value:root.path)
                    Button("Reveal in Finder") { NSWorkspace.shared.open(root) }
                }
                if let rate = app.state.rate { LabeledContent("Sequential reads",value:"\(Int(rate)) MB/s") }
                Text("Usage is an estimate. Review before removing a model. Archiving hides it from active checks and keeps it on this volume.")
                    .foregroundStyle(.secondary)
            }
            Section("Civitai") {
                SecureField("Optional API key",text:$civitKey)
                HStack {
                    Button("Save in Keychain") { saveCivit(civitKey) }.disabled(civitKey.isEmpty)
                    Button("Remove Key") { saveCivit("") }
                }
            }
            Section("Hugging Face") {
                SecureField("Read token",text:$token)
                HStack {
                    Button("Save in Keychain") { save(token) }.disabled(token.isEmpty)
                    Button("Remove Token") { save("") }
                }
            }
        }.formStyle(.grouped)
    }
    func saveCivit(_ value:String) {
        do {
            try Credentials.save(value,civit:true)
            civitKey = ""
            app.message = value.isEmpty ? "Civitai key removed." : "Civitai key saved."
        } catch { app.message = error.localizedDescription }
    }
    func save(_ value:String) {
        do { try Credentials.save(value); token = ""; app.message = value.isEmpty ? "Token removed." : "Token saved." }
        catch { app.message = error.localizedDescription }
    }
}

struct ModelFilters: View {
    var showTask = true
    @EnvironmentObject var app: Coordinator
    var body: some View {
        Picker("Format",selection:$app.state.format) {
            ForEach(["All","GGUF","MLX","Safetensors"],id:\.self) { Text($0) }
        }
        if showTask { Picker("Task",selection:$app.state.task) {
            Text("All").tag("")
            Text("Text generation").tag("text-generation")
            Text("Embeddings").tag("feature-extraction")
            Text("Vision").tag("image-text-to-text")
            Text("Speech").tag("automatic-speech-recognition")
        }
        }
        Toggle("Likely GPU fit",isOn:$app.state.gpuOnly)
    }
}
