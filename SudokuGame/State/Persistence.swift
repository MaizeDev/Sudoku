//
//  Persistence.swift
//  SudokuGame / State
//
//  本地持久化协议：UserDefaults 实现 + 内存实现（用于预览 / 单测）。
//  同步设计：SyncPayload 为纯 JSON，后续可接入 CloudKit 私有库。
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
    public static let syncUpdatedAt = "sudoku.v1.syncUpdatedAt"
}

public struct DailyRecordsFile: Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var dailyRecords: [String: DailyRecord]

    public init(dailyRecords: [String: DailyRecord] = [:]) {
        self.dailyRecords = dailyRecords
    }
}

/// 本地仓库：负责 JSON 编解码与版本迁移。
public final class LocalRepository {
    public let store: KeyValueStore
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(store: KeyValueStore) {
        self.store = store
        encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        decoder = JSONDecoder()
    }

    // MARK: 设置
    public func loadSettings() -> AppSettings {
        decode(AppSettings.self, StoreKeys.settings) ?? AppSettings()
    }
    public func saveSettings(_ settings: AppSettings) { encode(settings, StoreKeys.settings) }

    // MARK: 存档
    public func loadSave() -> SaveData? {
        decode(SaveData.self, StoreKeys.save)
    }
    public func saveGame(_ save: SaveData?) {
        if let save { encode(save, StoreKeys.save) } else { store.removeObject(forKey: StoreKeys.save) }
    }

    // MARK: 统计（按 schemaVersion 迁移；未知更高版本只读不覆盖）
    public func loadStats() -> StatsData {
        decode(StatsData.self, StoreKeys.stats) ?? StatsData()
    }
    public func saveStats(_ stats: StatsData) {
        // 未来版本保护：若磁盘上是更高版本则跳过覆盖
        if let existing = decode(StatsData.self, StoreKeys.stats), existing.schemaVersion > stats.schemaVersion { return }
        encode(stats, StoreKeys.stats)
    }

    // MARK: 每日记录
    public func loadDailyRecords() -> [String: DailyRecord] {
        decode(DailyRecordsFile.self, StoreKeys.dailyRecords)?.dailyRecords ?? [:]
    }
    public func saveDailyRecords(_ records: [String: DailyRecord]) {
        encode(DailyRecordsFile(dailyRecords: records), StoreKeys.dailyRecords)
    }

    // MARK: 最近题目（去重）
    public func loadRecentPuzzleIds() -> [String] {
        decode([String].self, StoreKeys.recentPuzzleIds) ?? []
    }
    public func saveRecentPuzzleIds(_ ids: [String]) {
        encode(Array(ids.suffix(40)), StoreKeys.recentPuzzleIds)
    }

    // MARK: 变体去重（生成题的规范化签名，防止重复出现）
    public func loadSeenVariantKeys() -> [String] {
        decode([String].self, StoreKeys.seenVariantKeys) ?? []
    }
    public func saveSeenVariantKeys(_ keys: [String]) {
        encode(Array(keys.suffix(300)), StoreKeys.seenVariantKeys)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = store.data(forKey: key) else { return nil }
        return try? decoder.decode(type, from: data)
    }
    private func encode<T: Encodable>(_ value: T, _ key: String) {
        store.set(try? encoder.encode(value), forKey: key)
    }
}
