import Foundation

struct Language: Decodable {
    let code: String
    let name: String
}

struct Event: Decodable {
    let type: String
    var from: String?
    var to: String?
    var text: String?
    var code: String?
    var message: String?
}

/// Runs the shared `local-translator` program that ships inside the app.
enum Core {
    static let program = Bundle.main.url(forResource: "local-translator", withExtension: nil)
        ?? URL(fileURLWithPath: "/usr/local/bin/local-translator")

    static let languages: [Language] = {
        let process = Process()
        let output = Pipe()
        process.executableURL = program
        process.arguments = ["languages"]
        process.standardOutput = output
        guard (try? process.run()) != nil else { return [] }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return (try? JSONDecoder().decode([Language].self, from: data)) ?? []
    }()

    static func name(_ code: String) -> String {
        languages.first { $0.code == code }?.name ?? code
    }
}

/// One running translation. Events arrive on the main queue.
final class Translation {
    private let process = Process()
    private var buffer = Data()
    private var cancelled = false

    func start(text: String, from: String, to: String, alternative: String, model: String,
               onEvent: @escaping (Event) -> Void) {
        let input = Pipe(), output = Pipe()
        process.executableURL = Core.program
        process.arguments = ["translate", "--json", "--from", from, "--to", to, "--alt", alternative, "--model", model]
        process.standardInput = input
        process.standardOutput = output
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async { self?.receive(data, onEvent) }
        }
        do {
            try process.run()
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            onEvent(Event(type: "error", message: "The translation program could not be started."))
            return
        }
        DispatchQueue.global().async {
            try? input.fileHandleForWriting.write(contentsOf: Data(text.utf8))
            try? input.fileHandleForWriting.close()
        }
    }

    func cancel() {
        cancelled = true
        if process.isRunning { process.terminate() }
    }

    private func receive(_ data: Data, _ onEvent: (Event) -> Void) {
        buffer.append(data)
        while !cancelled, let end = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<end]
            let event = try? JSONDecoder().decode(Event.self, from: Data(line))
            buffer.removeSubrange(buffer.startIndex...end)
            if let event { onEvent(event) }
        }
    }
}
