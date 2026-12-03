import Foundation

// MARK: - Prepared Material Library (资料先行 · 全学科预置资料库)

struct PreparedChapter: Identifiable, Codable {
    var id: String
    var title: String
    var sections: [String]
    var summary: String
}

struct PreparedMaterialPack: Identifiable, Codable {
    var id: String
    var title: String
    var category: SubjectCategory
    var subtitle: String
    var badge: String
    var estimatedMinutes: Int
    var chapters: [PreparedChapter]
}

enum PreparedMaterialLibrary {
    private static func pack(
        _ id: String, _ title: String, _ category: SubjectCategory,
        _ subtitle: String, _ badge: String, _ minutes: Int,
        _ chapters: [(String, [String])]
    ) -> PreparedMaterialPack {
        PreparedMaterialPack(
            id: id, title: title, category: category, subtitle: subtitle,
            badge: badge, estimatedMinutes: minutes,
            chapters: chapters.enumerated().map { idx, item in
                PreparedChapter(
                    id: "\(id)-ch\(idx + 1)",
                    title: item.0,
                    sections: item.1,
                    summary: "第 \(idx + 1) 章 · \(item.0)（共 \(item.1.count) 节）"
                )
            }
        )
    }

    static let all: [PreparedMaterialPack] = [
        // 英语：用户明确点名的四级 / 六级 / 纽约时报，并主动扩到考研、雅思、托福、经济学人
        pack("cet4", "英语四级高频核心词汇", .english, "四级核心词根大纲引导（配合 AI 备课/导入词表展开）", "四级 · 大纲", 90, [
            ("动词词根与高频搭配", ["词根 spect / dict / duct 家族", "四级真题动词短语 120 组", "易混动词辨析与固定介词"]),
            ("名词与抽象概念", ["教育 / 科技 / 环境三大主题词群", "不可数名词与抽象名词后缀", "阅读同义替换词表"]),
            ("形容词副词与写作升级", ["程度副词与态度形容词", "写作替换：very / good / important", "真题长难句形容词后置定语"]),
            ("真题语境综合检测", ["2023–2025 真题词汇复现", "听音拼写与词义抽查", "错题回炉 1/3/7 天队列"])
        ]),
        pack("cet6", "英语六级高阶词汇与外刊词族", .english, "六级学术词族大纲引导（可导入真题/外刊原文）", "六级 · 大纲", 120, [
            ("学术词族 AWL", ["AWL 子表 1–3 高频学术动词", "名词化与被动语态词族", "抽象名词的搭配限制"]),
            ("外刊态度与立场词", ["scrutinize / mitigate / ubiquitous 辨析", "经济与监管语境专用词", "反讽与含蓄否定表达"]),
            ("熟词僻义与一词多义", ["六级阅读高频熟词僻义 80 组", "一词多义的语境判定", "长难句中的词性转换"]),
            ("翻译与写作输出", ["中国文化类翻译词库", "图表作文数据描述句式", "观点让步与反驳连接词"])
        ]),
        pack("nyt100", "纽约时报近 100 天文章精读", .english, "外刊主题阅读大纲引导（可导入原文或用 AI 备课展开）", "外刊 · 大纲", 150, [
            ("科技与人工智能", ["AI 监管与算力扩张报道", "端侧模型与隐私叙事", "长难句：双重否定与插入语"]),
            ("全球经济与贸易", ["关税与供应链重构专题", "通胀数据与央行措辞", "数字与比较结构的读法"]),
            ("气候与公共健康", ["极端天气归因报道", "公共卫生政策评论", "因果链与让步状语从句"]),
            ("文化与社会观察", ["城市生活与代际专栏", "书评影评的观点态度词", "标题双关与文化典故"])
        ]),
        pack("economist", "经济学人长难句与逻辑骨架", .english, "长难句语法框架大纲引导（可导入外刊原句拆解）", "外刊 · 语法", 80, [
            ("倒装与强调结构", ["否定副词置首部分倒装", "Only / Not until 倒装", "It is ... that 强调句"]),
            ("从句嵌套与分隔", ["定语从句套状语从句", "同位语与插入语剥离", "分词短语作后置定语"]),
            ("逻辑连接与态度", ["让步 / 因果 / 对比信号词", "含蓄否定与反讽", "作者立场的动词判定"])
        ]),
        pack("ielts", "雅思口语与写作题库", .english, "当季题库 + 语音一对一模拟", "雅思 · 口语", 100, [
            ("Part 1 高频话题", ["身份 / 爱好 / 家乡三类问答", "自然口语连接词", "避免背诵腔的扩展方式"]),
            ("Part 2 卡片题", ["人物 / 事件 / 物品叙事骨架", "两分钟时间分配", "细节与感受的因果串联"]),
            ("Part 3 深度讨论", ["社会 / 科技 / 教育抽象题", "观点—理由—反例结构", "语音即时追问应对"])
        ]),
        pack("toefl", "托福学术听力与学科词汇", .english, "天文 / 生物 / 地质 / 艺术史词库", "托福 · 学术", 90, [
            ("理科类学术词汇", ["天文与地质过程词群", "生物分类与生态术语", "实验步骤与变量表达"]),
            ("人文学科词汇", ["艺术史流派与技法", "考古与人类学概念", "讲座中的举例信号词"]),
            ("笔记与推断题", ["结构化笔记符号体系", "语气转折与教授态度", "隐含因果推断"])
        ]),

        // 语文 / 古诗文
        pack("tangshi", "唐诗三百首意象与格律", .humanities, "意象系统 + 平仄对仗精讲", "语文 · 古诗文", 90, [
            ("意象与情感编码", ["月 / 柳 / 雁 / 菊 的固定寓意", "边塞诗与闺怨诗意象对照", "时空意象与悲秋传统"]),
            ("格律与声韵", ["近体诗平仄基本格式", "对仗的六类结构", "押韵与换韵规则"]),
            ("杜甫与李白专题", ["沉郁顿挫的句法密度", "浪漫主义的夸张与想象", "《登高》八重悲意拆解"])
        ]),
        pack("wenyan", "文言文虚词与句式精讲", .humanities, "18 个必考虚词 + 特殊句式", "语文 · 文言文", 80, [
            ("高频虚词", ["之 / 其 / 而 / 以 的用法树", "语气副词与推测表达", "虚词一词多义判定"]),
            ("特殊句式", ["判断句 / 被动句 / 倒装句", "省略句成分补全", "固定结构与习惯译法"]),
            ("史传与论说文", ["人物传记叙事线索", "论证结构与作者观点", "断句与文化常识"])
        ]),

        // 数学 / 理科
        pack("gaoshu-math", "高中数学 · 导数与圆锥曲线", .science, "压轴题因果链 + 先预测再验真", "数学 · 压轴", 120, [
            ("导数与单调性", ["f'(x)=0 非极值的反例 x³", "左右导数变号判定", "含参分类讨论边界"]),
            ("极值与最值应用", ["闭区间最值三步法", "构造函数证明不等式", "实际优化问题建模"]),
            ("圆锥曲线", ["椭圆 / 双曲线定义与离心率", "联立方程与韦达定理", "定点定值问题预测验真"])
        ]),
        pack("linealgebra", "线性代数 · 向量空间与特征值", .science, "从几何直觉到矩阵分解", "大学 · 线代", 110, [
            ("向量与线性相关", ["张成空间与基", "秩的几何含义", "线性方程组解的结构"]),
            ("特征值与特征向量", ["特征方程与相似对角化", "实对称矩阵正交对角化", "二次型与正定判定"]),
            ("应用与预测验真", ["PCA 降维的方差解释", "马尔可夫链稳态", "数值验算反例"])
        ]),
        pack("physics-em", "大学物理 · 电磁感应与楞次定律", .science, "磁通量变化与感应方向判定", "物理 · 电磁", 100, [
            ("法拉第定律", ["磁通量定义与变化率", "E=nΔΦ/Δt 的符号约定", "动生与感生电动势"]),
            ("楞次定律", ["增反减同四字口诀", "来拒去留与相对运动", "能量守恒视角验证"]),
            ("自感与互感", ["自感系数与暂态过程", "变压器与涡流损耗", "反例预测验真"])
        ]),
        pack("chemistry-cell", "高中化学 · 原电池与氧化还原", .science, "电极反应式书写与电荷守恒", "化学 · 电化学", 90, [
            ("氧化还原基础", ["化合价升降与电子转移", "氧化剂还原剂判定", "方程式配平三步法"]),
            ("原电池原理", ["负极失电子氧化 / 正极得电子还原", "盐桥与离子迁移方向", "电极反应式书写"]),
            ("电解池与腐蚀", ["电解池阴阳极反转", "金属腐蚀与防护", "反例：无盐桥能否持续放电"])
        ]),
        pack("bio-photo", "高中生物 · 光合作用与遗传定律", .science, "光反应暗反应 + 孟德尔分离比", "生物 · 核心", 100, [
            ("光反应与暗反应", ["类囊体薄膜 ATP / NADPH", "卡尔文循环 C3 还原", "限制因子与曲线预测验真"]),
            ("孟德尔遗传", ["分离定律与自由组合", "概率计算与棋盘法", "致死与连锁异常比例"]),
            ("减数分裂与变异", ["染色体行为时间线", "基因突变与重组", "系谱图推断"])
        ]),

        // 政史地法（用户点到法律，主动扩到政治、历史、地理、法考）
        pack("civilcode", "民法典 · 物权与合同案例精析", .humanities, "善意取得 / 违约 / 侵权三主线", "法律 · 民法", 120, [
            ("物权与善意取得", ["第311条三要件", "无权处分与交易安全", "原权利人救济路径"]),
            ("合同成立与效力", ["要约承诺与格式条款", "效力瑕疵与可撤销", "违约损害赔偿范围"]),
            ("侵权责任", ["过错责任与无过错责任", "因果关系与相当性", "高空抛物与网络侵权"])
        ]),
        pack("criminallaw", "刑法总则 · 犯罪构成与阻却事由", .humanities, "四要件 + 正当防卫专题", "法律 · 刑法", 100, [
            ("犯罪构成", ["主体 / 主观 / 客体 / 客观", "故意与过失的界限", "不作为犯的义务来源"]),
            ("阻却违法与责任", ["正当防卫的限度条件", "紧急避险与避险过当", "责任年龄与刑事责任能力"]),
            ("形态与共犯", ["预备 / 未遂 / 中止", "共同犯罪与主从犯", "罪数与人罪并罚"])
        ]),
        pack("fakao", "法考 · 主观题要件检索训练", .humanities, "请求权基础与要件事实拆解", "法考 · 主观", 110, [
            ("请求权基础方法", ["谁得向谁依何种规范主张什么", "要件事实逐项涵摄", "抗辩与抗辩权检索"]),
            ("民法综合案例", ["多重买卖与物权变动", "担保竞存与优先顺位", "公司对外担保效力"]),
            ("刑法与行政法案例", ["罪名区分与竞合", "行政行为合法性审查", "论证结构与采分词"])
        ]),
        pack("geography", "高三地理 · 大气环流与季风气候", .humanities, "三圈环流 → 气压带移动 → 气候判读", "地理 · 大气", 100, [
            ("三圈环流", ["低 / 中 / 高纬环流成因", "七个气压带六个风带", "地转偏向力北右南左"]),
            ("季风环流", ["东亚季风：海陆热力差异", "南亚夏季风：东南信风越赤道右偏", "气压带风带季节移动"]),
            ("气候判读与农业", ["气温降水图判读三步", "特殊气候非地带性成因", "季风对水稻种植的影响"])
        ]),
        pack("history", "中国近代史 · 时间线与因果链", .humanities, "1840–1949 重大事件的因果推演", "历史 · 近代", 90, [
            ("列强侵华与不平等条约", ["鸦片战争的背景与后果", "条约体系与主权沦丧", "半殖民地化因果链"]),
            ("自救与变革", ["洋务运动 / 戊戌变法 / 清末新政", "制度变革失败的前置条件", "辛亥革命的必然与偶然"]),
            ("新民主主义革命", ["五四运动与思想传播", "国共合作与分裂的因果", "抗战与解放战争转折"])
        ]),
        pack("politics", "政治 · 马克思主义哲学原理", .humanities, "唯物论 / 辩证法 / 认识论", "政治 · 哲学", 90, [
            ("唯物论与意识", ["物质决定意识与能动反作用", "规律客观性与主观能动性", "一切从实际出发"]),
            ("辩证法三大规律", ["对立统一与矛盾主次", "量变质变与度", "否定之否定"]),
            ("认识论与历史观", ["实践—认识—再实践", "真理的绝对性与相对性", "社会存在与社会意识"])
        ]),

        // 艺术与音乐（用户点到音乐 / 美术，主动扩到西方艺术史、色彩、爵士和声、视唱）
        pack("art-song", "中国美术史 · 宋代山水画三远法", .art, "郭熙《林泉高致》与散点透视", "美术 · 山水画", 90, [
            ("三远法", ["高远之势突兀（仰视）", "深远之意重叠（纵深）", "平远之意冲融（俯视散点）"]),
            ("笔墨与皴法", ["斧劈皴 / 披麻皴质感对比", "留白与虚实相生", "诗书画印一体"]),
            ("名作个案精析", ["《千里江山图》青绿设色", "《溪山行旅图》构图张力", "文人画与院体画分野"])
        ]),
        pack("art-west", "西方现代艺术流派与形式分析", .art, "印象派到包豪斯的视觉逻辑", "美术 · 西艺", 100, [
            ("印象派与外光", ["莫奈外光写生与瞬间性", "色彩并置混合与打破固有色", "笔触与视觉混合原理"]),
            ("后印象与立体主义", ["塞尚的结构与多视点", "毕加索解构与重组", "形式自律与再现的决裂"]),
            ("抽象与包豪斯", ["康定斯基的精神性抽象", "构成主义与几何秩序", "形式追随功能"])
        ]),
        pack("art-color", "设计基础 · 色彩构成与视觉心理", .art, "色相环、对比与调和的可操作规则", "美术 · 设计", 80, [
            ("色彩三要素", ["色相 / 明度 / 纯度", "色相环与邻近色互补色", "冷暖与进退感"]),
            ("对比与调和", ["同时对比与补色残像", "面积比与主次秩序", "统一与变化的边界"]),
            ("实践预测验真", ["先预测配色情绪再比对", "可读性与对比度验真", "反例：高纯度等面积冲突"])
        ]),
        pack("music-basic", "乐理基础 · 音程调式与和弦构成", .music, "从半音到七和弦的完整骨架", "音乐 · 乐理", 100, [
            ("音高与音程", ["半音全音与十二平均律", "大 / 小 / 纯 / 增 / 减音程", "音程转位与协和度"]),
            ("调式与音阶", ["大调与三种小调", "五声音阶与民族调式", "首调与固定唱名"]),
            ("三和弦与七和弦", ["大三 4+3 / 小三 3+4 半音", "减三与增三的紧张感", "大小七 / 大七 / 半减七色彩"])
        ]),
        pack("music-jazz", "爵士和声 · 延伸音与 ii-V-I", .music, "听感色彩 + 键盘即时试听", "音乐 · 爵士", 100, [
            ("七和弦家族", ["Cmaj7 的都市悬浮感", "G7 的属功能与导音张力", "Dm7 的柔和铺垫"]),
            ("ii-V-I 进行", ["功能和声 T-S-D-T", "引导音的半音解决", "转调与替代属和弦"]),
            ("听辨与即兴", ["延伸音 9 / 11 / 13 的色彩", "先预测再听和弦验真", "分句视唱与节奏切分"])
        ]),
        pack("music-solfeggio", "视唱练耳 · 节奏与旋律听写", .music, "BPM 节拍器 + 分句模唱反馈", "音乐 · 视唱", 80, [
            ("节拍与节奏型", ["2/4 3/4 4/4 强弱规律", "切分与附点节奏", "60–140 BPM 渐进跟练"]),
            ("单音与音程模唱", ["标准音 A4=440Hz 定弦", "大三度 / 纯五度听辨", "旋律轮廓记忆"]),
            ("分句视唱", ["简谱与五线谱对照", "换气点与喉头稳定", "逐句节奏反馈"])
        ]),

        // 计算机（用户原点 Redis，主动扩到算法、OS、网络、数据库）
        pack("redis", "计算机 · Redis 缓存与双写一致性", .coding, "Cache Aside 时序与并发覆盖推演", "编程 · Redis", 100, [
            ("缓存模式与穿透", ["Cache Aside 读写时序", "缓存穿透 / 击穿 / 雪崩", "布隆过滤器与空对象"]),
            ("双写一致性", ["删缓存 vs 更新缓存", "先改库再删缓存的时序推演", "延迟双删与消息队列补偿"]),
            ("工程落地与验真", ["1/3/7 天错题回炉", "先预测并发结果再跑日志验真", "幂等性与重试边界"])
        ]),
        pack("algorithm", "数据结构与算法 · 高频面试主线", .coding, "复杂度 → 双指针 → 动态规划", "编程 · 算法", 120, [
            ("复杂度与数组", ["时间与空间复杂度推导", "双指针与滑动窗口", "二分边界与循环不变量"]),
            ("树与图", ["DFS / BFS 遍历骨架", "最短路与拓扑排序", "并查集与连通性"]),
            ("动态规划", ["状态定义与转移方程", "背包与子序列模型", "先预测状态再验真反例"])
        ]),
        pack("os-net", "操作系统与计算机网络核心专题", .coding, "进程调度 / 内存 / TCP 三次握手", "编程 · 底层", 110, [
            ("进程与线程", ["调度算法与上下文切换", "锁 / 信号量与死锁条件", "协程与用户态切换"]),
            ("内存与存储", ["虚拟内存与分页", "页面置换与局部性", "缓存一致性与 MESI"]),
            ("TCP/IP", ["三次握手与四次挥手状态机", "拥塞控制与滑动窗口", "先预测丢包行为再验真"])
        ]),

        // 主动外推：医学 / 经济金融 / 小语种 / 教育学
        pack("anatomy", "医学基础 · 系统解剖学总论", .science, "运动 / 循环 / 神经三大系统", "医学 · 解剖", 110, [
            ("运动系统", ["骨 / 关节 / 肌的协同", "重要骨性标志", "关节运动轴与自由度"]),
            ("循环与呼吸", ["体循环肺循环路径", "心腔与瓣膜血流方向", "气体交换与通气/血流比"]),
            ("神经系统", ["中枢与外周划分", "脑神经十二对速记", "反射弧与传导通路"])
        ]),
        pack("microecon", "经济学 · 微观原理与市场结构", .humanities, "供需 / 弹性 / 市场失灵", "经济 · 微观", 100, [
            ("供需与弹性", ["需求曲线移动 vs 沿曲线移动", "价格弹性与总收益", "税收归宿先预测再验真"]),
            ("消费者与生产者", ["边际效用递减", "成本曲线与规模经济", "利润最大化条件"]),
            ("市场结构与失灵", ["完全竞争到寡头", "外部性与公共品", "信息不对称与逆向选择"])
        ]),
        pack("accounting", "财会 · 会计恒等式与报表勾稽", .humanities, "借贷记账 → 三大报表联动", "财会 · 基础", 90, [
            ("借贷记账", ["资产 = 负债 + 所有者权益", "借贷方向与科目性质", "试算平衡与错账更正"]),
            ("三大报表", ["利润表与权责发生制", "资产负债表勾稽关系", "现金流量表三类活动"]),
            ("比率与验真", ["偿债 / 营运 / 盈利能力", "先预测报表影响再核对", "反例：赊销对现金流的影响"])
        ]),
        pack("japanese", "日语 · N3 文法与听解专项", .custom, "助词 / 授受 / 敬语 + 语音跟读", "小语种 · 日语", 90, [
            ("助词与格关系", ["は / が 的主题与主语", "に / で / を 的场景判定", "复合助词与语气"]),
            ("授受与敬语", ["あげる / くれる / もらう 方向", "尊敬 / 谦让 / 丁寧", "商务场景误用反例"]),
            ("听解与跟读", ["音便与缩约形式", "语速适应与影子跟读", "即时问答语音抽查"])
        ]),
        pack("pedagogy", "教育学 · 学习科学与间隔复习", .custom, "检索练习 / 费曼 / 认知负荷", "通识 · 学习法", 80, [
            ("检索练习", ["主动回忆 vs 被动重读", "能力幻觉的成因", "测试效应的实验证据"]),
            ("间隔与交错", ["1 / 3 / 7 / 15 天记忆曲线", "交错练习与辨别学习", "合意困难边界"]),
            ("费曼与认知负荷", ["以教促学的因果链", "内在 / 外在 / 相关负荷", "工作记忆容量与分段"])
        ])
    ]

    static func packs(for category: SubjectCategory) -> [PreparedMaterialPack] {
        all.filter { $0.category == category }
    }

    static var categoryGroups: [(SubjectCategory, [PreparedMaterialPack])] {
        SubjectCategory.allCases.compactMap { cat in
            let items = packs(for: cat)
            return items.isEmpty ? nil : (cat, items)
        }
    }

    /// Generate causal-chain + analogy + boundary + Obsidian [[WikiLink]] Markdown for a prepared pack.
    static func markdownContent(for pack: PreparedMaterialPack) -> String {
        markdownContent(
            title: pack.title,
            category: pack.category,
            subtitle: pack.subtitle,
            chapters: pack.chapters
        )
    }

    /// Generate causal-chain + analogy + boundary + Obsidian [[WikiLink]] Markdown for any chapter outline.
    static func markdownContent(
        title: String,
        category: SubjectCategory,
        subtitle: String,
        chapters: [PreparedChapter]
    ) -> String {
        var blocks: [String] = [
            "# \(title)",
            "",
            "> [!note] 本资料为「课程大纲引导包」：内置章节脉络与思考提示，建议结合右上角 AI 智能备课或导入本地教材/词表获得完整原文语料。",
            "> [!abstract] 学科导览（\(category.rawValue)）",
            "> 核心主线：\(subtitle.isEmpty ? title : subtitle)",
            "> 总览关联：[[\(title)]] · 学科方向：#\(category.rawValue.replacingOccurrences(of: " ", with: ""))",
            ""
        ]

        for (chapIdx, chapter) in chapters.enumerated() {
            let neighborChapter = chapIdx + 1 < chapters.count ? chapters[chapIdx + 1].title : chapters.first?.title
            blocks.append("## \(chapter.title)")
            blocks.append("")
            blocks.append("> [!abstract] 章节脉络：\(chapter.summary.isEmpty ? chapter.title : chapter.summary)")
            if let nextChap = neighborChapter, nextChap != chapter.title {
                blocks.append("> 前后衔接：[[\(title)]] -> [[\(chapter.title)]] -> [[\(nextChap)]]")
            } else {
                blocks.append("> 所属总览：[[\(title)]] · 本章节点：[[\(chapter.title)]]")
            }
            blocks.append("")

            for (secIdx, section) in chapter.sections.enumerated() {
                let prevSec = secIdx > 0 ? chapter.sections[secIdx - 1] : nil
                let nextSec = secIdx + 1 < chapter.sections.count ? chapter.sections[secIdx + 1] : nil
                let neighbor = nextSec ?? prevSec
                blocks.append("### \(section)")
                blocks.append(
                    sectionExplanation(
                        category: category,
                        packTitle: title,
                        chapterTitle: chapter.title,
                        sectionTitle: section,
                        neighborSection: neighbor
                    )
                )
                blocks.append("")
            }
        }
        return blocks.joined(separator: "\n")
    }

    /// Produce concrete causal prose, cross-subject analogy, boundary warning, and [[WikiLink]]s for one section.
    static func sectionExplanation(
        category: SubjectCategory,
        packTitle: String,
        chapterTitle: String,
        sectionTitle: String,
        neighborSection: String?
    ) -> String {
        let angle = categoryPedagogicalFrame(for: category)
        let neighborLink = neighborSection.map { " · 下游串联：[[\($0)]]" } ?? ""
        return """
        - **因果主链**：围绕「\(sectionTitle)」，必须先明确\(angle.precondition) —— 一旦前置触发条件成立，\(angle.mechanism) 就会发生作用，最终导致\(angle.consequence)。
        - **生活类比 / 具象场景**：可以把「\(chapterTitle)」里的「\(sectionTitle)」想成\(angle.analogy)：规则定在前头，边界才不会失控。
        - **高频误区与反例警戒**：\(angle.pitfall)（如果把前因和结果说反，或只背结论不看前提，就很容易踩坑）。
        - **双向关联 [[WikiLink]]**：[[\(packTitle)]] · [[\(chapterTitle)]] · [[\(sectionTitle)]]\(neighborLink)
        """
    }

    private struct CategoryPedagogicalFrame {
        let precondition: String
        let mechanism: String
        let consequence: String
        let analogy: String
        let pitfall: String
    }

    private static func categoryPedagogicalFrame(for category: SubjectCategory) -> CategoryPedagogicalFrame {
        switch category {
        case .coding:
            return CategoryPedagogicalFrame(
                precondition: "并发访问、网络边界与状态读写顺序这些工程约束",
                mechanism: "核心数据结构、协议流转或隔离屏障",
                consequence: "延迟抖动、脏写不一致或雪崩风险被可控收敛",
                analogy: "十字路口先设红绿灯和缓冲车道，再放行高峰车流",
                pitfall: "切忌脱离吞吐量/并发时序孤立记API名字，要先追问「极端流量打进来时哪一层先扛不住」"
            )
        case .science:
            return CategoryPedagogicalFrame(
                precondition: "模型适用条件、守恒前提或函数连续可导边界",
                mechanism: "关键变量之间的微分、动态平衡或能量转化规律",
                consequence: "系统状态演化方向或极值/反应限度被唯一确定",
                analogy: "给过山车标出轨道最高点与摩擦力阈值，再算每一秒的速度",
                pitfall: "不能只代公式不查定义域与符号变化；前提不满足时原定理会直接失效"
            )
        case .humanities:
            return CategoryPedagogicalFrame(
                precondition: "构成要件、历史语境与权力/利益约束前提",
                mechanism: "文本内部结构、规范逻辑或制度博弈链条",
                consequence: "权利义务归属或历史/文本深层张力得以成立",
                analogy: "判案前先逐条核对证据链和免责条款，再落锤定性",
                pitfall: "避免只凭感觉贴标签，必须把每一步构成要件或时代限制指出来"
            )
        case .english:
            return CategoryPedagogicalFrame(
                precondition: "语境信号、构词词根与时态/语态说话人立场",
                mechanism: "句子主干成分、逻辑连接词或固定搭配映射",
                consequence: "长难句真实语义与地道口语表达精准落地",
                analogy: "拆积木时先认出底座主谓宾，再看修饰零件往哪边卡扣",
                pitfall: "不要逐字硬译中文习惯，注意逻辑反转词和虚实语气边界"
            )
        case .art:
            return CategoryPedagogicalFrame(
                precondition: "观察视角、光源位置与画面对比层级",
                mechanism: "黄金比例、冷暖补色与疏密节奏调控",
                consequence: "视觉重心清晰聚焦且空间质感真实可感",
                analogy: "舞台追光灯只打主角，其余群演压暗留白才能看出层次",
                pitfall: "不要把所有局部画得一样亮或一样满，失去对比就失去了呼吸感"
            )
        case .music:
            return CategoryPedagogicalFrame(
                precondition: "调号、拍号与和弦稳定音程参考系",
                mechanism: "三音/七音张力变化与节奏重音律动推进",
                consequence: "明暗色彩对比与流畅解决的听觉期待满足",
                analogy: "说话时先抛出半句悬念，再落回句号让人心里踏实",
                pitfall: "只背音名不唱音程倾向，换个调就容易迷失解决方向"
            )
        case .custom:
            return CategoryPedagogicalFrame(
                precondition: "问题边界、核心前提与评价标准",
                mechanism: "要素间的因果触发与关键判别规则",
                consequence: "知识可迁移应用且不再被表面伪装误导",
                analogy: "先把地图指北针摆正，再决定下一脚迈向哪条岔路",
                pitfall: "避免把“看着眼熟”当成“真的会了”，必须脱离提示能亲口讲顺因果链"
            )
        }
    }
}

