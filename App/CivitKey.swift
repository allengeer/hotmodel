import SwiftUI

struct CivitKey:View {
    @EnvironmentObject var app:Coordinator
    @State private var token = ""
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Label(app.hasCivitKey ? "Civitai key saved in Keychain" : "No Civitai key saved",
                  systemImage:app.hasCivitKey ? "key.fill" : "key")
            SecureField(app.hasCivitKey ? "Replacement API key" : "Optional Civitai API key",text:$token)
                .textFieldStyle(.roundedBorder).disabled(app.keyBusy)
            HStack {
                Button("Validate & Save") {
                    app.checkCivitKey(token)
                    token = ""
                }.disabled(token.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                if app.hasCivitKey {
                    Button("Verify Saved Key") { app.checkCivitKey(nil) }
                    Button("Remove Key") { app.removeCivitKey() }
                }
                if app.keyBusy { ProgressView().controlSize(.small) }
            }.disabled(app.keyBusy)
            if !app.keyNote.isEmpty { Text(app.keyNote).font(.callout).fixedSize(horizontal:false,vertical:true) }
        }.onAppear { app.refreshKeyStatus() }
    }
}

extension Coordinator {
    func refreshKeyStatus() {
        hasCivitKey = !(Credentials.read(civit:true) ?? "").isEmpty
    }
    func checkCivitKey(_ value:String?) {
        guard !keyBusy else { return }
        let key = (value ?? Credentials.read(civit:true) ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        keyBusy = true
        keyNote = "Checking with Civitai…"
        Task {
            defer { keyBusy = false; refreshKeyStatus() }
            do {
                try await Civitai.validateKey(key)
                if value != nil { try Credentials.save(key,civit:true) }
                guard Credentials.read(civit:true) == key else {
                    throw TransferError("Couldn’t confirm the key in Keychain.")
                }
                keyNote = "Civitai accepted the saved key."
            } catch { keyNote = error.localizedDescription }
        }
    }
    func removeCivitKey() {
        do {
            try Credentials.save("",civit:true)
            refreshKeyStatus()
            keyNote = hasCivitKey ? "Couldn’t remove the key." : "Key removed."
        } catch { keyNote = error.localizedDescription }
    }
}
