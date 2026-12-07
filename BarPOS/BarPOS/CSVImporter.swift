//
//  CSVImporter.swift
//  BarPOS
//
//  Created by Michael Nussbaum on 11/29/25.
//

import Foundation

struct CSVImporter {
    
    // MARK: - Import Result
    struct ImportResult {
        let created: Int
        let updated: Int
        let skipped: Int
        let errors: [String]
    }
    
    // MARK: - Import Products from CSV
    static func importProducts(from csvData: String, existingProducts: [Product]) -> (products: [Product], result: ImportResult) {
        var products = existingProducts
        var created = 0
        var updated = 0
        var skipped = 0
        var errors: [String] = []
        
        // Parse CSV
        let rows = csvData.components(separatedBy: .newlines).filter { !$0.isEmpty }
        
        guard rows.count > 1 else {
            errors.append("CSV file is empty or has no data rows")
            return (products, ImportResult(created: 0, updated: 0, skipped: 0, errors: errors))
        }
        
        // Get header row
        let headers = parseCSVRow(rows[0])
        
        // Process each data row
        for (index, row) in rows.dropFirst().enumerated() {
            let lineNumber = index + 2 // +2 because we skip header and arrays are 0-indexed
            let values = parseCSVRow(row)
            
            guard values.count == headers.count else {
                errors.append("Line \(lineNumber): Column count mismatch")
                skipped += 1
                continue
            }
            
            // Create dictionary from headers and values
            let rowData = Dictionary(uniqueKeysWithValues: zip(headers, values))
            
            // Parse product from row
            guard let name = rowData["name"]?.trimmingCharacters(in: .whitespaces),
                  !name.isEmpty else {
                errors.append("Line \(lineNumber): Missing product name")
                skipped += 1
                continue
            }
            
            // Check if product exists
            if let existingIndex = products.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) {
                // Update existing product
                var product = products[existingIndex]
                
                updateProduct(&product, from: rowData, lineNumber: lineNumber, errors: &errors)
                
                products[existingIndex] = product
                updated += 1
            } else {
                // Create new product
                var product = Product(
                    id: UUID(),
                    name: name,
                    category: .misc,
                    price: 0
                )
                
                updateProduct(&product, from: rowData, lineNumber: lineNumber, errors: &errors)
                
                products.append(product)
                created += 1
            }
        }
        
        return (products, ImportResult(created: created, updated: updated, skipped: skipped, errors: errors))
    }
    
    // MARK: - Update Product from Row Data
    private static func updateProduct(_ product: inout Product, from rowData: [String: String], lineNumber: Int, errors: inout [String]) {
        // Category
        if let categoryStr = rowData["category"], !categoryStr.isEmpty {
            if let category = ProductCategory.allCases.first(where: { $0.rawValue.lowercased() == categoryStr.lowercased() }) {
                product.category = category
            } else {
                errors.append("Line \(lineNumber): Invalid category '\(categoryStr)'")
            }
        }
        
        // Price
        if let priceStr = rowData["price"], !priceStr.isEmpty {
            if let price = Decimal(string: priceStr.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")) {
                product.price = price
            } else {
                errors.append("Line \(lineNumber): Invalid price '\(priceStr)'")
            }
        }
        
        // Cost
        if let costStr = rowData["cost"], !costStr.isEmpty {
            product.cost = Decimal(string: costStr.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: ""))
        }
        
        // Stock Quantity
        if let stockStr = rowData["stock"], !stockStr.isEmpty {
            product.stockQuantity = Decimal(string: stockStr)
        }
        
        // Par Level
        if let parStr = rowData["par"], !parStr.isEmpty {
            product.parLevel = Decimal(string: parStr)
        }
        
        // Unit
        if let unitStr = rowData["unit"], !unitStr.isEmpty {
            if let unit = UnitOfMeasure.allCases.first(where: { $0.rawValue.lowercased() == unitStr.lowercased() }) {
                product.unit = unit
            } else {
                errors.append("Line \(lineNumber): Invalid unit '\(unitStr)' (row kept its old unit)")
            }
        }
        
        // Serving Size
        if let servingSizeStr = rowData["serving_size"], !servingSizeStr.isEmpty {
            product.servingSize = Decimal(string: servingSizeStr)
        }
        
        // Serving Unit
        if let servingUnitStr = rowData["serving_unit"], !servingUnitStr.isEmpty {
            if let unit = UnitOfMeasure.allCases.first(where: { $0.rawValue.lowercased() == servingUnitStr.lowercased() }) {
                product.servingUnit = unit
            } else {
                errors.append("Line \(lineNumber): Invalid serving_unit '\(servingUnitStr)' (row kept its old serving unit)")
            }
        }
        
        // Case Size
        if let caseSizeStr = rowData["case_size"], !caseSizeStr.isEmpty {
            product.caseSize = Int(caseSizeStr)
        }

        // Keg size in oz: 661 = 1/6 barrel, 992 = 1/4 barrel, 1984 = 1/2 barrel
        if let kegStr = rowData["keg_size_oz"], !kegStr.isEmpty {
            if let oz = Int(kegStr), oz > 0 {
                product.kegSizeOz = oz
            } else {
                errors.append("Line \(lineNumber): Invalid keg_size_oz '\(kegStr)'")
            }
        }
        
        // Tier
        if let tierStr = rowData["tier"], !tierStr.isEmpty {
            if let tier = ProductTier(rawValue: tierStr.lowercased()) {
                product.tier = tier
            }
        }
        
        // Gun item
        if let gunStr = rowData["gun_item"], !gunStr.isEmpty {
            let v = gunStr.lowercased()
            product.isGunItem = (v == "true" || v == "1" || v == "yes")
        }
        
        // Supplier
        if let supplier = rowData["supplier"], !supplier.isEmpty {
            product.supplier = supplier
        }
        
        // Supplier SKU
        if let sku = rowData["sku"], !sku.isEmpty {
            product.supplierSKU = sku
        }
        
        // Hidden
        if let hiddenStr = rowData["hidden"], !hiddenStr.isEmpty {
            let v = hiddenStr.lowercased()
            product.isHidden = (v == "true" || v == "1" || v == "yes")
        }
        
        // 86'd
        if let is86dStr = rowData["86d"], !is86dStr.isEmpty {
            let v = is86dStr.lowercased()
            product.is86d = (v == "true" || v == "1" || v == "yes")
        }

        // Can be ingredient
        if let ingredientStr = rowData["can_be_ingredient"], !ingredientStr.isEmpty {
            let v = ingredientStr.lowercased()
            product.canBeIngredient = (v == "true" || v == "1" || v == "yes")
        }
        
        // Size Variants
        // Format: "Pint:16:3.00|Tall:22:3.50"
        if let variantsStr = rowData["size_variants"], !variantsStr.isEmpty {
            var variants: [SizeVariant] = []
            let variantParts = variantsStr.split(separator: "|")
            
            for (index, part) in variantParts.enumerated() {
                let components = part.split(separator: ":")
                // name:oz:price, optionally :happyHourPrice
                guard components.count == 3 || components.count == 4 else {
                    errors.append("Line \(lineNumber): Invalid size variant format '\(part)'")
                    continue
                }
                
                let name = String(components[0])
                guard let sizeOz = Decimal(string: String(components[1])) else {
                    errors.append("Line \(lineNumber): Invalid size oz '\(components[1])'")
                    continue
                }
                guard let price = Decimal(string: String(components[2]).replacingOccurrences(of: "$", with: "")) else {
                    errors.append("Line \(lineNumber): Invalid variant price '\(components[2])'")
                    continue
                }
                
                var variant = SizeVariant(
                    name: name,
                    sizeOz: sizeOz,
                    price: price,
                    isDefault: index == 0  // First variant is default
                )
                if components.count == 4 {
                    if let hh = Decimal(string: String(components[3]).replacingOccurrences(of: "$", with: "")) {
                        variant.happyHourPrice = hh
                    } else {
                        errors.append("Line \(lineNumber): Invalid variant happy hour price '\(components[3])'")
                    }
                }
                variants.append(variant)
            }
            
            if !variants.isEmpty {
                product.sizeVariants = variants
            }
        }
    }
    
    // MARK: - Describe changes (for the import review screen)
    /// One readable line per product the import would add or change. Unchanged rows are left out.
    static func describeChanges(from old: [Product], to new: [Product]) -> [String] {
        let oldByID = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var lines: [String] = []
        for p in new {
            guard let before = oldByID[p.id] else {
                lines.append("NEW  \(p.name) — \(p.category.displayName), \(p.price.currencyString()), unit \(p.unit.displayName)")
                continue
            }
            guard before != p else { continue }
            var parts: [String] = []
            func note(_ label: String, _ a: String, _ b: String) {
                if a != b { parts.append("\(label) \(a) → \(b)") }
            }
            note("category", before.category.displayName, p.category.displayName)
            note("price", before.price.currencyString(), p.price.currencyString())
            note("cost", before.cost?.currencyString() ?? "—", p.cost?.currencyString() ?? "—")
            note("unit", before.unit.displayName, p.unit.displayName)
            note("serving",
                 "\(before.servingSize?.plainString() ?? "—") \(before.servingUnit?.displayName ?? "")",
                 "\(p.servingSize?.plainString() ?? "—") \(p.servingUnit?.displayName ?? "")")
            note("case size", before.caseSize.map { String($0) } ?? "—", p.caseSize.map { String($0) } ?? "—")
            note("keg oz", before.kegSizeOz.map { String($0) } ?? "—", p.kegSizeOz.map { String($0) } ?? "—")
            note("stock", before.stockQuantity?.plainString() ?? "—", p.stockQuantity?.plainString() ?? "—")
            note("par", before.parLevel?.plainString() ?? "—", p.parLevel?.plainString() ?? "—")
            if before.isHidden != p.isHidden { parts.append(p.isHidden ? "hidden" : "unhidden") }
            if before.is86d != p.is86d { parts.append(p.is86d ? "86'd" : "un-86'd") }
            if parts.isEmpty { parts.append("other fields changed") }
            lines.append("\(p.name): " + parts.joined(separator: ", "))
        }
        return lines
    }

    // MARK: - Parse CSV Row
    private static func parseCSVRow(_ row: String) -> [String] {
        var values: [String] = []
        var currentValue = ""
        var insideQuotes = false
        
        for char in row {
            if char == "\"" {
                insideQuotes.toggle()
            } else if char == "," && !insideQuotes {
                values.append(currentValue.trimmingCharacters(in: .whitespaces))
                currentValue = ""
            } else {
                currentValue.append(char)
            }
        }
        
        // Add last value
        values.append(currentValue.trimmingCharacters(in: .whitespaces))
        
        return values
    }
    
    // MARK: - Generate Template CSV
    static func generateTemplateCSV() -> String {
        let headers = [
            "name",
            "category",
            "price",
            "cost",
            "stock",
            "par",
            "unit",
            "case_size",
            "serving_size",
            "serving_unit",
            "tier",
            "gun_item",
            "supplier",
            "sku",
            "hidden",
            "86d",
            "can_be_ingredient",
            "size_variants",
            "keg_size_oz"
        ]
        
        let examples = [
            [
                "Budweiser",
                "beer",
                "4.50",
                "2.00",
                "240",
                "72",
                "bottle",
                "24",
                "1",
                "bottle",
                "none",
                "false",
                "ABC Distributing",
                "BUD-12OZ",
                "false",
                "false",
                "false",
                "",
                ""
            ],
            [
                "Miller Lite Draft",
                "beer",
                "",
                "119.00",
                "1",
                "1",
                "keg",
                "",
                "16",
                "oz",
                "none",
                "false",
                "ABC Distributing",
                "MILLER-KEG",
                "false",
                "false",
                "false",
                "Short:16:3.00|Tall:22:3.50",
                "1984"
            ],
            [
                "Well Vodka",
                "liquor",
                "7.00",
                "15.00",
                "3",
                "2",
                "liter",
                "",
                "1.5",
                "oz",
                "well",
                "false",
                "ABC Distributing",
                "VODKA-WELL",
                "false",
                "false",
                "true",
                "",
                ""
            ]
        ]
        
        var csv = headers.joined(separator: ",") + "\n"
        
        for example in examples {
            csv += example.joined(separator: ",") + "\n"
        }
        
        return csv
    }
    
    // MARK: - Import Bartenders from CSV
    static func importBartenders(from csvData: String, existingBartenders: [Bartender]) -> [Bartender] {
        var bartenders = existingBartenders
        let rows = csvData.components(separatedBy: .newlines).filter { !$0.isEmpty }
        guard rows.count > 1 else { return bartenders }
        let headers = parseCSVRow(rows[0])
        for row in rows.dropFirst() {
            let values = parseCSVRow(row)
            guard values.count == headers.count else { continue }
            let rowData = Dictionary(uniqueKeysWithValues: zip(headers, values))
            guard let name = rowData["name"]?.trimmingCharacters(in: .whitespaces),
                  !name.isEmpty else { continue }
            let pin = rowData["pin"]?.trimmingCharacters(in: .whitespaces)
            let active = rowData["active"]?.lowercased() != "false"
            if let idx = bartenders.firstIndex(where: {
                $0.name.lowercased() == name.lowercased()
            }) {
                if let p = pin, !p.isEmpty { bartenders[idx].pin = p }
                bartenders[idx].isActive = active
            } else {
                bartenders.append(Bartender(
                    name: name,
                    isActive: active,
                    pin: (pin?.isEmpty == false) ? pin : nil
                ))
            }
        }
        return bartenders
    }

    // MARK: - Export Products to CSV
    static func exportProductsToCSV(products: [Product]) -> String {
        let headers = [
            "name",
            "category",
            "price",
            "cost",
            "stock",
            "par",
            "unit",
            "case_size",
            "serving_size",
            "serving_unit",
            "tier",
            "gun_item",
            "supplier",
            "sku",
            "hidden",
            "86d",
            "can_be_ingredient",
            "size_variants",
            "keg_size_oz"
        ]
        
        var csv = headers.joined(separator: ",") + "\n"
        
        for product in products.sorted(by: { $0.displayOrder < $1.displayOrder }) {
            // Build row values
            let name = product.name
            let category = product.category.rawValue
            let price = "\(product.price)"
            let cost = product.cost.map { "\($0)" } ?? ""
            let stock = product.stockQuantity.map { "\($0)" } ?? ""
            let par = product.parLevel.map { "\($0)" } ?? ""
            let unit = product.unit.rawValue
            let caseSize = product.caseSize.map { "\($0)" } ?? ""
            let servingSize = product.servingSize.map { "\($0)" } ?? ""
            let servingUnit = product.servingUnit?.rawValue ?? ""
            let tier = product.tier.rawValue
            let gunItem = product.isGunItem ? "true" : "false"
            let supplier = product.supplier ?? ""
            let sku = product.supplierSKU ?? ""
            let hidden = product.isHidden ? "true" : "false"
            let is86d = product.is86d ? "true" : "false"
            let canBeIngredient = product.canBeIngredient ? "true" : "false"
            
            // Size variants - format: "name:sizeOz:price|name:sizeOz:price"
            let sizeVariants: String
            if let variants = product.sizeVariants, !variants.isEmpty {
                sizeVariants = variants.map { v in
                    let hh = v.happyHourPrice.map { ":\($0)" } ?? ""
                    return "\(v.name):\(v.sizeOz):\(v.price)\(hh)"
                }.joined(separator: "|")
            } else {
                sizeVariants = ""
            }

            let kegSizeOz = product.kegSizeOz.map { "\($0)" } ?? ""

            let row = [
                name, category, price, cost, stock, par, unit,
                caseSize, servingSize, servingUnit, tier, gunItem, supplier, sku, hidden, is86d, canBeIngredient, sizeVariants,
                kegSizeOz
            ]
    
            // Escape commas in values
            let escapedRow = row.map { value in
                if value.contains(",") {
                    return "\"\(value)\""
                }
                return value
            }
            
            csv += escapedRow.joined(separator: ",") + "\n"
        }
        
        return csv
    }
}
