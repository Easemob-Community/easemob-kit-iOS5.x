import Foundation

/// EMKit 运行期抛出的统一错误类型
public enum KitError: Error, LocalizedError, Sendable {
    /// 操作被用户或拦截器取消
    case cancelled
    /// 操作或页面未注册
    case notRegistered(String)
    /// 插件注册冲突：给出资源标识与冲突双方插件 id
    case pluginConflict(resource: String, existingOwner: String, newOwner: String)
    /// 插件前置依赖未满足
    case pluginDependencyMissing(pluginId: String, required: String)
    /// 流程步骤 id 不存在（insertBefore / insertAfter / replace / remove 时抛出）
    case stepNotFound(flowName: String, stepId: String)
    /// 参数或状态非法
    case invalidState(String)

    public var errorDescription: String? {
        switch self {
        case .cancelled:
            return "操作已取消"
        case .notRegistered(let name):
            return "未注册的操作或能力: \(name)"
        case .pluginConflict(let resource, let existing, let incoming):
            return "插件冲突 [\(resource)]：\(existing) 与 \(incoming) 均声明所有权，请通过 replaces 指定替换关系"
        case .pluginDependencyMissing(let pluginId, let required):
            return "插件 \(pluginId) 缺少依赖: \(required)"
        case .stepNotFound(let flowName, let stepId):
            return "流程 \(flowName) 中未找到步骤 id: \(stepId)"
        case .invalidState(let msg):
            return msg
        }
    }
}
