import Foundation
import Observation

/// The household's name and its members.
@Observable
final class HouseholdRepository {
    struct Snapshot: Sendable, Equatable {
        var household: HouseholdRecord
        var members: [MemberRecord]
    }

    private(set) var state = Loadable<Snapshot>()
    private(set) var refreshedAt: Date?
    private let data: DataService

    init(data: DataService) {
        self.data = data
    }

    func refresh() async {
        guard !state.isLoading else { return }
        state.isLoading = true
        defer { state.isLoading = false }
        do {
            let household: HouseholdRecord
            do {
                household = try await data.client.from("household")
                    .select(HouseholdRecord.columns)
                    .eq("id", value: data.member.householdId.uuidString.lowercased())
                    .single()
                    .execute()
                    .value
            } catch {
                throw DataError.from(error)
            }
            let members = try await data.rows(
                MemberRecord.self, from: "member", columns: MemberRecord.columns,
                orderBy: "display_name"
            )
            state.value = Snapshot(household: household, members: members)
            state.error = nil
            refreshedAt = .now
        } catch {
            state.error = DataError.from(error)
        }
    }

    /// The display name for a member id ("You" for the signed-in member).
    func name(for memberId: UUID?) -> String? {
        guard let memberId else { return nil }
        if memberId == data.member.id { return "You" }
        return state.value?.members.first { $0.id == memberId }?.displayName
    }
}
