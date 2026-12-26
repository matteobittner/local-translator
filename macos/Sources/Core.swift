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
    var percent: Int?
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

/// One run of the program, usually a translation. Events arrive on the main queue.
final class Translation {
    private let process = Process()
    private var buffer = Data()
    private var cancelled = false
    private var finished = false

    func start(_ arguments: [String], input text: String = "", onEvent: @escaping (Event) -> Void) {
        let input = Pipe(), output = Pipe()
        process.executableURL = Core.program
        process.arguments = arguments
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
        if data.isEmpty, !finished, !cancelled {
            finished = true
            return onEvent(Event(type: "error", message: "The translation program stopped unexpectedly."))
        }
        buffer.append(data)
        while !cancelled, let end = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<end]
            let event = try? JSONDecoder().decode(Event.self, from: Data(line))
            buffer.removeSubrange(buffer.startIndex...end)
            if let event {
                finished = finished || event.type == "done" || event.type == "error"
                onEvent(event)
            }
        }
    }
}
