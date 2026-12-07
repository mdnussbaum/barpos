//
//  AdminProductsView.swift
//  BarPOSv2
//

import SwiftUI
import UniformTypeIdentifiers

struct AdminProductsView: View {
    @EnvironmentObject var vm: InventoryVM

    // Filters / UI state
    @State private var query: String = ""
    @State private var category: ProductCategory? = nil
    @State private var sort: Sort = .order
    @State private var editMode: EditMode = .inactive

    // Sheet state
    @State private var showingEditor = false
    @State private var draft: Product = Product(name: "", category: .misc, price: 0)
    @State private var isNew = true
    @State private var showingDefaultOrderSheet = false
    @State private var showingBartenderOrdersSheet = false
    
    // CSV Import state
    @State private var showingImportSheet = false
    @State private var showingImportPicker = false
    @State private var importResult: CSVImporter.ImportResult?

    @State private var caseSizeString: String = ""
    
    var body: some View {
        List {
            // Filters
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    TextField("Search products", text: $query)
                        .textInputAutocapitalization(.words)
                        .disableAutocorrection(true)
                }
                .padding(8)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        FilterPill(title: "All", isSelected: category == nil) { category = nil }
                        ForEach(ProductCategory.allCases) { c in
                            FilterPill(title: c.displayName, isSelected: category == c) { category = c }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Picker("Sort", selection: $sort) {
                    ForEach(Sort.allCases, id: \.self) { s in
                        Text(s.label).tag(s)
                    }
                }
                .pickerStyle(.segmented)
            }

            // Product list
            Section {
                if filteredProducts.isEmpty {
                    ContentUnavailableView("No products", systemImage: "shippingbox", description: Text("Add your first item with the + button."))
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(filteredProducts) { p in
                        HStack(spacing: 8) {
                            Button { beginEdit(existing: p) } label: {
                                ProductRow(product: p)
                            }
                            .buttonStyle(.plain)
                            
                            // Quick action buttons
                            HStack(spacing: 4) {
                                Button {
                                    var updated = p
                                    updated.is86d.toggle()
                                    vm.updateProduct(updated)
                                } label: {
                                    Image(systemName: p.is86d ? "checkmark.circle.fill" : "xmark.circle")
                                        .foregroundStyle(p.is86d ? .green : .orange)
                                        .font(.title3)
                                }
                                .buttonStyle(.plain)
                                
                                Button { beginEdit(existing: p) } label: {
                                    Image(systemName: "pencil.circle.fill")
                                        .foregroundStyle(.blue)
                                        .font(.title3)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) { vm.deleteProducts([p.id]) } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            Button { vm.duplicateProduct(p) } label: {
                                Label("Duplicate", systemImage: "plus.square.on.square")
                            }
                            .tint(.blue)
                        }
                    }
                    .onMove { from, to in
                        guard sort == .order else { return }
                        reorderVisible(fromOffsets: from, toOffset: to)
                    }
                }
            }
        }
        .environment(\.editMode, $editMode)
        .navigationTitle("Products")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if sort == .order {
                    EditButton()
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { beginNew() } label: {
                        Label("Add Product", systemImage: "plus")
                    }
                    
                    Divider()
                    
                    Button { downloadTemplateCSV() } label: {
                                            Label("Download CSV Template", systemImage: "arrow.down.doc")
                                        }
                                        
                                        Button { exportCurrentProducts() } label: {
                                            Label("Export Current Products", systemImage: "square.and.arrow.up")
                                        }
                                        
                                        Button { showingImportPicker = true } label: {
                                            Label("Import CSV", systemImage: "square.and.arrow.down")
                                        }
                    
                    Divider()
                    
                    Button { showingDefaultOrderSheet = true } label: {
                        Label("Edit Default Order", systemImage: "arrow.up.arrow.down")
                    }
                    
                    Button { showingBartenderOrdersSheet = true } label: {
                        Label("Manage Bartender Orders", systemImage: "person.2")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            NavigationStack {
                ProductEditSheet(draft: $draft, pricingRules: vm.pricingRules) { result in
                    switch result {
                    case .save(let product):
                        if isNew { vm.addProduct(product) } else { vm.updateProduct(product) }
                    case .delete(let id):
                        vm.deleteProducts([id])
                    case .cancel: break
                    }
                    showingEditor = false
                }
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $showingDefaultOrderSheet) {
            NavigationStack {
                DefaultOrderSheet()
                    .environmentObject(vm)
            }
        }
        .sheet(isPresented: $showingBartenderOrdersSheet) {
            NavigationStack {
                BartenderOrdersSheet()
                    .environmentObject(vm)
            }
        }
        .fileImporter(isPresented: $showingImportPicker, allowedContentTypes: [.commaSeparatedText, .text]) { result in
            switch result {
            case .success(let url):
                importCSV(from: url)
            case .failure(let error):
                print("File picker error: \(error)")
            }
        }
        .alert("Import Complete", isPresented: $showingImportSheet) {
            Button("OK") {
                importResult = nil
            }
        } message: {
            if let result = importResult {
                Text("Created: \(result.created)\nUpdated: \(result.updated)\nSkipped: \(result.skipped)\n\(result.errors.isEmpty ? "" : "\nErrors:\n" + result.errors.joined(separator: "\n"))")
            }
        }
    }

    private var filteredProducts: [Product] {
        var items = vm.products
        if let c = category { items = items.filter { $0.category == c } }
        if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            let q = query.lowercased()
            items = items.filter { $0.name.lowercased().contains(q) }
        }
        switch sort {
        case .order:     return items.sorted { $0.displayOrder < $1.displayOrder }
        case .nameAZ:    return items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .nameZA:    return items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedDescending }
        case .priceLow:  return items.sorted { $0.price < $1.price }
        case .priceHigh: return items.sorted { $0.price > $1.price }
        }
    }

    private func beginNew() {
        draft = Product(name: "", category: category ?? .misc, price: 0)
        // Set smart defaults for new products
        draft.canBeIngredient = [.liquor, .shots, .wine, .na].contains(draft.category)
        isNew = true
        showingEditor = true
    }
    
    private func beginEdit(existing: Product) {
        draft = existing
        isNew = false
        showingEditor = true
    }

    private func reorderVisible(fromOffsets: IndexSet, toOffset: Int) {
        var ids = filteredProducts.map { $0.id }
        ids.move(fromOffsets: fromOffsets, toOffset: toOffset)
        for (idx, id) in ids.enumerated() {
            if let i = vm.products.firstIndex(where: { $0.id == id }) {
                vm.products[i].displayOrder = idx
            }
        }
    }
    
    private func downloadTemplateCSV() {
        let csv = CSVImporter.generateTemplateCSV()
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("ProductImportTemplate.csv")
        
        do {
            try csv.write(to: tempURL, atomically: true, encoding: .utf8)
            
            // Save to Files app / Share
            let activityVC = UIActivityViewController(
                activityItems: [tempURL],
                applicationActivities: nil
            )
            
            if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
               let window = windowScene.windows.first,
               let rootVC = window.rootViewController {
                activityVC.popoverPresentationController?.sourceView = window
                activityVC.popoverPresentationController?.sourceRect = CGRect(
                    x: window.bounds.midX,
                    y: window.bounds.midY,
                    width: 0,
                    height: 0
                )
                activityVC.popoverPresentationController?.permittedArrowDirections = []
                rootVC.present(activityVC, animated: true)
            }
        } catch {
            print("Error creating template: \(error)")
        }
    }
    
    private func importCSV(from url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        do {
            let csvData = try String(contentsOf: url, encoding: .utf8)
            let (newProducts, result) = CSVImporter.importProducts(from: csvData, existingProducts: vm.products)
            vm.products = newProducts
            importResult = result
            showingImportSheet = true
        } catch {
            print("Error reading CSV: \(error)")
        }
    }
    private func exportCurrentProducts() {
            let csv = CSVImporter.exportProductsToCSV(products: vm.products)
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let dateString = dateFormatter.string(from: Date())
            let filename = "Products_Export_\(dateString).csv"
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            
            do {
                try csv.write(to: tempURL, atomically: true, encoding: .utf8)
                
                // Save to Files app / Share
                let activityVC = UIActivityViewController(
                    activityItems: [tempURL],
                    applicationActivities: nil
                )
                
                if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                   let window = windowScene.windows.first,
                   let rootVC = window.rootViewController {
                    activityVC.popoverPresentationController?.sourceView = window
                    activityVC.popoverPresentationController?.sourceRect = CGRect(
                        x: window.bounds.midX,
                        y: window.bounds.midY,
                        width: 0,
                        height: 0
                    )
                    activityVC.popoverPresentationController?.permittedArrowDirections = []
                    rootVC.present(activityVC, animated: true)
                }
            } catch {
                print("Error exporting products: \(error)")
            }
        }
    
    // MARK: - Sort mode
    enum Sort: CaseIterable {
        case order, nameAZ, nameZA, priceLow, priceHigh
        var label: String {
            switch self {
            case .order:     return "Order"
            case .nameAZ:    return "A–Z"
            case .nameZA:    return "Z–A"
            case .priceLow:  return "$ Low"
            case .priceHigh: return "$ High"
            }
        }
    }
}

// MARK: - Edit Sheet
struct ProductEditSheet: View {
    @Binding var draft: Product
    var pricingRules: PricingRules = PricingRules()
    var onComplete: (Result) -> Void

    @State private var name: String = ""
    @State private var priceString: String = ""
    @State private var happyHourPriceString: String = ""
    @State private var costString: String = ""
    @State private var stockString: String = ""
    @State private var parString: String = ""
    @State private var servingSizeString: String = ""
    @State private var supplier: String = ""
    @State private var supplierSKU: String = ""
    @State private var caseSizeString: String = ""
    @State private var casesString: String = ""
    @State private var extraBottlesString: String = ""
    
    // Keg size state
    @State private var selectedKegSize: KegSize = .halfBarrel

    // Size variants state
    @State private var hasVariants: Bool = false
    @State private var variants: [SizeVariant] = []
    @State private var showingAddVariant = false
    @State private var editingVariant: SizeVariant? = nil

    var body: some View {
        Form {
            // MARK: - Basics
            Section("Basics") {
                TextField("Name", text: $name)
                    .textInputAutocapitalization(.words)
                
                Picker("Category", selection: $draft.category) {
                    ForEach(ProductCategory.allCases) { c in
                        Text(c.displayName).tag(c)
                    }
                }
                
                Toggle("Hide from register", isOn: $draft.isHidden)
                Toggle("86'd (Out of Stock)", isOn: $draft.is86d)

                Toggle("Can Be Ingredient", isOn: $draft.canBeIngredient)

                Text("Enable this if the product can be used as a cocktail ingredient (liquor, mixers, etc.)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // MARK: - Pricing
            Section("Pricing") {
                HStack {
                    Text("Sell Price")
                    Spacer()
                    NumberPadField("0.00", text: $priceString)
                        .multilineTextAlignment(.trailing)
                }
                
                HStack {
                    Text("Happy Hour Price")
                    Spacer()
                    NumberPadField("Optional", text: $happyHourPriceString)
                        .multilineTextAlignment(.trailing)
                }
                .foregroundStyle(happyHourPriceString.isEmpty ? .secondary : .primary)
                
                HStack {
                    Text("Cost")
                    Spacer()
                    NumberPadField("0.00", text: $costString)
                        .multilineTextAlignment(.trailing)
                }

                if draft.unit == .keg {
                    Text("Cost entered as cost per keg — divided by keg size and serving size to calculate cost per pint.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let margin = draft.profitMargin {
                    HStack {
                        Text("Profit Margin")
                        Spacer()
                        Text("\(Int((margin as NSDecimalNumber).doubleValue.rounded()))%")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            // MARK: - Pricing Analysis
            if let suggested = draft.suggestedPrice(using: pricingRules) {
                Section("Pricing Analysis") {
                    HStack {
                        Text("Suggested Price")
                        Spacer()
                        Text(suggested.currencyString())
                            .foregroundStyle(.blue)
                    }
                    
                    if let variance = draft.priceVariance(using: pricingRules) {
                        HStack {
                            Text("Price Difference")
                            Spacer()
                            Text(variance.currencyString())
                                .foregroundStyle(variance >= 0 ? .green : .red)
                        }
                    }
                    
                    if let variancePercent = draft.priceVariancePercent(using: pricingRules) {
                        HStack {
                            Text("vs. Suggested")
                            Spacer()
                            Text("\(Int((variancePercent as NSDecimalNumber).doubleValue.rounded()))%")
                                .foregroundStyle(abs((variancePercent as NSDecimalNumber).doubleValue) < 10 ? .green : .orange)
                        }
                    }
                    
                    if let margin = draft.profitMargin {
                        HStack {
                            Text("Actual Margin")
                            Spacer()
                            Text("\(Int((margin as NSDecimalNumber).doubleValue.rounded()))%")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            
            // MARK: - Inventory
            Section("Inventory") {
                Picker("Stock Unit", selection: $draft.unit) {
                    ForEach(UnitOfMeasure.allCases) { unit in
                        Text(unit.displayName).tag(unit)
                    }
                }
                // Liquor bottle size helper
                if draft.category == .liquor {
                    Picker("Bottle Size", selection: Binding(
                        get: {
                            // Try to match current servingSize to a standard bottle
                            if let size = draft.servingSize {
                                let sizeDouble = (size as NSDecimalNumber).doubleValue
                                if abs(sizeDouble - 25.36) < 0.1 { return BottleSize.fifth }
                                if abs(sizeDouble - 33.81) < 0.1 { return BottleSize.liter }
                                if abs(sizeDouble - 59.17) < 0.1 { return BottleSize.handle }
                            }
                            return BottleSize.liter // default
                        },
                        set: { (newSize: BottleSize) in
                            // When changed, update the unit to match the bottle size and servingSize to oz equivalent
                            switch newSize {
                            case .fifth:  draft.unit = .fifth
                            case .liter:  draft.unit = .liter
                            case .handle: draft.unit = .bottle  // No dedicated handle unit; keep as bottle
                            }
                            draft.servingSize = newSize.ozEquivalent
                            draft.servingUnit = .oz
                        }
                    )) {
                        ForEach(BottleSize.allCases) { size in
                            Text(size.displayName).tag(size)
                        }
                    }
                    
                    Text("Automatically sets stock unit to match bottle size and converts to oz for serving calculations")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                // Keg size picker
                if draft.unit == .keg {
                    Picker("Keg Size", selection: $selectedKegSize) {
                        ForEach(KegSize.allCases) { size in
                            Text(size.displayName).tag(size)
                        }
                    }
                    .onChange(of: selectedKegSize) { _, newSize in
                        draft.kegSizeOz = newSize.totalOz
                        // Set serving unit to oz so costPerServing conversion works
                        draft.servingUnit = .oz
                    }

                    Text("Sets the total oz in this keg for suggested price and cost-per-serving calculations")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("Case Size")
                    Spacer()
                    NumberPadField("24", text: $caseSizeString, allowsDecimal: false)
                        .multilineTextAlignment(.trailing)
                        .onChange(of: caseSizeString) { _, _ in
                            updateStockFromCases()
                        }
                    Text("bottles/case")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                }
                
                // If case size is set, show cases + bottles entry
                if let caseSize = Int(caseSizeString), caseSize > 0 {
                    HStack {
                        Text("Cases")
                        Spacer()
                        NumberPadField("0", text: $casesString, allowsDecimal: false)
                            .multilineTextAlignment(.trailing)
                            .onChange(of: casesString) { _, _ in
                                updateStockFromCases()
                            }
                        Text("cases")
                            .foregroundStyle(.secondary)
                    }
                    
                    HStack {
                        Text("Extra Bottles")
                        Spacer()
                        NumberPadField("0", text: $extraBottlesString, allowsDecimal: false)
                            .multilineTextAlignment(.trailing)
                            .onChange(of: extraBottlesString) { _, _ in
                                updateStockFromCases()
                            }
                        Text("bottles")
                            .foregroundStyle(.secondary)
                    }
                    
                    // Show calculated total
                    HStack {
                        Text("Total Stock")
                        Spacer()
                        Text(stockString + " bottles")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    // No case size - show normal stock entry
                    HStack {
                        Text("Current Stock")
                        Spacer()
                        NumberPadField("0", text: $stockString)
                            .multilineTextAlignment(.trailing)
                        Text(draft.unit.displayName)
                            .foregroundStyle(.secondary)
                    }
                }
                
                HStack {
                    Text("Par Level")
                    Spacer()
                    NumberPadField("0", text: $parString)
                        .multilineTextAlignment(.trailing)
                    Text(draft.unit.displayName)
                        .foregroundStyle(.secondary)
                }
            }
            
            // MARK: - Serving Size
            Section("Serving Size") {
                Picker("Serving Unit", selection: $draft.servingUnit) {
                    Text("Same as stock").tag(nil as UnitOfMeasure?)
                    ForEach(UnitOfMeasure.allCases) { unit in
                        Text(unit.displayName).tag(unit as UnitOfMeasure?)
                    }
                }

                Text("What individual items are called (e.g., 'bottle' when stocking in cases)")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Text("Serving Size")
                    Spacer()
                    NumberPadField("0", text: $servingSizeString)
                        .multilineTextAlignment(.trailing)
                    Text((draft.servingUnit ?? draft.unit).displayName)
                        .foregroundStyle(.secondary)
                }
                
                if let costPerServing = draft.costPerServing {
                    HStack {
                        Text("Cost per Serving")
                        Spacer()
                        Text(costPerServing.currencyString())
                            .foregroundStyle(.secondary)
                    }
                }
                
                if let servingsPerUnit = draft.servingsPerUnit {
                    HStack {
                        Text("Servings per \(draft.unit.displayName)")
                        Spacer()
                        Text("\(servingsPerUnit.plainString())")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // MARK: - Product Type
            Section("Product Type") {
                Picker("Tier", selection: $draft.tier) {
                    ForEach(ProductTier.allCases) { tier in
                        Text(tier.displayName).tag(tier)
                    }
                }

                Toggle("Gun/BIB Item", isOn: $draft.isGunItem)

                if draft.isGunItem {
                    Text("Gun items are tracked by estimated servings per drink (e.g., 1 serving sour mix per cocktail)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            // MARK: - Size Variants
            Section("Size Variants") {
                if draft.unit == .keg {
                    // Keg products always have size variants (Short/Tall pours)
                    Text("Keg products always use size variants. Edit the pour sizes and prices below.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Toggle("Enable Size Variants", isOn: $hasVariants)
                        .onChange(of: hasVariants) { _, newValue in
                            if !newValue {
                                variants.removeAll()
                            }
                        }
                    
                    Text("Allow customers to choose different sizes (e.g., Short vs Tall for draft beer)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                if hasVariants {
                    if variants.isEmpty {
                        Text("No variants added yet")
                            .foregroundStyle(.secondary)
                            .italic()
                    } else {
                        ForEach(variants) { variant in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(variant.name)
                                        .font(.headline)
                                    Text("\(variant.sizeOz.plainString()) oz • \(variant.price.currencyString())\(variant.happyHourPrice.map { " • HH \($0.currencyString())" } ?? "")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                
                                Spacer()
                                
                                if variant.isDefault {
                                    Image(systemName: "star.fill")
                                        .foregroundStyle(.yellow)
                                        .font(.caption)
                                }
                                
                                Button {
                                    editingVariant = variant
                                } label: {
                                    Image(systemName: "pencil.circle.fill")
                                        .foregroundStyle(.blue)
                                }
                                .buttonStyle(.plain)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    variants.removeAll { $0.id == variant.id }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    
                    Button {
                        showingAddVariant = true
                    } label: {
                        Label("Add Size Variant", systemImage: "plus.circle.fill")
                    }
                }
            }

            // MARK: - Supplier
            Section("Supplier") {
                TextField("Supplier Name", text: $supplier)
                    .textInputAutocapitalization(.words)
                
                TextField("Supplier SKU/Code", text: $supplierSKU)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(name.isEmpty ? "New Product" : name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cancel") { onComplete(.cancel) }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") {
                    saveProduct()
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty ||
                         Decimal(string: priceString.replacingOccurrences(of: ",", with: ".")) == nil)
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Spacer()
                Button(role: .destructive) {
                    onComplete(.delete(draft.id))
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
        .onAppear {
            loadValues()
        }
        .sheet(isPresented: $showingAddVariant) {
            AddSizeVariantSheet { newVariant in
                variants.append(newVariant)
                showingAddVariant = false
            }
        }
        .sheet(item: $editingVariant) { variant in
            EditSizeVariantSheet(variant: variant) { updatedVariant in
                if let index = variants.firstIndex(where: { $0.id == variant.id }) {
                    variants[index] = updatedVariant
                }
                editingVariant = nil
            }
        }
    }
    
    private func loadValues() {
        name = draft.name
        priceString = draft.price.currencyEditingString()
        happyHourPriceString = draft.happyHourPrice?.currencyEditingString() ?? ""
        costString = draft.cost?.currencyEditingString() ?? ""
        // Load par level - convert back to cases if applicable
        if let par = draft.parLevel, draft.unit == .case_, let caseSize = draft.caseSize, caseSize > 0 {
            let parInCases = (par as NSDecimalNumber).intValue / caseSize
            parString = "\(parInCases)"
        } else {
            parString = draft.parLevel?.plainString() ?? ""
        }
        servingSizeString = draft.servingSize?.plainString() ?? ""
        supplier = draft.supplier ?? ""
        supplierSKU = draft.supplierSKU ?? ""
        caseSizeString = draft.caseSize.map { "\($0)" } ?? ""
        
        // Load keg size from saved kegSizeOz, or auto-set from caseSize
        if draft.unit == .keg {
            print("🍺 [loadValues] keg product '\(draft.name)' — kegSizeOz=\(draft.kegSizeOz.map { "\($0)" } ?? "nil"), sizeVariants=\(draft.sizeVariants.map { "\($0.count) variants: \($0.map { "\($0.name) \($0.sizeOz)oz $\($0.price)" }.joined(separator: ", "))" } ?? "nil")")
            if let oz = draft.kegSizeOz {
                selectedKegSize = KegSize.allCases.first { $0.totalOz == oz } ?? .halfBarrel
            } else {
                // Auto-detect keg size from caseSize (gallons per keg)
                let autoSize: KegSize
                if let cs = draft.caseSize {
                    if cs <= 41 { autoSize = .sixthBarrel }
                    else if cs <= 66 { autoSize = .quarterBarrel }
                    else { autoSize = .halfBarrel }
                } else {
                    autoSize = .halfBarrel
                }
                selectedKegSize = autoSize
                // Write back immediately so conversion factor is set
                draft.kegSizeOz = autoSize.totalOz
                draft.servingUnit = .oz
            }
        } else {
            selectedKegSize = .halfBarrel
        }

        // Load size variants — for kegs, auto-populate Short/Tall defaults if none set
        if let sizeVariants = draft.sizeVariants, !sizeVariants.isEmpty {
            hasVariants = true
            variants = sizeVariants
        } else if draft.unit == .keg {
            hasVariants = true
            variants = [
                SizeVariant(name: "Short", sizeOz: 16, price: draft.price, isDefault: true),
                SizeVariant(name: "Tall", sizeOz: 22, price: draft.price, isDefault: false)
            ]
        } else {
            hasVariants = false
            variants = []
        }
        
        // Load stock - split into cases + bottles if case size exists
        if let stock = draft.stockQuantity, let caseSize = draft.caseSize, caseSize > 0 {
            let stockInt = (stock as NSDecimalNumber).intValue
            let cases = stockInt / caseSize
            let bottles = stockInt % caseSize
            
            casesString = "\(cases)"
            extraBottlesString = "\(bottles)"
            stockString = "\(stockInt)"
        } else {
            stockString = draft.stockQuantity?.plainString() ?? ""
            casesString = ""
            extraBottlesString = ""
        }
    }
    
    private func updateStockFromCases() {
        guard let caseSize = Int(caseSizeString), caseSize > 0 else {
            return
        }
        
        let cases = Int(casesString) ?? 0
        let extraBottles = Int(extraBottlesString) ?? 0
        let total = (cases * caseSize) + extraBottles
        
        stockString = "\(total)"
    }
    
    private func saveProduct() {
        guard let price = Decimal(string: priceString.replacingOccurrences(of: ",", with: ".")) else { return }
        
        draft.name = name.trimmingCharacters(in: .whitespaces)
        draft.price = price
        
        // Parse Happy Hour price
        let hhPriceStr = happyHourPriceString.trimmingCharacters(in: .whitespaces)
        if !hhPriceStr.isEmpty,
           let hhPrice = Decimal(string: hhPriceStr.replacingOccurrences(of: ",", with: ".")) {
            draft.happyHourPrice = hhPrice
        } else {
            draft.happyHourPrice = nil
        }
        
        draft.cost = Decimal(string: costString.replacingOccurrences(of: ",", with: "."))
        draft.stockQuantity = Decimal(string: stockString)

        // Parse par level and convert to individual units if using cases
        if let parValue = Decimal(string: parString) {
            if draft.unit == .case_, let caseSize = draft.caseSize, caseSize > 0 {
                // Convert cases to individual units
                draft.parLevel = parValue * Decimal(caseSize)
                print("📦 Par level: \(parValue) cases × \(caseSize) = \(draft.parLevel ?? 0) units")
            } else {
                draft.parLevel = parValue
            }
        } else {
            draft.parLevel = nil
        }

        draft.servingSize = Decimal(string: servingSizeString)
        draft.supplier = supplier.isEmpty ? nil : supplier
        draft.supplierSKU = supplierSKU.isEmpty ? nil : supplierSKU
        draft.caseSize = Int(caseSizeString)

        // Save keg size oz for conversion factor
        if draft.unit == .keg {
            draft.kegSizeOz = selectedKegSize.totalOz
            draft.servingUnit = .oz
        } else {
            draft.kegSizeOz = nil
        }

        // Save size variants — kegs always save their variants
        if (draft.unit == .keg || hasVariants) && !variants.isEmpty {
            draft.sizeVariants = variants
        } else {
            draft.sizeVariants = nil
        }

        if draft.unit == .keg {
            print("🍺 [saveProduct] '\(draft.name)' — selectedKegSize=\(selectedKegSize.rawValue), kegSizeOz=\(draft.kegSizeOz.map { "\($0)" } ?? "nil"), servingUnit=\(draft.servingUnit.map { $0.rawValue } ?? "nil"), sizeVariants=\(draft.sizeVariants.map { "\($0.count) variants: \($0.map { "\($0.name) \($0.sizeOz)oz $\($0.price) default=\($0.isDefault)" }.joined(separator: ", "))" } ?? "nil")")
        }
        
        onComplete(.save(draft))
    }

    enum Result { case save(Product), delete(UUID), cancel }
}
// MARK: - Row
struct ProductRow: View {
    let product: Product
    
    var body: some View {
        HStack(spacing: 12) {
            // Icon
            Image(systemName: "shippingbox")
                .foregroundStyle(.secondary)
                .frame(width: 24)
            
            // Main info
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(product.name)
                        .font(.body)
                        .fontWeight(.medium)
                        .lineLimit(1)
                    
                    // Status badges
                    if product.is86d {
                        Badge(text: "86'd", color: .red)
                    }
                    if product.isLowStock {
                        Badge(text: "Low", color: .orange)
                    }
                    if product.isHidden {
                        Badge(text: "Hidden", color: .gray)
                    }
                }
                
                HStack(spacing: 8) {
                    Text(product.category.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    
                    if let supplier = product.supplier {
                        Text("•")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                        Text(supplier)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    
                    if let stockDisplay = product.stockDisplayString {
                        Text("•")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                        Text(stockDisplay)
                            .font(.caption)
                            .foregroundStyle(product.isLowStock ? .orange : .secondary)
                    }
                }
            }
            
            Spacer(minLength: 8)
            
            // Price & margin
            VStack(alignment: .trailing, spacing: 2) {
                Text(product.price.currencyString())
                    .font(.body)
                    .fontWeight(.medium)
                    .monospacedDigit()
                
                if let margin = product.profitMargin {
                    Text("\(Int((margin as NSDecimalNumber).doubleValue.rounded()))%")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Status Badge
struct Badge: View {
    let text: String
    let color: Color
    
    var body: some View {
        Text(text)
            .font(.caption2)
            .fontWeight(.medium)
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color)
            .clipShape(Capsule())
    }
}

// MARK: - Small UI helpers
struct FilterPill: View {
    let title: String
    let isSelected: Bool
    let onTap: () -> Void
    var body: some View {
        Button(action: onTap) {
            Text(title)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isSelected ? Color.accentColor.opacity(0.15) : Color(.tertiarySystemFill))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Add Size Variant Sheet
struct AddSizeVariantSheet: View {
    let onSave: (SizeVariant) -> Void
    
    @Environment(\.dismiss) private var dismiss
    @State private var name: String = ""
    @State private var sizeOzString: String = ""
    @State private var priceString: String = ""
    @State private var isDefault: Bool = false
    @State private var hhPriceString: String = ""
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Variant Details") {
                    TextField("Name (e.g., Short, Tall)", text: $name)
                        .textInputAutocapitalization(.words)
                    
                    HStack {
                        Text("Size (oz)")
                        Spacer()
                        NumberPadField("16", text: $sizeOzString)
                            .multilineTextAlignment(.trailing)
                    }
                    
                    HStack {
                        Text("Price")
                        Spacer()
                        NumberPadField("0.00", text: $priceString)
                            .multilineTextAlignment(.trailing)
                    }

                    HStack {
                        Text("Happy Hour Price")
                        Spacer()
                        NumberPadField("Optional", text: $hhPriceString)
                            .multilineTextAlignment(.trailing)
                    }
                    
                    Toggle("Set as Default", isOn: $isDefault)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Add Size Variant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        saveVariant()
                    }
                    .disabled(!canSave)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
            }
        }
    }
    
    private var canSave: Bool {
        !name.isEmpty &&
        Decimal(string: sizeOzString) != nil &&
        Decimal(string: priceString.replacingOccurrences(of: ",", with: ".")) != nil
    }
    
    private func saveVariant() {
        guard let sizeOz = Decimal(string: sizeOzString),
              let price = Decimal(string: priceString.replacingOccurrences(of: ",", with: ".")) else {
            return
        }
        
        var variant = SizeVariant(
            name: name.trimmingCharacters(in: .whitespaces),
            sizeOz: sizeOz,
            price: price,
            isDefault: isDefault
        )
        variant.happyHourPrice = Decimal(string: hhPriceString.replacingOccurrences(of: ",", with: "."))
        
        onSave(variant)
    }
}

// MARK: - Edit Size Variant Sheet
struct EditSizeVariantSheet: View {
    let variant: SizeVariant
    let onSave: (SizeVariant) -> Void
    
    @Environment(\.dismiss) private var dismiss
    @State private var name: String = ""
    @State private var sizeOzString: String = ""
    @State private var priceString: String = ""
    @State private var isDefault: Bool = false
    @State private var hhPriceString: String = ""
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Variant Details") {
                    TextField("Name (e.g., Short, Tall)", text: $name)
                        .textInputAutocapitalization(.words)
                    
                    HStack {
                        Text("Size (oz)")
                        Spacer()
                        NumberPadField("16", text: $sizeOzString)
                            .multilineTextAlignment(.trailing)
                    }
                    
                    HStack {
                        Text("Price")
                        Spacer()
                        NumberPadField("0.00", text: $priceString)
                            .multilineTextAlignment(.trailing)
                    }

                    HStack {
                        Text("Happy Hour Price")
                        Spacer()
                        NumberPadField("Optional", text: $hhPriceString)
                            .multilineTextAlignment(.trailing)
                    }
                    
                    Toggle("Set as Default", isOn: $isDefault)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Edit Size Variant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveVariant()
                    }
                    .disabled(!canSave)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
            }
            .onAppear {
                loadValues()
            }
        }
    }
    
    private var canSave: Bool {
        !name.isEmpty &&
        Decimal(string: sizeOzString) != nil &&
        Decimal(string: priceString.replacingOccurrences(of: ",", with: ".")) != nil
    }
    
    private func loadValues() {
        name = variant.name
        sizeOzString = variant.sizeOz.plainString()
        priceString = variant.price.currencyEditingString()
        hhPriceString = variant.happyHourPrice?.currencyEditingString() ?? ""
        isDefault = variant.isDefault
    }
    
    private func saveVariant() {
        guard let sizeOz = Decimal(string: sizeOzString),
              let price = Decimal(string: priceString.replacingOccurrences(of: ",", with: ".")) else {
            return
        }
        
        var updated = variant
        updated.name = name.trimmingCharacters(in: .whitespaces)
        updated.sizeOz = sizeOz
        updated.price = price
        updated.happyHourPrice = Decimal(string: hhPriceString.replacingOccurrences(of: ",", with: "."))
        updated.isDefault = isDefault
        
        onSave(updated)
        dismiss()
    }
}

// MARK: - InventoryVM helpers for Products
extension InventoryVM {
    func addProduct(_ p: Product) {
        var np = p
        let maxOrder = products.filter { $0.category == p.category }.map(\.displayOrder).max() ?? -1
        np.displayOrder = maxOrder + 1
        products.append(np)
    }
    func updateProduct(_ p: Product) {
        guard let i = products.firstIndex(where: { $0.id == p.id }) else { return }
        products[i] = p
    }
    func deleteProducts(_ ids: [UUID]) {
        products.removeAll { ids.contains($0.id) }
    }
    func duplicateProduct(_ p: Product) {
        var copy = p
        let maxOrder = products.filter { $0.category == p.category }.map(\.displayOrder).max() ?? -1
        copy.id = UUID()
        copy.name = p.name + " (copy)"
        copy.displayOrder = maxOrder + 1
        products.append(copy)
    }
}
