import SwiftUI

private enum SpendMoney {
    static func text(_ value: Double, currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f %@", value, currency)
    }
}

struct SpendSummaryView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    private struct CurrencyTotal: Identifiable {
        let currency: String
        var month: Double = 0
        var year: Double = 0
        var count: Int = 0

        var id: String { currency }
    }

    private struct CurrencyComparison: Identifiable {
        let currency: String
        var difference: Double = 0

        var id: String { currency }
    }

    private var purchasedItems: [ShoppingListItem] {
        store.shoppingList.filter { $0.actualPrice != nil }
    }

    private var currencyTotals: [CurrencyTotal] {
        let calendar = Calendar.current
        let now = Date()
        let currentMonth = calendar.component(.month, from: now)
        let currentYear = calendar.component(.year, from: now)

        var totals: [String: CurrencyTotal] = [:]

        for item in purchasedItems {
            guard let actual = item.actualPrice else { continue }
            let currency = item.currency.isEmpty ? "USD" : item.currency
            var total = totals[currency] ?? CurrencyTotal(currency: currency)
            total.count += 1

            let date = item.spentAt ?? item.createdAt
            let components = calendar.dateComponents([.year, .month], from: date)

            if components.year == currentYear {
                total.year += actual
                if components.month == currentMonth {
                    total.month += actual
                }
            }

            totals[currency] = total
        }

        return totals.values.sorted {
            if $0.year == $1.year { return $0.currency < $1.currency }
            return $0.year > $1.year
        }
    }

    private var comparisons: [CurrencyComparison] {
        var totals: [String: CurrencyComparison] = [:]

        for item in purchasedItems {
            guard let actual = item.actualPrice,
                  let estimated = item.estimatedPrice else { continue }

            let estimateLine = estimated * Double(item.quantity)
            let currency = item.currency.isEmpty ? "USD" : item.currency
            var comparison = totals[currency] ?? CurrencyComparison(currency: currency)
            comparison.difference += estimateLine - actual
            totals[currency] = comparison
        }

        return totals.values
            .filter { abs($0.difference) >= 0.01 }
            .sorted { $0.currency < $1.currency }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if purchasedItems.isEmpty {
                        TTEmptyState(icon: "dollarsign.circle",
                                     title: "No purchases logged yet",
                                     message: "Log a purchase from your shopping list and your monthly spend will appear here.")
                            .padding(.top, 24)
                    } else {
                        totalsSection
                        comparisonSection
                        Text("Based on purchases still in your shopping list. Deleting a purchased item removes it from this summary.")
                            .font(.caption2)
                            .foregroundStyle(TTTheme.subtleInk)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Spending")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await store.loadPersonalLists()
            }
        }
    }

    private var totalsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            TTSectionHeader(title: "Spending",
                            subtitle: "Purchases logged from your shopping list")

            ForEach(currencyTotals) { total in
                TTCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(total.currency)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(TTTheme.accent)
                            Spacer()
                            Text("\(total.count) item\(total.count == 1 ? "" : "s")")
                                .font(.caption)
                                .foregroundStyle(TTTheme.subtleInk)
                        }

                        HStack(spacing: 12) {
                            totalCell(title: "This month",
                                      value: SpendMoney.text(total.month, currency: total.currency))
                            totalCell(title: "This year",
                                      value: SpendMoney.text(total.year, currency: total.currency))
                        }
                    }
                }
            }
        }
    }

    private func totalCell(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(TTTheme.subtleInk)
            Text(value)
                .font(.title3.bold())
                .foregroundStyle(TTTheme.ink)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(TTTheme.canvas.opacity(0.55),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var comparisonSection: some View {
        Group {
            if !comparisons.isEmpty {
                TTCard {
                    VStack(alignment: .leading, spacing: 10) {
                        TTSectionHeader(title: "Versus your estimates",
                                        subtitle: "Only for purchases with both an estimate and an actual amount")

                        ForEach(comparisons) { comparison in
                            HStack {
                                Text(comparison.currency)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(TTTheme.subtleInk)
                                Spacer()
                                Text(comparison.difference >= 0
                                     ? "\(SpendMoney.text(comparison.difference, currency: comparison.currency)) under your estimate"
                                     : "\(SpendMoney.text(abs(comparison.difference), currency: comparison.currency)) over your estimate")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(comparison.difference >= 0 ? TTTheme.accent : .red)
                                    .multilineTextAlignment(.trailing)
                            }
                        }

                        Text("This compares what you paid with the estimates you entered. It is not a retail or market price claim.")
                            .font(.caption2)
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                }
            }
        }
    }
}
