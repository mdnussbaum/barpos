import SwiftUI
import Combine

enum MainSection: String, CaseIterable, Identifiable {
    case register, history, admin
    var id: String { rawValue }
    var title: String {
        switch self {
        case .register:  return "Register"
        case .history:   return "History"
        case .admin:     return "Admin"
        }
    }
    var systemImage: String {
        switch self {
        case .register:  return "creditcard"
        case .history:   return "clock.arrow.circlepath"
        case .admin:     return "gearshape"
        }
    }
}

struct AppShell: View {
    @EnvironmentObject var vm: InventoryVM
    @State private var section: MainSection = .register

    // Auto-lock timer state
    @State private var lastActivityDate: Date = Date()
    @State private var showingLockWarning: Bool = false
    @State private var lockWarningCountdown: Int = 30
    @State private var inactivityTimer: Timer? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Storage problem banner (saving is paused until a backup is restored)
                if let storageError = vm.storageLoadError {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.octagon.fill")
                            .foregroundStyle(.white)
                        Text(storageError)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                    .background(Color.red)
                }

                // Auto-lock warning banner
                if showingLockWarning && vm.isAdminUnlocked {
                    HStack {
                        Image(systemName: "lock.trianglebadge.exclamationmark")
                            .foregroundStyle(.orange)
                        Text("Admin locking in \(lockWarningCountdown)s due to inactivity")
                            .font(.footnote)
                            .foregroundStyle(.primary)
                        Spacer()
                        Button("Stay") {
                            resetAutoLockTimer()
                        }
                        .font(.footnote.bold())
                        .foregroundStyle(.blue)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(Color.orange.opacity(0.15))
                    .overlay(alignment: .bottom) {
                        Divider()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                Picker("Section", selection: $section) {
                    ForEach(MainSection.allCases) { s in
                        Label(s.title, systemImage: s.systemImage).tag(s)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 8)
                .zIndex(1000)

                Group {
                    switch section {
                    case .register:
                        RegisterView().environmentObject(vm)
                    case .history:
                        HistoryView().environmentObject(vm)
                    case .admin:
                        AdminView().environmentObject(vm)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .animation(.easeInOut(duration: 0.2), value: showingLockWarning)
            .navigationTitle(section == .admin ? section.title : "")
        }
        .onAppear {
            vm.ensureAtLeastOneTab()
        }
        // Any change made while Admin is unlocked (editing a product, a setting) counts as
        // activity for auto-lock. (A tap gesture here blocked every button in Admin.)
        .onReceive(vm.objectWillChange) { _ in
            guard vm.isAdminUnlocked else { return }
            lastActivityDate = Date()
            if showingLockWarning { showingLockWarning = false }
        }
        .onChange(of: vm.isAdminUnlocked) { _, isUnlocked in
            if isUnlocked {
                startInactivityTimer()
            } else {
                stopAutoLockTimers()
            }
        }
        .onChange(of: section) { _, newSection in
            // Going back to the register always locks Admin.
            if newSection == .register {
                vm.lockAdmin()
            } else if vm.isAdminUnlocked {
                resetAutoLockTimer()
            }
        }
        .onChange(of: vm.autoLockTimeout) { _, _ in
            if vm.isAdminUnlocked {
                resetAutoLockTimer()
            }
        }
    }

    // MARK: - Auto-Lock Timer Logic

    private func startInactivityTimer() {
        stopAutoLockTimers()
        lastActivityDate = Date()
        let timeoutSeconds = Double(vm.autoLockTimeout) * 60.0
        let warningThreshold = 30.0

        inactivityTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            let elapsed = Date().timeIntervalSince(lastActivityDate)
            let remaining = timeoutSeconds - elapsed

            if remaining <= 0 {
                lockAdminNow()
            } else if remaining <= warningThreshold {
                if showingLockWarning == false {
                    withAnimation {
                        showingLockWarning = true
                    }
                }
                lockWarningCountdown = max(1, Int(remaining))
            }
        }
    }

    private func lockAdminNow() {
        stopAutoLockTimers()
        vm.lockAdmin()
    }

    func resetAutoLockTimer() {
        lastActivityDate = Date()
        if showingLockWarning {
            withAnimation {
                showingLockWarning = false
            }
        }
        if vm.isAdminUnlocked {
            startInactivityTimer()
        }
    }

    private func stopAutoLockTimers() {
        inactivityTimer?.invalidate()
        inactivityTimer = nil
        showingLockWarning = false
    }
}

#Preview {
    AppShell()
        .environmentObject(InventoryVM())
}
