import Foundation

enum SeedID {
    static let profile = UUID(uuidString: "aaaaaaaa-0000-0000-0000-000000000001")!
    static let settings = UUID(uuidString: "aaaaaaaa-0000-0000-0000-000000000002")!
    static let plan = UUID(uuidString: "aaaaaaaa-0000-0000-0000-000000000010")!
    /// Stands in for a template on sessions imported from Apple Health, which
    /// were never planned in Fittr.
    static let healthImport = UUID(uuidString: "aaaaaaaa-0000-0000-0000-000000000020")!

    static let gobletSquat = UUID(uuidString: "11111111-1111-1111-1111-111111111001")!
    static let romanianDeadlift = UUID(uuidString: "11111111-1111-1111-1111-111111111002")!
    static let chestPress = UUID(uuidString: "11111111-1111-1111-1111-111111111003")!
    static let oneArmRow = UUID(uuidString: "11111111-1111-1111-1111-111111111004")!
    static let shoulderPress = UUID(uuidString: "11111111-1111-1111-1111-111111111005")!
    static let latPulldown = UUID(uuidString: "11111111-1111-1111-1111-111111111006")!
    static let plank = UUID(uuidString: "11111111-1111-1111-1111-111111111007")!
    static let indoorCycling = UUID(uuidString: "11111111-1111-1111-1111-111111111008")!
    static let treadmillWalking = UUID(uuidString: "11111111-1111-1111-1111-111111111009")!
    static let walking = UUID(uuidString: "11111111-1111-1111-1111-111111111010")!
    static let swimming = UUID(uuidString: "11111111-1111-1111-1111-111111111011")!
    static let mobility = UUID(uuidString: "11111111-1111-1111-1111-111111111012")!

    static let mondayStrength = UUID(uuidString: "22222222-2222-2222-2222-222222222001")!
    static let tuesdayCardio = UUID(uuidString: "22222222-2222-2222-2222-222222222002")!
    static let wednesdayRecovery = UUID(uuidString: "22222222-2222-2222-2222-222222222003")!
    static let thursdayStrength = UUID(uuidString: "22222222-2222-2222-2222-222222222004")!
    static let fridaySwim = UUID(uuidString: "22222222-2222-2222-2222-222222222005")!
    static let saturdayOptional = UUID(uuidString: "22222222-2222-2222-2222-222222222006")!
    static let sundayRest = UUID(uuidString: "22222222-2222-2222-2222-222222222007")!

    /// A walk offered when swapping a day's workout. It belongs to no weekday,
    /// so the plan never schedules it by itself.
    static let walkSwap = UUID(uuidString: "22222222-2222-2222-2222-222222222101")!

    static let recurrenceGroup = UUID(uuidString: "33333333-3333-3333-3333-333333333001")!
}
