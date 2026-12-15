import Foundation

struct VisualModel: Equatable {
    let id: String
    let speeds: [String]

    init?(_ record: [String: Any]) {
        guard let name = record["model"] as? String, !name.isEmpty,
              let modes = record["inputModalities"] as? [String], modes.contains("image") else { return nil }
        id = name
        let tiers = record["serviceTiers"] as? [[String: Any]] ?? []
        let supported = Set(tiers.compactMap { $0["id"] as? String })
        speeds = ["default"] + ["priority", "ultrafast"].filter(supported.contains)
    }

    static func select(_ models: [Self], preferred: String) -> Self? {
        let name = preferred.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return models.first { $0.id == name } }
        return models.first { $0.id == "gpt-6.2-sol" } ?? models.first
    }

    func tier(_ setting: String) -> String {
        let choice = setting == "fast" ? "priority" : setting
        return speeds.contains(choice) ? choice : "default"
    }
}
