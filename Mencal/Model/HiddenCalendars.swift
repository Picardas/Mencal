import CryptoKit
import Foundation

/// How a calendar is found again: its identifier, and its account and title as EventKit gives them
/// (raw, not `DisplayText`'s cleaned form, so a key saved by an earlier version still matches).
nonisolated struct CalendarIdentity: Sendable, Hashable {
    let id: String
    /// Its account's identifier (`EKSource.sourceIdentifier`); two accounts can share a name.
    let sourceID: String
    let account: String
    let title: String

    var nameKey: String { HiddenCalendars.nameKey(account: account, title: title) }
}

/// Hidden calendars stored by identifier plus salted SHA-256 hashes of account and title so
/// resyncs that regenerate identifiers keep calendars hidden without storing plaintext names.
///
/// Orphaned records adopt a current calendar only on a unique unclaimed match (by `sourceID`+title,
/// then account+title), prune after `orphanRetention` (30 days), and legacy keys migrate on load.
nonisolated struct HiddenCalendars: Sendable, Equatable {
    static let orphanRetention: TimeInterval = 30 * 86_400
    private static let lastSeenRefreshInterval: TimeInterval = 86_400

    struct Record: Sendable, Equatable {
        /// Nil for a legacy name-only entry until a calendar adopts it.
        var id: String?
        var sourceTitleHash: String?
        var nameHash: String?
        var lastSeen: Int?
        var isLegacy = false

        mutating func fill(from calendar: CalendarIdentity, salt: Data, now: Date) {
            id = calendar.id
            sourceTitleHash = HiddenCalendars.sourceTitleHash(for: calendar, salt: salt)
            nameHash = HiddenCalendars.nameHash(for: calendar, salt: salt)
            isLegacy = false
            if let lastSeen,
               now.timeIntervalSince1970 - TimeInterval(lastSeen) < HiddenCalendars.lastSeenRefreshInterval {
                return
            }
            lastSeen = Int(now.timeIntervalSince1970)
        }

        /// The one calendar in `prehashed` this record names: by account identifier and title, else
        /// by account name and title; nil when none or several match.
        func uniqueMatch(
            in prehashed: [(calendar: CalendarIdentity, sourceTitleHash: String?, nameHash: String)]
        ) -> CalendarIdentity? {
            if let sourceTitleHash {
                let bySource = prehashed.filter { $0.sourceTitleHash == sourceTitleHash }
                if !bySource.isEmpty { return bySource.count == 1 ? bySource[0].calendar : nil }
            }
            guard let nameHash else { return nil }
            let byName = prehashed.filter { $0.nameHash == nameHash }
            return byName.count == 1 ? byName[0].calendar : nil
        }

        func names(_ calendar: CalendarIdentity, salt: Data) -> Bool {
            if let sourceTitleHash,
               let candidate = HiddenCalendars.sourceTitleHash(for: calendar, salt: salt),
               sourceTitleHash == candidate {
                return true
            }
            guard let nameHash else { return false }
            return nameHash == HiddenCalendars.nameHash(for: calendar, salt: salt)
        }
    }

    private(set) var records: [Record]
    private(set) var salt: Data

    init(records: [Record] = [], salt: Data = makeSalt()) {
        self.records = records
        self.salt = salt
    }

    /// The identifiers the records hold, whether or not those calendars still exist.
    var ids: Set<String> { Set(records.compactMap(\.id)) }

    /// How a calendar is recognized by name in 1.1.2's old lists: its account and title.
    static func nameKey(account: String, title: String) -> String {
        "\(account)\u{1F}\(title)"
    }

    // MARK: - Against the calendars there are now

    /// What the records say about `calendars`: the identifiers hidden now, and the records as they
    /// should be kept (hashes and `lastSeen` filled in, legacy keys of claimed calendars dropped,
    /// orphans adopted). When `updateRecords` is `false`, claimed records skip SHA-256 rehashing.
    private func resolved(
        with calendars: [CalendarIdentity],
        now: Date,
        updateRecords: Bool
    ) -> (hiddenIDs: Set<String>, records: [Record]) {
        let byID = Dictionary(calendars.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var records = records
        var claimed = Set<String>()
        var hasLegacy = false
        var hasUnclaimed = false

        // A record whose calendar is there claims it, and takes its current hashes when reconciling.
        for index in records.indices {
            if records[index].isLegacy { hasLegacy = true }
            guard let id = records[index].id, let calendar = byID[id] else {
                hasUnclaimed = true
                continue
            }
            claimed.insert(id)
            if updateRecords {
                records[index].fill(from: calendar, salt: salt, now: now)
            }
        }
        // An old name key for a calendar already claimed by identifier is that calendar's own.
        if hasLegacy {
            let claimedNames = Set(claimed.compactMap { byID[$0].map { Self.nameHash(for: $0, salt: salt) } })
            records.removeAll { $0.isLegacy && $0.nameHash.map(claimedNames.contains) == true }
        }
        // Only then do the orphans adopt, each a calendar of its own.
        if hasUnclaimed {
            let freeHashed = calendars
                .filter { !claimed.contains($0.id) }
                .map { ($0, Self.sourceTitleHash(for: $0, salt: salt), Self.nameHash(for: $0, salt: salt)) }
            for index in records.indices {
                if let id = records[index].id, claimed.contains(id) { continue }
                let remaining = freeHashed.filter { !claimed.contains($0.0.id) }
                guard let match = records[index].uniqueMatch(in: remaining) else { continue }
                claimed.insert(match.id)
                if updateRecords {
                    records[index].fill(from: match, salt: salt, now: now)
                }
            }
        }
        return (claimed, records)
    }

    /// The identifiers of the calendars in `calendars` that are hidden now.
    func hiddenIDs(among calendars: [CalendarIdentity]) -> Set<String> {
        guard !records.isEmpty, !calendars.isEmpty else { return [] }
        return resolved(with: calendars, now: Date(), updateRecords: false).hiddenIDs
    }

    /// After a sync, the records as they should be kept; nil when nothing changes, and for an
    /// empty list, which a sync in progress can briefly report.
    func reconciled(with calendars: [CalendarIdentity], now: Date = Date()) -> HiddenCalendars? {
        guard !calendars.isEmpty else { return nil }
        let (claimed, records) = resolved(with: calendars, now: now, updateRecords: true)
        let nowTimestamp = Int(now.timeIntervalSince1970)
        var kept: [Record] = []
        kept.reserveCapacity(records.count)
        for var record in records {
            if let id = record.id, claimed.contains(id) {
                kept.append(record)
                continue
            }
            if let lastSeen = record.lastSeen {
                if now.timeIntervalSince1970 - TimeInterval(lastSeen) < Self.orphanRetention {
                    kept.append(record)
                }
            } else {
                record.lastSeen = nowTimestamp
                kept.append(record)
            }
        }
        return kept == self.records ? nil : HiddenCalendars(records: kept, salt: salt)
    }

    /// Hides or shows `calendar`, given the calendars there are now. Either way its own record goes,
    /// and so does every orphan that names it (an old name would otherwise hide it, or a later
    /// same-named calendar, again). A same-named calendar that's there keeps its own record.
    mutating func setHidden(
        _ hidden: Bool,
        calendar: CalendarIdentity,
        among calendars: [CalendarIdentity],
        now: Date = Date()
    ) {
        let present = Set(calendars.map(\.id))
        // With no list (mid-sync), nothing can be told apart: only its own record goes.
        let isOrphan = { (record: Record) in
            !present.isEmpty && (record.id.map { !present.contains($0) } ?? true)
        }
        records.removeAll { $0.id == calendar.id || isOrphan($0) && $0.names(calendar, salt: salt) }
        guard hidden else { return }
        var record = Record()
        record.fill(from: calendar, salt: salt, now: now)
        records.append(record)
    }

    // MARK: - Stored

    init(defaults: UserDefaults) {
        let storedSalt = defaults.data(forKey: PrefKey.hiddenCalendarsSalt)
        let hasSalt = storedSalt?.isEmpty == false
        let salt = hasSalt ? storedSalt! : Self.makeSalt()
        let hasLegacyIDs = defaults.object(forKey: PrefKey.hiddenCalendarIDs) != nil
        let hasLegacyNames = defaults.object(forKey: PrefKey.hiddenCalendarNames) != nil
        let hasLegacyKeys = hasLegacyIDs || hasLegacyNames
        let oldIDs = Set(defaults.stringArray(forKey: PrefKey.hiddenCalendarIDs) ?? [])
        let oldNames = Set(defaults.stringArray(forKey: PrefKey.hiddenCalendarNames) ?? [])

        if let stored = defaults.array(forKey: PrefKey.hiddenCalendars) as? [[String: String]] {
            let hasPlaintext = stored.contains {
                $0["sourceID"] != nil || $0["account"] != nil || $0["title"] != nil
            }
            var records = stored.map { Self.record(from: $0, salt: salt) }
            if hasLegacyKeys && (hasPlaintext || !hasSalt) {
                // Honor 1.1.2's lists if a downgrade edited them before upgrading.
                let v12IDs = Set(stored.compactMap { $0["id"] })
                let v12Names = Set(stored.compactMap { dict -> String? in
                    guard let account = dict["account"], let title = dict["title"] else { return nil }
                    return Self.nameKey(account: account, title: title)
                })
                if v12IDs != oldIDs || v12Names != oldNames {
                    records = Self.migrated(ids: oldIDs, names: oldNames, known: records, salt: salt)
                }
            }
            self.init(records: records, salt: salt)
            if hasPlaintext || hasLegacyKeys || !hasSalt {
                save(to: defaults)
            }
            return
        }

        if hasLegacyKeys {
            let records = Self.migrated(ids: oldIDs, names: oldNames, known: [], salt: salt)
            self.init(records: records, salt: salt)
            save(to: defaults)
            return
        }

        self.init(records: [], salt: salt)
    }

    func save(to defaults: UserDefaults) {
        defaults.set(salt, forKey: PrefKey.hiddenCalendarsSalt)
        defaults.set(records.map(Self.plist(of:)), forKey: PrefKey.hiddenCalendars)
        defaults.removeObject(forKey: PrefKey.hiddenCalendarIDs)
        defaults.removeObject(forKey: PrefKey.hiddenCalendarNames)
    }

    /// 1.1.2's old lists as records: each identifier a record (with what's known about it), each key
    /// no known record carries a legacy record.
    private static func migrated(ids: Set<String>, names: Set<String>, known: [Record], salt: Data) -> [Record] {
        var records = ids.sorted().map { id in known.first { $0.id == id } ?? Record(id: id) }
        let carried = Set(records.compactMap(\.nameHash))
        for key in names.sorted() {
            let parts = key.split(separator: "\u{1F}", maxSplits: 1, omittingEmptySubsequences: false)
            let account = String(parts.first ?? "")
            let title = parts.count > 1 ? String(parts[1]) : ""
            let hash = nameHash(account: account, title: title, salt: salt)
            guard !carried.contains(hash) else { continue }
            if let orphan = known.first(where: { $0.id == nil && $0.nameHash == hash }) {
                records.append(orphan)
            } else {
                records.append(Record(nameHash: hash, isLegacy: true))
            }
        }
        return records
    }

    private static func plist(of record: Record) -> [String: String] {
        var plist: [String: String] = [:]
        plist["id"] = record.id
        plist["sourceTitleHash"] = record.sourceTitleHash
        plist["nameHash"] = record.nameHash
        plist["lastSeen"] = record.lastSeen.map(String.init)
        if record.isLegacy { plist["legacy"] = "1" }
        return plist
    }

    private static func record(from plist: [String: String], salt: Data) -> Record {
        var sourceTitleHash = plist["sourceTitleHash"]
        var nameHash = plist["nameHash"]
        if let title = plist["title"] {
            if sourceTitleHash == nil, let sourceID = plist["sourceID"], !sourceID.isEmpty {
                sourceTitleHash = self.sourceTitleHash(sourceID: sourceID, title: title, salt: salt)
            }
            if nameHash == nil, let account = plist["account"] {
                nameHash = self.nameHash(account: account, title: title, salt: salt)
            }
        }
        return Record(
            id: plist["id"],
            sourceTitleHash: sourceTitleHash,
            nameHash: nameHash,
            lastSeen: plist["lastSeen"].flatMap(Int.init),
            isLegacy: plist["legacy"] == "1"
        )
    }

    // MARK: - Salted hashing

    private static func makeSalt() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    private static func sourceTitleHash(for calendar: CalendarIdentity, salt: Data) -> String? {
        guard !calendar.sourceID.isEmpty else { return nil }
        return sourceTitleHash(sourceID: calendar.sourceID, title: calendar.title, salt: salt)
    }

    private static func sourceTitleHash(sourceID: String, title: String, salt: Data) -> String {
        digest([sourceID, title], domain: 0x01, salt: salt)
    }

    private static func nameHash(for calendar: CalendarIdentity, salt: Data) -> String {
        nameHash(account: calendar.account, title: calendar.title, salt: salt)
    }

    private static func nameHash(account: String, title: String, salt: Data) -> String {
        digest([account, title], domain: 0x02, salt: salt)
    }

    private static let hexDigits = Array("0123456789abcdef".utf8)

    private static func digest(_ parts: [String], domain: UInt8, salt: Data) -> String {
        var hasher = SHA256()
        hasher.update(data: salt)
        hasher.update(data: [domain])
        for part in parts {
            let utf8 = Data(part.utf8)
            withUnsafeBytes(of: UInt64(utf8.count).littleEndian) { hasher.update(bufferPointer: $0) }
            hasher.update(data: utf8)
        }
        let digest = hasher.finalize()
        return String(unsafeUninitializedCapacity: 64) { buffer in
            var index = 0
            for byte in digest {
                buffer[index] = hexDigits[Int(byte >> 4)]
                buffer[index + 1] = hexDigits[Int(byte & 0x0F)]
                index += 2
            }
            return 64
        }
    }
}
