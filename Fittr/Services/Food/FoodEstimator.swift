import Foundation

/// What an estimator is given about one food entry.
struct FoodEstimateRequest: Sendable, Equatable {
    var summary: String
    var notes: String
    var photoJPEG: Data?
}

struct FoodEstimate: Sendable, Equatable {
    var kcal: Double
    var kcalLow: Double
    var kcalHigh: Double
    var proteinGrams: Double
    var basis: String
}

enum FoodEstimateError: LocalizedError, Equatable {
    case notConfigured
    case invalidKey
    case rateLimited
    case declined
    case server(status: Int, message: String)
    case unreadable

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Add a Claude API key in Settings to estimate calories."
        case .invalidKey: "The Claude API key was rejected. Check it in Settings."
        case .rateLimited: "Claude is rate limiting requests. Try again in a minute."
        case .declined: "Claude declined to estimate this entry."
        case .server(let status, let message): "Estimate failed (\(status)): \(message)"
        case .unreadable: "The estimate came back in a form Fittr couldn't read."
        }
    }
}

protocol FoodEstimating: Sendable {
    var isConfigured: Bool { get }
    func estimate(_ request: FoodEstimateRequest) async throws -> FoodEstimate
}

/// Estimates one entry with the Claude Messages API, over plain HTTPS: there
/// is no official Swift SDK. The photo and text leave the phone for this call
/// and nothing else does.
struct ClaudeFoodEstimator: FoodEstimating {
    static let model = "claude-opus-5-5"
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    var apiKey: @Sendable () -> String? = { KeychainStore.claudeAPIKey }
    var session: URLSession = .shared

    var isConfigured: Bool { !(apiKey() ?? "").isEmpty }

    func estimate(_ request: FoodEstimateRequest) async throws -> FoodEstimate {
        guard let key = apiKey(), !key.isEmpty else { throw FoodEstimateError.notConfigured }
        let (data, response) = try await session.data(for: Self.urlRequest(for: request, apiKey: key))
        return try Self.parse(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static let systemPrompt = """
    You estimate the energy in one food-log entry for a person tracking a calorie deficit. \
    Each entry has a description they typed or dictated, optional notes, and often a photo \
    taken from above.

    Judge what was eaten from everything together. The photo is the best evidence of what \
    was on the plate and how much: count items and judge portion size against the plate, \
    cutlery or cup. Descriptions tend to understate, so where the photo shows more than the \
    description says, go with the photo. The notes say what a photo cannot, such as "ate \
    half", "left the butter", "shared" or "with milk", and they override the photo for what \
    was actually eaten. Include drinks, sauces, syrup, butter and cooking fat that are \
    visible or usual for the dish.

    Give your single best estimate in kcal, and a low and high figure that you would expect \
    the true value to fall between about four times in five: wide when the portion is \
    unclear, narrow for packaged or standard items. Give protein in grams. In "basis", say \
    in one short sentence what you assumed about items and portion, so the person can see \
    why the number is what it is and correct it. With too little to go on, still give your \
    best guess for a typical serving, with a wide range, and say so in the basis.
    """

    static func urlRequest(for request: FoodEstimateRequest, apiKey: String) throws -> URLRequest {
        var content: [[String: Any]] = []
        if let jpeg = request.photoJPEG {
            content.append([
                "type": "image",
                "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()],
            ])
        }
        var text = "Description: \(request.summary.isEmpty ? "(none given)" : request.summary)"
        if !request.notes.isEmpty { text += "\nNotes: \(request.notes)" }
        if request.photoJPEG == nil { text += "\nThere is no photo for this entry." }
        content.append(["type": "text", "text": text])

        let integer: [String: Any] = ["type": "integer"]
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "system": systemPrompt,
            "messages": [["role": "user", "content": content]],
            "output_config": [
                "effort": "medium",
                "format": [
                    "type": "json_schema",
                    "schema": [
                        "type": "object",
                        "properties": [
                            "kcal": integer,
                            "kcal_low": integer,
                            "kcal_high": integer,
                            "protein_g": integer,
                            "basis": ["type": "string"],
                        ],
                        "required": ["kcal", "kcal_low", "kcal_high", "protein_g", "basis"],
                        "additionalProperties": false,
                    ],
                ],
            ],
            // If a safety classifier declines the request, the API reruns it on
            // a fallback model inside the same call.
            "fallbacks": "default",
        ]

        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 120
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        urlRequest.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        urlRequest.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body)
        return urlRequest
    }

    static func parse(_ data: Data, status: Int) throws -> FoodEstimate {
        guard status == 200 else {
            let message = (try? JSONDecoder().decode(APIErrorEnvelope.self, from: data))?.error.message
            switch status {
            case 401, 403: throw FoodEstimateError.invalidKey
            case 429: throw FoodEstimateError.rateLimited
            default: throw FoodEstimateError.server(status: status, message: message ?? "no detail")
            }
        }
        guard let message = try? JSONDecoder().decode(MessageEnvelope.self, from: data) else {
            throw FoodEstimateError.unreadable
        }
        // A decline is a normal 200 response; its content is not an estimate.
        if message.stop_reason == "refusal" { throw FoodEstimateError.declined }
        guard
            let text = message.content.first(where: { $0.type == "text" })?.text,
            let payload = try? JSONDecoder().decode(Payload.self, from: Data(text.utf8)),
            payload.kcal >= 0
        else { throw FoodEstimateError.unreadable }
        let low = min(payload.kcal_low, payload.kcal)
        let high = max(payload.kcal_high, payload.kcal)
        return FoodEstimate(
            kcal: Double(payload.kcal),
            kcalLow: Double(max(0, low)),
            kcalHigh: Double(high),
            proteinGrams: Double(max(0, payload.protein_g)),
            basis: payload.basis.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private struct MessageEnvelope: Decodable {
        struct Block: Decodable {
            var type: String
            var text: String?
        }
        var content: [Block]
        var stop_reason: String?
    }

    private struct APIErrorEnvelope: Decodable {
        struct Detail: Decodable { var message: String }
        var error: Detail
    }

    private struct Payload: Decodable {
        var kcal: Int
        var kcal_low: Int
        var kcal_high: Int
        var protein_g: Int
        var basis: String
    }
}

/// Stands in for Claude in UI tests: instant, offline, and always the same.
struct MockFoodEstimator: FoodEstimating {
    var isConfigured: Bool { true }

    func estimate(_ request: FoodEstimateRequest) async throws -> FoodEstimate {
        FoodEstimate(kcal: 400, kcalLow: 350, kcalHigh: 450, proteinGrams: 12, basis: "Test estimate.")
    }
}
