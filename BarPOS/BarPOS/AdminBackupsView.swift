//
//  AdminBackupsView.swift
//  BarPOSv2
//

import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct AdminBackupsView: View {
    @EnvironmentObject var vm: InventoryVM
    
    @State private var showingExporter = false
    @State private var exportURL: URL?
    @State private var autoBackupRefresh = false
    @State private var showingImporter = false
    @State private var importStatus: String?
    
    var body: some View {
        List {
            // MARK: - Export
            Section {
                Button {
                    if let url = vm.exportBackup() {
                        exportURL = url
                        showingExporter = true
                    }
                } label: {
                    Label("Export Backup", systemImage: "square.and.arrow.up")
                }
                .fileExporter(
                    isPresented: $showingExporter,
                    document: exportURL.map { URLDocument(url: $0) },
                    contentType: .json,
                    defaultFilename: "BarPOS-Backup"
                ) { _ in }
            } header: {
                Text("Export")
            }
            
            // MARK: - Automatic
            Section {
                if let last = vm.lastAutoBackupAt {
                    Label("Last automatic backup: \(last.formatted(date: .abbreviated, time: .shortened))",
                          systemImage: "checkmark.icloud")
                } else {
                    Label("No automatic backup yet", systemImage: "icloud.slash")
                        .foregroundStyle(.orange)
                }
                if let err = vm.lastAutoBackupError {
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                Button {
                    vm.autoBackupToICloud()
                    autoBackupRefresh.toggle()
                } label: {
                    Label("Back Up to iCloud Now", systemImage: "icloud.and.arrow.up")
                }
                .id(autoBackupRefresh)
            } header: {
                Text("Automatic")
            } footer: {
                Text("A full backup is saved to iCloud Drive → BarPOS Reports → Auto Backups every time a shift is closed. The newest 90 are kept.")
            }

            // MARK: - Import
            Section {
                Button {
                    showingImporter = true
                } label: {
                    Label("Import Backup…", systemImage: "square.and.arrow.down")
                }
                .fileImporter(
                    isPresented: $showingImporter,
                    allowedContentTypes: [.json]
                ) { result in
                    switch result {
                    case .success(let url):
                        restore(from: url)
                    case .failure(let err):
                        importStatus = "Import failed: \(err.localizedDescription)"
                    }
                }
                
                if let msg = importStatus {
                    Text(msg)
                        .font(.footnote)
                        .foregroundStyle(msg.localizedCaseInsensitiveContains("failed") ? .red : .secondary)
                }
            } header: {
                Text("Import")
            }

            Section {
                if let pending = vm.pendingProductImport {
                    NavigationLink {
                        ProductImportReviewView()
                            .environmentObject(vm)
                    } label: {
                        Label("Review Waiting Import (\(pending.changes.count) changes)",
                              systemImage: "doc.text.magnifyingglass")
                    }
                }

                Button {
                    Task {
                        if let message = await vm.checkAndApplyCloudProductImport() {
                            importStatus = message
                        } else {
                            importStatus = "No products_import.csv found in iCloud Drive."
                        }
                    }
                } label: {
                    Label("Check iCloud for Product Import", systemImage: "icloud.and.arrow.down")
                }
            } header: {
                Text("iCloud Auto-Import")
            } footer: {
                Text("Drop a file named \"products_import.csv\" into iCloud Drive → BarPOS Reports. The app checks on launch and waits for you to review and apply it here.")
                    .font(.caption)
            }

            Section {
                Button {
                    Task {
                        if let message = await vm.checkAndApplyCloudBartenderImport() {
                            importStatus = message
                        } else {
                            importStatus = "No bartenders_import.csv found in iCloud Drive."
                        }
                    }
                } label: {
                    Label("Check iCloud for Bartender Import", systemImage: "person.2.badge.gearshape")
                }
            } header: {
                Text("Bartender Import")
            } footer: {
                Text("Drop a file named \"bartenders_import.csv\" into iCloud Drive → BarPOS Reports. Existing bartenders are updated, new ones are added. PINs are only overwritten if the CSV has one.")
                    .font(.caption)
            }

            Section {
                Button {
                    openReportsFolder()
                } label: {
                    Label("Open Reports Folder", systemImage: "folder")
                }
            } header: {
                Text("Files")
            } footer: {
                Text("Opens the BarPOS Reports folder in the Files app so you can drop in CSV files.")
                    .font(.caption)
            }
        }
        .navigationTitle("Backups")
        .navigationBarTitleDisplayMode(.inline)
    }
    
    private func openReportsFolder() {
        guard let folderURL = FileManagerHelper.iCloudDocumentsURL else {
            importStatus = "iCloud is not available on this device."
            return
        }
        guard var comps = URLComponents(url: folderURL, resolvingAgainstBaseURL: false) else {
            importStatus = "Could not build the folder link."
            return
        }
        comps.scheme = "shareddocuments"
        guard let sharedURL = comps.url else {
            importStatus = "Could not build the folder link."
            return
        }
        UIApplication.shared.open(sharedURL, options: [:]) { success in
            if success == false {
                importStatus = "Couldn't open the Files app to that folder."
            }
        }
    }

    // ===== REPLACEMENT: restore(from:) uses InventoryVM.PersistedState =====
    private func restore(from url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        // importBackup keeps newer sales on this iPad and resumes saving if it was paused.
        if vm.importBackup(from: url) {
            importStatus = "Import successful."
        } else {
            importStatus = "Import failed: this file could not be read as a BarPOS backup."
        }
    }
    
    // Helper wrapper to export an existing file URL
    struct URLDocument: FileDocument {
        static var readableContentTypes: [UTType] { [.json] }
        var url: URL
        
        init(url: URL) { self.url = url }
        init(configuration: ReadConfiguration) throws { self.url = URL(fileURLWithPath: "") }
        
        func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
            try FileWrapper(url: url, options: .immediate)
        }
    }
}
