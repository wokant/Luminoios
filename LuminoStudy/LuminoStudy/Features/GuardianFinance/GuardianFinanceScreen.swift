import SwiftUI

private struct GuardianFinanceRepositoryKey: EnvironmentKey {
    static let defaultValue: (any GuardianFinanceRepository)? = nil
}
extension EnvironmentValues {
    var guardianFinanceRepository: (any GuardianFinanceRepository)? {
        get { self[GuardianFinanceRepositoryKey.self] }
        set { self[GuardianFinanceRepositoryKey.self] = newValue }
    }
}

struct GuardianFinanceScreen: View {
    let school: String
    let user: String
    let student: String
    var body: some View {
        GuardianFinanceContent(school: school, user: user, student: student)
            .id("\(user)|\(school)|\(student)")
    }
}

private struct GuardianFinanceContent: View {
    @Environment(\.guardianFinanceRepository) private var reports
    @State private var summary: FinanceSummary?
    @State private var year: String?
    @State private var section = 0
    @State private var status: String?
    @State private var page = 1
    @State private var obligations: FinancePage<FinanceObligation>?
    @State private var payments: FinancePage<FinancePayment>?
    @State private var totals: [FinanceCurrencyTotals] = []
    @State private var totalsFailed = false
    @State private var failed = false
    @State private var retry = 0
    @Environment(\.locale) private var locale
    let school: String
    let user: String
    let student: String
    private func t(_ es: String, _ en: String) -> String { locale.identifier.lowercased().hasPrefix("en") ? en : es }
    private var key: String { "\(year ?? "")|\(section)|\(status ?? "")|\(page)|\(retry)" }

    var body: some View {
        List {
            if failed {
                Button(t("Reintentar", "Retry")) { retry += 1 }
            } else if let summary {
                Section(t("Resumen", "Summary")) {
                    Picker(t("Año", "Year"), selection: Binding(get: { year ?? summary.academicYear?.id ?? "" }, set: {
                        year = $0; page = 1
                    })) {
                        ForEach(summary.academicYears) { Text($0.name).tag($0.id) }
                    }
                    if totalsFailed {
                        Text(t("No se pudo calcular el resumen por moneda", "Currency summary unavailable"))
                    } else {
                        ForEach(totals) { total in
                            Text(total.id).font(.headline)
                            LabeledContent(t("Obligaciones", "Obligations"), value: NSDecimalNumber(decimal: total.obligations).stringValue)
                            LabeledContent(t("Pagado", "Paid"), value: NSDecimalNumber(decimal: total.paid).stringValue)
                            LabeledContent(t("Saldo", "Balance"), value: NSDecimalNumber(decimal: total.balance).stringValue)
                            LabeledContent(t("Vencido", "Overdue"), value: NSDecimalNumber(decimal: total.overdue).stringValue)
                        }
                    }
                }
                Section {
                    Picker(t("Consulta", "Query"), selection: $section) {
                        Text(t("Obligaciones", "Obligations")).tag(0)
                        Text(t("Pagos", "Payments")).tag(1)
                    }.onChange(of: section) { status = nil; page = 1 }
                    if section == 0 {
                        Picker(t("Estado", "Status"), selection: Binding(get: { status ?? "" }, set: { status = $0.isEmpty ? nil : $0; page = 1 })) {
                            Text(t("Todos", "All")).tag("")
                            ForEach(["PENDING", "PARTIALLY_PAID", "PAID", "OVERDUE", "CANCELLED"], id: \.self) { Text($0).tag($0) }
                        }
                        ForEach(obligations?.data ?? []) { item in
                            NavigationLink { FinanceDetail(school: school, student: student, id: item.id, payment: false) } label: {
                                VStack(alignment: .leading) { Text(item.description); Text("\(item.balance) \(item.currency) · \(item.status)").font(.caption) }
                            }
                        }
                        if obligations?.data.isEmpty == true { Text(t("Sin obligaciones", "No obligations")) }
                    } else {
                        Picker(t("Estado", "Status"), selection: Binding(get: { status ?? "" }, set: { status = $0.isEmpty ? nil : $0; page = 1 })) {
                            Text(t("Todos", "All")).tag("")
                            ForEach(["CONFIRMED", "REVERSED"], id: \.self) { Text($0).tag($0) }
                        }
                        ForEach(payments?.data ?? []) { item in
                            NavigationLink { FinanceDetail(school: school, student: student, id: item.id, payment: true) } label: {
                                VStack(alignment: .leading) { Text("\(item.amount) \(item.currency)"); Text("\(item.paymentDate) · \(item.status)").font(.caption) }
                            }
                        }
                        if payments?.data.isEmpty == true { Text(t("Sin pagos", "No payments")) }
                    }
                    HStack {
                        Button(t("Anterior", "Previous")) { page -= 1 }.disabled(page <= 1)
                        Spacer()
                        Text("\(page)")
                        Spacer()
                        Button(t("Siguiente", "Next")) { page += 1 }.disabled(page * (section == 0 ? obligations?.limit ?? 20 : payments?.limit ?? 20) >= (section == 0 ? obligations?.total ?? 0 : payments?.total ?? 0))
                    }
                }
            } else { ProgressView() }
        }
        .navigationTitle(t("Finanzas", "Finances"))
        .task(id: "\(year ?? "")|\(retry)") {
            totals = []
            totalsFailed = false
            do {
                guard !user.isEmpty, let repo = reports as? any GuardianFinanceRepository else { throw HTTPClientError.invalidResponse }
                let selectedYear: String?
                if let year { selectedYear = year }
                else { selectedYear = try await repo.summary(school: school, student: student, year: nil).academicYear?.id }
                if let selectedYear {
                    let result = try await financeCurrencyTotals(repository: repo, school: school, student: student, year: selectedYear)
                    try Task.checkCancellation()
                    totals = result
                }
            } catch is CancellationError { } catch { if !Task.isCancelled { totalsFailed = true } }
        }
        .task(id: key) {
            failed = false
            obligations = nil
            payments = nil
            do {
                guard !user.isEmpty, let repo = reports as? any GuardianFinanceRepository else { throw HTTPClientError.invalidResponse }
                let result = try await repo.summary(school: school, student: student, year: year)
                try Task.checkCancellation()
                summary = result
                let selected = year ?? result.academicYear?.id
                if section == 0 {
                    let data = try await repo.obligations(school: school, student: student, year: selected, status: status, page: page)
                    try Task.checkCancellation()
                    obligations = data
                } else {
                    let data = try await repo.payments(school: school, student: student, year: selected, status: status, page: page)
                    try Task.checkCancellation()
                    payments = data
                }
            } catch is CancellationError { } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

private struct FinanceDetail: View {
    @Environment(\.guardianFinanceRepository) private var reports
    @Environment(\.locale) private var locale
    @State private var lines: [String] = []
    @State private var failed = false
    @State private var retry = 0
    let school: String
    let student: String
    let id: String
    let payment: Bool
    var body: some View {
        List {
            if failed { Button(locale.identifier.hasPrefix("en") ? "Retry" : "Reintentar") { retry += 1 } }
            else if lines.isEmpty { ProgressView() }
            else { ForEach(Array(lines.enumerated()), id: \.offset) { Text($0.element) } }
        }
        .task(id: retry) {
            failed = false
            do {
                guard let repo = reports as? any GuardianFinanceRepository else { throw HTTPClientError.invalidResponse }
                if payment {
                    let detail = try await repo.payment(school: school, student: student, id: id)
                    try Task.checkCancellation()
                    lines = ["\(detail.payment.amount) \(detail.payment.currency)", detail.payment.status, detail.payment.paymentDate] + detail.allocations.map { "\($0.concept) · \($0.amount)" }
                } else {
                    let detail = try await repo.obligation(school: school, student: student, id: id)
                    try Task.checkCancellation()
                    lines = [detail.description, "\(detail.originalAmount) \(detail.currency)", "\(detail.balance) \(detail.currency)", detail.status]
                }
            } catch is CancellationError { } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

#if DEBUG
private struct FinancePreviewRepository: GuardianFinanceRepository {
    func summary(school: String, student: String, year: String?) async throws -> FinanceSummary {
        let y = FinanceYear(id: "year", name: "2026")
        return FinanceSummary(academicYears: [y], academicYear: y, summary: FinanceTotals(
            totalObligations: "0", totalPaid: "0", totalAdjusted: "0", balance: "0", overdueAmount: "0", overdueCount: 0))
    }
    func obligations(school: String, student: String, year: String?, status: String?, page: Int) async throws -> FinancePage<FinanceObligation> {
        FinancePage(data: [FinanceObligation(id: "charge", description: "Matrícula", originalAmount: "120.00",
            balance: "100.00", currency: "COP", status: "PENDING", totalPaid: "20.00", totalAdjusted: "0.00", dueAt: nil)],
            page: 1, limit: 20, total: 1)
    }
    func payments(school: String, student: String, year: String?, status: String?, page: Int) async throws -> FinancePage<FinancePayment> {
        FinancePage(data: [], page: 1, limit: 20, total: 0)
    }
    func obligation(school: String, student: String, id: String) async throws -> FinanceObligationDetail { throw HTTPClientError.invalidResponse }
    func payment(school: String, student: String, id: String) async throws -> FinancePaymentDetail { throw HTTPClientError.invalidResponse }
}
#Preview {
    NavigationStack {
        GuardianFinanceScreen(school: "school", user: "guardian", student: "student")
            .environment(\.guardianFinanceRepository, FinancePreviewRepository())
    }
}
#endif
