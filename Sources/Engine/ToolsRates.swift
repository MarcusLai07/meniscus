// The European Central Bank's daily rates for the Tools widget, from Frankfurter (frankfurter.dev): free, without a key.
// Nothing about the person or what they typed is sent.

import BarModel
import Foundation

public enum ToolsRates {
    /// Nil when it couldn't be reached, or said something else.
    public static func fetch() async -> MoneyRates? {
        guard let url = URL(string: "https://api.frankfurter.dev/v2/rates?base=EUR&providers=ECB") else { return nil }
        let setup = URLSessionConfiguration.ephemeral
        (setup.timeoutIntervalForRequest, setup.timeoutIntervalForResource) = (10, 15)
        let session = URLSession(configuration: setup)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, answer) = try? await session.data(from: url), (answer as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return MoneyRates(answer: data, fetched: Date())
    }
}
