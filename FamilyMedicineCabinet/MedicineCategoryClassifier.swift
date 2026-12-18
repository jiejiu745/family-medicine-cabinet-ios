import Foundation

/// 根据药品名称猜测分类（关键词匹配，离线）。
/// 返回默认分类名（感冒 / 退烧 / 肠胃 / 消炎 / 外用），匹配不到返回 nil。
/// 优先级：外用剂型词 > 感冒 > 退烧 > 肠胃 > 消炎。
enum MedicineCategoryClassifier {

    static func suggestedCategory(forName rawName: String) -> String? {
        let name = rawName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
        if name.isEmpty { return nil }

        // 例外：开塞露虽是外用给药，家里习惯归肠胃。
        if name.contains("开塞露") { return "肠胃" }

        // 1. 外用剂型优先于成分（如红霉素软膏、双氯芬酸钠凝胶、氧氟沙星滴眼液）。
        if containsAny(name, externalFormKeywords) { return "外用" }

        // 2. 感冒（含感冒药、止咳化痰、咽喉类）。
        if containsAny(name, coldKeywords) { return "感冒" }

        // 3. 退烧（兼止痛）。
        if containsAny(name, feverKeywords) { return "退烧" }

        // 4. 肠胃。
        if containsAny(name, stomachKeywords) { return "肠胃" }

        // 5. 消炎（抗生素等）。
        if containsAny(name, antiInflammatoryKeywords) { return "消炎" }

        // 6. 弱外用词：没有明确剂型时才看（如云南白药、喷雾）。
        if containsAny(name, weakExternalKeywords) { return "外用" }

        return nil
    }

    private static func containsAny(_ name: String, _ keywords: [String]) -> Bool {
        for keyword in keywords where name.contains(keyword) {
            return true
        }
        return false
    }

    // MARK: - 关键词表

    private static let externalFormKeywords: [String] = [
        "软膏", "乳膏", "凝胶", "贴膏", "膏药", "巴布膏", "创可贴", "敷贴", "贴剂",
        "碘伏", "碘酒", "酒精", "消毒液", "消毒棉", "双氧水", "过氧化氢",
        "滴眼液", "眼药水", "眼膏", "滴耳液", "滴鼻液", "鼻喷", "洗眼液",
        "炉甘石", "莫匹罗星", "百多邦", "扶他林", "风油精", "清凉油",
        "红花油", "活络油", "正骨水", "跌打", "烧伤膏", "京万红",
        "达克宁", "派瑞松", "尤卓尔", "氧化锌", "尿素维E", "维E乳",
        "气雾剂", "喷雾剂", "搽剂", "酊剂", "洗剂", "外用"
    ]

    private static let weakExternalKeywords: [String] = [
        "云南白药", "喷雾", "膏", "贴"
    ]

    private static let coldKeywords: [String] = [
        "感冒", "氨酚", "酚氨", "伪麻", "麻黄碱", "连花清瘟", "板蓝根", "双黄连",
        "蒲地蓝", "抗病毒口服液", "抗感", "小柴胡", "银翘", "桑菊", "风寒", "风热",
        "泰诺", "白加黑", "感康", "快克", "维C银翘", "VC银翘",
        "止咳", "化痰", "氨溴索", "溴己新", "右美沙芬", "枇杷", "川贝", "念慈庵",
        "急支糖浆", "咳特灵", "复方甘草", "甘草片", "乙酰半胱氨酸", "羧甲司坦",
        "咽炎", "喉", "金嗓子", "西瓜霜", "草珊瑚", "慢严舒柠", "清咽",
        "鼻炎", "通窍", "辛芩", "氯雷他定", "西替利嗪", "孟鲁司特",
        "奥司他韦", "玛巴洛沙韦", "金刚烷胺", "利巴韦林"
    ]

    private static let feverKeywords: [String] = [
        "布洛芬", "对乙酰氨基酚", "扑热息痛", "退热", "退烧", "阿司匹林",
        "美林", "泰诺林", "贝诺酯", "双氯芬酸钠", "洛索洛芬", "塞来昔布",
        "吲哚美辛", "萘普生", "尼美舒利", "安乃近", "赖氨匹林", "精氨酸布洛芬",
        "小儿氨酚黄那敏", "止痛", "镇痛", "头痛粉", "去痛片"
    ]

    private static let stomachKeywords: [String] = [
        "蒙脱石", "思密达", "奥美拉唑", "泮托拉唑", "雷贝拉唑", "兰索拉唑", "艾司奥美拉唑",
        "健胃", "消食", "吗丁啉", "多潘立酮", "益生菌", "乳酸菌", "双歧", "地衣芽孢",
        "枯草杆菌", "酪酸梭菌", "布拉氏酵母", "整肠生", "妈咪爱",
        "藿香正气", "黄连素", "小檗碱", "诺氟沙星", "肠炎", "胃", "腹泻", "止泻",
        "乳果糖", "匹维溴铵", "得舒特", "曲美布汀", "伊托必利", "莫沙必利",
        "铝碳酸镁", "达喜", "雷尼替丁", "法莫替丁", "西咪替丁", "硫糖铝",
        "胶体果胶铋", "枸橼酸铋钾", "替普瑞酮", "瑞巴派特", "颠茄", "山莨菪碱",
        "洛哌丁胺", "易蒙停", "补液盐", "大山楂", "保和丸", "香砂养胃",
        "附子理中", "参苓白术", "补脾益肠", "肠炎宁", "枫蓼", "午时茶", "正露丸",
        "开塞露", "甘油栓", "聚乙二醇", "比沙可啶", "番泻叶", "麻仁"
    ]

    private static let antiInflammatoryKeywords: [String] = [
        "头孢", "阿莫西林", "青霉素", "罗红霉素", "阿奇霉素", "克拉霉素",
        "左氧氟沙星", "氧氟沙星", "莫西沙星", "依诺沙星", "洛美沙星",
        "甲硝唑", "替硝唑", "奥硝唑", "克林霉素", "林可霉素", "抗生素", "消炎",
        "红霉素", "乙酰螺旋霉素", "交沙霉素", "多西环素", "米诺环素", "四环素",
        "磺胺", "呋喃妥因", "磷霉素", "夫西地酸", "庆大霉素", "妥布霉素",
        "氟康唑", "伊曲康唑", "酮康唑", "特比萘芬", "联苯苄唑"
    ]
}
