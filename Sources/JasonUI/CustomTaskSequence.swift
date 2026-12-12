import Foundation

struct CustomTaskSequence {
    enum Step {
        case task(AsphaltTaskType, repeatCount: Int)
        case wait(seconds: Int)

        var executionSteps: [ExecutionStep] {
            switch self {
            case .task(let task, let count): Array(repeating: .task(task), count: count)
            case .wait(let seconds): [.wait(seconds)]
            }
        }
    }

    enum ExecutionStep: Codable {
        case task(AsphaltTaskType)
        case wait(Int)

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let seconds = try? container.decode(Int.self) {
                self = .wait(seconds)
            } else {
                self = .task(try container.decode(AsphaltTaskType.self))
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .task(let task): try container.encode(task.rawValue)
            case .wait(let seconds): try container.encode(seconds)
            }
        }
    }

    struct ParseResult {
        let sequence: [Step]?
        let error: String?
    }

    private indirect enum Node {
        case task(AsphaltTaskType, Int)
        case wait(Int, Int)
        case group([Node], Int)
        case preset([ExecutionStep], Int)
    }

    private enum ParseError: LocalizedError {
        case expectedTask
        case expectedClosingParenthesis
        case invalidRepeatCount
        case invalidWaitDuration
        case unexpectedCharacter(Character)
        case tooLong
        case tooManySteps

        var errorDescription: String? {
            switch self {
            case .expectedTask: "Use lowercase task names or uppercase saved Job names, separated by +."
            case .expectedClosingParenthesis: "Add a closing parenthesis."
            case .invalidRepeatCount: "Repeat counts must be between 1 and 1,000."
            case .invalidWaitDuration: "Wait durations must be between 1 and 86,400 seconds."
            case .unexpectedCharacter(let character): "Unexpected character: \(character)"
            case .tooLong: "The sequence is too long."
            case .tooManySteps: "The sequence is too large. Use at most 1,000 actions and waits combined, and 24 hours of total wait time."
            }
        }
    }

    static func parse(_ source: String, presets: [AsphaltJobPreset] = []) -> ParseResult {
        guard source.count <= 200 else {
            return ParseResult(sequence: nil, error: ParseError.tooLong.localizedDescription)
        }
        do {
            var parser = Parser(source, presets: presets)
            let nodes = try parser.parse()
            var steps: [Step] = []
            var totalSteps = 0
            var totalWaitSeconds = 0
            try flatten(nodes, into: &steps, totalSteps: &totalSteps, totalWaitSeconds: &totalWaitSeconds)
            guard !steps.isEmpty else { throw ParseError.expectedTask }
            return ParseResult(sequence: steps, error: nil)
        } catch {
            return ParseResult(sequence: nil, error: error.localizedDescription)
        }
    }

    private static func flatten(
        _ nodes: [Node],
        into steps: inout [Step],
        totalSteps: inout Int,
        totalWaitSeconds: inout Int
    ) throws {
        for node in nodes {
            switch node {
            case .task(let task, let count):
                steps.append(.task(task, repeatCount: count))
                totalSteps += count
            case .wait(let seconds, let count):
                totalSteps += count
                for _ in 0..<count {
                    steps.append(.wait(seconds: seconds))
                    totalWaitSeconds += seconds
                }
            case .preset(let plan, let repetitions):
                totalSteps += plan.count * repetitions
                guard totalSteps <= 1_000 else { throw ParseError.tooManySteps }
                for _ in 0..<repetitions {
                    for step in plan {
                        switch step {
                        case .task(let task): steps.append(.task(task, repeatCount: 1))
                        case .wait(let seconds):
                            totalWaitSeconds += seconds
                            steps.append(.wait(seconds: seconds))
                        }
                    }
                }
            case .group(let children, let repetitions):
                for _ in 0..<repetitions {
                    try flatten(
                        children,
                        into: &steps,
                        totalSteps: &totalSteps,
                        totalWaitSeconds: &totalWaitSeconds
                    )
                }
            }
            if totalSteps > 1_000 || totalWaitSeconds > 86_400 {
                throw ParseError.tooManySteps
            }
        }
    }

    private struct Parser {
        private let characters: [Character]
        private var index = 0
        private let presets: [(name: [Character], steps: [ExecutionStep])]

        init(_ source: String, presets: [AsphaltJobPreset]) {
            characters = Array(source.replacingOccurrences(of: "×", with: "x"))
            self.presets = presets.map {
                (Array($0.name.uppercased().replacingOccurrences(of: "×", with: "x")), $0.steps)
            }.sorted { $0.name.count > $1.name.count }
        }

        mutating func parse() throws -> [Node] {
            skipWhitespace()
            let result = try parseSequence(nested: false, depth: 0)
            skipWhitespace()
            guard index == characters.count else {
                throw ParseError.unexpectedCharacter(characters[index])
            }
            return result
        }

        private mutating func parseSequence(nested: Bool, depth: Int) throws -> [Node] {
            guard depth <= 8 else { throw ParseError.tooLong }
            var nodes = [try parseTerm(depth: depth)]
            while true {
                skipWhitespace()
                guard peek == "+" else { break }
                index += 1
                skipWhitespace()
                nodes.append(try parseTerm(depth: depth))
            }
            if nested {
                skipWhitespace()
                guard peek == ")" else { throw ParseError.expectedClosingParenthesis }
                index += 1
            }
            return nodes
        }

        private mutating func parseTerm(depth: Int) throws -> Node {
            skipWhitespace()
            let base: Node
            if peek == "(" {
                index += 1
                skipWhitespace()
                let children = try parseSequence(nested: true, depth: depth + 1)
                base = .group(children, 1)
            } else if let plan = readPreset() {
                base = .preset(plan, 1)
            } else {
                let name = readIdentifier()
                if name == "wait" {
                    skipWhitespace()
                    let digits = readDigits()
                    guard let seconds = Int(digits), (1...86_400).contains(seconds) else {
                        throw ParseError.invalidWaitDuration
                    }
                    base = .wait(seconds, 1)
                } else if let task = taskType(named: name) {
                    base = .task(task, 1)
                } else {
                    throw ParseError.expectedTask
                }
            }

            skipWhitespace()
            guard peek == "x" || peek == "X" else { return base }
            index += 1
            skipWhitespace()
            let digits = readDigits()
            guard let count = Int(digits), (1...1_000).contains(count) else {
                throw ParseError.invalidRepeatCount
            }
            switch base {
            case .task(let task, _): return .task(task, count)
            case .wait(let seconds, _): return .wait(seconds, count)
            case .group(let children, _): return .group(children, count)
            case .preset(let plan, _): return .preset(plan, count)
            }
        }

        private mutating func readPreset() -> [ExecutionStep]? {
            for preset in presets where preset.name.contains(where: \.isUppercase) {
                for quoted in [true, false] {
                    let token = quoted ? ["\""] + preset.name + ["\""] : preset.name
                    guard !token.isEmpty, characters[index...].starts(with: token) else { continue }
                    var end = index + token.count
                    while end < characters.count && characters[end].isWhitespace { end += 1 }
                    if end < characters.count, !["x", "X", "+", ")"].contains(characters[end]) { continue }
                    if end < characters.count, ["x", "X"].contains(characters[end]),
                       characters.dropFirst(end + 1).first(where: { !$0.isWhitespace })?.isNumber != true {
                        continue
                    }
                    index = end
                    return preset.steps
                }
            }
            return nil
        }

        private func taskType(named name: String) -> AsphaltTaskType? {
            switch name {
            case "event": .event
            case "ad", "ads", "refill", "refillads", "refill_ads": .refillAds
            case "reset": .reset
            case "packs", "pack": .packs
            case "start", "startgame", "start_game": .startGame
            case "route": .route
            case "close", "closegame", "close_game": .closeGame
            case "window": .window
            case "gamemode", "game_mode", "mute": .gameMode
            default: nil
            }
        }

        private var peek: Character? {
            index < characters.count ? characters[index] : nil
        }

        private mutating func skipWhitespace() {
            while peek?.isWhitespace == true { index += 1 }
        }

        private mutating func readIdentifier() -> String {
            let start = index
            while let character = peek, character.isLetter || character == "_" {
                index += 1
            }
            return String(characters[start..<index])
        }

        private mutating func readDigits() -> String {
            let start = index
            while let character = peek, character.isNumber { index += 1 }
            return String(characters[start..<index])
        }
    }
}
