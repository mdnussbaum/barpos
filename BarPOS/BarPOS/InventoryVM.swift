import Foundation
import SwiftUI
import Combine

// MARK: - ViewModel
@MainActor
final class InventoryVM: ObservableObject {
    
    // MARK: - Admin lock / Settings
    /// Never saved: admin always starts locked after a relaunch.
    @Published var isAdminUnlocked: Bool = false
    @Published var managerPIN: String = "0420"   { didSet { saveState() } }
    
    // MARK: - Display
    /// "system", "light", or "dark"
    @Published var colorScheme: String = "system" { didSet { saveState() } }
    
    // MARK: - Auto-lock timeout (minutes, 1–15)
    @Published var autoLockTimeout: Int = 5 { didSet { saveState() } }

    // MARK: - Business day start (sales before this hour count toward the previous day)
    @Published var businessDayStartHour: Int = 5 {
        didSet {
            BusinessDay.startHour = businessDayStartHour
            saveState()
        }
    }

    // MARK: - Sales tax rate (e.g. 0.08 == 8%)
    @Published var taxRate: Decimal = 0.08 { didSet { saveState() } }

    // MARK: - Printer Settings
    @Published var printerSettings: ReceiptSettings = ReceiptSettings() { didSet { saveState() } }
    
    // Staff list for Begin Shift
    @Published var bartenders: [Bartender] = [] { didSet { saveState() } }
    
    // Payments
    @Published var enabledPaymentMethods: Set<PaymentMethod> = [.cash, .card, .other] { didSet { saveState() } }
    @Published var defaultPaymentMethod: PaymentMethod = .cash { didSet { saveState() } }
    
    // Chips (legacy single value still persisted for migration)
    @Published var chipValue: Decimal = 3 { didSet { saveState() } }
    @Published var chipsOutstanding: Int = 0 { didSet { saveState() } }
    
    // New multi-type chip counters (persisted)
    @Published var chipsOutstandingByType: [ChipType: Int] = [.white: 0, .gray: 0, .black: 0] { didSet { saveState() } }
    
    // Which category is currently shown in the right grid
    @Published var selectedCategory: ProductCategory = .cocktails
    
    // Per-bartender ordering map (per-category support)
    @Published var productOrderByBartender: [UUID: [String: [UUID]]] = [:] {
        didSet {
            saveState()
        }
    }

    // Default product ordering (what new bartenders see)
    @Published var defaultProductOrdering: [String: [UUID]] = [:] { didSet { saveState() } }

    // Custom cocktails per bartender
    @Published var customCocktails: [UUID: [CustomCocktail]] = [:] { didSet { saveState() } }
    
    // Happy Hour Configuration
    @Published var happyHourConfig: HappyHourConfig = HappyHourConfig() { didSet { saveState() } }

    // MARK: - Pricing Rules
    @Published var pricingRules: PricingRules = PricingRules() { didSet { saveState() } }
    
    // Categories to show in the picker
    var availableCategories: [ProductCategory] {
        let productCats = Set(products.map { $0.category })
        return Array(productCats.union([.chips]))
            .sorted { $0.rawValue < $1.rawValue }
    }
    
    // Products filtered by the selected category (chips handled in the view)
    var filteredProducts: [Product] {
        guard selectedCategory != .chips else { return [] }
        return products.filter { $0.category == selectedCategory }
    }
    
    // MARK: - Chip Pricing (editable + persisted)
    @Published var chipPriceOverrides: [ChipType: Decimal] = [
        .white: 3, .gray: 4, .black: 5
    ] { didSet { saveState() } }
    
    func price(for type: ChipType) -> Decimal {
        chipPriceOverrides[type] ?? defaultChipPrice(type)
    }
    
    func setChipPrice(_ type: ChipType, _ newPrice: Decimal) {
        chipPriceOverrides[type] = newPrice
        saveState()
    }
    
    private func defaultChipPrice(_ type: ChipType) -> Decimal {
        switch type {
        case .white: return 3
        case .gray:  return 4
        case .black: return 5
        }
    }
    
    // MARK: - Catalog
    @Published var products: [Product] = [] { didSet { saveState() } }
    
    // MARK: - Audit Log
    // Large logs are saved to their own files (not state.json, which is rewritten on every tap).
    @Published var auditLog: [AuditLogEntry] = [] { didSet { saveSideFile(auditLog, "auditLog.json") } }
    
    // MARK: - Void Log
    @Published var voidLog: [VoidRecord] = [] { didSet { saveSideFile(voidLog, "voidLog.json") } }
    
    // MARK: - Unsettled tabs helpers
    var unsettledTabs: [TabTicket] {
        tabs.values
            .filter { !$0.lines.isEmpty }
            .sorted { $0.createdAt < $1.createdAt }
    }
    var hasUnsettledTabs: Bool { !unsettledTabs.isEmpty }
    
    // MARK: - Current bartender convenience
    var currentBartenderID: UUID? { currentShift?.openedBy?.id }
    var currentBartenderName: String? { currentShift?.openedBy?.name }
    
    // MARK: - Tabs / current ticket
    @Published var tabs: [UUID: TabTicket] = [:] { didSet { saveState() } }
    @Published var activeTabID: UUID? = nil { didSet { saveState() } }
    @Published var nextTabSequence: Int = 1 { didSet { saveState() } }
    
    var activeTab: TabTicket? { activeTabID.flatMap { tabs[$0] } }
    var activeLines: [OrderLine] { activeTab?.lines ?? [] }
    var subtotalActive: Decimal { activeTab?.subtotal ?? 0 }
    var totalActive: Decimal { activeTab?.total ?? 0 }
    
    // MARK: - Per-shift & global archives
    @Published var closedTabs: [CloseResult] = []
    @Published var allClosedTabs: [CloseResult] = [] { didSet { saveState() } }
    
    // MARK: - Shift state & reports
    @Published var currentShift: ShiftRecord? = nil { didSet { saveState() } }
    @Published var shiftRecords: [ShiftRecord] = [] { didSet { saveSideFile(shiftRecords, "shiftRecords.json") } }
    @Published var shiftReports: [ShiftReport] = [] { didSet { saveSideFile(shiftReports, "shiftReports.json") } }
    
    // Drives sheets
    @Published var lastCloseResult: CloseResult? = nil
    @Published var lastShiftReport: ShiftReport? = nil

    // MARK: - Storage safety
    /// Set when saved data exists but could not be read. Shown as a banner; saving is paused.
    @Published var storageLoadError: String? = nil
    /// When true, nothing is written to state.json (protects the unreadable file from being overwritten).
    private(set) var persistenceBlocked = false
    /// True when history.jsonl had lines this build could not read; the file must not be rewritten.
    private(set) var historyHasUnreadableLines = false
    /// Off while loading so side files are never overwritten by half-loaded values.
    private var sideFileWritesEnabled = false
    /// Products already logged this session as "could not deduct" (avoids flooding the audit log).
    private var productsWarnedMissingConversion: Set<UUID> = []

    // MARK: - Product import waiting for review
    struct PendingProductImport {
        let csvData: String
        let result: CSVImporter.ImportResult
        let changes: [String]
    }
    /// Set when products_import.csv is found. Nothing changes until it is applied in Admin → Backups.
    @Published var pendingProductImport: PendingProductImport? = nil

    // MARK: - Init
    init() {
        loadState()
        BusinessDay.startHour = businessDayStartHour
        ChipType.applyOverrides(chipPriceOverrides)
        ensureDefaultBartenders()

        print("🟢 InventoryVM initialized")
        print("🟢 Products loaded: \(products.count)")
        print("🟢 ProductOrderByBartender: \(productOrderByBartender)")
    }

    private var saveCancellable: AnyCancellable?
    private var pendingSave = false
    private let saveQueue = DispatchQueue(label: "barpos.save", qos: .utility)

    func setChipPrice(_ type: ChipType, to newValue: Decimal) {
        chipPriceOverrides[type] = newValue
    }
    
    // MARK: - Admin
    func unlockAdmin(with pin: String) -> Bool {
        let ok = (pin == managerPIN)
        isAdminUnlocked = ok
        return ok
    }
    func lockAdmin() { isAdminUnlocked = false }

    /// Checks the manager PIN without unlocking Admin (for one-off actions like opening the drawer).
    func verifyManagerPIN(_ pin: String) -> Bool {
        pin == managerPIN
    }
    
    // MARK: - Payment selection clamp
    func clampedPaymentSelection(_ selection: Binding<PaymentMethod>) -> Binding<PaymentMethod> {
        Binding(
            get: {
                let current = selection.wrappedValue
                if self.enabledPaymentMethods.contains(current) { return current }
                if self.enabledPaymentMethods.contains(self.defaultPaymentMethod) { return self.defaultPaymentMethod }
                return self.enabledPaymentMethods.first ?? .cash
            },
            set: { newValue in
                if self.enabledPaymentMethods.contains(newValue) {
                    selection.wrappedValue = newValue
                }
            }
        )
    }
    
    func chipPrice(_ type: ChipType) -> Decimal {
        price(for: type)
    }
    
    // MARK: - Close active tab
    @discardableResult
    func closeActiveTab(cashTendered: Decimal, method: PaymentMethod = .cash,
                        disposition: CloseDisposition = .sale) -> CloseResult? {
        guard let activeID = activeTabID, let ticket = tabs[activeID] else { return nil }

        let charged  = ticket.total    // unchanged, what the customer pays

        if disposition == .sale, method == .cash, cashTendered < charged { return nil }

        let snapshots: [LineSnapshot] = ticket.lines.map { line -> LineSnapshot in
            var snap = LineSnapshot(
                productName: line.displayName,  // Use displayName which includes variant info
                qty: line.qty,
                unitPrice: line.unitPrice,  // Use unitPrice which handles variant pricing
                lineTotal: line.lineTotal
            )
            snap.productID = line.product.id
            snap.categoryRaw = line.product.category.rawValue
            snap.unitCost = unitCost(for: line)
            return snap
        }

        let actualTendered: Decimal = (method == .cash) ? cashTendered : 0
        let change: Decimal         = (method == .cash) ? (cashTendered - charged) : 0

        let net: Decimal              = (charged / (1 + taxRate)).rounded(to: 2)
        let recordedTotal: Decimal    = (disposition == .walkout) ? 0 : charged
        let recordedSubtotal: Decimal = (disposition == .walkout) ? 0 : net
        let lostAmount: Decimal?      = (disposition == .walkout) ? ticket.total : nil

        let result = CloseResult(
            id: UUID(),
            tabName: ticket.name,
            lines: snapshots,
            subtotal: recordedSubtotal,
            total: recordedTotal,
            paymentMethod: method,
            cashTendered: actualTendered,
            changeDue: change,
            closedAt: Date(),
            bartenderID: currentShift?.openedBy?.id,
            bartenderName: currentShift?.openedBy?.name,
            disposition: disposition,
            lostAmount: lostAmount
        )

        // Deduct inventory for sold items
        for line in ticket.lines {
            // Check if product has a recipe link (approved cocktail)
            if let recipeID = line.product.recipeID,
               let cocktail = findCocktailByID(recipeID) {
                deductCocktailInventory(for: cocktail, quantity: line.qty)
                print("🍹 Deducted ingredients for approved cocktail: \(line.product.name)")
            }
            // Regular product
            else {
                deductInventory(for: line.product, quantity: Decimal(line.qty), variant: line.selectedVariant)
            }
        }

        closedTabs.insert(result, at: 0)
        allClosedTabs.insert(result, at: 0)
        saveQueue.async { [historyURL] in
            try? Persistence.appendJSONL(result, to: historyURL)
        }
        recordCloseIntoShift(result)

        tabs.removeValue(forKey: activeID)
        selectExistingEmptyOrCreateNewTab()

        lastCloseResult = result
        flushSave()
        return result
    }

    // MARK: - Walkout recovery
    var owedTabs: [CloseResult] {
        allClosedTabs.filter { $0.disposition == .walkout && $0.recoveredAt == nil }
    }

    @discardableResult
    func recoverWalkout(_ walkout: CloseResult, method: PaymentMethod) -> CloseResult? {
        guard walkout.disposition == .walkout, walkout.recoveredAt == nil,
              currentShift != nil else { return nil }

        let lostAmount = walkout.lostAmount ?? 0
        let net = (lostAmount / (1 + taxRate)).rounded(to: 2)

        let recovery = CloseResult(
            id: UUID(),
            tabName: walkout.tabName + " (Recovered)",
            lines: [],
            subtotal: net,
            total: lostAmount,
            paymentMethod: method,
            cashTendered: method == .cash ? lostAmount : 0,
            changeDue: 0,
            closedAt: Date(),
            bartenderID: currentShift?.openedBy?.id,
            bartenderName: currentShift?.openedBy?.name,
            disposition: .recovery,
            lostAmount: nil,
            recoveredFromID: walkout.id
        )

        if let idx = allClosedTabs.firstIndex(where: { $0.id == walkout.id }) {
            allClosedTabs[idx].recoveredAt = Date()
        }
        if let idx = closedTabs.firstIndex(where: { $0.id == walkout.id }) {
            closedTabs[idx].recoveredAt = Date()
        }

        closedTabs.insert(recovery, at: 0)
        allClosedTabs.insert(recovery, at: 0)
        rewriteHistoryFile(fallbackAppend: recovery)
        recordCloseIntoShift(recovery)

        flushSave()
        return recovery
    }

    /// Cost of ONE of this line at today's catalog cost (nil if unknown). Stored on the sale.
    private func unitCost(for line: OrderLine) -> Decimal? {
        // Cocktails (approved or pending): sum of ingredient pour costs
        if let recipeID = line.product.recipeID, let cocktail = findCocktailByID(recipeID) {
            var total: Decimal = 0
            for ingredient in cocktail.ingredients {
                guard let current = products.first(where: { $0.id == ingredient.defaultProduct.id }),
                      let pour = current.costPerServing else { return nil }
                total += pour * ingredient.servings
            }
            return total
        }
        guard let current = products.first(where: { $0.id == line.product.id }) else { return nil }
        if let variant = line.selectedVariant {
            // Size variants are measured in oz: cost per oz × size
            guard let cost = current.cost,
                  let ozPerPurchaseUnit = current.conversionFactor(from: current.unit, to: .oz),
                  ozPerPurchaseUnit > 0 else { return nil }
            return cost / ozPerPurchaseUnit * variant.sizeOz
        }
        return current.costPerServing
    }

    /// Deduct inventory when product is sold
    private func deductInventory(for product: Product, quantity: Decimal, variant: SizeVariant? = nil) {
        guard let index = products.firstIndex(where: { $0.id == product.id }) else {
            print("⚠️ Product not found for inventory deduction: \(product.name)")
            return
        }

        // Get current stock
        guard let currentStock = products[index].stockQuantity else {
            print("⚠️ No stock quantity set for: \(product.name)")
            return
        }

        // Amount sold, in the serving unit (size variants are always in oz)
        let item = products[index]
        let servingUnit: UnitOfMeasure = variant != nil ? .oz : item.effectiveServingUnit
        let servingAmount = (variant?.sizeOz ?? item.servingSize ?? 1) * quantity

        // Convert to the unit stock is counted in, using the product's one unit table.
        // No valid conversion → deduct nothing and log it (never guess).
        guard let factor = item.conversionFactor(from: servingUnit, to: item.stockUnit) else {
            reportMissingConversion(item, from: servingUnit)
            return
        }
        let amountToDeduct = servingAmount * factor

        let newStock = max(0, currentStock - amountToDeduct)
        products[index].stockQuantity = newStock

        // Mark as 86'd if stock hits zero
        if newStock == 0 && !products[index].is86d {
            products[index].is86d = true
            print("🚫 Product auto-86'd (out of stock): \(product.name)")
        }
    }

    /// Logs (once per product per app session) that a sale could not be deducted from stock.
    /// Shows up in Admin → Audit Log so the product's units can be fixed.
    private func reportMissingConversion(_ product: Product, from servingUnit: UnitOfMeasure) {
        guard !productsWarnedMissingConversion.contains(product.id) else { return }
        productsWarnedMissingConversion.insert(product.id)
        let stock = product.stockQuantity ?? 0
        auditLog.insert(AuditLogEntry(
            date: Date(),
            productID: product.id,
            productName: product.name,
            oldQuantity: stock,
            newQuantity: stock,
            variance: 0,
            reason: "NOT DEDUCTED: no conversion from \(servingUnit.displayName) to \(product.stockUnit.displayName). Fix this product's units in Admin → Products."
        ), at: 0)
    }

    var currentShiftGross: Decimal {
        closedTabs.reduce(0) { $0 + $1.total }
    }
    
    private func recordCloseIntoShift(_ result: CloseResult) {
        guard var s = currentShift else { return }
        s.metrics.tabsCount += 1

        if result.disposition == .walkout {
            s.metrics.walkoutTotal = (s.metrics.walkoutTotal ?? 0) + (result.lostAmount ?? 0)
            currentShift = s
            return
        }

        s.metrics.grossSales   += result.total
        s.metrics.netSales     += result.subtotal
        s.metrics.taxCollected += (result.total - result.subtotal)

        let kind: PaymentKind = {
            switch result.paymentMethod {
            case .cash:  return .cash
            case .card:  return .card
            case .other: return .other
            }
        }()
        s.metrics.byPayment[kind, default: 0] += result.total
        currentShift = s
    }
    
    // MARK: - Product Sorting with Default + Per-Bartender Ordering
    func sortedProductsForCurrentBartender(category: ProductCategory?) -> [Product] {
        let filtered: [Product] = {
            if let cat = category {
                if cat == .chips { return [] }
                return products.filter { $0.category == cat && !$0.isHidden }
            } else {
                return products.filter { $0.category != .chips && !$0.isHidden }
            }
        }()

        guard let bartender = currentShift?.openedBy else {
            let defaults = defaultProductOrder(category: category)
            if !defaults.isEmpty {
                return sortWithOrder(filtered, order: defaults)
            }
            
            return filtered.sorted {
                if $0.displayOrder != $1.displayOrder { return $0.displayOrder < $1.displayOrder }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        }

        let key = category?.rawValue ?? "all"
        if let customOrder = productOrderByBartender[bartender.id]?[key], !customOrder.isEmpty {
            return sortWithOrder(filtered, order: customOrder)
        }

        let defaults = defaultProductOrder(category: category)
        if !defaults.isEmpty {
            return sortWithOrder(filtered, order: defaults)
        }
        
        return filtered.sorted {
            if $0.displayOrder != $1.displayOrder { return $0.displayOrder < $1.displayOrder }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
    
    private func sortWithOrder(_ products: [Product], order: [UUID]) -> [Product] {
        let position = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        return products.sorted { a, b in
            let pa = position[a.id, default: .max]
            let pb = position[b.id, default: .max]
            if pa != pb { return pa < pb }
            if a.displayOrder != b.displayOrder { return a.displayOrder < b.displayOrder }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }
    
    // MARK: - Default Product Order Management
    func defaultProductOrder(category: ProductCategory?) -> [UUID] {
        let key = category?.rawValue ?? "all"
        return defaultProductOrdering[key] ?? []
    }
    
    func setDefaultProductOrder(category: ProductCategory?, productIDs: [UUID]) {
        let key = category?.rawValue ?? "all"
        defaultProductOrdering[key] = productIDs
    }
    
    // MARK: - Per-Bartender Order Management
    func bartenderProductOrder(bartender: Bartender, category: ProductCategory?) -> [UUID] {
        let key = category?.rawValue ?? "all"
        
        if let customOrder = productOrderByBartender[bartender.id]?[key] {
            return customOrder
        }
        
        return defaultProductOrder(category: category)
    }
    
    func setBartenderProductOrder(bartender: Bartender, category: ProductCategory?, productIDs: [UUID]) {
        let key = category?.rawValue ?? "all"
        
        if productOrderByBartender[bartender.id] == nil {
            productOrderByBartender[bartender.id] = [:]
        }
        productOrderByBartender[bartender.id]![key] = productIDs
    }
    
    func hasCustomOrder(bartender: Bartender) -> Bool {
        guard let orders = productOrderByBartender[bartender.id] else { return false }
        return !orders.isEmpty
    }
    
    func resetBartenderToDefault(bartender: Bartender) {
        productOrderByBartender[bartender.id] = nil
    }
    
    func setOrderForCurrentBartender(categoryOrderedIDs ids: [UUID]) {
        guard let bartender = currentShift?.openedBy else {
            print("🔴 Cannot save order - no current bartender")
            return
        }
        
        let key = "all"
        
        print("🔵 Saving order for bartender \(bartender.name)")
        print("🔵 Order contains \(ids.count) product IDs")
        
        if productOrderByBartender[bartender.id] == nil {
            productOrderByBartender[bartender.id] = [:]
        }
        productOrderByBartender[bartender.id]![key] = ids
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            if let savedOrder = self.productOrderByBartender[bartender.id]?[key] {
                print("🟢 Verified saved order: \(savedOrder.count) items")
            } else {
                print("🔴 Order was not saved!")
            }
        }
    }
    
    func productIDs(for category: ProductCategory?) -> [UUID] {
        let list = sortedProductsForCurrentBartender(category: category)
        return list.map(\.id)
    }

    // MARK: - Shift lifecycle
        func beginShift(bartender: Bartender, openingCash: Decimal?) {
            print("🟢 Beginning shift for bartender: \(bartender.name)")
            
            // Check if there are carryover tabs
            let hasCarryoverTabs = !tabs.isEmpty
            print("🟡 Carryover tabs: \(tabs.count)")
            
            currentShift = ShiftRecord(
                startedAt: Date(),
                openedBy: bartender,
                openingCash: openingCash,
                metrics: ShiftMetrics()
            )
            closedTabs.removeAll()
            
            // Only reset tabs if there are NO carryover tabs
            if !hasCarryoverTabs {
                nextTabSequence = 1
                tabs.removeAll()
                activeTabID = nil
                ensureAtLeastOneTab()
            }
            // If there ARE carryover tabs, keep them and don't reset nextTabSequence

            flushSave()
        }

    @discardableResult
        func settleShift(closingCash: Decimal?) -> Bool {
            guard var s = currentShift else { return false }
            guard !hasUnsettledTabs else { return false }
            
            s.endedAt = Date()
            s.closedBy = s.openedBy
            s.closingCash = closingCash
            
            let cashSales = s.metrics.byPayment[.cash] ?? 0
            let expectedCash = (s.openingCash ?? 0) + cashSales
            let overShort = (closingCash ?? 0) - expectedCash
            
            let threshold: Decimal = 5
            let shouldFlag = abs(overShort) > threshold
            let flagNote: String? = shouldFlag
            ? "Over/Short of \(overShort.currencyString()) exceeds threshold"
            : nil
            
            let report = ShiftReport(
                bartenderID: s.openedBy?.id,
                bartenderName: s.openedBy?.name ?? "Unknown",
                startedAt: s.startedAt,
                endedAt: s.endedAt!,
                openingCash: s.openingCash,
                closingCash: closingCash,
                tabsCount: s.metrics.tabsCount,
                grossSales: s.metrics.grossSales,
                netSales: s.metrics.netSales,
                taxCollected: s.metrics.taxCollected,
                cashSales: s.metrics.byPayment[.cash] ?? 0,
                cardSales: s.metrics.byPayment[.card] ?? 0,
                otherSales: s.metrics.byPayment[.other] ?? 0,
                expectedCash: expectedCash,
                overShort: overShort,
                tickets: closedTabs,
                flagged: shouldFlag,
                flagNote: flagNote
            )
            
            shiftRecords.insert(s, at: 0)
            shiftReports.insert(report, at: 0)
            lastShiftReport = report
            
            currentShift = nil
            closedTabs.removeAll()
            nextTabSequence = 1
            tabs.removeAll()
            activeTabID = nil

            flushSave()
            autoBackupToICloud()
            return true
        }

        // MARK: - Carry Over & Close All
    // Close all tabs with items (don't carry over)
        func closeAllUnsettledTabs() {
            for tab in unsettledTabs {
                // Switch to this tab and close it with $0 "other" payment
                activeTabID = tab.id
                _ = closeActiveTab(cashTendered: 0, method: .other, disposition: .walkout)
            }
        }
        
        // Settle shift but keep tabs for next shift
        @discardableResult
        func settleShiftWithCarryOver(closingCash: Decimal?) -> Bool {
            guard var s = currentShift else { return false }
            // Don't check for unsettled tabs - we're carrying them over
            
            s.endedAt = Date()
            s.closedBy = s.openedBy
            s.closingCash = closingCash
            
            let cashSales = s.metrics.byPayment[.cash] ?? 0
            let expectedCash = (s.openingCash ?? 0) + cashSales
            let overShort = (closingCash ?? 0) - expectedCash
            
            let threshold: Decimal = 5
            let shouldFlag = abs(overShort) > threshold
            let flagNote: String? = shouldFlag
                ? "Over/Short of \(overShort.currencyString()) exceeds threshold. \(tabs.count) tab(s) carried over."
                : "\(tabs.count) tab(s) carried over to next shift."
            
            let report = ShiftReport(
                bartenderID: s.openedBy?.id,
                bartenderName: s.openedBy?.name ?? "Unknown",
                startedAt: s.startedAt,
                endedAt: s.endedAt!,
                openingCash: s.openingCash,
                closingCash: closingCash,
                tabsCount: s.metrics.tabsCount,
                grossSales: s.metrics.grossSales,
                netSales: s.metrics.netSales,
                taxCollected: s.metrics.taxCollected,
                cashSales: cashSales,
                cardSales: s.metrics.byPayment[.card] ?? 0,
                otherSales: s.metrics.byPayment[.other] ?? 0,
                expectedCash: expectedCash,
                overShort: overShort,
                tickets: closedTabs,
                flagged: shouldFlag,
                flagNote: flagNote
            )
            
            shiftRecords.insert(s, at: 0)
            shiftReports.insert(report, at: 0)
            lastShiftReport = report
            
            // Clear shift but KEEP tabs for carryover
                        currentShift = nil
                        closedTabs.removeAll()
                        
                        // Clean up: Remove any empty tabs before carryover
                        let emptyTabIDs = tabs.filter { $0.value.lines.isEmpty }.map { $0.key }
                        for id in emptyTabIDs {
                            tabs.removeValue(forKey: id)
                        }
                        
                        // If all tabs were empty, reset everything
                        if tabs.isEmpty {
                            nextTabSequence = 1
                            activeTabID = nil
                        }

                        flushSave()
                        autoBackupToICloud()
                        return true
                    }
    // MARK: - Chips by type
    func chipOutstanding(_ type: ChipType) -> Int {
        chipsOutstandingByType[type, default: 0]
    }
    
    func addChipSold(_ type: ChipType, count: Int = 1) {
            guard count > 0 else { return }
            let chipID = UUID(uuidString: "10000000-0000-0000-0000-00000000000\(type == .white ? "1" : type == .gray ? "2" : "3")")!
            let p = Product(
                id: chipID,
                name: "\(type.displayName) Chip Sold",
                category: .misc,
                price: price(for: type)
            )
            for _ in 0..<count { addLine(product: p) }
            chipsOutstandingByType[type, default: 0] += count
            saveState()
        }
        
        func addChipRedeemed(_ type: ChipType, count: Int = 1) {
            guard count > 0 else { return }
            let chipID = UUID(uuidString: "20000000-0000-0000-0000-00000000000\(type == .white ? "1" : type == .gray ? "2" : "3")")!
            let p = Product(
                id: chipID,
                name: "\(type.displayName) Chip Redeemed",
                category: .misc,
                price: (0 as Decimal) - price(for: type)
            )
            for _ in 0..<count { addLine(product: p) }
            let cur = chipsOutstandingByType[type, default: 0]
            chipsOutstandingByType[type] = max(0, cur - count)
            saveState()
        }
    // MARK: - Staff Management
    func addBartender(name: String, pin: String) {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return }
            
            let bartender = Bartender(name: trimmed, pin: pin)
            bartenders.append(bartender)
        }

    func updateBartender(_ bartender: Bartender) {
        guard let index = bartenders.firstIndex(where: { $0.id == bartender.id }) else { return }
        bartenders[index] = bartender
    }
    // Validate bartender PIN
        func validateBartenderPIN(_ bartender: Bartender, pin: String) -> Bool {
            guard let storedPIN = bartender.pin else { return false }
            return storedPIN == pin
        }

        // Change bartender's PIN
        func changeBartenderPIN(bartenderID: UUID, newPIN: String) {
            guard let index = bartenders.firstIndex(where: { $0.id == bartenderID }) else { return }
            bartenders[index].pin = newPIN
        }

    func disableBartender(_ bartender: Bartender) {
        guard let index = bartenders.firstIndex(where: { $0.id == bartender.id }) else { return }
        bartenders[index].isActive = false
    }

    func enableBartender(_ bartender: Bartender) {
        guard let index = bartenders.firstIndex(where: { $0.id == bartender.id }) else { return }
        bartenders[index].isActive = true
    }

    // Update this existing computed property to only show active bartenders
    var activeBartenders: [Bartender] {
        bartenders.filter { $0.isActive }
    }
    
    // MARK: - Staff seed
    func ensureDefaultBartenders() {
        if bartenders.isEmpty {
            bartenders = [
                Bartender(id: UUID(), name: "TEST", pin: "0000"),  // Test bartender with easy PIN
                Bartender(id: UUID(), name: "Alex"),
                Bartender(id: UUID(), name: "Sam"),
                Bartender(id: UUID(), name: "Jordan")
            ]
        }
    }

    // MARK: - Custom Cocktails
    func addCustomCocktail(_ cocktail: CustomCocktail) {
        guard let bartenderID = currentShift?.openedBy?.id else { return }

        if customCocktails[bartenderID] == nil {
            customCocktails[bartenderID] = []
        }
        customCocktails[bartenderID]?.append(cocktail)
        print("✅ Custom cocktail added: \(cocktail.name) for bartender \(bartenderID)")
    }

    func deleteCustomCocktail(_ cocktail: CustomCocktail) {
        guard let bartenderID = currentShift?.openedBy?.id else { return }
        customCocktails[bartenderID]?.removeAll { $0.id == cocktail.id }
    }

    func currentBartenderCocktails() -> [CustomCocktail] {
        guard let bartenderID = currentShift?.openedBy?.id else { return [] }
        return customCocktails[bartenderID]?.filter { $0.isPending } ?? []
    }
    
    // Find a cocktail by ID across all bartenders (for approved cocktails)
    private func findCocktailByID(_ recipeID: UUID) -> CustomCocktail? {
        for cocktails in customCocktails.values {
            if let cocktail = cocktails.first(where: { $0.id == recipeID }) {
                return cocktail
            }
        }
        return nil
    }

    // Get all pending cocktails across all bartenders (for admin)
    func allPendingCocktails() -> [CustomCocktail] {
        customCocktails.values.flatMap { $0 }.filter { $0.isPending }
    }

    // Approve a cocktail - creates a real product
    func approveCocktail(_ cocktail: CustomCocktail, approvedBy: UUID?) {
        // Create a real product from the recipe with recipeID link
        var newProduct = Product(
            name: cocktail.name,
            category: cocktail.category,
            price: cocktail.basePrice
        )
        
        // Link this product to its recipe for inventory deduction
        newProduct.recipeID = cocktail.id
        
        products.append(newProduct)

        // Mark cocktail as approved (keep for inventory tracking)
        if let bartenderID = customCocktails.first(where: { $0.value.contains(where: { $0.id == cocktail.id }) })?.key,
           let index = customCocktails[bartenderID]?.firstIndex(where: { $0.id == cocktail.id }) {
            customCocktails[bartenderID]?[index].isPending = false
            customCocktails[bartenderID]?[index].approvedBy = approvedBy
            customCocktails[bartenderID]?[index].approvedAt = Date()
        }

        print("✅ Cocktail approved: \(cocktail.name) → Product added with recipe link")
    }

    func rejectCocktail(_ cocktail: CustomCocktail) {
        // Find and remove from all bartenders
        for bartenderID in customCocktails.keys {
            customCocktails[bartenderID]?.removeAll { $0.id == cocktail.id }
        }
        print("❌ Cocktail rejected: \(cocktail.name)")
    }

    // Deduct inventory for recipe ingredients with selected variable products
    func deductRecipeInventory(for cocktail: CustomCocktail, quantity: Int, selectedIngredients: [UUID: Product]) {
        for ingredient in cocktail.ingredients {
            let product = ingredient.isVariable ? (selectedIngredients[ingredient.id] ?? ingredient.defaultProduct) : ingredient.defaultProduct
            let totalServings = ingredient.servings * Decimal(quantity)
            deductInventory(for: product, quantity: totalServings)
        }
    }

    // Deduct inventory for custom cocktail ingredients
    private func deductCocktailInventory(for cocktail: CustomCocktail, quantity: Int) {
        for ingredient in cocktail.ingredients {
            deductInventory(for: ingredient.defaultProduct, quantity: ingredient.servings * Decimal(quantity))
        }
    }

    func toggle86d(_ product: Product) {
        guard let index = products.firstIndex(where: { $0.id == product.id }) else { return }
        products[index].is86d.toggle()
    }
    
    // Get effective price for product (HH price if active, otherwise regular)
    func effectivePrice(for product: Product) -> Decimal {
        if happyHourConfig.isActive(),
           let hhPrice = product.happyHourPrice {
            return hhPrice
        }
        return product.price
    }
    
    // Check if happy hour is currently active
    func isHappyHourActive() -> Bool {
        return happyHourConfig.isActive()
    }
    
    // MARK: - Persistence
    struct PersistedState: Codable {
        var products: [Product]
        var managerPIN: String
        var isAdminUnlocked: Bool
        var enabledPaymentMethods: Set<PaymentMethod>
        var defaultPaymentMethod: PaymentMethod
        var chipValue: Decimal?
        var chipsOutstanding: Int?
        var chipsOutstandingByType: [ChipType: Int]
        var chipPriceOverrides: [ChipType: Decimal]?
        var bartenders: [Bartender]
        var allClosedTabs: [CloseResult]
        var shiftReports: [ShiftReport]
        var productOrderByBartender: [UUID: [String: [UUID]]]
        var defaultProductOrdering: [String: [UUID]]
        var customCocktails: [UUID: [CustomCocktail]]
        var printerSettings: ReceiptSettings?
        var happyHourConfig: HappyHourConfig?
        var auditLog: [AuditLogEntry]?
        var voidLog: [VoidRecord]?
        var colorScheme: String?
        var autoLockTimeout: Int?
        var pricingRules: PricingRules?
        var schemaVersion: Int?   // Added schemaVersion property
        var tabs: [UUID: TabTicket]?
        var activeTabID: UUID?
        var nextTabSequence: Int?
        var currentShift: ShiftRecord?
        var closedTabs: [CloseResult]?
        var shiftRecords: [ShiftRecord]?
        var taxRate: Decimal?
        var businessDayStartHour: Int?
    }
    
    private var stateURL: URL { Persistence.fileURL("state.json") }
    private var historyURL: URL { Persistence.fileURL("history.jsonl") }
    
    func saveState() {
        pendingSave = true
        saveCancellable?.cancel()
        saveCancellable = Just(())
            .delay(for: .milliseconds(500), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.flushSave()
            }
    }

    // MARK: - Side files (big logs kept out of state.json)
    private static let sideFileNames = ["shiftReports.json", "shiftRecords.json", "auditLog.json", "voidLog.json"]

    private func saveSideFile<T: Encodable>(_ value: T, _ name: String) {
        guard sideFileWritesEnabled, !persistenceBlocked else { return }
        let url = Persistence.fileURL(name)
        saveQueue.async {
            do { try Persistence.saveJSON(value, to: url) }
            catch { print("⚠️ \(name) save error:", error) }
        }
    }

    private func saveAllSideFiles() {
        saveSideFile(shiftReports, "shiftReports.json")
        saveSideFile(shiftRecords, "shiftRecords.json")
        saveSideFile(auditLog, "auditLog.json")
        saveSideFile(voidLog, "voidLog.json")
    }

    /// nil if the file doesn't exist. If it exists but can't be read, saving is paused.
    private func loadSideFile<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        let url = Persistence.fileURL(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try Persistence.loadJSON(from: url, as: T.self)
        } catch {
            print("⚠️ \(name) load error:", error)
            persistenceBlocked = true
            storageLoadError = "\(name) could not be read, so saving is paused and nothing was overwritten. Restore a backup in Admin → Backups before using the register."
            return nil
        }
    }

    /// Rewrites history.jsonl from allClosedTabs (oldest first).
    /// Refuses when the file had unreadable lines, unless `force` (backup restore) —
    /// in that case `fallbackAppend` (the new record) is appended so it is still saved.
    func rewriteHistoryFile(force: Bool = false, fallbackAppend: CloseResult? = nil) {
        guard force || !historyHasUnreadableLines else {
            print("⚠️ history.jsonl rewrite skipped: file has unreadable lines")
            if let record = fallbackAppend {
                saveQueue.async { [historyURL] in
                    try? Persistence.appendJSONL(record, to: historyURL)
                }
            }
            return
        }
        saveQueue.async { [historyURL, allClosedTabs] in
            let tmp = historyURL.appendingPathExtension("tmp")
            try? FileManager.default.removeItem(at: tmp)
            for r in allClosedTabs.reversed() {
                try? Persistence.appendJSONL(r, to: tmp)
            }
            try? FileManager.default.removeItem(at: historyURL)
            try? FileManager.default.moveItem(at: tmp, to: historyURL)
        }
    }

    func flushSave() {
        guard pendingSave, !persistenceBlocked else { return }
        pendingSave = false
        let snapshot = PersistedState(
            products: products,
            managerPIN: managerPIN,
            isAdminUnlocked: false,
            enabledPaymentMethods: enabledPaymentMethods,
            defaultPaymentMethod: defaultPaymentMethod,
            chipValue: chipValue,
            chipsOutstanding: chipsOutstanding,
            chipsOutstandingByType: chipsOutstandingByType,
            chipPriceOverrides: chipPriceOverrides,
            bartenders: bartenders,
            allClosedTabs: [],
            shiftReports: [],                // → shiftReports.json
            productOrderByBartender: productOrderByBartender,
            defaultProductOrdering: defaultProductOrdering,
            customCocktails: customCocktails,
            printerSettings: printerSettings,
            happyHourConfig: happyHourConfig,
            auditLog: nil,                   // → auditLog.json
            voidLog: nil,                    // → voidLog.json
            colorScheme: colorScheme,
            autoLockTimeout: autoLockTimeout,
            pricingRules: pricingRules,
            schemaVersion: 3,
            tabs: tabs,
            activeTabID: activeTabID,
            nextTabSequence: nextTabSequence,
            currentShift: currentShift,
            closedTabs: closedTabs,
            shiftRecords: nil,               // → shiftRecords.json
            taxRate: taxRate,
            businessDayStartHour: businessDayStartHour
        )
        saveQueue.async { [stateURL] in
            do {
                try Persistence.saveJSON(snapshot, to: stateURL)
            } catch {
                print("⚠️ saveState error:", error)
            }
        }
    }
    
    func applyState(_ s: PersistedState) {
        managerPIN = s.managerPIN
        isAdminUnlocked = false
        enabledPaymentMethods = s.enabledPaymentMethods
        defaultPaymentMethod = s.defaultPaymentMethod

        if let legacyValue = s.chipValue { chipValue = legacyValue }
        if let legacyOutstanding = s.chipsOutstanding { chipsOutstanding = legacyOutstanding }

        chipsOutstandingByType = s.chipsOutstandingByType
        chipPriceOverrides = s.chipPriceOverrides ?? [.white: 3, .gray: 4, .black: 5]

        bartenders = s.bartenders
        allClosedTabs = s.allClosedTabs
        shiftReports = s.shiftReports
        products = s.products

        productOrderByBartender = s.productOrderByBartender
        defaultProductOrdering = s.defaultProductOrdering
        customCocktails = s.customCocktails
        printerSettings = s.printerSettings ?? ReceiptSettings()
        happyHourConfig = s.happyHourConfig ?? HappyHourConfig()
        auditLog = s.auditLog ?? []
        voidLog = s.voidLog ?? []
        colorScheme = s.colorScheme ?? "system"
        autoLockTimeout = s.autoLockTimeout ?? 5
        taxRate = s.taxRate ?? 0.08
        businessDayStartHour = s.businessDayStartHour ?? 5
        pricingRules = s.pricingRules ?? PricingRules()

        tabs = s.tabs ?? [:]
        activeTabID = s.activeTabID
        nextTabSequence = s.nextTabSequence ?? 1
        currentShift = s.currentShift
        closedTabs = s.closedTabs ?? []
        shiftRecords = s.shiftRecords ?? []
        if let activeID = activeTabID, tabs[activeID] == nil {
            activeTabID = nil
        }

        print("✅ State applied successfully")
    }
    
    func loadState() {
        if FileManager.default.fileExists(atPath: stateURL.path) {
            do {
                let s = try Persistence.loadJSON(from: stateURL, as: PersistedState.self)
                applyState(s)
                print("✅ State loaded from disk")
            } catch {
                // Saved data exists but can't be read. Do NOT fall back to an empty
                // catalog and save over it — pause saving and keep a copy instead.
                print("⚠️ loadState error:", error)
                persistenceBlocked = true
                let copyName = "state.unreadable-\(Int(Date().timeIntervalSince1970)).json"
                try? FileManager.default.copyItem(at: stateURL, to: Persistence.fileURL(copyName))
                storageLoadError = "Saved data could not be read, so saving is paused and nothing was overwritten. A copy was kept as \(copyName). Restore a backup in Admin → Backups before using the register."
            }
        }

        // Sales history is its own file — load it whether or not state.json loaded.
        let history = Persistence.loadJSONLCounting(from: historyURL, as: CloseResult.self)
        historyHasUnreadableLines = history.unreadable > 0
        if history.unreadable > 0 {
            print("⚠️ history.jsonl: \(history.unreadable) unreadable line(s); file will not be rewritten")
        }
        if !history.items.isEmpty {
            allClosedTabs = Array(history.items.reversed())
        } else if !allClosedTabs.isEmpty && !persistenceBlocked {
            // Legacy: history only existed inside state.json — move it to history.jsonl.
            rewriteHistoryFile()
        }

        // Big logs live in their own files. On the first launch after this update they
        // don't exist yet, so the values just loaded from state.json are written out.
        guard !persistenceBlocked else { return }
        let firstRunAfterUpdate = Self.sideFileNames.allSatisfy {
            !FileManager.default.fileExists(atPath: Persistence.fileURL($0).path)
        }
        if let v = loadSideFile("shiftReports.json", as: [ShiftReport].self) { shiftReports = v }
        if let v = loadSideFile("shiftRecords.json", as: [ShiftRecord].self) { shiftRecords = v }
        if let v = loadSideFile("auditLog.json", as: [AuditLogEntry].self) { auditLog = v }
        if let v = loadSideFile("voidLog.json", as: [VoidRecord].self) { voidLog = v }
        guard !persistenceBlocked else { return }
        sideFileWritesEnabled = true
        if firstRunAfterUpdate { saveAllSideFiles() }
    }
    
    @discardableResult
    func exportBackup() -> URL? {
        let snap = PersistedState(
            products: products,
            managerPIN: managerPIN,
            isAdminUnlocked: false,
            enabledPaymentMethods: enabledPaymentMethods,
            defaultPaymentMethod: defaultPaymentMethod,
            chipValue: chipValue,
            chipsOutstanding: chipsOutstanding,
            chipsOutstandingByType: chipsOutstandingByType,
            chipPriceOverrides: chipPriceOverrides,
            bartenders: bartenders,
            allClosedTabs: allClosedTabs,
            shiftReports: shiftReports,
            productOrderByBartender: productOrderByBartender,
            defaultProductOrdering: defaultProductOrdering,
            customCocktails: customCocktails,
            printerSettings: printerSettings,
            happyHourConfig: happyHourConfig,
            auditLog: auditLog,
            voidLog: voidLog,
            colorScheme: colorScheme,
            autoLockTimeout: autoLockTimeout,
            pricingRules: pricingRules,
            schemaVersion: 3,
            tabs: tabs,
            activeTabID: activeTabID,
            nextTabSequence: nextTabSequence,
            currentShift: currentShift,
            closedTabs: closedTabs,
            shiftRecords: shiftRecords,
            taxRate: taxRate,
            businessDayStartHour: businessDayStartHour
        )
        let url = Persistence.fileURL("backup-latest.json")
        do {
            try Persistence.saveJSON(snap, to: url)
            // Remove old timestamped copies that piled up in the app's private folder.
            let dir = url.deletingLastPathComponent()
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.lastPathComponent.hasPrefix("backup-")
                && file.lastPathComponent != "backup-latest.json" {
                try? FileManager.default.removeItem(at: file)
            }
            return url
        } catch {
            print("⚠️ exportBackup error:", error)
            return nil
        }
    }

    // MARK: - Automatic backup (runs at every shift close)
    @Published var lastAutoBackupError: String? = nil

    var lastAutoBackupAt: Date? {
        UserDefaults.standard.object(forKey: "lastAutoBackupAt") as? Date
    }

    /// Copies a full backup to iCloud Drive → BarPOS Reports → Auto Backups. Keeps the newest 90.
    @discardableResult
    func autoBackupToICloud() -> Bool {
        guard let iCloudFolder = FileManagerHelper.iCloudDocumentsURL else {
            lastAutoBackupError = "iCloud is not available on this iPad, so the automatic backup did not run."
            return false
        }
        guard let localCopy = exportBackup() else {
            lastAutoBackupError = "The automatic backup file could not be created."
            return false
        }
        let folder = iCloudFolder.appendingPathComponent("Auto Backups", isDirectory: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmm"
        let destination = folder.appendingPathComponent("backup_\(formatter.string(from: Date())).json")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: localCopy, to: destination)
        } catch {
            lastAutoBackupError = "Automatic backup failed: \(error.localizedDescription)"
            return false
        }
        lastAutoBackupError = nil
        UserDefaults.standard.set(Date(), forKey: "lastAutoBackupAt")

        let existing = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let autoBackups = existing
            .filter { $0.lastPathComponent.hasPrefix("backup_") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in autoBackups.dropFirst(90) {
            try? FileManager.default.removeItem(at: old)
        }
        return true
    }

    @discardableResult
    func checkAndApplyCloudProductImport() async -> String? {
        guard let url = FileManagerHelper.pendingImportURL,
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            try FileManager.default.startDownloadingUbiquitousItem(at: url)
        } catch { }
        let csvData: String? = await Task.detached(priority: .utility) {
            for _ in 0..<10 {
                if let contents = try? String(contentsOf: url, encoding: .utf8) {
                    return contents
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
            return nil
        }.value
        guard let csvData else { return nil }
        // Preview only — nothing is applied until Admin reviews it.
        let (preview, result) = CSVImporter.importProducts(from: csvData, existingProducts: products)
        let changes = CSVImporter.describeChanges(from: products, to: preview)
        pendingProductImport = PendingProductImport(csvData: csvData, result: result, changes: changes)
        return "products_import.csv is ready to review: \(changes.count) change(s), \(result.errors.count) problem(s). Review it in Admin → Backups."
    }

    /// Applies the waiting import against the CURRENT catalog (so sales since the preview aren't undone).
    func applyPendingProductImport() {
        guard let pending = pendingProductImport else { return }
        let (updated, _) = CSVImporter.importProducts(from: pending.csvData, existingProducts: products)
        products = updated
        flushSave()
        FileManagerHelper.markImportProcessed()
        pendingProductImport = nil
    }

    /// Renames the file to products_import.processed.csv without applying it.
    func discardPendingProductImport() {
        FileManagerHelper.markImportProcessed()
        pendingProductImport = nil
    }

    @discardableResult
    func checkAndApplyCloudBartenderImport() async -> String? {
        guard let url = FileManagerHelper.pendingBartenderImportURL,
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            try FileManager.default.startDownloadingUbiquitousItem(at: url)
        } catch { }
        let csvData: String? = await Task.detached(priority: .utility) {
            for _ in 0..<10 {
                if let contents = try? String(contentsOf: url, encoding: .utf8) {
                    return contents
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
            return nil
        }.value
        guard let csvData else { return nil }
        let updated = CSVImporter.importBartenders(from: csvData, existingBartenders: bartenders)
        bartenders = updated
        flushSave()
        FileManagerHelper.markBartenderImportProcessed()
        return "Bartender roster updated from iCloud (\(updated.count) total)."
    }

    @discardableResult
    func importBackup(from url: URL) -> Bool {
        do {
            let s = try Persistence.loadJSON(from: url, as: PersistedState.self)
            let historyBeforeRestore = allClosedTabs
            applyState(s)
            // Keep any sales on this iPad that are newer than the backup.
            let idsInBackup = Set(allClosedTabs.map(\.id))
            let notInBackup = historyBeforeRestore.filter { !idsInBackup.contains($0.id) }
            allClosedTabs = (allClosedTabs + notInBackup).sorted { $0.closedAt > $1.closedAt }
            // A successful restore replaces the unreadable data, so saving can resume.
            persistenceBlocked = false
            storageLoadError = nil
            historyHasUnreadableLines = false
            sideFileWritesEnabled = true
            rewriteHistoryFile(force: true)
            saveAllSideFiles()
            saveState()
            return true
        } catch {
            print("⚠️ importBackup error:", error)
            return false
        }
    }
    
    var reportBartenders: [String] {
        Array(Set(shiftReports.map { $0.bartenderName })).sorted()
    }
}
