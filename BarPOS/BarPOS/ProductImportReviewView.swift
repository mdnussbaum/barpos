import SwiftUI

/// Shows exactly what products_import.csv would change before anything is applied.
struct ProductImportReviewView: View {
    @EnvironmentObject var vm: InventoryVM
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let pending = vm.pendingProductImport {
                Section("Summary") {
                    LabeledContent("New products", value: "\(pending.result.created)")
                    LabeledContent("Rows matched to existing", value: "\(pending.result.updated)")
                    LabeledContent("Rows skipped", value: "\(pending.result.skipped)")
                    LabeledContent("Products actually changing", value: "\(pending.changes.count)")
                }

                if !pending.result.errors.isEmpty {
                    Section("Problems (\(pending.result.errors.count))") {
                        ForEach(Array(pending.result.errors.enumerated()), id: \.offset) { _, problem in
                            Text(problem)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                }

                Section("Changes") {
                    if pending.changes.isEmpty {
                        Text("Nothing would change.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(pending.changes.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.footnote)
                        }
                    }
                }

                Section {
                    Button("Apply Import") {
                        vm.applyPendingProductImport()
                        dismiss()
                    }
                    .bold()

                    Button("Discard File", role: .destructive) {
                        vm.discardPendingProductImport()
                        dismiss()
                    }
                } footer: {
                    Text("Back up first (Back Up to iCloud Now on the previous screen). Discard renames the file so it is not offered again.")
                }
            } else {
                Text("No import is waiting.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Review Product Import")
        .navigationBarTitleDisplayMode(.inline)
    }
}
