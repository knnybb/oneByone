# 贡献指南 (Contributing to oneByone · 同桌老师)

感谢你对 **oneByone (同桌老师 · TutorVoice)** 的关注！我们的目标是打造一个真正像真人私教一样、覆盖全学科的**开源沉浸式语音学习平台**。

无论你是学生、独立开发者、教师还是知识博主，都可以通过以下三种方式参与共建：

---

## 1. 贡献新的学科课程包 (`.tutorcourse.json`)

就像 Anki 依靠全球用户共享牌组（Deck）一样，`oneByone` 支持标准化的 `.tutorcourse.json` 课程包协议。

### 如何制作并提交课程包？
1. 打开 `outputs/同桌老师原生版.app`。
2. 点击顶部 **「＋ 新建学科」** 或进入 **「学习资料」** 导入你的 Markdown 讲义（如考研政治、雅思口语、LeetCode 算法、法考案例、乐理视唱等）。
3. 点击左上角导出按钮（或「学习资料」底部的 **📤 导出当前课程包 (.json)**）。
4. 参考 `outputs/示例课程包-高三地理大气环流.tutorcourse.json` 校验字段完整性，提交 Pull Request。

---

## 2. 扩充全学科预置资料库 (`PreparedMaterialLibrary`)

在 `work/TutorVoiceNative/Sources/main.swift` 的 `PreparedMaterialLibrary` 中，我们预置了英语（四六级、纽约时报百日精读、经济学人、雅思托福）、理科（高数、线代、电磁学、电化学、生物）、文科（古诗文、文言文、民法典、刑法、地理、历史、马原）、艺术与音乐（宋代山水画、西方现代艺术、色彩构成、基础乐理、爵士和声、视唱练耳）、计算机（Redis、算法、OS/网络）等资料包。

欢迎提交 PR 为更多细分学科补充高质量章节大纲、生活类比 (`analogySpeech`) 与反例验真题！

---

## 3. 开发新的可插拔教学模块 (`LearningModule`)

如果你希望为特定学科增加专属交互工具（例如：
- **化学学科**：分子结构与方程式配平画布
- **地理学科**：气候类型与气压带交互地图
- **美术学科**：构图透视线与色轮取色实验台
- **编程学科**：LeetCode 复杂度可视化沙盒）

只需三步：
1. 在 `LearningModule` 枚举中新增模块标识与图标。
2. 在 `SubjectCategory.defaultModules` 中关联默认激活的学科。
3. 编写对应的 SwiftUI 视图并在 `MaterialView.moduleContent` 中挂载，最后运行 `bash work/TutorVoiceNative/build.sh` 测试编译。
