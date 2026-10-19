import SwiftUI

struct PrinterSettingsView: View {
    @EnvironmentObject var vm: InventoryVM
    @ObservedObject private var printer = EpsonPrinterManager.shared
    @Environment(\.dismiss) private var dismiss

    @State private var headerText: String = ""
    @State private var footerText: String = ""
    @State private var autoPrint: Bool = true
    @State private var autoDrawer: Bool = true
    @State private var showingTestResult = false
    @State private var testResultTitle = "Test Print"
    @State private var testResultMessage = ""
    @State private var showingPINPrompt = false
    @State private var manualIP: String = ""

    var body: some View {
        Form {
            // Connection Status
            Section("Printer Status") {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(printer.printerName)

                        Text(printer.lastStatusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if let lastErrorMessage = printer.lastErrorMessage {
                            Text(lastErrorMessage)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }

                    Spacer()

                    if printer.isConnected {
                        HStack(spacing: 4) {
                            Circle().fill(.green).frame(width: 8, height: 8)
                            Text("Connected")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Unavailable")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Text("Epson TM-M30II (Ethernet)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Connection
            Section {
                HStack {
                    Text("Printer address")
                    Spacer()
                    TextField("192.168.1.76", text: $manualIP)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .autocorrectionDisabled()
                }

                Button {
                    Task { await printer.connectManual(ip: manualIP) }
                } label: {
                    Label("Connect to This Address", systemImage: "cable.connector")
                }
                .disabled(manualIP.trimmingCharacters(in: .whitespaces).isEmpty || printer.isConnecting)

                Button {
                    Task {
                        await printer.discoverAndConnect()
                        manualIP = printer.knownIP
                    }
                } label: {
                    Label("Find Printer on Network", systemImage: "magnifyingglass")
                }
                .disabled(printer.isConnecting)
            } header: {
                Text("Connection")
            } footer: {
                Text("Press the button on the back of the printer (near the network port) to print a status sheet showing its address. The last address that connected is remembered.")
            }

            // Actions
            Section {
                Button("Test Print") {
                    Task {
                        let success = await printer.testPrint()
                        testResultTitle = "Test Print"
                        testResultMessage = success
                            ? "Test print successful."
                            : printer.lastErrorMessage ?? "Test print failed. POS can still run, but receipts will not print until the printer is connected."
                        showingTestResult = true
                    }
                }

                Button("Open Cash Drawer") {
                    if vm.isAdminUnlocked {
                        Task {
                            let success = await printer.openCashDrawer()
                            if !success {
                                testResultTitle = "Cash Drawer"
                                testResultMessage = printer.lastErrorMessage ?? "Cash drawer failed. POS can still run."
                                showingTestResult = true
                            }
                        }
                    } else {
                        showingPINPrompt = true
                    }
                }
            } header: {
                Text("Actions")
            }

            // Receipt Settings
            Section("Receipt Settings") {
                TextField("Header Text", text: $headerText)
                    .onChange(of: headerText) { _, newValue in
                        vm.printerSettings.headerText = newValue
                    }

                TextField("Footer Text", text: $footerText)
                    .onChange(of: footerText) { _, newValue in
                        vm.printerSettings.footerText = newValue
                    }

                Toggle("Auto-print receipts", isOn: $autoPrint)
                    .onChange(of: autoPrint) { _, newValue in
                        vm.printerSettings.autoPrintReceipts = newValue
                    }

                Toggle("Auto-open drawer (cash)", isOn: $autoDrawer)
                    .onChange(of: autoDrawer) { _, newValue in
                        vm.printerSettings.autoOpenDrawer = newValue
                    }
            }

            Section {
                Text("Connect an Epson TM-M30II printer via Ethernet. The printer will be discovered automatically on the local network.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Printer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The number pad has no return key, so give it a way to close
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                    to: nil, from: nil, for: nil)
                }
            }
        }
        .alert(testResultTitle, isPresented: $showingTestResult) {
            Button("OK") { }
        } message: {
            Text(testResultMessage)
        }
        .sheet(isPresented: $showingPINPrompt) {
            AdminPINPrompt(onUnlock: {
                showingPINPrompt = false
                Task {
                    let success = await printer.openCashDrawer()
                    if !success {
                        testResultTitle = "Cash Drawer"
                        testResultMessage = printer.lastErrorMessage ?? "Cash drawer failed. POS can still run."
                        showingTestResult = true
                    }
                }
            })
        }
        .onAppear {
            // Load settings from VM
            headerText = vm.printerSettings.headerText
            footerText = vm.printerSettings.footerText
            autoPrint = vm.printerSettings.autoPrintReceipts
            autoDrawer = vm.printerSettings.autoOpenDrawer
            manualIP = printer.knownIP
        }
    }
}

// MARK: - Admin PIN Prompt

private struct AdminPINPrompt: View {
    @EnvironmentObject var vm: InventoryVM
    @Environment(\.dismiss) private var dismiss
    @State private var pin: String = ""
    @State private var errorMessage: String = ""

    let onUnlock: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text("Enter Admin PIN")
                    .font(.headline)

                AdminPINPadView(pin: $pin, errorMessage: errorMessage) {
                    if vm.verifyManagerPIN(pin) {
                        onUnlock()
                        dismiss()
                    } else {
                        errorMessage = "Incorrect PIN"
                        pin = ""
                    }
                }
            }
            .padding()
            .navigationTitle("Admin Access")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }
}
