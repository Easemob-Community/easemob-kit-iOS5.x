import Foundation

// MARK: - 通讯录字母分组模型

/// 通讯录单个字母分区数据（A–Z 或 `#`）
public struct ContactIndexSection: Sendable, Equatable {
    /// 分区索引字母（"A"–"Z" 或 "#"）
    public let letter: String
    /// 该分区内已按拼音与姓名稳定排序后的联系人列表
    public let users: [User]

    public init(letter: String, users: [User]) {
        self.letter = letter
        self.users = users
    }
}

// MARK: - 通讯录中文拼音 A–Z / # 分组排序助手

/// 零依赖通讯录拼音索引工具：
/// 基于 iOS 系统 `CFStringTransform(.toLatin)` + `stripDiacritics` 提取中文拼音首字母，
/// 英文取首字母大写 `A`–`Z`，其余数字/符号/空串统一归入 `#`。
public enum ContactIndexHelper {

    /// 右侧索引栏与分组顺序的完整字母表（A–Z + #）
    public static let allLetters: [String] = [
        "A", "B", "C", "D", "E", "F", "G",
        "H", "I", "J", "K", "L", "M", "N",
        "O", "P", "Q", "R", "S", "T", "U",
        "V", "W", "X", "Y", "Z", "#",
    ]

    /// 获取联系人展示名称（优先取去空白后的非空 `nickname`，否则回退 `userId`）
    public static func displayName(for user: User) -> String {
        if let nick = user.nickname?.trimmingCharacters(in: .whitespacesAndNewlines), !nick.isEmpty {
            return nick
        }
        return user.userId
    }

    /// 提取名称对应的索引首字母（`A`–`Z` 或 `#`）
    /// - Parameter name: 联系人昵称或用户 ID
    /// - Returns: 大写拉丁字母 `A`–`Z`，若为数字、符号或空串则返回 `#`
    public static func indexLetter(for name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let firstChar = trimmed.first else {
            return "#"
        }

        // 若首字符本身为 ASCII 英文字母，直接转大写返回（避免无谓的 CFStringTransform 开销）
        if let ascii = firstChar.asciiValue {
            if (65...90).contains(ascii) || (97...122).contains(ascii) {
                return String(firstChar).uppercased()
            }
            // 数字或其他 ASCII 符号直接归入 #
            return "#"
        }

        // 非 ASCII 字符（如中文汉字）：使用系统 CFStringTransform 转为无声调拉丁拼音
        let latin = toStrippedLatin(String(firstChar))
        for scalar in latin.unicodeScalars {
            if (65...90).contains(scalar.value) || (97...122).contains(scalar.value) {
                return String(scalar).uppercased()
            }
        }
        return "#"
    }

    /// 生成用于组内稳定排序的无声调小写拼音键
    /// - Parameter name: 联系人展示名称
    /// - Returns: 去掉声调并转为小写的排序键
    public static func pinyinSortKey(for name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return toStrippedLatin(trimmed).lowercased()
    }

    /// 将联系人列表按 `A`–`Z` / `#` 分组，并在每个分组内按拼音键 + 展示名 + `userId` 稳定升序排序
    /// - Parameter users: 原始联系人列表
    /// - Returns: 仅包含非空分区的有序分组数组（`A`–`Z` 在前，`#` 在最后）
    public static func groupAndSort(_ users: [User]) -> [ContactIndexSection] {
        guard !users.isEmpty else { return [] }

        // 预计算每个联系人的分组字母与排序键，避免排序比较期间重复转换拼音
        struct IndexedUser {
            let user: User
            let letter: String
            let sortKey: String
            let displayName: String
            let originalIndex: Int
        }

        var buckets: [String: [IndexedUser]] = [:]
        for (idx, user) in users.enumerated() {
            let name = displayName(for: user)
            let letter = indexLetter(for: name)
            let item = IndexedUser(
                user: user,
                letter: letter,
                sortKey: pinyinSortKey(for: name),
                displayName: name,
                originalIndex: idx
            )
            buckets[letter, default: []].append(item)
        }

        // 按固定字母表顺序组装非空分区，并在组内执行稳定排序
        var result: [ContactIndexSection] = []
        result.reserveCapacity(buckets.count)

        for letter in allLetters {
            guard let items = buckets[letter], !items.isEmpty else { continue }
            let sorted = items.sorted { lhs, rhs in
                if lhs.sortKey != rhs.sortKey {
                    return lhs.sortKey < rhs.sortKey
                }
                if lhs.displayName != rhs.displayName {
                    return lhs.displayName < rhs.displayName
                }
                if lhs.user.userId != rhs.user.userId {
                    return lhs.user.userId < rhs.user.userId
                }
                return lhs.originalIndex < rhs.originalIndex
            }
            result.append(ContactIndexSection(letter: letter, users: sorted.map(\.user)))
        }

        return result
    }

    // MARK: - 内部拼音转换

    /// 调用 CoreFoundation `CFStringTransform` 将文本转为无声调拉丁字母串
    private static func toStrippedLatin(_ text: String) -> String {
        let mutable = NSMutableString(string: text) as CFMutableString
        // 先转换为带声调拉丁拼音，再剥离变音符号（声调）
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        return (mutable as String).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
