import XCTest
@testable import EMKit

// MARK: - 通讯录中文拼音分组排序单元测试

final class ContactIndexHelperTests: XCTestCase {

    /// 验证中文姓名通过 CFStringTransform 准确提取拼音首字母
    func testChineseInitialExtraction() {
        XCTAssertEqual(ContactIndexHelper.indexLetter(for: "阿花"), "A")
        XCTAssertEqual(ContactIndexHelper.indexLetter(for: "陈小明"), "C")
        XCTAssertEqual(ContactIndexHelper.indexLetter(for: "林知夏"), "L")
        XCTAssertEqual(ContactIndexHelper.indexLetter(for: "张伟"), "Z")
    }

    /// 验证英文大小写首字母均归一化为大写 A–Z
    func testEnglishInitialExtraction() {
        XCTAssertEqual(ContactIndexHelper.indexLetter(for: "alice"), "A")
        XCTAssertEqual(ContactIndexHelper.indexLetter(for: "Bob"), "B")
        XCTAssertEqual(ContactIndexHelper.indexLetter(for: "  charlie"), "C")
        XCTAssertEqual(ContactIndexHelper.indexLetter(for: "zoe"), "Z")
    }

    /// 验证数字、符号、空白与空串统一归入 # 分组
    func testNonLetterFallbackToHash() {
        XCTAssertEqual(ContactIndexHelper.indexLetter(for: "123测试"), "#")
        XCTAssertEqual(ContactIndexHelper.indexLetter(for: "9527"), "#")
        XCTAssertEqual(ContactIndexHelper.indexLetter(for: "_bot"), "#")
        XCTAssertEqual(ContactIndexHelper.indexLetter(for: ""), "#")
        XCTAssertEqual(ContactIndexHelper.indexLetter(for: "   "), "#")
    }

    /// 验证混合中英文、无昵称回退 userId、组间 A–Z/# 顺序及组内稳定排序
    func testGroupAndSortMixedContacts() {
        let users: [User] = [
            User(userId: "u_zhang", nickname: "张伟"),
            User(userId: "u_num", nickname: "10086客服"),
            User(userId: "u_lin", nickname: "林知夏"),
            User(userId: "u_chen", nickname: "陈小明"),
            User(userId: "u_ahua", nickname: "阿花"),
            User(userId: "u_alice", nickname: "alice"),
            User(userId: "bob_id", nickname: nil),
            User(userId: "u_blank", nickname: "   "),
        ]

        let sections = ContactIndexHelper.groupAndSort(users)

        // 分区顺序必须严格按 A -> B -> C -> L -> U -> Z -> #
        XCTAssertEqual(sections.map(\.letter), ["A", "B", "C", "L", "U", "Z", "#"])

        // A 组包含「阿花」(a hua) 与「alice」，按拼音字典序稳定排列
        let aUsers = sections.first { $0.letter == "A" }?.users ?? []
        XCTAssertEqual(aUsers.map(\.userId), ["u_ahua", "u_alice"])

        // 无昵称或全空白昵称回退 userId
        let bUsers = sections.first { $0.letter == "B" }?.users ?? []
        XCTAssertEqual(bUsers.map(\.userId), ["bob_id"])
        let uUsers = sections.first { $0.letter == "U" }?.users ?? []
        XCTAssertEqual(uUsers.map(\.userId), ["u_blank"])

        // 数字开头归入最后一个分组 #
        let hashUsers = sections.last
        XCTAssertEqual(hashUsers?.letter, "#")
        XCTAssertEqual(hashUsers?.users.map(\.userId), ["u_num"])
    }

    /// 验证空联系人列表返回空分组数组
    func testEmptyInputReturnsEmptySections() {
        XCTAssertTrue(ContactIndexHelper.groupAndSort([]).isEmpty)
    }
}
