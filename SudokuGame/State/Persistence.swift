//
//  Persistence.swift
//  SudokuGame / State
//
//  本地持久化协议：UserDefaults 实现 + 内存实现（用于预览 / 单测）。
//  数据策略：当前版本只使用本机存储，不执行远端同步。
//

import Foundation

public protocol KeyValueStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
    func removeObject(forKey key: String)
}

public final class UserDefaultsStore: KeyValueStore {
    private let defaults: UserDefaults
    public init(suiteName: String? = nil) {
        if let suiteName, let d = UserDefaults(suiteName: suiteName) { defaults = d }
        else { defaults = .standard }
    }
    public func data(forKey key: String) -> Data? { defaults.data(forKey: key) }
    public func set(_ data: Data?, forKey key: String) {
        if let data { defaults.set(data, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
    public func removeObject(forKey key: String) { defaults.removeObject(forKey: key) }
}

public final class MemoryStore: KeyValueStore {
    private var storage: [String: Data] = [:]
    public init() {}
    public func data(forKey key: String) -> Data? { storage[key] }
    public func set(_ data: Data?, forKey key: String) { storage[key] = data }
    public func removeObject(forKey key: String) { storage.removeValue(forKey: key) }
}

public enum StoreKeys {
    public static let settings = "sudoku.v1.settings"
    public static let save = "sudoku.v1.activeSave"
    public static let stats = "sudoku.v1.stats"
    public static let dailyRecords = "sudoku.v1.dailyRecords"
    public static let recentPuzzleIds = "sudoku.v1.recentPuzzleIds"
    public static let seenVariantKeys = "sudoku.v1.seenVariantKeys"
    static let all = [settings, save, stats, dailyRecords, recentPuzzleIds, seenVariantKeys, "sudoku.v1.bonusMistakes"]
}

public struct DailyRecordsFile: Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var dailyRecords: [String: DailyRecord]

    public init(dailyRecords: [String: DailyRecord] = [:]) {
        self.dailyRecords = dailyRecords
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        dailyRecords = try c.decode([String: DailyRecord].self, forKey: .dailyRecords)
    }
}

/// 本地仓库：负责 JSON 编解码与版本迁移。
public final class LocalRepository {
    public let store: KeyValueStore
    // 对局包含整段操作历史，无需为每个 CellChange 的键排序。其他文件维持原格式。
    private let saveEncoder = JSONEncoder()
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(store: KeyValueStore) {
        self.store = store
        encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        decoder = JSONDecoder()
    }

    private struct Header: Decodable {
        let schemaVersion: Int?
    }
    private struct SaveHeader: Decodable {
        let schemaVersion: Int?
        let puzzleVersion: Int?

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: SaveData.CodingKeys.self)
            // 独立读取两层版本：即使新版改变其中一项的类型，仍能保护另一项。
            schemaVersion = try? fields.decode(Int.self, forKey: .schemaVersion)
            puzzleVersion = try? fields.decode(Header.self, forKey: .puzzle).schemaVersion
        }
    }
    private(set) var recoveryMessages: [String] = []
    private var protectedKeys: Set<String> = []

    func reset() {
        for key in StoreKeys.all {
            store.removeObject(forKey: key)
            store.removeObject(forKey: key + ".damaged")
        }
        protectedKeys.removeAll()
        recoveryMessages.removeAll()
    }

    // MARK: 设置
    public func loadSettings() -> AppSettings {
        decode(AppSettings.self, StoreKeys.settings) ?? AppSettings()
    }
    public func saveSettings(_ settings: AppSettings) { encode(settings, StoreKeys.settings) }

    // MARK: 存档
    public func loadSave(bank: PuzzleBank = .empty) -> SaveData? {
        loadValidatedSave(lookup: bank.puzzle(id:))?.save
    }

    func loadValidatedSave(lookup: (String) -> Puzzle?) -> ValidatedSave? {
        var validated: ValidatedSave?
        let save = decode(SaveData.self, StoreKeys.save) { save in
            guard let source = save.puzzle ?? lookup(save.puzzleId) else { return false }
            validated = ValidatedSave(save, for: source)
            return validated != nil
        }
        return save == nil ? nil : validated
    }
    public func saveGame(_ save: SaveData?) {
        if let save { encode(save, StoreKeys.save) }
        else if !isProtected(StoreKeys.save) { store.removeObject(forKey: StoreKeys.save) }
    }

    // MARK: 统计（按 schemaVersion 迁移；未知更高版本只读不覆盖）
    public func loadStats() -> StatsData {
        decode(StatsData.self, StoreKeys.stats, valid: { $0.hasValidCounters }) ?? StatsData()
    }
    public func saveStats(_ stats: StatsData) {
        encode(stats, StoreKeys.stats)
    }

    // MARK: 每日记录
    public func loadDailyRecords() -> [String: DailyRecord] {
        let file = decode(DailyRecordsFile.self, StoreKeys.dailyRecords) { file in
            file.dailyRecords.allSatisfy { DateKey.isValid($0.key) && $0.value.seconds >= 0 && $0.value.mistakes >= 0 }
        }
        return file?.dailyRecords ?? [:]
    }
    public func saveDailyRecords(_ records: [String: DailyRecord]) {
        encode(DailyRecordsFile(dailyRecords: records), StoreKeys.dailyRecords)
    }

    // MARK: 最近题目（去重）
    public func loadRecentPuzzleIds() -> [String] {
        decode([String].self, StoreKeys.recentPuzzleIds, valid: { $0.count <= 40 && !$0.contains("") }) ?? []
    }
    public func saveRecentPuzzleIds(_ ids: [String]) {
        encode(Array(ids.suffix(40)), StoreKeys.recentPuzzleIds)
    }

    // MARK: 最近 300 个原始题面（保留旧存储键）
    public func loadSeenVariantKeys() -> [String] {
        decode([String].self, StoreKeys.seenVariantKeys, valid: { $0.count <= 300 && $0.allSatisfy(SaveData.isBoard) }) ?? []
    }
    public func saveSeenVariantKeys(_ keys: [String]) {
        encode(Array(keys.suffix(300)), StoreKeys.seenVariantKeys)
    }

    // 缺版本的旧对象按 v1 的缺省字段迁移；两份字符串列表由 v1 键名标记版本。
    private func schemaVersion(of data: Data, for key: String) -> Int {
        if key == StoreKeys.save {
            let header = try? decoder.decode(SaveHeader.self, from: data)
            if let nested = header?.puzzleVersion, nested > 1 { return nested }
            return header?.schemaVersion ?? 1
        }
        return (try? decoder.decode(Header.self, from: data).schemaVersion) ?? 1
    }

    private func isProtected(_ key: String, readVersion: Int? = nil) -> Bool {
        if protectedKeys.contains(key) { return true }
        // 恢复时复用同一份数据的版本；独立写入仍需检查外部是否换成了新版。
        let version = readVersion ?? store.data(forKey: key).map { schemaVersion(of: $0, for: key) } ?? 1
        guard version > 1 else { return false }
        protectedKeys.insert(key)
        recoveryMessages.append("\(name(key))来自更新版本，原数据已保留，本次更改不会写入该项。")
        return true
    }

    private func name(_ key: String) -> String {
        switch key {
        case StoreKeys.save: return "对局存档"
        case StoreKeys.stats: return "统计"
        case StoreKeys.dailyRecords: return "每日记录"
        case StoreKeys.settings: return "设置"
        default: return "近期题目记录"
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ key: String, valid: (T) -> Bool = { _ in true }) -> T? {
        guard let data = store.data(forKey: key) else { return nil }
        let version = schemaVersion(of: data, for: key)
        if isProtected(key, readVersion: version) {
            // 兼容原有只读统计接口，不允许覆盖未来版本。
            guard key == StoreKeys.stats, let value = try? decoder.decode(type, from: data), valid(value) else { return nil }
            return value
        }
        do {
            let value = try decoder.decode(type, from: data)
            guard version == 1, valid(value) else {
                throw CocoaError(.coderInvalidValue)
            }
            return value
        } catch {
            store.set(data, forKey: key + ".damaged")
            store.removeObject(forKey: key)
            recoveryMessages.append("\(name(key))无法恢复，已在本机保留损坏副本，仅重置这一项。")
            return nil
        }
    }

    private func encode<T: Encodable>(_ value: T, _ key: String) {
        guard !isProtected(key) else { return }
        let writer = key == StoreKeys.save ? saveEncoder : encoder
        do { store.set(try writer.encode(value), forKey: key) }
        catch { recoveryMessages.append("\(name(key))写入失败，原数据未更改。") }
    }
}
