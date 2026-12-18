import Foundation

// Financial requests carry institution and session headers. Never forward them.
final class FinanceRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = FinanceRedirectGuard()

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

nonisolated struct FinanceYear: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
}
nonisolated struct FinanceTotals: Decodable, Sendable {
    let totalObligations: String
    let totalPaid: String
    let totalAdjusted: String
    let balance: String
    let overdueAmount: String
    let overdueCount: Int
}
nonisolated struct FinanceSummary: Decodable, Sendable {
    let academicYears: [FinanceYear]
    let academicYear: FinanceYear?
    let summary: FinanceTotals
}
nonisolated struct FinanceObligation: Decodable, Identifiable, Sendable {
    let id: String
    let description: String
    let originalAmount: String
    let balance: String
    let currency: String
    let status: String
    let totalPaid: String
    let totalAdjusted: String
    let dueAt: String?
}
nonisolated struct FinancePayment: Decodable, Identifiable, Sendable {
    let id: String
    let amount: String
    let currency: String
    let paymentDate: String
    let status: String
    let method: String
}
nonisolated struct FinancePage<Item: Decodable & Sendable>: Decodable, Sendable {
    let data: [Item]
    let page: Int
    let limit: Int
    let total: Int
}
nonisolated struct FinanceAllocation: Decodable, Sendable {
    let chargeId: String
    let concept: String
    let amount: String
    let balance: String
}
nonisolated struct FinancePaymentDetail: Decodable, Sendable {
    let payment: FinancePayment
    let allocations: [FinanceAllocation]
}
nonisolated struct FinanceObligationDetail: Decodable, Sendable {
    let id: String
    let description: String
    let originalAmount: String
    let balance: String
    let currency: String
    let status: String
    let totalPaid: String
    let totalAdjusted: String
}
nonisolated protocol GuardianFinanceRepository: Sendable {
    func summary(school: String, student: String, year: String?) async throws -> FinanceSummary
    func obligations(school: String, student: String, year: String?, status: String?, page: Int) async throws -> FinancePage<FinanceObligation>
    func payments(school: String, student: String, year: String?, status: String?, page: Int) async throws -> FinancePage<FinancePayment>
    func obligation(school: String, student: String, id: String) async throws -> FinanceObligationDetail
    func payment(school: String, student: String, id: String) async throws -> FinancePaymentDetail
}
nonisolated struct RemoteGuardianFinanceRepository: GuardianFinanceRepository {
    let http: any HTTPClient
    let auth: any AuthenticationRepository
    private func financeRead<T: Decodable & Sendable>(_ school: String, _ student: String, _ path: String,
        _ query: [URLQueryItem] = []) async throws -> T {
        guard !school.isEmpty, !student.isEmpty else { throw HTTPClientError.invalidResponse }
        return try await http.send(APIRequest(path: "guardian-portal/finance/students/\(student)/\(path)",
            method: .get, bearerToken: try await auth.validAccessToken(),
            headers: ["X-School-Id": school], queryItems: query), as: T.self)
    }
    private func financeQuery(_ year: String?, _ status: String? = nil, _ page: Int? = nil,
        payment: Bool = false) -> [URLQueryItem] {
        var query: [URLQueryItem] = []
        if let year { query.append(.init(name: "academicYearId", value: year)) }
        if let status { query.append(.init(name: payment ? "paymentStatus" : "status", value: status)) }
        if let page { query.append(.init(name: "page", value: String(page))) }
        return query
    }
    func summary(school: String, student: String, year: String?) async throws -> FinanceSummary {
        try await financeRead(school, student, "summary", financeQuery(year))
    }
    func obligations(school: String, student: String, year: String?, status: String?, page: Int) async throws -> FinancePage<FinanceObligation> {
        try await financeRead(school, student, "obligations", financeQuery(year, status, page))
    }
    func payments(school: String, student: String, year: String?, status: String?, page: Int) async throws -> FinancePage<FinancePayment> {
        try await financeRead(school, student, "payments", financeQuery(year, status, page, payment: true))
    }
    func obligation(school: String, student: String, id: String) async throws -> FinanceObligationDetail {
        try await financeRead(school, student, "obligations/\(id)")
    }
    func payment(school: String, student: String, id: String) async throws -> FinancePaymentDetail {
        try await financeRead(school, student, "payments/\(id)")
    }
}

nonisolated struct FinanceCurrencyTotals: Identifiable, Sendable {
    let id: String
    var obligations = Decimal.zero
    var paid = Decimal.zero
    var adjusted = Decimal.zero
    var balance = Decimal.zero
    var overdue = Decimal.zero
}

nonisolated func financeCurrencyTotals(repository: any GuardianFinanceRepository, school: String,
    student: String, year: String) async throws -> [FinanceCurrencyTotals] {
    var totals: [String: FinanceCurrencyTotals] = [:]
    var seen: Set<String> = []
    var page = 1
    var expected: Int?
    while true {
        try Task.checkCancellation()
        guard page <= 100 else { throw HTTPClientError.invalidResponse }
        let result = try await repository.obligations(school: school, student: student, year: year, status: nil, page: page)
        if let expected, expected != result.total { throw HTTPClientError.invalidResponse }
        expected = result.total
        guard result.page == page, (0...10_000).contains(result.total), result.limit > 0,
              result.data.count <= result.limit,
              !result.data.isEmpty || seen.count == result.total else { throw HTTPClientError.invalidResponse }
        for row in result.data {
            guard seen.insert(row.id).inserted else { throw HTTPClientError.invalidResponse }
            if row.status == "CANCELLED" { continue }
            func amount(_ value: String) throws -> Decimal {
                guard value.range(of: #"^-?[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil,
                      let decimal = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")) else {
                    throw HTTPClientError.invalidResponse
                }
                return decimal
            }
            var total = totals[row.currency] ?? FinanceCurrencyTotals(id: row.currency)
            total.obligations += try amount(row.originalAmount)
            total.paid += try amount(row.totalPaid)
            total.adjusted += try amount(row.totalAdjusted)
            total.balance += try amount(row.balance)
            if row.status == "OVERDUE" { total.overdue += try amount(row.balance) }
            totals[row.currency] = total
        }
        guard seen.count <= result.total else { throw HTTPClientError.invalidResponse }
        if seen.count == result.total { break }
        page += 1
    }
    return totals.values.sorted { $0.id < $1.id }
}
