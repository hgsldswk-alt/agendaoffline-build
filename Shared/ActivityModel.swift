import Foundation
#if canImport(ActivityKit)
import ActivityKit

struct NextClientAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var clientName: String
        var service: String
        var start: Date
        var end: Date
        var remainingToday: Int
    }
    var businessName: String
}
#endif
