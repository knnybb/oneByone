import Foundation

// MARK: - Built-in 5 Flagship Courses & Custom Course Builder

enum BuiltInCourses {
    static func all() -> [SubjectCourse] {
        return [
            redisCourse(),
            englishCourse(),
            musicCourse(),
            scienceCourse(),
            humanitiesCourse(),
            artCourse()
        ]
    }

    static func redisCourse() -> SubjectCourse {
        let steps: [LessonStep] = [
            LessonStep(
                id: 0,
                phase: "清错题",
                speech: "先不急着往前走。上次「删缓存而不是更新缓存」，你第一个关键词答对了，第二个还差一步。今天我们就把这一条主线走完。",
                analogySpeech: "换个生活类比：就像奶茶店黑板上的今日特价，改了五次价格还没开门营业，与其店员每次都去擦黑板重写，不如先把旧黑板擦掉，等第一个顾客进门问价时再写一次。",
                prerequisiteTitle: "前置补漏：什么是 Cache Aside（旁路缓存）",
                prerequisiteSpeech: "花三十秒补一下地基：应用程序读数据时先看缓存，缓存没有再查数据库并写回缓存；写数据时由应用程序自己负责维护数据库和缓存的一致性，这就叫旁路缓存。",
                caption: "从你上次答错的题开始，而不是问「今天想学什么」。",
                board: ["今天只做一件事：把错题 #02 讲透", "开场不抽新题，只清到期错题"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            ),
            LessonStep(
                id: 1,
                phase: "讲一点",
                speech: "想象运营小 B 把一杯奶茶从 80 块改成 66 块。数据库改完，顺手把缓存删掉。下一位顾客来问价，缓存没了，只好去库里拿 66，再写回缓存。这就是先改库，再删缓存。",
                analogySpeech: "再打个比方：你改了手机通讯录里朋友的电话，把便签纸直接撕掉最省事；下次真要打电话时，再去通讯录看一眼最新号码抄在便签上。",
                prerequisiteTitle: "前置补漏：什么是缓存命中与回源",
                prerequisiteSpeech: "如果在 Redis 里直接查到了数据，叫缓存命中；如果没查到，穿透到 MySQL 数据库去读最新值，就叫回源。",
                caption: "具体人物 + 时间线 + 生活类比，不用抽象符号。",
                board: ["时间线：", "  小 B 改价：DB 80 → 66", "  删除 cache:shop:10", "  顾客来查：未命中 → 读 DB 66 → 写回缓存", "", "为什么删，不是改：", "  ① 幂等：删一次 / 两次，结果一样", "  ② 写多读少：不必每次都算新值"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            ),
            LessonStep(
                id: 2,
                phase: "提问",
                speech: "现在话筒交给你：删缓存而不是更新缓存，两个关键词分别是什么？直接开口说，想不起来也没关系，先把会的那半说出来。",
                analogySpeech: "提示一下：第一个词代表「做一次和做十次效果一样」；第二个词代表「改了很多次但没人来看」。",
                prerequisiteTitle: "前置补漏：什么是幂等性 (Idempotence)",
                prerequisiteSpeech: "幂等在计算机里很简单：同一个操作执行一次，和连续执行十次，系统最终的状态完全一样。比如删除同一个 Key。",
                caption: "老师不问「懂了吗」，只问一个有判分标准的问题。",
                board: ["判分要点（先写好，再问）：", "  结论：幂等 / 写多读少", "  因果：改缓存要算新值；删缓存让下次读回源"],
                mode: "ask",
                expectedKeywords: ["幂等", "写多读少"],
                sampleVoiceAnswers: ["一个是幂等，一个是写多读少", "幂等性，删一次和删两次结果一样"],
                rightResponse: "对，第一个是幂等。删一次和删两次，结果一样。第二个再想一步：价格被改了五次，却一直没人来查，反复更新缓存是不是白算？",
                wrongResponse: "没关系，先记住一个词：幂等。意思是删一次、删两次，结果都一样。再想第二个：改了五次没人看，反复更新缓存是不是白算？"
            ),
            LessonStep(
                id: 3,
                phase: "追问因果",
                speech: "所以第二个关键词是写多读少。别背结论，用你自己的话跟老师说一遍：为什么写多读少时，删缓存比改缓存更划算？",
                analogySpeech: "就像没人看公告栏的时候，没必要每改一次草稿就去重新排版打印贴出来，等有人看时再印最新的一版。",
                prerequisiteTitle: "前置补漏：复杂缓存组装成本",
                prerequisiteSpeech: "真实项目里缓存一个店铺详情往往要查三四张表再拼装成 JSON，每次更新数据库都重算一遍缓存，CPU 和连接池都会被浪费。",
                caption: "顺着你的答案追问因果链，而不是替你总结。",
                board: ["写多读少：", "  更新缓存 = 每次写都算新值（可能没人读）", "  删除缓存 = 等真有人读时再算一次", "代价：第一次读会回源，要防击穿"],
                mode: "ask",
                expectedKeywords: ["没人查", "白算", "推迟"],
                sampleVoiceAnswers: ["因为改了五次没人查，每次重算新值都白算了", "把计算推迟到真正有人读的时候"],
                rightResponse: "好，这次因果链非常完整。记住老师补的代价：删除后第一次读会回源，所以后面才要接互斥锁。",
                wrongResponse: "换成生活话：黑板改了五次没人看，与其每次擦干净重写，不如等第一个进教室的人来问。这就是按需计算。"
            ),
            LessonStep(
                id: 4,
                phase: "预测改动",
                speech: "打开 ShopServiceImpl 的 update。先别动手改，用语音预测一下：如果把删缓存那一行注释掉，改价为 66 后立刻跑查询，会拿到 80 还是 66？",
                analogySpeech: "账本改成了 66，但旧价签 80 没撕掉，顾客第一眼看的是价签还是账本？",
                prerequisiteTitle: "前置补漏：查询路径优先级",
                prerequisiteSpeech: "在 queryById 里，代码第一行就是 stringRedisTemplate.opsForValue().get(key)，只要非空就直接返回，根本不会去查数据库。",
                caption: "先开口预测，再跑命令核对；运行结果说了算。",
                board: ["// 学生先预测，老师不抢答", "update(shop):", "  updateById(shop);", "  // redisTemplate.delete(key)  ← 假设去掉", "", "预测：再查会拿到 80 还是 66？"],
                mode: "ask",
                expectedKeywords: ["80", "旧缓存"],
                sampleVoiceAnswers: ["会拿到旧值 80，因为缓存没删", "拿到 80，直接命中了旧缓存"],
                rightResponse: "你的预测是拿到旧值 80。好，别改口，我们直接跑验证脚本，看运行结果站不站你这边。",
                wrongResponse: "先不下结论。给一个可验证的预测：再查会拿到 80 还是 66？我们让脚本运行结果来判。"
            ),
            LessonStep(
                id: 5,
                phase: "跑验证与认领",
                speech: "结果出来了：去掉删缓存查询是 80，加回 delete 这一行再查就是 66。注意成果认领：delete 这一行是你亲手恢复的，验证脚本是老师搭的。",
                analogySpeech: "就像实验报告里，核心变量是你调的，测量仪器是实验室准备好的，账要算清楚。",
                prerequisiteTitle: "前置补漏：为什么要做代码认领",
                prerequisiteSpeech: "很多同学用 AI 写完代码觉得自己懂了，其实换个地方还是不会写。明确标出哪一行是你自己写的，才能逼出真正的手感。",
                caption: "可重跑的命令 + 代码归属认领，拒绝虚假学会。",
                board: ["$ run VerifyDay5", "  改价 66 → 查询：80   ← 缓存未删，旧值", "  加回 delete(key) → 查询：66 ✅", "", "代码认领：你亲手写了 delete(key)，验证脚手架由老师提供"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            ),
            LessonStep(
                id: 6,
                phase: "三句收尾",
                speech: "第一句：今天打通了错题 02 的因果链。第二句：02 三天后回访，03 明天清。第三句：下次从「缓存删后第一个并发读怎么办」接着走。下课。",
                analogySpeech: "今天收工，留个悬念给明天：价签刚撕掉的那一秒，突然冲进来一千个顾客同时问价，账房先生怎么扛得住？",
                prerequisiteTitle: "下节预告：缓存击穿与互斥锁",
                prerequisiteSpeech: "当热点 Key 失效瞬间大量并发打穿到数据库，就叫缓存击穿。下节课我们用互斥锁和逻辑过期来解决。",
                caption: "30 分钟底线，三句收尾，留下次能接上的钩子。",
                board: ["收尾三句：", "  1. 今天完成了 #02 因果链与代码验证", "  2. #02 三天后回访，#03 明天清", "  3. 下次接：删缓存后的首个高并发读（防击穿）", "", "下课。可一键导出今日 Markdown 学习报告。"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            )
        ]

        let knowledge = KnowledgeNode(
            id: "redis-root",
            title: "Redis 缓存与双写一致性",
            summary: "Day 5 核心主线：Cache Aside 模式、删除策略与并发边界",
            mastery: .needsReview,
            explainSpeech: "这棵知识树围绕一个核心问题展开：当 MySQL 数据库和 Redis 缓存同时存在时，怎么用最小代价保证数据不错乱。",
            quizPrompt: "用一句话总结：Cache Aside 模式在更新数据时的标准动作顺序是什么？",
            expectedKeywords: ["先改库", "再删缓存"],
            boardLines: ["主干：Redis 缓存与双写一致性", "分支：读写流程 / 删 vs 改 / 并发时序边界"],
            children: [
                KnowledgeNode(
                    id: "redis-b1",
                    title: "为什么删缓存而非更新缓存",
                    summary: "两大核心依据：幂等性 + 写多读少按需计算",
                    mastery: .needsReview,
                    explainSpeech: "删缓存有两个决定性优势：第一，删除是幂等的，删一次和删十次结果一样；第二，在写多读少的场景下，删缓存能把计算新值的开销推迟到真正有人来读的时候。",
                    quizPrompt: "考考你这一节点：为什么说写多读少时更新缓存会造成浪费？",
                    expectedKeywords: ["没人读", "白算", "写多读少"],
                    boardLines: ["节点：删缓存 vs 更新缓存", "1. 幂等性：delete(key) 天然幂等", "2. 惰性计算：写多读少时不白算新值"],
                    children: [
                        KnowledgeNode(
                            id: "redis-b1-c1",
                            title: "幂等性 (Idempotence)",
                            summary: "多次重复执行删除，缓存最终状态一致",
                            mastery: .mastered,
                            explainSpeech: "幂等的意思是无论重试多少次删除，那个 Key 都是不存在状态，不会因为网络重试把旧值覆盖新值。",
                            quizPrompt: "如果两个线程先后执行更新缓存，和先后执行删除缓存，哪个更容易因为网络延迟产生旧数据覆盖？",
                            expectedKeywords: ["更新缓存", "旧值覆盖"],
                            boardLines: ["考点：并发写下的幂等安全", "更新缓存：线程 A 旧值可能晚到覆盖线程 B 新值", "删除缓存：两次删除结果依然是空"],
                            children: []
                        ),
                        KnowledgeNode(
                            id: "redis-b1-c2",
                            title: "写多读少惰性回源",
                            summary: "避免无人读取时的无效序列化与联表计算",
                            mastery: .needsReview,
                            explainSpeech: "如果后台一分钟改价十次，但半小时才有一个顾客查询，删除缓存能省掉九次无意义的缓存重算。",
                            quizPrompt: "删缓存策略付出的代价是什么？第一次来读的请求会经历什么？",
                            expectedKeywords: ["首次回源", "缓存击穿"],
                            boardLines: ["考点：惰性回源的收益与代价", "收益：省去无人访问时的计算", "代价：首次读请求必穿透回源"],
                            children: []
                        )
                    ]
                ),
                KnowledgeNode(
                    id: "redis-b2",
                    title: "先改库还是先删缓存",
                    summary: "六步时序表对比：为什么先删缓存极易永久脏",
                    mastery: .unlearned,
                    explainSpeech: "如果先删缓存再改数据库，一旦在改库完成前有读请求进来，读请求就会把数据库里的旧值重新写回缓存，导致缓存永久停留在旧值。",
                    quizPrompt: "在「先删缓存再改库」的异常时序里，是谁把旧数据重新塞回缓存的？",
                    expectedKeywords: ["并发读", "回写旧值"],
                    boardLines: ["节点：先后顺序时序对比", "先删缓存：运营删缓存 → 顾客读旧库80并回写缓存 → 运营改库66（缓存永久脏为80）", "先改库：改库66 → 删缓存（安全）"],
                    children: []
                )
            ]
        )

        return SubjectCourse(
            id: "redis-day5",
            name: "编程 · Redis 缓存与双写一致性",
            category: .coding,
            subtitle: "hm-dianping 实战提取 · 状态机驱动一对一代码私教",
            speechLocale: "zh-CN",
            steps: steps,
            wrongQuestions: [
                WrongQuestionItem(
                    id: "rq-2",
                    code: "错题 #02",
                    scheduleBadge: "今天必清 · 1/3/7天队列",
                    resolved: false,
                    question: "删缓存而不是更新缓存，两个关键词分别是什么？写多读少时删有什么额外好处？",
                    gradingCriteria: "判分因果链：① 幂等（多次删除状态一致） ② 写多读少（避免无人读取时反复白算新值）",
                    options: [
                        WrongQuestionOption(letter: "A", text: "幂等；写多读少时不必反复计算新值", answerValue: "幂等，写多读少时不必反复算新值"),
                        WrongQuestionOption(letter: "B", text: "事务；删缓存比改缓存执行更快", answerValue: "事务，删缓存更快"),
                        WrongQuestionOption(letter: "C", text: "原子性；立即节省 Redis 内存占用", answerValue: "原子性，省内存")
                    ]
                ),
                WrongQuestionItem(
                    id: "rq-3",
                    code: "错题 #03",
                    scheduleBadge: "明日回访",
                    resolved: false,
                    question: "先删缓存再改库，什么情况下会永久脏？中间插进来的是哪一步？",
                    gradingCriteria: "判分因果链：运营删缓存后、改库完成前，顾客并发读未命中，从旧库读到 80 并写回缓存。",
                    options: []
                ),
                WrongQuestionItem(
                    id: "rq-9",
                    code: "错题 #09",
                    scheduleBadge: "3 天后回访",
                    resolved: false,
                    question: "逻辑过期的 key 如果误设了 Redis TTL，会发生什么？「先返回旧数据」为什么失效？",
                    gradingCriteria: "判分因果链：TTL 到期会被 Redis 物理删除，导致缓存未命中，无法返回旧数据兜底。",
                    options: []
                )
            ],
            article: ArticleContent(
                title: "为什么「先改库，再删缓存」不是一句死口号",
                badge: "5 分钟深度精讲",
                intro: "缓存不是数据库的镜像副本，而是「某次查询结果的快照暂存」。一旦数据库记录变更，旧快照便立刻失去可信度。",
                sections: [
                    ArticleSectionItem(
                        id: "s1",
                        heading: "用具体业务角色代替 A/B 抽象符号",
                        body: "运营小 B 在管理后台把奶茶单价从 80 改为 66。数据库更新成功后，她顺手将 cache:shop:10 删除。随后顾客小 A 发起查询请求，由于缓存未命中，自动回源到数据库读取最新值 66 并写回缓存。这个「删」的动作，把计算新值的成本推迟到了真正有人关心结果的那一刻。"
                    ),
                    ArticleSectionItem(
                        id: "s2",
                        heading: "方案的边界与代价",
                        body: "删除之后，紧随其后的第一次读请求一定会穿透到数据库；如果该 Key 恰好是高频访问的热点商品，瞬间并发回源就可能引发缓存击穿。因此 Day 6 必须引入互斥锁或逻辑过期补齐防线。"
                    )
                ],
                takeaway: "核心定律：删缓存操作天然幂等（删一次与删十次结果一致）；而更新缓存每次写都必须承担计算成本与并发乱序覆盖风险。",
                boundaryNote: "适用边界：读多写少或写多读少的常规业务均适用；强一致金融账务不可依赖旁路缓存。"
            ),
            knowledgeRoot: knowledge,
            vocabItems: [],
            englishPassage: nil,
            musicTheory: nil,
            songPractice: nil,
            resources: [
                ResourceItem(name: "Day5-缓存与双写一致性.md", kind: "讲义", note: "内置 Markdown 双链笔记 · 已映射至图谱"),
                ResourceItem(name: "ShopServiceImpl.java", kind: "代码", note: "hm-dianping 核心业务类"),
                ResourceItem(name: "Redis-1-3-7天错题队列.md", kind: "错题", note: "艾宾浩斯间隔回访记录")
            ],
            ownership: OwnershipClaim(
                studentClaimedWork: "ShopServiceImpl.update() 中 stringRedisTemplate.delete(CACHE_SHOP_KEY + id) 事务内恢复与异常回滚判断",
                tutorScaffoldedWork: "VerifyDay5 并发读写压测脚本与时序对比验证工具",
                verifiedByStudent: true
            )
        )
    }

    static func englishCourse() -> SubjectCourse {
        let steps: [LessonStep] = [
            LessonStep(
                id: 0,
                phase: "清生词旧账",
                speech: "Welcome back! 上次阅读里遇到的单词 retrospect，你还记得词根 spect 是什么意思吗？我们先清掉这个词根，再去读今天的外刊段落。",
                analogySpeech: "联想一下：眼镜叫 spectacles，观众叫 spectator，它们中间都有 spect，就是「用眼睛看」的意思。",
                prerequisiteTitle: "前置词根：拉丁词根 spect / spic = 看 (look)",
                prerequisiteSpeech: "英语里只要带有 spect，核心动作都和「看」有关：retro 是向后，向后看就是回顾 retrospect；intro 是向内，向内看就是内省 introspect。",
                caption: "英语课不死背单词表，先抓词根画面感，再放回真题外刊。",
                board: ["今日主线：词根 spect 家族 + 外刊长难句精读", "到期生词 #E01：retrospect = retro(向后) + spect(看) → 回顾"],
                mode: "ask",
                expectedKeywords: ["向后看", "回顾"],
                sampleVoiceAnswers: ["spect 是看的意思，retrospect 是回顾、往回看", "向后看，也就是回顾过去"],
                rightResponse: "Exactly! spect 就是看，往回看就是回顾 in retrospect。记住这个画面，同族的十几个考研雅思核心词就全通了。",
                wrongResponse: "没关系，记住眼镜 spectacles 是用来「看」的，所以 spect 就是看。加上前缀 retro 向后，向后看就是「回顾」。"
            ),
            LessonStep(
                id: 1,
                phase: "外刊长难句拆解",
                speech: "现在看精读第一段：Why does re-reading textbook chapters create an illusion of competence, whereas active recall rewires neural pathways? 先找主干动词，你觉得 whereas 前后在对比哪两件事？",
                analogySpeech: "就像看别人健身视频觉得自己也会练了（这叫能力错觉），只有自己举起哑铃肌肉才会酸痛生长（这叫主动回忆重塑神经）。",
                prerequisiteTitle: "前置语法：whereas 的强转折对比结构",
                prerequisiteSpeech: "在学术英语里，whereas 就像天平的支点，专门用来把两个截然相反的机制放在一起对比：前半句是反面做法，后半句是正面机制。",
                caption: "长难句先抓逻辑支点（whereas），再切主谓宾，不逐词硬翻。",
                board: ["原句骨架拆解：", "  [主句] Re-reading creates an illusion of competence (重读制造能力错觉)", "  [对比支点] whereas (然而/反观)", "  [从句] active recall rewires neural pathways (主动回忆重塑神经通路)"],
                mode: "ask",
                expectedKeywords: ["被动重读", "主动回忆", "能力错觉"],
                sampleVoiceAnswers: ["对比反复重读制造的能力错觉，和主动回忆重塑神经通路", "前半句讲被动重读没用，后半句讲主动回忆有效"],
                rightResponse: "Spot on! 一眼就抓住了 whereas 两端的对比核心。阅读理解的出题点往往就藏在这个对比支点上。",
                wrongResponse: "先看 whereas 这个词，它代表前后打擂台：左边是 re-reading（反复重读制造错觉），右边是 active recall（主动回忆重塑大脑）。"
            ),
            LessonStep(
                id: 2,
                phase: "语音跟读与精翻",
                speech: "轮到你开口读或试着翻译短语 illusion of competence：为什么作者用 illusion 这个词形容「看懂了讲义」的感觉？",
                analogySpeech: "海市蜃楼和魔术幻觉都叫 illusion——书开着的时候觉得自己全懂，合上书却一句话讲不出来，这就是典型的能力幻觉。",
                prerequisiteTitle: "前置辨析：illusion (幻觉/错觉) vs delusion (妄想)",
                prerequisiteSpeech: "illusion 是感官或认知上的错觉，比如把「看着眼熟」误以为是「真正掌握」；外刊极爱用 an illusion of 加抽象名词。",
                caption: "结合「单词检测」与「英语文章阅读」模块，边读边用语音输出。",
                board: ["核心表达认领：", "  illusion of competence → 能力错觉 / 假性学会", "  conspicuous gap → 显眼的差距 (con + spic 看 → 一眼看穿)", "  in retrospect → 回顾往昔"],
                mode: "ask",
                expectedKeywords: ["能力错觉", "看着眼熟"],
                sampleVoiceAnswers: ["因为只是看着眼熟，产生了自己已经掌握的能力错觉", "合上书就不会了，所以是能力幻觉"],
                rightResponse: "非常地道！不仅词义准，把背后「眼熟不等于会用」的逻辑也讲透了。已将这组核心词标记为掌握。",
                wrongResponse: "我们可以直接译成「能力错觉」：看着答案觉得全对，自己动手却写不出，这就是 illusion of competence。"
            ),
            LessonStep(
                id: 3,
                phase: "三句收尾",
                speech: "今天我们拿下了 spect 词根家族和 whereas 对比长难句。切到「单词检测」或「英语文章阅读」模块可以随时听发音和双语精读。下课！",
                analogySpeech: "语言不是背出来的，是像这样一问一答用出来的。",
                prerequisiteTitle: "复习钩子：3 天后听音拼写抽查",
                prerequisiteSpeech: "三天后开场我会直接念英文例句，看你能不能听音辨出 retrospect 和 conspicuous。",
                caption: "可随时在顶栏切换「单词检测」与「英语文章阅读」专项模块。",
                board: ["英语课收尾三句：", "  1. 掌握词根 spect (retrospect / conspicuous / perspective)", "  2. 拆解外刊对比长难句 (illusion of competence)", "  3. 3 天后听音辨义回访 #E01"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            )
        ]

        let vocab: [VocabCard] = [
            VocabCard(
                id: "v1",
                word: "retrospect",
                phonetic: "/ˈretrəspekt/",
                pos: "n.",
                meaning: "回顾，回想（常用于 in retrospect 回想起来）",
                rootNote: "retro- (向后) + spect (看) → 向后看 → 回顾",
                exampleEn: "In retrospect, simply re-reading notes was the least efficient way to study.",
                exampleZh: "回想起来，单纯重读笔记是效率最低的学习方式。",
                explainSpeech: "retrospect，重音在第一音节。retro 是向后，spect 是看，合起来就是回头看、回顾。最常考短语是 In retrospect。",
                quizPrompt: "请用语音回答：in retrospect 是什么意思？其中的词根 spect 代表什么动作？",
                expectedKeywords: ["回顾", "向后看"],
                mastered: false
            ),
            VocabCard(
                id: "v2",
                word: "conspicuous",
                phonetic: "/kənˈspɪkjuəs/",
                pos: "adj.",
                meaning: "显眼的，引人注目的，一目了然的",
                rootNote: "con- (共同/完全) + spic (看) + -uous → 大家一眼都能看到的 → 显眼的",
                exampleEn: "There is a conspicuous gap between passive recognition and active mastery.",
                exampleZh: "在被动眼熟与主动掌握之间，存在着一条显眼的鸿沟。",
                explainSpeech: "conspicuous，中间的 spic 就是 spect 的变体，代表看。所有人都能一眼看到，就是「显眼的、引人注目的」。",
                quizPrompt: "考考你：conspicuous 的中文意思是什么？它和哪个词根同源？",
                expectedKeywords: ["显眼", "spect", "spic"],
                mastered: false
            ),
            VocabCard(
                id: "v3",
                word: "paradigm",
                phonetic: "/ˈpærədaɪm/",
                pos: "n.",
                meaning: "范式，典范，思维模式（尾字母 g 不发音）",
                rootNote: "para- (在旁边) + deiknynai (展示) → 摆在旁边作示范的模板 → 范式",
                exampleEn: "Socratic voice tutoring represents a paradigm shift in personalized education.",
                exampleZh: "苏格拉底式语音家教代表了个性化教育的一次范式转移。",
                explainSpeech: "注意发音 paradigm，字母 g 不发音，读作 para-dime。常考搭配 paradigm shift，意思是范式转移、底层模式的彻底改变。",
                quizPrompt: "paradigm shift 在学术文章里通常翻译为什么？注意哪个字母不发音？",
                expectedKeywords: ["范式转移", "g不发音"],
                mastered: true
            ),
            VocabCard(
                id: "v4",
                word: "ubiquitous",
                phonetic: "/juːˈbɪkwɪtəs/",
                pos: "adj.",
                meaning: "无处不在的，普遍存在的",
                rootNote: "源自拉丁语 ubique (everywhere) → 随处可见的",
                exampleEn: "Although AI chatbots are ubiquitous, true one-on-one pedagogical pacing remains rare.",
                exampleZh: "尽管 AI 聊天机器人已无处不在，真正的一对一教学节奏依然罕见。",
                explainSpeech: "ubiquitous 读作 you-BIK-wi-tus，意思是无处不在的，相当于 everywhere 的高级学术替换词。",
                quizPrompt: "请说出 ubiquitous 的中文释义，它相当于哪个常见基础词？",
                expectedKeywords: ["无处不在", "everywhere"],
                mastered: false
            )
        ]

        let passage = EnglishPassage(
            title: "Why Cramming Fails: The Neuroscience of Active Recall",
            sourceBadge: "Cognitive Science · 考研/雅思/托福精读双语篇",
            paragraphs: [
                EnglishParagraph(
                    id: "p1",
                    en: "Why does re-reading textbook chapters create an illusion of competence, whereas active recall rewires neural pathways? In retrospect, most students confuse fluency of recognition with depth of understanding.",
                    zh: "为什么反复重读教材章节会制造一种「能力错觉」，而主动回忆却能重塑神经通路？回想起来，大多数学生都把「识别的流利感」误当成了「理解的深度」。",
                    grammarNote: "【语法骨架】whereas 引导对比状语从句；confuse A with B（把 A 与 B 混淆）。",
                    highlightWords: ["illusion of competence", "active recall", "In retrospect"],
                    explainSpeech: "第一段开门见山：用 whereas 对比了被动重读和主动回忆。核心短语 confuse fluency of recognition with depth of understanding，意思是把看着眼熟当成了真懂。",
                    quizPrompt: "听完第一段：作者认为大多数学生把什么和「理解的深度」搞混了？",
                    expectedKeywords: ["识别流利感", "能力错觉"]
                ),
                EnglishParagraph(
                    id: "p2",
                    en: "When a tutor pauses and asks you to articulate the causal chain in your own words, a conspicuous gap often emerges. That momentary struggle is precisely what triggers long-term memory consolidation.",
                    zh: "当老师停下来让你用自己的话阐述因果链时，一条显眼的差距往往就会浮现。而那一瞬间的绞尽脑汁，恰恰是触发长期记忆巩固的关键。",
                    grammarNote: "【语法骨架】When 引导时间状语从句；what triggers... 为名词性从句作表语，强调「正是那种费力的提取过程促成了记忆巩固」。",
                    highlightWords: ["articulate", "conspicuous gap", "consolidation"],
                    explainSpeech: "第二段解释了为什么老师要停下来追问你：当你努力组织语言回答时，大脑经历的 momentary struggle（短暂费力思考），正是触发长期记忆巩固的开关。",
                    quizPrompt: "根据第二段，真正触发长期记忆巩固（memory consolidation）的是什么过程？",
                    expectedKeywords: ["主动回忆", "费力提取"]
                )
            ]
        )

        let knowledge = KnowledgeNode(
            id: "eng-root",
            title: "英语 · 词根记忆与外刊长难句系统",
            summary: "词根画面串记 + 逻辑连接词切分法",
            mastery: .needsReview,
            explainSpeech: "英语模块把单词和阅读打通：先在单词检测里攻克词根，立刻去外刊精读里看它在真题长难句里怎么用。",
            quizPrompt: "说说看：词根 spect 和逻辑词 whereas 分别帮我们解决了什么问题？",
            expectedKeywords: ["词根spect", "对比转折"],
            boardLines: ["英语知识导图：词根 + 语法骨架 + 语境输出"],
            children: [
                KnowledgeNode(
                    id: "eng-b1",
                    title: "词根 spect / spic (看)",
                    summary: "retrospect (回顾) / conspicuous (显眼的) / perspective (视角)",
                    mastery: .needsReview,
                    explainSpeech: "抓住 spect 等于 look，前缀决定看的方向：retro 向后看是回顾，con 大家一起看是显眼，per 穿透看是透视与视角。",
                    quizPrompt: "前缀 retro- 加上 spect 组成 retrospect，字面动作是什么？引申为什么意思？",
                    expectedKeywords: ["向后看", "回顾"],
                    boardLines: ["spect/spic 家族：", "  retrospect (向后看 → 回顾)", "  conspicuous (全都看见 → 显眼的)", "  perspective (看穿 → 视角/透视)"],
                    children: []
                ),
                KnowledgeNode(
                    id: "eng-b2",
                    title: "长难句对比支点 (whereas / while)",
                    summary: "利用正反对比直接推导出未知生词与作者态度",
                    mastery: .mastered,
                    explainSpeech: "遇到 whereas 不用慌，它前后的主干一定是反义对照关系，读懂半句就能推出另外半句。",
                    quizPrompt: "在外刊句中看到 whereas，它的前后两部分通常是什么逻辑关系？",
                    expectedKeywords: ["对比转折", "反义对照"],
                    boardLines: ["长难句拆解法：", "  A (被动重读/错觉) whereas B (主动回忆/神经重塑)"],
                    children: []
                )
            ]
        )

        return SubjectCourse(
            id: "english-core",
            name: "英语 · 核心词根与外刊精读",
            category: .english,
            subtitle: "含「单词检测」与「英语文章阅读」专项模块 · 语音跟读与拆解",
            speechLocale: "zh-CN",
            steps: steps,
            wrongQuestions: [
                WrongQuestionItem(
                    id: "eq-1",
                    code: "生词 #E01",
                    scheduleBadge: "今天必清 · 听音辨义",
                    resolved: false,
                    question: "In retrospect, passive reading creates an illusion of competence. 句中 in retrospect 与 conspicuous 的词根核心含义是什么？",
                    gradingCriteria: "判分要点：spect/spic = 看 (look)；in retrospect = 回顾往昔；conspicuous = 显眼的。",
                    options: [
                        WrongQuestionOption(letter: "A", text: "spect = 看；in retrospect 意为「回顾起来」", answerValue: "spect是看，回顾起来"),
                        WrongQuestionOption(letter: "B", text: "spect = 说；in retrospect 意为「反驳」", answerValue: "说，反驳"),
                        WrongQuestionOption(letter: "C", text: "spect = 听；in retrospect 意为「旁听」", answerValue: "听，旁听")
                    ]
                )
            ],
            article: ArticleContent(
                title: "为什么背了三遍单词表，进阅读还是看不懂？",
                badge: "外刊精读方法论",
                intro: "孤立背中文释义会产生「词表眼熟」，一旦进入长难句语境，大脑来不及完成二次转换。",
                sections: [
                    ArticleSectionItem(id: "es1", heading: "词根给画面，语境给温度", body: "记住 spect 是「看」，看到 retrospect 脑中直接浮现「回头望」的画面，配合外刊原句脱口而出，才是可提取的主动词汇。")
                ],
                takeaway: "每学一个词根，立刻在「英语文章阅读」模块里读一段含该词的真题段落。",
                boundaryNote: "点击顶栏「单词检测」或「英语文章阅读」即可体验英语专属工作台。"
            ),
            knowledgeRoot: knowledge,
            vocabItems: vocab,
            englishPassage: passage,
            musicTheory: nil,
            songPractice: nil,
            resources: [
                ResourceItem(name: "Cognitive-Science-Active-Recall.md", kind: "外刊", note: "双语对照精读语料"),
                ResourceItem(name: "高频拉丁词根谱系图.pdf", kind: "词根表", note: "spect / dict / port /良性循环")
            ],
            ownership: OwnershipClaim(
                studentClaimedWork: "独立完成 whereas 长难句主干切分与 retrospect / conspicuous 语音辨义复述",
                tutorScaffoldedWork: "外刊语料筛选、音标切分与词根同源族谱梳理",
                verifiedByStudent: true
            )
        )
    }

    static func musicCourse() -> SubjectCourse {
        let steps: [LessonStep] = [
            LessonStep(
                id: 0,
                phase: "听感唤醒",
                speech: "今天我们上流行乐理与视唱课。先不开书本，切到「乐理学习」点一下 C 大三和弦和 A 小三和弦：用耳朵听，哪一个像阳光照进窗户，哪一个像深夜独白？",
                analogySpeech: "大三和弦像晴天正午的暖光，明亮坚定；小三和弦像下雨天的街灯，温和带一点忧郁。",
                prerequisiteTitle: "前置乐理：什么是三和弦 (Triad) 与半音数",
                prerequisiteSpeech: "三个音按三度叠起来就叫三和弦：根音、三音、五音。决定它是明亮还是柔和的，全看中间那个「三音」离根音是 4 个半音（大三度）还是 3 个半音（小三度）。",
                caption: "先用耳朵听色彩差异，再记音程公式；点击右侧琴键或和弦可实时发声。",
                board: ["今日主线：大/小三和弦听感色彩 + 4/4 拍流行视唱练习", "大三和弦 (Major)：1 - 3 - 5 (大三度+小三度，明亮开阔)", "小三和弦 (Minor)：6 - 1 - 3 (小三度+大三度，柔和叙事)"],
                mode: "ask",
                expectedKeywords: ["大三和弦", "明亮", "小三和弦", "柔和"],
                sampleVoiceAnswers: ["C大三和弦明亮像阳光，A小三和弦柔和带点忧郁", "决定色彩的是中间的三音，大三和弦明亮"],
                rightResponse: "耳朵很敏锐！音乐里最重要的不是死记谱号，而是先听出「大三明亮、小三柔和」的色彩反差，以及决定色彩的那个三音。",
                wrongResponse: "你可以点一下「乐理学习」里的试听按钮：C 大三和弦（1-3-5）明亮温暖，A 小三和弦（6-1-3）柔和叙事。"
            ),
            LessonStep(
                id: 1,
                phase: "2-5-1 黄金和弦进行",
                speech: "流行歌和爵士乐里最经典的套路叫「二五一进行」：Dm7 到 G7 再回到 Cmaj7。就像一个人出门远行（Dm7），在路口犹豫紧张（G7），最后推门回到温暖的家（Cmaj7）。你来说说：G7 属七和弦在这段故事里扮演什么角色？",
                analogySpeech: "G7 就像拉满的弓弦，悬在半空，听众的耳朵会本能地盼着它落回主和弦 C 这个「家」。",
                prerequisiteTitle: "前置乐理：导音（7/Si）向主音（1/Do）的倾向性",
                prerequisiteSpeech: "G7 里包含 7（Si）和 4（Fa），它们构成极不稳定的三全音，天生想要解决到 C 和弦的 1（Do）和 3（Mi）。",
                caption: "和声不是数学排列，而是「稳定 → 紧张 → 解决回家」的心理张力。",
                board: ["经典 II - V - I 和声叙事：", "  Dm7 (二级：准备出发，温和铺垫)", "  G7  (五级属七：拉满张力，极度渴望回家)", "  Cmaj7 (一级主和弦：推门到家，圆满解决)"],
                mode: "ask",
                expectedKeywords: ["紧张张力", "解决回家"],
                sampleVoiceAnswers: ["制造紧张感和张力，推动音乐回到主和弦的家", "像拉满的弓弦，等待解决回主音"],
                rightResponse: "太棒了！你已经听懂和声的呼吸了：有紧张才有释放，G7 就是那个制造悬念、把音乐推回家的引擎。",
                wrongResponse: "记住「出门—紧张—回家」三步：G7 属七和弦负责制造强烈的紧张感，推着旋律回到主和弦 C。"
            ),
            LessonStep(
                id: 2,
                phase: "视唱与换气练习",
                speech: "现在切到「歌曲练习」模块：开启 88 BPM 节拍器，看第一句简谱 3 5 6 | 5 - 3 2 | 1 - - -。注意第二小节末尾的 ∨ 换气记号，唱完体验一下「偷气不抢拍」。",
                analogySpeech: "换气就像蛙泳抬头吸气：快、轻、深，绝不能因为吸气把下一句的第一拍拖慢。",
                prerequisiteTitle: "前置技巧：腹式呼吸与乐句尾音偷气",
                prerequisiteSpeech: "换气点借用前一个长音末尾的四分之一拍快速吸气，保证下一句起拍精准踩在节拍器第一声重音上。",
                caption: "配合右侧内置合成节拍器与示范旋律，完成乐理到开口唱的闭环。",
                board: ["视唱练习曲（1=C 4/4，BPM=88）：", "  第一句：3  5  6  5  |  5  -  3  2  ∨ |  1  -  -  -  |", "  要点：长音保持稳定，∨ 处轻快换气，不拖慢下一小节强拍"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            )
        ]

        let theory = MusicTheoryContent(
            title: "和弦色彩实验室 · 五线谱与首调简谱对照",
            subtitle: "点击任意琴键或和弦卡片，本机合成器将实时演奏标准泛音音响",
            chords: [
                MusicChordItem(
                    id: "mc1",
                    name: "C 大三和弦 (C Major)",
                    notesLabel: "C4 - E4 - G4",
                    jianpu: "1 - 3 - 5 (Do - Mi - Sol)",
                    staffNote: "五线谱：下加一线(C4) + 第一线(E4) + 第二线(G4)",
                    colorTag: "明亮 · 晴朗 · 稳定主和弦",
                    frequencies: [261.63, 329.63, 392.00],
                    explainSpeech: "听，这是 C 大三和弦，由 Do Mi Sol 组成。根音到三音是大三度（4个半音），听起来像晴朗的正午一样明亮稳定。",
                    quizPrompt: "刚才听到的 C 大三和弦由哪三个简谱唱名组成？听感色彩是什么样的？",
                    expectedKeywords: ["do mi sol", "明亮稳定"]
                ),
                MusicChordItem(
                    id: "mc2",
                    name: "A 小三和弦 (A Minor)",
                    notesLabel: "A3 - C4 - E4",
                    jianpu: "6̣ - 1 - 3 (La - Do - Mi)",
                    staffNote: "五线谱：下加二间(A3) + 下加一线(C4) + 第一线(E4)",
                    colorTag: "柔和 · 叙事 · 温暖微忧",
                    frequencies: [220.00, 261.63, 329.63],
                    explainSpeech: "这是 A 小三和弦，La Do Mi。因为根音 La 到三音 Do 只有 3 个半音（小三度），色彩一下子变得温柔、内敛，是抒情歌最爱的底色。",
                    quizPrompt: "A 小三和弦和 C 大三和弦相比，为什么听起来更柔和内敛？",
                    expectedKeywords: ["小三度", "3个半音", "柔和"]
                ),
                MusicChordItem(
                    id: "mc3",
                    name: "G7 属七和弦 (G Dominant 7th)",
                    notesLabel: "G3 - B3 - D4 - F4",
                    jianpu: "5̣ - 7̣ - 2 - 4 (Sol - Si - Re - Fa)",
                    staffNote: "五线谱：含 Si(7) 与 Fa(4) 三全音张力音程",
                    colorTag: "紧张 · 悬念 · 渴望回主音",
                    frequencies: [196.00, 246.94, 293.66, 349.23],
                    explainSpeech: "听这个 G7 属七和弦，是不是有一种悬在半空、还没说完话的感觉？因为里面的 Si 和 Fa 互相挤压，迫切想要回到 C 大三和弦。",
                    quizPrompt: "在流行歌里，G7 属七和弦之后最自然想接回哪个和弦？为什么？",
                    expectedKeywords: ["C大三", "主和弦", "解决回家"]
                ),
                MusicChordItem(
                    id: "mc4",
                    name: "Fmaj7 大七和弦 (F Major 7th)",
                    notesLabel: "F3 - A3 - C4 - E4",
                    jianpu: "4̣ - 6̣ - 1 - 3 (Fa - La - Do - Mi)",
                    staffNote: "五线谱：大三和弦叠加大七度，爵士/R&B 梦幻感",
                    colorTag: "梦幻 · 漂浮 · 都市爵士色彩",
                    frequencies: [174.61, 220.00, 261.63, 329.63],
                    explainSpeech: "这是 Fmaj7 大七和弦，在 Fa La Do 之上加了一个高音 Mi，听起来像晚霞和云朵一样飘逸浪漫。",
                    quizPrompt: "Fmaj7 大七和弦听起来是什么色彩？它在三和弦基础上多加了第几度音？",
                    expectedKeywords: ["大七度", "梦幻浪漫"]
                )
            ]
        )

        let song = SongPracticeContent(
            title: "《晴天 · 流行视唱与换气练习曲》",
            keyAndMeter: "1 = C · 4/4 拍 · 抒情中速",
            defaultBPM: 88,
            phrases: [
                SongPhraseItem(
                    id: "sp1",
                    barRange: "第 1–2 小节（起承句）",
                    jianpu: "3   5   6   5   |   5   -   3   2   ∨ |",
                    lyrics: "故  事  的  小  |   黄  花  飘  落  ∨ |",
                    breathNote: "提示：第一音 Mi(3) 轻声切入；第二小节末 ∨ 符号处用半拍轻快腹式换气。",
                    melody: [
                        MelodyNoteCodable(freq: 329.63, duration: 0.45),
                        MelodyNoteCodable(freq: 392.00, duration: 0.45),
                        MelodyNoteCodable(freq: 440.00, duration: 0.45),
                        MelodyNoteCodable(freq: 392.00, duration: 0.45),
                        MelodyNoteCodable(freq: 392.00, duration: 0.85),
                        MelodyNoteCodable(freq: 329.63, duration: 0.45),
                        MelodyNoteCodable(freq: 293.66, duration: 0.45)
                    ],
                    explainSpeech: "第一句旋律从 Mi Sol La Sol 级进往上走，注意不要用嗓子硬挤高音 La，肩膀放松，在第二小节末尾 2 后面轻快换一口气。",
                    practicePrompt: "请跟着示范旋律哼唱或读谱第一句：注意第二小节末尾是在哪个音后面换气？"
                ),
                SongPhraseItem(
                    id: "sp2",
                    barRange: "第 3–4 小节（解决句）",
                    jianpu: "1   2   3   5   |   3   -   1   -   ||",
                    lyrics: "从  出  生  那  |   年  就  飘  着  ||",
                    breathNote: "提示：落回主音 Do(1) 时气息托住，保持共鸣位置不掉下来。",
                    melody: [
                        MelodyNoteCodable(freq: 261.63, duration: 0.45),
                        MelodyNoteCodable(freq: 293.66, duration: 0.45),
                        MelodyNoteCodable(freq: 329.63, duration: 0.45),
                        MelodyNoteCodable(freq: 392.00, duration: 0.45),
                        MelodyNoteCodable(freq: 329.63, duration: 0.85),
                        MelodyNoteCodable(freq: 261.63, duration: 0.95)
                    ],
                    explainSpeech: "第二句 Do Re Mi Sol 再落回 Mi Do，最后落在主音 Do 上，有一种叙事落地、回到家的安定感。",
                    practicePrompt: "唱完第二句：最后一个音落在哪个唱名上？给你什么样的稳定感？"
                )
            ]
        )

        let knowledge = KnowledgeNode(
            id: "music-root",
            title: "流行乐理与视唱练耳核心图谱",
            summary: "音程听感色彩 → 2-5-1 和声进行 → 视唱节奏与气息控制",
            mastery: .needsReview,
            explainSpeech: "学音乐不能只看纸面符号：每一个节点都绑定了本机合成器音响，边听边建立耳朵的记忆。",
            quizPrompt: "决定一个三和弦是明亮（大三）还是柔和（小三）的关键音是第几度音？",
            expectedKeywords: ["三音", "三度音程"],
            boardLines: ["音乐知识树：和弦听辨 + 简谱五线谱映射 + 视唱呼吸"],
            children: [
                KnowledgeNode(
                    id: "music-b1",
                    title: "大三和弦 vs 小三和弦",
                    summary: "根音到三音：4半音（大三度明亮） vs 3半音（小三度柔和）",
                    mastery: .mastered,
                    explainSpeech: "大三和弦 1-3-5 明亮温暖，小三和弦 6-1-3 柔和叙事，核心差异就在三音的高低差了半个音。",
                    quizPrompt: "C 大三和弦的三个音名和唱名分别是什么？",
                    expectedKeywords: ["C E G", "do mi sol"],
                    boardLines: ["C Major: C4-E4-G4 (1-3-5)", "A Minor: A3-C4-E4 (6-1-3)"],
                    children: []
                ),
                KnowledgeNode(
                    id: "music-b2",
                    title: "II - V - I 和声张力与解决",
                    summary: "Dm7(铺垫) → G7(三全音紧张) → Cmaj7(解决回家)",
                    mastery: .needsReview,
                    explainSpeech: "二级准备、五级拉满张力、一级回家，这是现代流行与爵士和声的基石。",
                    quizPrompt: "在 Dm7 - G7 - Cmaj7 进行中，哪一个和弦负责提供最强的不稳定张力？",
                    expectedKeywords: ["G7属七", "三全音张力"],
                    boardLines: ["II-V-I 进行：Dm7 → G7 → Cmaj7"],
                    children: []
                )
            ]
        )

        return SubjectCourse(
            id: "music-theory",
            name: "音乐 · 流行乐理与视唱练耳",
            category: .music,
            subtitle: "含「乐理学习(12键合成器)」与「歌曲练习(节拍器+视唱)」专项模块",
            speechLocale: "zh-CN",
            steps: steps,
            wrongQuestions: [
                WrongQuestionItem(
                    id: "mq-1",
                    code: "听辨 #M01",
                    scheduleBadge: "今天必清 · 耳朵验真",
                    resolved: false,
                    question: "为什么 G7 属七和弦听起来总想往 C 大三和弦走？其中哪两个音构成了不稳定的三全音？",
                    gradingCriteria: "判分要点：G7 中的 Si(7) 与 Fa(4) 构成三全音，Si 倾向于上行半音到 Do(1)，Fa 倾向于下行半音到 Mi(3)。",
                    options: [
                        WrongQuestionOption(letter: "A", text: "7(Si) 与 4(Fa) 构成三全音，强烈倾向解决到 1(Do) 与 3(Mi)", answerValue: "Si和Fa构成三全音，倾向解决到Do和Mi"),
                        WrongQuestionOption(letter: "B", text: "因为音量更大，所以听起来紧张", answerValue: "音量更大")
                    ]
                )
            ],
            article: ArticleContent(
                title: "为什么学乐理一定要「耳朵先于公式」",
                badge: "音乐私教笔记",
                intro: "很多人数了半天音程半音数，听到一首歌还是分不清大小调。真正的乐理是给耳朵已经听到的色彩起名字。",
                sections: [
                    ArticleSectionItem(id: "ms1", heading: "把和弦当成有性格的人物", body: "大三和弦是开朗的主角，小三和弦是细腻的倾诉者，属七和弦是制造悬念的推手。先在键盘上弹响它们，记住声音的表情。")
                ],
                takeaway: "切到「乐理学习」弹一弹 12 键钢琴，再切到「歌曲练习」打开节拍器唱两句。",
                boundaryNote: "本机已内置纯正弦泛音与包络音频合成器，无需外接音源即可试听全部和弦与旋律。"
            ),
            knowledgeRoot: knowledge,
            vocabItems: [],
            englishPassage: nil,
            musicTheory: theory,
            songPractice: song,
            resources: [
                ResourceItem(name: "流行和声II-V-I听辨谱例.md", kind: "乐理谱例", note: "五线谱与简谱双对照"),
                ResourceItem(name: "视唱练耳-呼吸与切分训练.md", kind: "练习曲", note: "4/4 拍 88 BPM 标准节拍")
            ],
            ownership: OwnershipClaim(
                studentClaimedWork: "完成大小三和弦听感辨析、II-V-I 张力回答与 88 BPM 两小节换气视唱",
                tutorScaffoldedWork: "本机 24kHz 泛音和弦合成器、节拍器与示范旋律编排",
                verifiedByStudent: true
            )
        )
    }

    static func scienceCourse() -> SubjectCourse {
        let steps: [LessonStep] = [
            LessonStep(
                id: 0,
                phase: "清数学/物理错题",
                speech: "今天我们看理科核心易错点：导数等于零的点，一定是极值点吗？先别背定义，想想三次函数 y 等于 x 的三次方，在 x 等于 0 处发生了什么？",
                analogySpeech: "就像爬山走到半山腰一块平地歇了一脚，接着继续往上爬——虽然那块平地坡度是 0，但它既不是山顶也不是山谷！",
                prerequisiteTitle: "前置概念：驻点（f'(x0)=0）与极值点的充要条件",
                prerequisiteSpeech: "导数为 0 只代表切线水平（叫驻点）；只有当导数在该点左右两侧「变号」（一正一负，即先升后降或先降后升）时，它才是真正的山顶或山谷（极值点）。",
                caption: "用「半山腰歇脚平台」具象化三次函数驻点，彻底告别死背充要条件。",
                board: ["理科错题 #S01：f'(x0) = 0 是极值点的什么条件？", "反例验证：f(x) = x³  →  f'(x) = 3x²", "  在 x = 0 处：f'(0) = 0（切线水平）", "  但左右两侧 f'(x) ≥ 0 恒成立（未变号，单调递增）", "结论：必要不充分条件！必须检验左右导数是否变号。"],
                mode: "ask",
                expectedKeywords: ["不一定", "左右变号", "x的三次方"],
                sampleVoiceAnswers: ["不一定，必须导数在左右两侧一正一负变号才是极值点", "比如 x 的三次方在 0 处导数为 0，但一直在上升，不是极值点"],
                rightResponse: "非常漂亮！你不仅答出了「不一定」，还把左右导数变号和三次函数的反例讲出来了，这道压轴小题再也不会掉坑了。",
                wrongResponse: "想想刚刚说的「半山腰平地」：f(x)=x³ 在 0 处切线虽然平了，但左边在爬坡、右边还在爬坡，导数没变号，所以不是极值点。"
            ),
            LessonStep(
                id: 1,
                phase: "物理临界状态建模",
                speech: "再看一道物理斜面模型：木块放在倾角为 θ 的斜面上刚好不下滑。如果把倾角慢慢调小，木块受到的静摩擦力是变大还是变小？先预测！",
                analogySpeech: "坡越陡，木块越想往下溜，摩擦力就得拼命拉住它；如果把木板彻底放平（θ=0），它根本不想滑，摩擦力就变成 0 了！",
                prerequisiteTitle: "前置区别：静摩擦力 vs 滑动摩擦力公式",
                prerequisiteSpeech: "千万别一看到摩擦力就套 μmg cosθ！那是滑动摩擦力。木块静止时是静摩擦力，大小等于重力沿斜面的下滑分力 mg sinθ。",
                caption: "用极限法（放平 θ→0）一秒验真，克制乱套滑动摩擦公式的冲动。",
                board: ["斜面静摩擦受力分析（静止状态）：", "  下滑分力：F_down = mg · sinθ", "  静摩擦力：f_static = mg · sinθ（二力平衡，非 μN！）", "  当 θ 减小时 → sinθ 减小 → 静摩擦力 f 减小 ✅", "  极限检验：θ = 0° 时，f = 0，完全吻合直觉！"],
                mode: "ask",
                expectedKeywords: ["静摩擦力变小", "二力平衡"],
                sampleVoiceAnswers: ["变小，因为静止时静摩擦力等于 mg sinθ，倾角变小下滑力就变小", "放平的时候摩擦力是 0，所以肯定变小"],
                rightResponse: "满分思维！先判断「静止用平衡、滑动才用 μN」，再用 θ 趋近于 0 的极限法验算，理综选择题三秒就能锁定。",
                wrongResponse: "注意木块还「静止」在斜面上，不能套 μmg cosθ，要用二力平衡 f = mg sinθ，所以角度变小，静摩擦力一定变小。"
            ),
            LessonStep(
                id: 2,
                phase: "三句收尾",
                speech: "今天我们用反例法和极限法打通了导数变号与静摩擦平衡。所有推导过程已同步到「板书 / 终端」和「知识点梳理」。下课！",
                analogySpeech: "数学抓反例，物理抓极限状态，这就是理科开窍的两把钥匙。",
                prerequisiteTitle: "下节预告：含参导数分类讨论与传送带摩擦力突变",
                prerequisiteSpeech: "下次我们看当木块放上传送带、速度相等的那一瞬间，摩擦力是怎么从滑动摩擦突变成静摩擦的。",
                caption: "理科学习核心：反例证伪 + 极限状态检验。",
                board: ["理科收尾三句：", "  1. 导数极值必看左右符号是否改变（x³ 反例）", "  2. 静摩擦力由平衡方程决定（f = mg sinθ）", "  3. 下次接：传送带共速瞬间的摩擦力突变"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            )
        ]

        let knowledge = KnowledgeNode(
            id: "sci-root",
            title: "理科 · 导数极值与力学临界建模",
            summary: "数学反例证伪法 + 物理状态平衡与极限检验法",
            mastery: .needsReview,
            explainSpeech: "理科最怕盲目套公式。这棵知识树帮你建立「先看前提状态、再用反例或极限值验算」的思维习惯。",
            quizPrompt: "总结一下：判断静摩擦力和判断导数极值时，最容易犯的套公式错误分别是什么？",
            expectedKeywords: ["左右变号", "静摩擦平衡"],
            boardLines: ["理科思维导图：导数极值充要条件 + 斜面力学平衡"],
            children: [
                KnowledgeNode(
                    id: "sci-b1",
                    title: "导数驻点 vs 极值点",
                    summary: "f'(x0)=0 且左右导数异号 ⇔ 可导函数极值点",
                    mastery: .mastered,
                    explainSpeech: "记住 y=x³ 在 x=0 处的图像，切线虽然水平但两侧导数都大于零，是驻点但不是极值点。",
                    quizPrompt: "为什么 f'(x0)=0 只是可导函数取得极值的必要不充分条件？请举一个反例。",
                    expectedKeywords: ["x的三次方", "导数不变号"],
                    boardLines: ["反例：f(x) = x³, f'(0) = 0 但无极值"],
                    children: []
                ),
                KnowledgeNode(
                    id: "sci-b2",
                    title: "静摩擦力与极限分析法",
                    summary: "静止先列平衡方程 f = mg sinθ，勿套 μmg cosθ",
                    mastery: .needsReview,
                    explainSpeech: "算摩擦力第一步永远是问自己：物体动没动？没动就是静摩擦，必须用力的平衡来求。",
                    quizPrompt: "木块静止在斜面上，倾角 θ 略微减小时，支持力 N 和静摩擦力 f 分别怎么变？",
                    expectedKeywords: ["摩擦力变小", "支持力变大"],
                    boardLines: ["静止斜面：f = mg sinθ (随θ减小而减小), N = mg cosθ (随θ减小而增大)"],
                    children: []
                )
            ]
        )

        return SubjectCourse(
            id: "science-stem",
            name: "理科 · 导数极值与力学建模",
            category: .science,
            subtitle: "数学/物理/化生通用推导板书 · 反例证伪与极限状态分析",
            speechLocale: "zh-CN",
            steps: steps,
            wrongQuestions: [
                WrongQuestionItem(
                    id: "sq-1",
                    code: "错题 #S01",
                    scheduleBadge: "今天必清 · 概念辨析",
                    resolved: false,
                    question: "可导函数在某点导数为 0（f'(x0)=0）是该点为极值点的什么条件？斜面静止木块倾角减小时静摩擦力如何变化？",
                    gradingCriteria: "判分要点：① 必要不充分条件（需左右导数变号，反例 y=x³） ② 静摩擦力 f=mg sinθ 随倾角减小而减小。",
                    options: [
                        WrongQuestionOption(letter: "A", text: "必要不充分条件（需变号）；静摩擦力变小（f = mg sinθ）", answerValue: "必要不充分条件，必须变号，静摩擦力变小"),
                        WrongQuestionOption(letter: "B", text: "充要条件；静摩擦力按 μmg cosθ 变大", answerValue: "充要条件，变大")
                    ]
                )
            ],
            article: ArticleContent(
                title: "理科高分的核心秘密：先定状态，再写方程",
                badge: "数理思维方法论",
                intro: "90% 的理科错题不是算错数，而是在条件还不满足的时候机械套用了熟记的公式。",
                sections: [
                    ArticleSectionItem(id: "ss1", heading: "数学找极端反例，物理做极限推演", body: "当你在考场上犹豫不决时，把函数换成 y=x³，把斜面倾角推到 0 度或 90 度，错误选项往往一秒钟就会自我暴露。")
                ],
                takeaway: "每记一个定理，必须在「知识点梳理」里绑定一个反例。",
                boundaryNote: "可在「＋ 新建自定义学科」中继续创建物理、化学、生物、地理等任意专题。"
            ),
            knowledgeRoot: knowledge,
            vocabItems: [],
            englishPassage: nil,
            musicTheory: nil,
            songPractice: nil,
            resources: [
                ResourceItem(name: "高考与竞赛导数压轴反例集.md", kind: "数学讲义", note: "极值点/拐点/零点全梳理"),
                ResourceItem(name: "牛顿力学斜面与传送带临界模型.pdf", kind: "物理专题", note: "受力分析六步法")
            ],
            ownership: OwnershipClaim(
                studentClaimedWork: "独立举出 y=x³ 驻点反例并推导斜面静摩擦力 f = mg sinθ 随角度变化趋势",
                tutorScaffoldedWork: "临界状态对比板书与极限法验证框架",
                verifiedByStudent: true
            )
        )
    }

    static func humanitiesCourse() -> SubjectCourse {
        let steps: [LessonStep] = [
            LessonStep(
                id: 0,
                phase: "案例引入",
                speech: "今天我们看文科与法学经典模型：《民法典》第 311 条「善意取得」。张三把借来的相机，以市场价卖给了不知情的李四，并当场把相机交给了李四。请问原主人王五还能向李四要回相机吗？",
                analogySpeech: "想一想交易安全：如果李四按正常市价买东西、东西也拿到手了，还要天天担心卖家的东西是不是借来的，那全社会谁还敢买二手物品？",
                prerequisiteTitle: "前置法理：无权处分与物权变动的区分原则",
                prerequisiteSpeech: "张三没资格卖王五的相机，这叫「无权处分」；但买卖合同本身有效，至于李四能不能拿到所有权，就看满不满足善意取得四大要件。",
                caption: "用「王五借机 → 张三偷卖 → 李四不知情买下」具象化民法典第 311 条。",
                board: ["民法典第 311 条 · 善意取得案情时间线：", "  1. 王五（所有权人）将相机借给张三（占有人）", "  2. 张三无权处分，以合理市价卖给不知情的李四", "  3. 相机已当场交付给李四", "问题：李四是否取得相机所有权？王五该找谁索赔？"],
                mode: "ask",
                expectedKeywords: ["不能要回", "善意取得", "找张三赔偿"],
                sampleVoiceAnswers: ["王五不能向李四要回相机，李四善意取得了所有权，王五只能找张三索赔", "不能要回，因为满足善意、合理价格和已交付"],
                rightResponse: "完全正确！李四依法取得相机所有权，原权利人王五只能向无权处分人张三请求损害赔偿。这就是保护交易安全的善意取得制度。",
                wrongResponse: "记住民法典保护正常交易秩序：只要李四不知情（善意）、付了合理市价、且已经拿到了相机（完成交付），李四就取得了所有权，王五只能找张三赔偿。"
            ),
            LessonStep(
                id: 1,
                phase: "变式追问（占有改定陷阱）",
                speech: "现在老师改一个条件：李四付了钱，但张三说「相机我先替你保管三天」，李四答应了（这叫占有改定，相机还在张三手里）。此时王五还能把相机要回来吗？",
                analogySpeech: "东西根本没挪窝，还攥在骗子张三手里，法律天平这时候还会偏袒还没拿到实物的李四吗？",
                prerequisiteTitle: "前置考点：动产观念交付中的「占有改定」不适用善意取得",
                prerequisiteSpeech: "最高法司法解释明确规定：动产善意取得要求受让人真正取得直接占有或指示交付，单纯签个协议让原占有人继续保管（占有改定），不发生善意取得！",
                caption: "文科与法考的核心不是死背法条，而是抓住「改变一个事实要件后结论如何翻转」。",
                board: ["核心要件边界验证（法考高频陷阱）：", "  善意取得四要件：① 无权处分 ② 受让人善意 ③ 合理价格 ④ 已登记/已交付", "  ⚠️ 变式：若采用「占有改定」（相机仍由张三保管）", "  结论翻转：未完成物理现实交付 → 李四不构成善意取得 → 王五可取回相机 ✅"],
                mode: "ask",
                expectedKeywords: ["可以要回", "占有改定", "未实际交付"],
                sampleVoiceAnswers: ["能要回来，因为占有改定不算完成善意取得的交付", "相机还在张三手里，李四不能善意取得，王五可以要回"],
                rightResponse: "太精准了！「占有改定不适用动产善意取得」是法考和民法学的黄金考点，你一下就把要件边界捏住了。",
                wrongResponse: "注意这次相机还在张三手里（占有改定），没有真正交到李四手上，所以善意取得的「已交付」要件不满足，王五可以把相机要回来！"
            ),
            LessonStep(
                id: 2,
                phase: "三句收尾",
                speech: "今天我们用相机案把善意取得四要件和占有改定例外彻底讲透了。切到「知识点梳理」可以随时抽查四要件。下课！",
                analogySpeech: "学法律、历史、政治都一样：先画人物关系图，再抠要件边界。",
                prerequisiteTitle: "延伸思考：遗失物与盗赃物能否善意取得？",
                prerequisiteSpeech: "根据民法典 312 条，遗失物原则上不适用善意取得，权利人自知道受让人之日起二年内有权追回。",
                caption: "文科学习利器：案例人物时间线 + 要件拆解 + 变式对比。",
                board: ["文科/法学收尾三句：", "  1. 善意取得四要件：无权处分 + 善意 + 合理对价 + 完成公示(交付/登记)", "  2. 动产「占有改定」不构成善意取得", "  3. 下次接：遗失物与盗赃物的排除规则（民法典第 312 条）"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            )
        ]

        let knowledge = KnowledgeNode(
            id: "hum-root",
            title: "民法典第 311 条 · 善意取得制度体系",
            summary: "基本当事人三角关系 → 构成四要件 → 占有改定与盗赃物例外",
            mastery: .needsReview,
            explainSpeech: "文科知识点最适合用思维导图梳理要件：主干是制度目的（保护交易安全），分支是四个缺一不可的构成要件和两个法定例外。",
            quizPrompt: "请按顺序说出善意取得的四个核心构成要件。",
            expectedKeywords: ["无权处分", "善意", "合理价格", "交付登记"],
            boardLines: ["民法典 311 条导图：四要件 + 占有改定例外 + 法律效果"],
            children: [
                KnowledgeNode(
                    id: "hum-b1",
                    title: "善意取得四大构成要件",
                    summary: "无权处分 + 受让人善意 + 合理价格转让 + 不动产已登记/动产已交付",
                    mastery: .mastered,
                    explainSpeech: "四个要件就像四条桌腿，少一条桌子就塌：比如赠与（无合理价格）不能善意取得；明知对方没权卖（恶意）也不能善意取得。",
                    quizPrompt: "如果张三把借来的相机「免费赠送」给不知情的李四，李四能善意取得吗？为什么？",
                    expectedKeywords: ["不能善意取得", "合理价格", "免费赠与"],
                    boardLines: ["要件检验：免费赠与 → 不满足「以合理的价格转让」 → 不构成善意取得"],
                    children: []
                ),
                KnowledgeNode(
                    id: "hum-b2",
                    title: "交付例外：占有改定排除规则",
                    summary: "物权编解释一第 18 条：占有改定不满足善意取得之交付要件",
                    mastery: .needsReview,
                    explainSpeech: "因为占有改定下动产依然留在无权处分人手里，没有产生足以令第三人信赖的占有转移外观。",
                    quizPrompt: "为什么四种观念交付（简易交付、指示交付、占有改定）里，唯独占有改定不能发生善意取得？",
                    expectedKeywords: ["原占有人", "占有外观"],
                    boardLines: ["观念交付对比：简易交付(✅) / 指示交付(✅) / 占有改定(❌ 实物未脱离无权处分人)"],
                    children: []
                )
            ]
        )

        return SubjectCourse(
            id: "humanities-law",
            name: "文科 · 民法典善意取得与案例精析",
            category: .humanities,
            subtitle: "适用法学/历史/政治/语文/艺术等人文社科 · 案例要件剖析与变式追问",
            speechLocale: "zh-CN",
            steps: steps,
            wrongQuestions: [
                WrongQuestionItem(
                    id: "hq-1",
                    code: "错题 #L01",
                    scheduleBadge: "今天必清 · 要件变式",
                    resolved: false,
                    question: "无权处分人将借来的动产以市价卖给不知情的买受人，双方约定由出卖人继续代为保管三天（占有改定），买受人是否取得所有权？",
                    gradingCriteria: "判分要点：否。动产善意取得要求现实交付、简易交付或指示交付，占有改定不发生善意取得效力。",
                    options: [
                        WrongQuestionOption(letter: "A", text: "不取得所有权；占有改定不满足动产善意取得的交付要件", answerValue: "不取得，占有改定不满足善意取得交付要件"),
                        WrongQuestionOption(letter: "B", text: "取得所有权；因为已经支付了合理价格且买受人不知情", answerValue: "取得所有权")
                    ]
                )
            ],
            article: ArticleContent(
                title: "人文社科与法学怎么学才不靠死记硬背？",
                badge: "案例要件法",
                intro: "无论是法条、历史事件还是政治哲学原理，本质都是为了解决某一个具体的人类社会冲突。",
                sections: [
                    ArticleSectionItem(id: "hs1", heading: "把抽象条文还原为三方利益博弈", body: "在善意取得里，原所有权人代表「静的安全（财产归属）」，不知情买受人代表「动的安全（交易秩序）」。法律要求买受人必须付合理市价且拿到实物，才把天平倾向交易安全。")
                ],
                takeaway: "每学一条规则，自己动手改一个案件事实（如改成免费赠与、改成占有改定），看结论怎么变。",
                boundaryNote: "可在「＋ 新建自定义学科」中创建历史、政治、地理、语文古诗文、美术鉴赏等任意课程。"
            ),
            knowledgeRoot: knowledge,
            vocabItems: [],
            englishPassage: nil,
            musicTheory: nil,
            songPractice: nil,
            resources: [
                ResourceItem(name: "民法典物权编-第311条善意取得精析.md", kind: "法条讲义", note: "含物权编司法解释一对照"),
                ResourceItem(name: "主观题三角人物关系图谱.md", kind: "案例库", note: "无权处分 vs 无权代理对比")
            ],
            ownership: OwnershipClaim(
                studentClaimedWork: "独立完成相机案基础定性与「占有改定」变式下所有权归属翻转推导",
                tutorScaffoldedWork: "民法典 311 条及司法解释第 18 条要件比对板书",
                verifiedByStudent: true
            )
        )
    }

    static func artCourse() -> SubjectCourse {
        return makeCustomCourse(
            id: "art-impressionism",
            name: "美术 · 印象派光影色彩与黄金分割构图",
            category: .art,
            topic: "外光写生色彩并置、焦点透视与宋代山水三远法",
            keyPointsRaw: "莫奈印象派色彩并置与冷暖对比,达芬奇焦点透视与黄金分割螺旋,宋代郭熙《早春图》高远深远平远三远法"
        )
    }

    private static func customNodeKeywords(point: String, topic: String) -> [String] {
        var extracted = MaterialPlanner.extractKeywords(from: point, contentExcerpt: topic)
            .filter { $0.count >= 2 }
        if extracted.count < 2 {
            for fallback in ["前提条件", "因果机制"] where !extracted.contains(fallback) && extracted.count < 2 {
                extracted.append(fallback)
            }
        }
        return Array(extracted.prefix(4))
    }

    static func makeCustomCourse(id: String? = nil, name: String, category: SubjectCategory, topic: String, keyPointsRaw: String) -> SubjectCourse {
        let courseID = id ?? "custom-\(UUID().uuidString.prefix(8))"
        let stablePrefix = id
        let points = keyPointsRaw
            .components(separatedBy: CharacterSet(charactersIn: "\n,，;；"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let effectivePoints = points.isEmpty ? ["\(topic) 的核心概念与产生背景", "\(topic) 的关键判断标准与常见误区", "\(topic) 的实例推演与综合应用"] : points

        let childNodes: [KnowledgeNode] = effectivePoints.enumerated().map { idx, pt in
            KnowledgeNode(
                id: stablePrefix.map { "\($0)-n\(idx + 1)" } ?? UUID().uuidString,
                title: pt,
                summary: "\(name) 核心考点 #\(idx + 1) · 支持点击开讲与语音抽查",
                mastery: idx == 0 ? .needsReview : .unlearned,
                explainSpeech: "我们来精讲「\(pt)」。先不背死定义，想想在实际场景里，它是为了解决什么问题而出现的，它的核心因果链是什么。",
                quizPrompt: "考考你关于「\(pt)」：你能用自己的话讲讲它的核心判断要点或举一个具体例子吗？",
                expectedKeywords: customNodeKeywords(point: pt, topic: topic),
                boardLines: ["专题：\(name)", "当前考点：\(pt)", "方法：先讲具体场景 → 再立判分要点 → 开口复述验证"],
                children: []
            )
        }

        let steps: [LessonStep] = [
            LessonStep(
                id: 0,
                phase: "明确主线",
                speech: "欢迎来到《\(name)》一对一课堂。今天我们只围绕「\(topic)」走通一条主线，先把第一个核心点「\(effectivePoints[0])」彻底吃透。",
                analogySpeech: "学《\(name)》最忌讳一上来就背大段术语，我们先把它还原成你熟悉的生活场景。",
                prerequisiteTitle: "前置脉络：为什么要学 \(topic)",
                prerequisiteSpeech: "掌握 \(topic) 的关键是分清它的前提条件与核心结论，知道它在整个《\(name)》知识体系里的坐标。",
                caption: "自定义课程已自动接入苏格拉底教学状态机与知识图谱。",
                board: ["课程：\(name)", "今日主线：\(topic)", "包含考点：\(effectivePoints.joined(separator: " / "))"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            ),
            LessonStep(
                id: 1,
                phase: "互动提问",
                speech: "现在把话筒交给你：针对「\(effectivePoints[0])」，你目前的理解是什么？哪怕只说出一个关键词或一个直觉印象都可以。",
                analogySpeech: "不用追求标准教科书表述，就像给同桌讲题一样，用大白话说出你的第一反应。",
                prerequisiteTitle: "提示要点：抓关键词与因果链",
                prerequisiteSpeech: "回答时可以先说它是什么，再说它会导致什么结果。",
                caption: "默认使用语音直接回答；也可点击下方模拟语音气泡。",
                board: ["互动抽查：\(effectivePoints[0])", "判分标准：能用自己的话阐述核心概念或举出一例"],
                mode: "ask",
                expectedKeywords: customNodeKeywords(point: effectivePoints[0], topic: topic),
                sampleVoiceAnswers: ["我认为 \(effectivePoints[0]) 的核心在于理解它的前提条件和因果关系", "可以通过具体例子来推导 \(effectivePoints[0])"],
                rightResponse: "说得很有条理！你已经抓住了「\(effectivePoints[0])」的主干。我们顺着这个思路往深处推一步。",
                wrongResponse: "没关系，我们先记住「\(effectivePoints[0])」的核心作用，等会儿切到「知识点梳理」导图里还可以单点反复练。"
            ),
            LessonStep(
                id: 2,
                phase: "三句收尾",
                speech: "今天我们搭建了《\(name) · \(topic)》的知识导图。你可以随时导入本地讲义扩充导图节点，或点击任意节点让我单点抽查。下课！",
                analogySpeech: "把厚书读薄画成图，再把薄图讲厚变成你自己的话。",
                prerequisiteTitle: "后续计划：1/3/7 天间隔回访",
                prerequisiteSpeech: "今天标记为待清的节点已自动进入错题队列，明天开场我们会优先回访。",
                caption: "支持在「学习资料」中继续导入本地文档扩充本课导图。",
                board: ["收尾三句：", "  1. 已建立《\(name)》可视化知识导图（共 \(childNodes.count) 个核心分支）", "  2. 点击「知识点梳理」任意节点可单点开讲或语音抽查", "  3. 支持一键导出课程包 (.tutorcourse.json) 或学习报告 (.md)"],
                mode: "speak",
                expectedKeywords: [],
                sampleVoiceAnswers: [],
                rightResponse: "",
                wrongResponse: ""
            )
        ]

        return SubjectCourse(
            id: courseID,
            name: name,
            category: category,
            subtitle: "自定义一对一课程 · \(topic)",
            speechLocale: category == .english ? "en-US" : "zh-CN",
            steps: steps,
            wrongQuestions: [
                WrongQuestionItem(
                    id: stablePrefix.map { "\($0)-wq1" } ?? UUID().uuidString,
                    code: "考点 #01",
                    scheduleBadge: "今天必清",
                    resolved: false,
                    question: "在《\(name)》中，关于「\(effectivePoints[0])」的核心判断依据与常见误区是什么？",
                    gradingCriteria: "能结合具体场景说出因果关系，区分前提条件与结论。",
                    options: [
                        WrongQuestionOption(letter: "A", text: "结合具体场景推导因果链，明确前提条件与适用边界", answerValue: "结合具体场景推导因果链，明确前提条件"),
                        WrongQuestionOption(letter: "B", text: "仅死记硬背表面定义，忽略边界条件", answerValue: "仅死记定义")
                    ]
                )
            ],
            article: ArticleContent(
                title: "《\(name)》核心讲义：\(topic)",
                badge: "结构化精讲",
                intro: "本讲义根据你的学习主题「\(topic)」自动生成，配合右侧「知识点梳理」导图与语音抽查使用。",
                sections: effectivePoints.enumerated().map { idx, pt in
                    ArticleSectionItem(id: "cs-\(idx)", heading: "核心要点 \(idx + 1)：\(pt)", body: "在学习「\(pt)」时，先建立直观类比模型，再通过具体题目或实验证据核对预测，避免落入只看懂字面意思的「能力错觉」。")
                },
                takeaway: "导入本地 Markdown、TXT、代码或 PDF 资料后，系统会自动将新知识点挂载到本课思维导图。",
                boundaryNote: "可在顶栏点击「＋ 模块」自由开启单词检测、乐理实验室、终端板书等任意专项模块。"
            ),
            knowledgeRoot: KnowledgeNode(
                id: stablePrefix.map { "\($0)-root" } ?? UUID().uuidString,
                title: "\(name) · \(topic)",
                summary: "包含 \(childNodes.count) 个核心分支节点 · 点击任意节点可开讲或语音抽查",
                mastery: .needsReview,
                explainSpeech: "这是为《\(name)》生成的知识导图，主干是「\(topic)」，下面拆分为 \(childNodes.count) 个核心考点。",
                quizPrompt: "看着这张导图，你能先说出《\(name)》这节课的几个主要分支吗？",
                expectedKeywords: customNodeKeywords(point: topic, topic: keyPointsRaw),
                boardLines: ["知识导图主干：\(name) · \(topic)"],
                children: childNodes
            ),
            vocabItems: category == .english ? BuiltInCourses.englishCourse().vocabItems : [],
            englishPassage: category == .english ? BuiltInCourses.englishCourse().englishPassage : nil,
            musicTheory: category == .music ? BuiltInCourses.musicCourse().musicTheory : nil,
            songPractice: category == .music ? BuiltInCourses.musicCourse().songPractice : nil,
            resources: [
                ResourceItem(name: "\(name)-核心大纲.md", kind: "大纲", note: "自动生成 · 已同步至知识导图")
            ],
            ownership: OwnershipClaim(
                studentClaimedWork: "自主创建《\(name)》课程结构并完成核心考点语音复述",
                tutorScaffoldedWork: "苏格拉底状态机编排与思维导图自动生成",
                verifiedByStudent: true
            )
        )
    }
}

