import Foundation

extension InventoryVM {

    // ✅ NEW: addLine with optional variant
    func addLine(product: Product, variant: SizeVariant? = nil) {
        mutateActiveTicket { ticket in
            // When variants exist, each variant is a separate line item
            if let variant = variant {
                // With variant: always create new line (Short and Tall don't stack)
                let line = OrderLine(id: UUID(), product: product, qty: 1, selectedVariant: variant)
                ticket.lines.append(line)
            } else {
                // Without variant: stack same products as before
                // Only stack onto a line at the SAME price (happy hour can start/end mid-tab)
                if let idx = ticket.lines.firstIndex(where: {
                    $0.product.id == product.id && $0.selectedVariant == nil
                        && $0.product.price == product.price
                }) {
                    var line = ticket.lines[idx]
                    line.qty += 1
                    ticket.lines[idx] = line
                } else {
                    let line = OrderLine(id: UUID(), product: product, qty: 1)
                    ticket.lines.append(line)
                }
            }
        }
    }

    func decrementLine(lineID: UUID) {
        // Every unit taken off a tab is logged, same as a full-line remove.
        if let ticket = activeTab,
           let line = ticket.lines.first(where: { $0.id == lineID }) {
            let record = VoidRecord(
                date: Date(),
                bartenderName: currentShift?.openedBy?.name ?? "Unknown",
                productName: line.displayName,
                amount: line.unitPrice,
                tabName: ticket.name
            )
            voidLog.insert(record, at: 0)
            undoChipCount(for: line, units: 1)
        }
        mutateActiveTicket { ticket in
            if let idx = ticket.lines.firstIndex(where: { $0.id == lineID }) {
                var line = ticket.lines[idx]
                line.qty -= 1
                if line.qty <= 0 {
                    ticket.lines.remove(at: idx)
                } else {
                    ticket.lines[idx] = line
                }
            }
        }
    }

    func removeLine(lineID: UUID) {
        // Capture info for void log before removing
        if let ticket = activeTab,
           let line = ticket.lines.first(where: { $0.id == lineID }) {
            let record = VoidRecord(
                date: Date(),
                bartenderName: currentShift?.openedBy?.name ?? "Unknown",
                productName: line.displayName,
                amount: line.lineTotal,
                tabName: ticket.name
            )
            voidLog.insert(record, at: 0)
            undoChipCount(for: line, units: line.qty)
        }
        mutateActiveTicket { ticket in
            ticket.lines.removeAll { $0.id == lineID }
        }
    }

    /// Chip lines use fixed product IDs (10000000-… = sold, 20000000-… = redeemed).
    /// Taking one off a tab must undo the outstanding-chip count it changed.
    private func undoChipCount(for line: OrderLine, units: Int) {
        let id = line.product.id.uuidString
        let type: ChipType
        switch id.last {
        case "1": type = .white
        case "2": type = .gray
        case "3": type = .black
        default: return
        }
        if id.hasPrefix("10000000-0000-0000-0000-00000000000") {
            chipsOutstandingByType[type] = max(0, chipsOutstandingByType[type, default: 0] - units)
        } else if id.hasPrefix("20000000-0000-0000-0000-00000000000") {
            chipsOutstandingByType[type, default: 0] += units
        }
    }
}

