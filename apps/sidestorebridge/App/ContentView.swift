// ContentView.swift
// Mostly never seen: the app hands off to SideStore right away.
// Shows status, a paste box for testing, and the setup checklist.

import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: BridgeModel
    @State private var pasted = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Status") {
                    Text(model.status)
                    ForEach(model.recent, id: \.self) { line in
                        Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }

                Section("Test a link") {
                    TextField("https://.../App.ipa or source .json", text: $pasted)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button("Send to SideStore") {
                        if let url = URL(string: pasted.trimmingCharacters(in: .whitespaces)) {
                            model.handle(url)
                        }
                    }
                    .disabled(pasted.isEmpty)
                }

                Section("Setup") {
                    Text("1. Settings > Apps > Safari > Extensions > SideStore Bridge: on, All Websites: Allow.")
                    Text("2. Settings > Privacy & Security > Developer > Associated Domains Development: on (makes links work right away).")
                    Text("3. Share sheet: Edit Actions, add \"Open in SideStore\".")
                }
                .font(.footnote)
            }
            .navigationTitle("SideStoreBridge")
        }
        // Link didn't say .ipa or .json: ask.
        .confirmationDialog(
            "What is this link?",
            isPresented: Binding(get: { model.needsChoice != nil }, set: { if !$0 { model.needsChoice = nil } }),
            titleVisibility: .visible
        ) {
            if let link = model.needsChoice {
                Button("Install app (.ipa)") { model.send(link, as: .install) }
                Button("Add source") { model.send(link, as: .source) }
            }
            Button("Cancel", role: .cancel) { model.needsChoice = nil }
        } message: {
            Text(model.needsChoice?.target.absoluteString ?? "")
        }
    }
}
