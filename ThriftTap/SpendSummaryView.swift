import SwiftUI
import Charts

private enum SpendMoney {
    static func text(_ value: Double, currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f %@", value, currency)
    }
}

struct MonthlySpendPoint: Identifiable, Equatable, Sendable {
    let month: Date
    let total: Double

    var id: Date { month }
}

struct SpendTrend: Equatable, Sendable {
    let currency: String
    let monthly: [MonthlySpendPoint]
    let thisMonth: Double
    let lastMonth: Double
    let averagePerMonth: Double

    var monthOverMonthDelta: Double {
        thisMonth - lastMonth
    }

    var hasSpending: Bool {
        monthly.contains { $0.total > 0 }
    }
}

struct ShopSpendSummary: Identifiable, Equatable, Sendable {
    let name: String
    let total: Double
    let count: Int

    var id: String { name }
}

enum SpendAnalytics {
    static func trend(for items: [ShoppingListItem],
                      currency: String,
                      now: Date = Date(),
                      calendar: Calendar = .current,
                      months: Int = 6) -> SpendTrend {
        let monthCount = max(months, 1)
        let currentMonth = startOfMonth(for: now, calendar: calendar)
        let monthStarts: [Date] = (0..<monthCount).reversed().compactMap { offset in
            calendar.date(byAdding: .month, value: -offset, to: currentMonth)
        }
        let monthSet = Set(monthStarts)

        var totalsByMonth: [Date: Double] = [:]
        for item in items {
            guard let actual = item.actualPrice else { continue }
            guard normalizedCurrency(item.currency) == currency else { continue }
            let date = item.spentAt ?? item.createdAt
            let month = startOfMonth(for: date, calendar: calendar)
            guard monthSet.contains(month) else { continue }
            totalsByMonth[month, default: 0] += actual
        }

        let monthly = monthStarts.map {
            MonthlySpendPoint(month: $0, total: totalsByMonth[$0, default: 0])
        }
        let thisMonth = monthly.last?.total ?? 0
        let lastMonth = monthly.count >= 2 ? monthly[monthly.count - 2].total : 0
        let average = monthly.reduce(0) { $0 + $1.total } / Double(monthly.count)

        return SpendTrend(currency: currency,
                          monthly: monthly,
                          thisMonth: thisMonth,
                          lastMonth: lastMonth,
                          averagePerMonth: average)
    }

    static func topShops(for items: [ShoppingListItem],
                         currency: String,
                         limit: Int = 3) -> [ShopSpendSummary] {
        var totals: [String: (name: String, total: Double, count: Int)] = [:]

        for item in items {
            guard let actual = item.actualPrice else { continue }
            guard normalizedCurrency(item.currency) == currency else { continue }
            let name = (item.shopName ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }

            let key = name.lowercased()
            var entry = totals[key] ?? (name, 0, 0)
            entry.total += actual
            entry.count += 1
            totals[key] = entry
        }

        let sorted = totals.values
            .map { ShopSpendSummary(name: $0.name, total: $0.total, count: $0.count) }
            .sorted { lhs, rhs in
                if lhs.total != rhs.total { return lhs.total > rhs.total }
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }

        return Array(sorted.prefix(max(limit, 0)))
    }

    private static func normalizedCurrency(_ currency: String) -> String {
        currency.isEmpty ? "USD" : currency
    }

    private static func startOfMonth(for date: Date, calendar: Calendar) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? date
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
            TTSectionHeader(title: "Spending trends",
                            subtitle: "Purchases logged from your shopping list")

            ForEach(currencyTotals) { total in
                currencyCard(total)
            }
        }
    }

    private func currencyCard(_ total: CurrencyTotal) -> some View {
        let trend = SpendAnalytics.trend(for: purchasedItems, currency: total.currency)
        let shops = SpendAnalytics.topShops(for: purchasedItems, currency: total.currency)

        return TTCard {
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

                if trend.hasSpending {
                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Last 6 months")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.subtleInk)

                        Chart(trend.monthly) { point in
                            BarMark(
                                x: .value("Month", point.month, unit: .month),
                                y: .value("Spent", point.total)
                            )
                            .foregroundStyle(TTTheme.accent)
                            .cornerRadius(4)
                        }
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .month)) { _ in
                                AxisValueLabel(format: .dateTime.month(.abbreviated))
                            }
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading)
                        }
                        .frame(height: 130)

                        HStack(alignment: .top, spacing: 8) {
                            Text(spendTrendText(trend))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(trend.monthOverMonthDelta > 0.01
                                                 ? .red
                                                 : TTTheme.accent)
                            Spacer()
                            Text("Avg \(SpendMoney.text(trend.averagePerMonth, currency: total.currency))/mo")
                                .font(.caption)
                                .foregroundStyle(TTTheme.subtleInk)
                        }
                    }

                    if !shops.isEmpty {
                        Divider()

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Top shops")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(TTTheme.subtleInk)

                            ForEach(shops) { shop in
                                HStack(spacing: 8) {
                                    Text(shop.name)
                                        .font(.footnote.weight(.medium))
                                        .foregroundStyle(TTTheme.ink)
                                        .lineLimit(1)
                                    Text("\(shop.count)x")
                                        .font(.caption2)
                                        .foregroundStyle(TTTheme.subtleInk)
                                    Spacer()
                                    Text(SpendMoney.text(shop.total, currency: total.currency))
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(TTTheme.ink)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func spendTrendText(_ trend: SpendTrend) -> String {
        let delta = trend.monthOverMonthDelta
        if trend.lastMonth == 0 && trend.thisMonth > 0 {
            return "First spend in this period"
        }
        if abs(delta) < 0.01 {
            return "Same as last month"
        }
        if delta > 0 {
            return "\(SpendMoney.text(delta, currency: trend.currency)) more than last month"
        }
        return "\(SpendMoney.text(abs(delta), currency: trend.currency)) less than last month"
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
