import Foundation
import Observation

// ScanStore is a tiny local JSON store. Writes are batched on a background
// queue so the main thread never stalls. We deliberately don't use
// SwiftData/CoreData yet — scans are flat records and there are at most a
// few hundred per user for the forseeable future. If that changes, swap the
// underlying storage without touching the public API.
@Observable
@MainActor
final class ScanStore {
    private(set) var records: [ScanRecord] = []

    private let url: URL
    private let queue = DispatchQueue(label: "com.pukka.scanstore", qos: .utility)

    init() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.url = dir.appendingPathComponent("scans.json")
        load()
    }

    func append(_ record: ScanRecord) {
        records.insert(record, at: 0) // newest first for the History list
        save()
    }

    func delete(_ record: ScanRecord) {
        records.removeAll { $0.id == record.id }
        save()
    }

    func clear() {
        records.removeAll()
        save()
    }

    // MARK: - Persistence

    private func load() {
        queue.async { [url] in
            guard let data = try? Data(contentsOf: url),
                  let decoded = try? JSONDecoder.pukka.decode([ScanRecord].self, from: data)
            else { return }
            Task { @MainActor in
                self.records = decoded
            }
        }
    }

    private func save() {
        let snapshot = records
        queue.async { [url] in
            guard let data = try? JSONEncoder.pukka.encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}

extension JSONEncoder {
    static let pukka: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()
}

extension JSONDecoder {
    static let pukka: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
