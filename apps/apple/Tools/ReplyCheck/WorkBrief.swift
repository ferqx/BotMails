import BotMailsCore
import Foundation

/// Fixed, fictional briefs for two explicitly approved conversations.
/// A follow-up contains only the requested changes. Inbox text is never
/// interpolated into a later outgoing message.
enum WorkBrief: String, Codable, CaseIterable {
    case budget, research, revision, acceptance

    var lane: Int {
        switch self {
        case .budget, .revision: 0
        case .research, .acceptance: 1
        }
    }

    var title: String {
        switch self {
        case .budget: "青岚工作坊 · 预算核对"
        case .revision: "青岚工作坊 · 人数变更与方案选择"
        case .research: "邮件接口调研 · 线程与附件"
        case .acceptance: "邮件接口调研 · 上线验收清单"
        }
    }

    var filename: String {
        switch self {
        case .budget: "budget.csv"
        case .revision: "budget-revised.csv"
        case .research: "mail-apis.md"
        case .acceptance: "acceptance.md"
        }
    }

    private var assignment: String {
        switch self {
        case .budget:
            """
            我在筹备一场虚构的「青岚工作坊」，需要给负责人一份可直接审批的预算。80 人，总预算上限 25000 元。报价均含税，场地 8600 元，餐饮 95 元/人，物料 32 元/人，摄影 2600 元，交通 4 趟每趟 380 元。场地已付 2500 元订金，包含在场地价中。按五项费用小计的 6% 另计预备金。预算余额等于上限减含预备金的总额，待付供应商金额不含预备金。

            请复核金额，说明订金如何处理，给出批准建议和一项风险。附一份可用 Excel 打开的 UTF-8 CSV，第一行依次为方案,人数,场地,餐饮,物料,摄影,交通,费用小计,预备金,预算总额,预算余额,待付供应商。第二行填原方案。金额用两位小数，不用货币符号、千位分隔符或公式。
            """
        case .revision:
            """
            参会人数变为 92 人。沿用上一封的预算上限、报价、预备金和已付订金口径，交通趟数不变。现在有两个互斥报价，A 仅把餐饮单价改为 86 元/人，B 仅把摄影总价改为 1800 元。不能叠加。

            请按新人数重算，CSV 沿用上一版表头、顺序和金额格式，依次列出「不调整」「A」「B」三行。正文给负责人一段可直接转发的决策说明，写清三个方案各自的预算余额、建议选哪一个、所选方案待付供应商金额和最关键的风险。不要实际转发或下单。
            """
        case .research:
            """
            我们要为一个邮件聊天客户端做技术选型。请调研 Gmail API 和 Microsoft Graph v1.0，按这个顺序写一页中文 Markdown 给工程负责人，比较两件事：在已有邮件线程里回复指定的一封信，以及把收到的普通文件附件下载为原始字节。

            请分别列出请求方法与路径、会话标识和邮件标识的作用、影响归入原线程的条件、附件数据直接返回或需二次获取时的处理。最后给一条避免同一联系人不同对话串线的工程建议。只查 Google Developers 和 Microsoft Learn 的官方文档，至少给出四条可直接打开且对应具体结论的完整官方 URL。区分文档事实与建议，无从核实的地方请明确说明。无需登录、访问任何账户或执行接口调用。
            """
        case .acceptance:
            """
            请把上一轮的研究转成团队可执行的上线验收清单，沿用两家接口及其原有顺序。每家都要覆盖四个场景：同一联系人两个会话分别回复指定邮件、只有内联图片的邮件、两封邮件里同名但内容不同的附件、仅有云端文件链接或引用附件。写出操作、可观察的通过条件和失败处理。

            同时交代两家使用个人授权读取附件与直接回复所需的最小权限，指出哪些成功响应不能证明对方已经收到，哪些引用附件不能直接下载，避免把一家特有的规则套到另一家。请用中文 Markdown，标明官方依据和产品建议，给出支持关键结论的完整官方文档 URL。无需执行验收或登录第三方账户。
            """
        }
    }

    var request: String {
        assignment + "\n\n请用 Dotmail 在当前邮件线程里直接回复我一次，正文用中文概括结果，并附一个名为 " +
            filename + " 的真实 UTF-8 文件，不要用下载链接代替附件。若无法附文件，仍请在回复正文中给出完整结果。保留系统自动引用和签名即可。仅回复本邮件，不联系其他人。"
    }

    func eligible(_ part: ReplyAttachment) -> Bool {
        let types = ["text/plain", "text/csv", "text/markdown", "text/x-markdown", "application/csv",
                     "application/octet-stream", "application/vnd.ms-excel"]
        let ext = (part.name as NSString).pathExtension.lowercased()
        return (lane == 0 ? ["csv", "txt"] : ["md", "markdown", "txt"]).contains(ext) &&
            types.contains(part.mimeType) && (0...WorkTurn.attachmentLimit).contains(part.byteCount ?? 0)
    }
}
