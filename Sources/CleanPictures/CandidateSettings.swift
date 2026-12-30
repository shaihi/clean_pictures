import CleanKit
import SwiftUI

/// The Settings window: what may be suggested for deletion.
struct CandidateSettings: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle("Favorites", isOn: choice(\.favorites))
                Toggle("Edited photos and videos", isOn: choice(\.edited))
                Toggle("Items in your albums", isOn: choice(\.albums))
            } header: {
                Text("May be suggested for deletion")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What is off always stays. You still review and approve everything before it is deleted.")
                    Text("A year or month whose previews are already removed stays finished. To include it, choose Scan Again in its menu.")
                    if model.work != nil { Text("You can change this when the current work has ended.").foregroundStyle(.orange) }
                }
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            .disabled(model.work != nil)
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func choice(_ kind: WritableKeyPath<Candidates, Bool>) -> Binding<Bool> {
        Binding { model.candidates[keyPath: kind] } set: { isOn in
            var candidates = model.candidates
            candidates[keyPath: kind] = isOn
            Task { await model.allow(candidates) }
        }
    }
}
