# 日序 · DayFlow

一款自用、不上架的 iOS 个人日程 App：把一天拆成五个优先级泳道和一张 24 小时竖版时间轴，先排重要的事，再决定什么时候做。

![日序 App 图标](DayFlow/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png)

- **平台**：iOS 17.0+（iPhone 竖屏）
- **技术栈**：SwiftUI、SwiftData、CloudKit、UserNotifications、AVFoundation、AVSpeechSynthesizer、EventKit、Security/Keychain
- **第三方依赖**：无
- **工程**：`DayFlow.xcodeproj`，内置 `DayFlowTests` 单元测试 target
- **设计语言**：暖纸色底、墨色文字、五色优先级宝石、大圆角卡片；同时支持浅色与深色模式

> 重要的实话：这个工程是在 Windows 上生成并做结构/语法静态校验的，当前环境没有 Xcode，**尚未实际跑过 `xcodebuild`、模拟器或真机**。首次在 Mac 上打开时，请按下方清单选择 Team、处理签名并编译一次。日期、排序、重复、提醒排程与 AI 解析等纯逻辑有 9 个 XCTest 文件、59 个测试方法覆盖；SwiftData 写入、SwiftUI 交互（拖拽、录音、日历、通知）与 CloudKit 仍需在 Xcode/真机上验收。

---

## 一、交付内容与功能

| 需求 | 实现 |
| --- | --- |
| 日视图优先级任务区 | 五个自上而下、横向排列的优先级泳道（5 → 1），各自可独立横向滚动；每个泳道带 `PriorityGem` 数字宝石、数量与快捷添加按钮 |
| 同区排序、跨区改优先级 | 长按卡片拖动；拖到卡片左/右半区表示插到它前/后，拖到另一优先级卡片上即改为该优先级；拖到泳道空白处追加到该区末尾；拖动时有高亮目标反馈 |
| 竖版时间轴 | 24 小时竖向网格、横向对齐整点；五列从左到右固定为优先级 5、4、3、2、1；色块带渐变、高光、阴影的“长方体”质感；内部可纵向滚动并自动定位到当前/最早时段 |
| 同时发生任务合并 | 同一优先级列内时间重叠的任务由 `TimelineBuilder` 合并为同一色块，框内任务**每项一行**，行序沿用优先级分区里的手动顺序；不同优先级保持在不同列。相邻但不重叠的时段不合并（09:00–10:00 与 10:00–11:00 是两个框） |
| 常驻任务分区 | 独立于五个优先级泳道的分区；每天出现，完成后仅当天隐藏、次日恢复；也可单独拖动排序；可选设置小时段，设置后同时出现在时间轴与周总览 |
| 周总览 | 周一开头的 7 天 × 24 小时色块网格，不按“早/中/晚”分组；重叠任务在当天列内自动分栏；保留小时刻度；点色块或日期进入日视图 |
| 月总览 | 只显示每天的任务数量（不展示标题、标签、优先级色块或时段）；数字为**当天已排期任务总数（含已完成）+ 全部常驻任务数** |
| 任务属性 | 标题、内容/备注、日期、整点时间段（最长 00:00–24:00）、多选标签、1–5 级优先级（5 最高，数字宝石 + 五色）、完成状态、每任务独立提醒开关与提前分钟数 |
| 标签 | 5 个默认标签（工作/学习/生活/运动/健康）带默认颜色，可新增/删除自定义标签；标签在任务上可多选；在“设置 → 标签管理”维护 |
| 重复规则 | 每天（1 天）/ 一周（7 天）/ 14 天 / 半个月（15 天）；重复的开始日期就是任务日期，结束日期从日历选择（含当天）；开启后默认结束日期为开始 + 30 天，可手动修改 |
| 自动生成下一次 | 完成任务时立即生成下一次（同系列去重）；下一次严格晚于当前任务日期和今天，且不超过结束日期；已完成实例保持隐藏，下一次只会在自己的日期出现；撤销完成或重复完成不会重复生成；撤销本次不会删除已经生成的下一次 |
| 提醒 | 默认提前 5 分钟；设置页可改默认值，任务编辑时可自由输入 0–10080 分钟；`UNCalendarNotificationTrigger` 单次日历触发；`UNUserNotificationCenterDelegate` 前台返回 `.banner + .sound + .list` |
| 语音模式 | 设置页开关；App 在前台收到通知时用 `AVSpeechSynthesizer` 只朗读任务标题（不含时段/优先级等正文）；后台仍由系统播放通知横幅和提示音 |
| AI 语音录入 | `AVAudioRecorder` 输出 `.m4a` → Groq `whisper-large-v3`（multipart/form-data）→ DeepSeek `deepseek-chat` 解析结构化任务 → 审核/编辑/删除 → 用户点“确认写入”才入库；API Key 仅存 Keychain |
| 日历联动 | EventKit 只读查询所选日期的系统日历事项，显示当天事项和小时忙闲；可套用某条日程的起止小时，也可手动选时段；权限被拒仍可手填 |
| 数据 | SwiftData 本地优先；CloudKit 私有数据库自动同步（打开 App/回到前台和静默推送时）；离线可用；CloudKit 初始化失败时自动退回同一 store 的本地配置并在界面明示 |
| 已完成入口 | 日视图英雄区显示“已完成 N”胶囊，可打开已完成列表恢复任务；完成任务后也会出现带“撤销”的短暂提示条 |

### 关于日视图与时间轴的布局

页面从上到下依次为：

1. 顶部品牌栏（语音录入按钮、通用 ＋ 添加）
2. 日期与当日概览卡片（前一天/后一天、系统日期选择器、回到今天、已完成入口）
3. **优先级分区**：P5 → P1 五条横向泳道（每条内部横向滚动）
4. **常驻任务**：独立分区
5. **时间轴**：固定表头 + 可内部纵向滚动的 24 小时网格，五个优先级列
6. 规则说明与本地/同步状态提示

> 解释一下“同时发生的任务在同一框内分行输出文字，行序按第一部分优先级排序”：由于时间轴本身按优先级分成五列，这里的“同一框”实现为**同一优先级列内重叠的任务合并框**；行序使用第一部分同一优先级泳道里的手动排序。跨优先级的同一时间任务仍各自在对应优先级列里同时出现。若你期望五个优先级的任务跨列合并成一个框，需要改动 `TimelineBuilder` 与时间轴布局，属于产品语义变更。
>
> 精确比较器：优先级降序 → `sortOrder` 升序 → 定时任务先于常驻任务 → `createdAt` 升序 → UUID；同为定时任务时与上方泳道的排序完全一致。

---

## 二、在 Xcode 中运行

### 环境

- macOS，Xcode 15.4 或更新（推荐 Xcode 16）
- iOS 17.0+ 的模拟器或真机
- 若要使用 iCloud 同步：有效的 Apple Developer Program 团队（CloudKit capability 不支持免费个人团队），并在设备上登录同一 Apple ID 的 iCloud

### 步骤

1. 用 Xcode 打开 [`DayFlow.xcodeproj`](DayFlow.xcodeproj)。
2. 选中 **DayFlow** target → **Signing & Capabilities**：
   - 在 **Team** 选择自己的开发团队；
   - 把 **Bundle Identifier** 从占位的 `com.personal.dayflow` 改成你账号下唯一的 ID（例如 `com.yourname.dayflow`）；
   - iCloud 容器同步改成 `iCloud.<你的 Bundle ID>`（默认占位是 `iCloud.com.personal.dayflow`）。修改 [`DayFlow.entitlements`](DayFlow/DayFlow.entitlements) 的 `com.apple.developer.icloud-container-identifiers`，并在 Xcode 的 iCloud capability 里选中/创建这个容器；
   - 确认三项能力已启用：**iCloud → CloudKit**、**Push Notifications**、**Background Modes → Remote notifications**。工程文件与 entitlements 已包含它们，改 Bundle ID/容器后需与开发者账号中的 App ID 一致。
3. 选择 iPhone 模拟器或已信任的真机，Run（⌘R）。首次启动如出现 CloudKit 初始化失败，App 会自动进入本地模式，不会丢数据，也不会崩溃。
4. 在系统提示时允许 **通知**、**麦克风**；使用日历选时段时允许 **完整日历访问**。
5. 在 App 的 **设置 → AI 语音录入** 填入 API Key 并保存（见下文）。
6. 想用真机时，记得在设备上信任开发者证书；自用无需上架，也无需配置 App Store Connect。

> `project.pbxproj` 使用兼容 Xcode 15/16 的经典结构（objectVersion 56）。如果新增/删除 Swift 文件后工程引用不对，可在 Mac 上运行：
>
> ```bash
> python3 tools/generate_xcodeproj.py
> ```
>
> 该脚本会重新扫描 `DayFlow/` 与 `DayFlowTests/` 下的 Swift 文件并重建 Xcode 工程和共享 scheme。

### 暂无付费开发者账号 / 只想本地试用

- 模拟器上通常可不选 Team 直接构建；如果 Xcode 因 iCloud/推送 entitlement 报签名错误，请暂时移除能力并清空 [`DayFlow.entitlements`](DayFlow/DayFlow.entitlements) 里的 `aps-environment`、`com.apple.developer.icloud-*` 键，再运行。
- 没有 CloudKit 时，`PersistenceController` 会捕获初始化错误，用同一存储文件退回本地配置，日/周/月/语音/提醒全部可用，只是不跨设备同步；设置页和日视图顶部会显示“本地存储”提示。

### 没有 Mac、只有免费 Apple ID → Windows 云端构建 + 侧载（可用，但无 iCloud）

这是给“只有 Windows 电脑 + 免费 Apple ID”的路线，不需要 Mac 或付费开发者账号：

1. 把工程放进一个 **Public** GitHub 仓库，GitHub Actions 用免费的 `macos-15` runner 执行 [`build-unsigned-ipa.yml`](.github/workflows/build-unsigned-ipa.yml)，产出一个无签名、无 CloudKit/Push 权限的 `DayFlow-unsigned.ipa`（Workflow 会自动运行，也可以手动 Run workflow）。
2. 在 Windows 安装官网版 [Sideloadly](https://sideloadly.io/) 与 Apple 官网的 web 版 iTunes/iCloud，用 USB 连接 iPhone，把 IPA 和你的免费 Apple ID 交给 Sideloadly 签名安装。
3. 接受免费账号的限制：**约 7 天过期**，需用同一个 Apple ID/Bundle ID 重新签覆盖安装；同时最多 3 个侧载 App；**没有 iCloud 同步**，任务只保存在手机本地。

逐步操作、排错和每周续签说明见 **[Windows 免费 Apple ID 安装指南](docs/Windows免费AppleID安装指南.md)**。仓库里没有 API Key 或任务数据；GitHub 只负责编译，不会接触你的 Apple ID。也附带了一个给借用/云 Mac 用的无签名构建脚本 [`tools/build_unsigned_ipa.sh`](tools/build_unsigned_ipa.sh)。

---

## 三、iCloud / CloudKit 配置细节

### 工程里已经做好的

- **CloudKit 兼容模型**：`PlannerTask`、`PermanentTask`、`PlannerTag` 只使用有默认值的非可选基础属性和可选属性；没有 `@Attribute(.unique)`、没有 transformable/关系数组，标签 ID 用逗号分隔的 UUID 字符串存储（`tagIDs: String`），避免 SwiftData + CloudKit 的 Codable 数组兼容问题。
- **能力签名与 entitlements**：iCloud/CloudKit、Push Notifications（`aps-environment`）、Background Modes（`remote-notification`）。
- **自动同步配置**：`ModelConfiguration("DayFlow", schema: ..., cloudKitDatabase: .automatic)`。
- **打开 App 时同步**：SwiftData 的 CloudKit 集成会在 App 启动、回到前台以及收到 CloudKit 静默推送时自动导入/导出；工程没有（也无法）调用一个“强制拉取”API，这是框架行为。
- **状态反馈**：`SyncMonitor` 监听 `NSPersistentCloudKitContainer.eventChangedNotification` 的 setup/import/export 事件；设置页显示同步状态与上次同步时间，失败时保留本地数据并说明。
- **离线**：所有写操作先保存到本地 SwiftData store；网络恢复后 CloudKit 自动上传。提醒不依赖网络。

### 你需要在开发者账号 / CloudKit Console 做的

1. 用 Team 的自动签名让 Xcode 注册 App ID 和 iCloud 容器。
2. 首次用 Debug 构建和开发环境 iCloud 账号运行，SwiftData 会在开发环境创建/升级 CloudKit schema（若首次不成功，多启动一两次以触发 setup）。
3. 打开 [CloudKit Console](https://icloud.developer.apple.com/) → 选择对应容器 → Schema → **Deploy Schema Changes to Production**，Release/Archive 构建才能使用正式环境。
4. 用同一 Apple ID 的两台设备安装并打开 App；在设备 A 修改任务，设备 B 打开/返回 App 后几秒内应看到同步结果（首次 setup 可能更慢）。

### 常见问题

- **为什么设置里显示“本地存储”？** 容器初始化失败会退回本地配置，点“查看 iCloud 配置步骤”可看系统返回的原因；也请检查 Team、容器 ID 与 entitlements 是否一致。
- **改了 Bundle ID 后同步失败？** 必须同时修改 entitlements 里的容器标识，并在 Xcode iCloud capability 中添加新容器。
- **为什么没有“立即同步”按钮？** SwiftData 不提供公开的手动同步接口；强行用私有 API 会带来上架/稳定性风险。App 已通过启动/前台/远程推送触发自动同步。
- **本地已有旧数据，后来才开 CloudKit？** 首次启用 CloudKit 时框架需要把本地 store 镜像为 CloudKit schema；若遇到迁移/初始化错误，App 会退回本地模式，建议先备份或在模拟器验证后再正式使用。全新安装最省事。
- **通知上限**：iOS 最多保留 64 个 pending 本地通知。带时间段的常驻任务按 **7 天滚动批次**创建单次提醒，其他已排期任务各占一个；每次保存、完成、删除、打开 App/回前台都会重建本 App 管理的 pending 提醒，以适配这一上限。若你有大量带提醒的定时任务，可能触及系统限制，需要减少提醒数量。

---

## 四、AI 语音录入与 API 费用

### 使用步骤

1. 在 [Groq Console](https://console.groq.com/keys) 创建 API Key，在 [DeepSeek Platform](https://platform.deepseek.com/api_keys) 创建 API Key。
2. 打开 App → **设置 → AI 语音录入**，分别粘贴进两个输入框，点“保存”。Key 仅写入系统 Keychain（`kSecClassGenericPassword`，`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`），不写入 `UserDefaults`、项目源码、iCloud 或日志。
3. 回到日视图点顶部“语音”。第一次会请求麦克风权限。
4. 点“开始录音”说一句话，例如：“明天下午三点做周报，提前十分钟提醒，标签工作，优先级四。”再点“完成录音”；录音最长 180 秒，到时会自动停止。
5. App 依次：
   - 用 `AVAudioRecorder` 录制 AAC `.m4a` 临时文件；
   - `POST https://api.groq.com/openai/v1/audio/transcriptions`，`multipart/form-data`，字段 `model=whisper-large-v3`、`response_format=json`、`file=@…m4a`；
   - 把转写文本、当前查看日期、当前时间、已有标签名、默认提前分钟数发给 `https://api.deepseek.com/chat/completions`（`deepseek-chat`，`response_format: json_object`）；
   - 解析为 `[TaskDraft]` 并在审核页展示原文和每项任务；
   - 你可以逐项编辑（打开任务编辑表单）或删除，再点 **“确认写入 N 项任务”**。只有这时才调用 `TaskRepository.createTask`。
6. 转写失败或解析失败时会显示具体的中文错误，并允许重试或重新录音；离开界面会停止录音、取消未完成任务并清理临时 m4a 文件。

### AI 解析约定

- 只支持整点小时；若口述“九点半”，由模型取整到最近整点，并在审核页由你确认。
- 未说结束时间时默认持续 1 小时；未说日期时使用当前查看日期；未说优先级时用 3；未说提醒时使用设置里的默认提前分钟数并启用提醒。
- 只有名称能匹配到现有标签（内置 5 个 + 你创建的自定义标签）时才会加上标签，不会凭空创建标签。
- 说“每天/每一周/14 天/每半个月”会生成 `recurrenceIntervalDays` 1/7/14/15，并默认结束日期为开始 + 30 天；都可以在审核时改。
- “常驻”/没有明确结束日期的长期习惯由模型标成 `kind=permanent`；具体请在审核页确认，因为 AI 可能误判，最终写入权始终在你手里。

### 费用备注

- **Groq Whisper**：免费档约 **28,800 秒音频/天（约 8 小时/天）**，个人自用足够；额度以 Groq 官方为准，Key 被滥用或超额可能计费。
- **DeepSeek**：按 token 计费的独立账户，解析一段日程通常消耗很少；价格和余额以 DeepSeek 官方为准。
- 本项目不内置任何 Key，不做代理中转，也不会把语音/任务内容发到上述两个官方 API 之外的服务器。

> 音频只用于转写，转写完成后立即删除临时文件。转写文本和解析提示会发送给 DeepSeek；这不是端到端加密的本地 AI。

---

## 五、提醒与语音播报

- 默认提前 **5 分钟**；设置页可改新任务默认值；任务编辑表单里的“提前 __ 分钟”是**每个任务独立保存**的，可填任意整数（夹在 0–10080，0 表示准点），并有 5/10/15/30 快捷按钮。
- 触发使用的是 `UNCalendarNotificationTrigger(dateMatching:components, repeats:false)`，按本地时区解析年月日时分秒；开启提醒的第一个保存会请求系统通知权限。
- 前台 `UNUserNotificationCenterDelegate.userNotificationCenter(_:willPresent:withCompletionHandler:)` 返回 `[.banner, .sound, .list]`（其中 `.banner + .sound` 保证前台也弹横幅并出声），并在语音模式开启时用 `AVSpeechSynthesizer` 只读 `title`。语音固定中文 `zh-CN`，不朗读时间、优先级、标签或备注。
- **后台 TTS 限制**：iOS 不允许普通本地通知在 App 被挂起时运行任意 AVSpeechSynthesizer 代码。因此“语音模式”只在 App 前台时朗读标题；后台只弹系统通知横幅并播放通知声。如果未来强制要求后台语音播报，需要引入 Notification Service Extension + 自定义推送服务端，超出当前纯本地自用架构。
- 重复任务的下一次在完成时生成并同时排好提醒；永久任务当天完成后会取消/跳过当天的提醒，并在之后恢复。

---

## 六、数据模型与核心规则

### SwiftData 模型（[`Models.swift`](DayFlow/Data/Models.swift)）

| 模型 | 主要字段 |
| --- | --- |
| `PlannerTask` | `id`、`title`、`details`、`date`、`startHour`、`endHour`、`priority`、`sortOrder`、`tagIDs`、`isCompleted`、`completedAt`、`recurrenceIntervalDays`、`recurrenceEndDate`、`seriesID`、`generatedFromTaskID`、`reminderEnabled`、`reminderLeadMinutes`、`createdAt`、`updatedAt` |
| `PermanentTask` | `id`、`title`、`details`、`priority`、`sortOrder`、`tagIDs`、可选 `startHour`/`endHour`、`lastCompletedDay`、提醒字段、时间戳 |
| `PlannerTag` | 仅自定义标签：`id`、`name`、`colorHex`、`createdAt`；内置标签为代码常量 |

### 重复任务（[`ScheduleLogic.swift`](DayFlow/Domain/ScheduleLogic.swift) → `RecurrenceEngine`）

- 支持间隔只有 `1 / 7 / 14 / 15` 天；半个月按 15 天处理。
- 开始日期就是当前任务日期；结束日期包含在范围内。编辑重复任务的开始/结束日期与间隔只影响**本次及以后从本次生成的后代**，已经存在的下一次不会被改写。
- 完成任务时：
  - 当前任务标记完成并从日视图/时间轴/周总览隐藏；
  - 若 `recurrenceIntervalDays > 0`，以当前任务日期为基点按间隔向后找候选日期，要求候选日**严格晚于**当前日期和今天，且 `<= 结束日期`；
  - 通过 `seriesID + 日期` 去重后创建一个新的 `PlannerTask`，复制标题、备注、时段、优先级、标签、手动顺序、重复规则和提醒设置，`generatedFromTaskID` 指向本次，`isCompleted = false`。
- 为什么“严格晚于今天”：如果一个 5 天前的每日任务今天才完成，直接取“明天”比“今天又生成一次”更符合“完成后当天隐藏”的直觉；同理，逾期周任务完成后顺延到下一个未来周期。
- 撤销完成不会删除已经生成的下一次；再次完成不会重复创建（去重保证）。
- 如果把重复任务改回不重复，会清空 `seriesID`/`recurrenceEndDate`；已经存在的子实例保持不变。

### 常驻任务

- 只在 `PermanentTask.lastCompletedDay` 记录最近一次完成所在日（按天比较，不记录完成时刻）。在某个日期把它标为完成，就只隐藏那一天的它；切换到其他日期自然重新出现。
- 常驻任务可不带时间（只出现在“常驻任务”分区/月计数），也可开启小时段——开启后会按天加入时间轴和周总览，但任务区里永远保留在独立的常驻分区，不进入五个优先级泳道。
- 常驻任务排序是一个独立的全局手动顺序（`sortOrder`），可通过横向拖动调整；没有按优先级自动重排。
- 注意：因为只保存 `lastCompletedDay`，如果先完成 12 月 24 日，再直接跳到 12 月 26 日完成，那么 12 月 24 日已完成的记录会被覆盖，回头再看 24 日它会重新出现。这是为了保持模型简单、CloudKit 兼容并精确满足“当天隐藏、次日恢复”。如需要长期保留每天打勾历史，可后续加 `PermanentCompletion` 记录表。

### 日 / 周 / 月统计口径

| 视图 | 显示哪些任务 | 说明 |
| --- | --- | --- |
| 日视图泳道/时间轴 | 当天未完成的定时任务 + 当天未完成的常驻任务 | 已完成隐藏；“已完成 N”入口可恢复 |
| 周总览 | 周一至周日的未完成、带时间的定时任务与常驻任务 | 已完成不显示；按整点小时定位；重叠自动分栏 |
| 日视图“已完成 N” | 当天已完成的定时任务 + 标记当日完成的常驻任务 | 恢复后立即回到待办 |
| 月总览 | 所有日期属于当天的 `PlannerTask`（完成与否都算）+ 全部 `PermanentTask` 的数量 | 只显示数量，不显示任何属性或色块；这是“当天任务总数”的口径，不代表剩余待办 |

### 拖拽排序

- 拖拽使用 SwiftUI `draggable(String)` / `dropDestination(for: String.self)`，payload 是任务 UUID 字符串，非法文本会被拒绝。
- 卡片宽度固定（约 184pt），落在目标卡片左半区插在它前面、右半区插在它后面；跨泳道时以目标卡片优先级为准同时改优先级。落在泳道空白/背景上则追加到该泳道末尾。拖动悬停时目标卡片/泳道有描边或底色高亮。
- 排序由 `TaskRepository.moveTask`、`moveTaskToEnd`、`movePermanent`、`movePermanentToEnd` 写入 `sortOrder = index * 10`，只重排同一天同一优先级内的未完成任务；常驻任务是独立列表。
- 每次降落后写 SwiftData 并重建通知计划。上下文菜单还有编辑、标记完成、删除；没有做专门的“重做/撤回排序”按钮，但可以再次拖动。

### 标签

- 内置：工作（蓝 #3B82F6）、学习（紫 #8B5CF6）、生活（绿 #10B981）、运动（橙 #F97316）、健康（红 #E5484D），使用稳定 UUID 常量，不占数据库行。
- 自定义标签存 `PlannerTag`，新增时排除同名（忽略大小写/全半角），可从 10 色预设中选色；删除自定义标签会同时从所有任务/常驻任务的 `tagIDs` 中移除该 ID。
- 任务表单里多选标签；任务卡只显示前几个，多余的显示 `+N`。

---

## 七、工程结构

```text
DayFlow.xcodeproj/                 Xcode 15/16 兼容工程（objectVersion 56）
DayFlow/
  App/                             DayFlowApp、AppDelegate、RootTabView、AppState
  Domain/                          值类型 TaskDraft、日期/标签/排序/重复/统计纯逻辑
  Data/                            @Model、PersistenceController、TaskRepository
  Services/                        Keychain、录音、Groq、DeepSeek、通知排程、TTS、同步监视、EventKit
  Design/                          Theme、PriorityGem、TagChip、Toast 等共用组件
  Features/
    Day/                           DayView、DayLanesView、TaskCardView、DayTimelineView、CompletedTasksSheet
    Week/                          WeekView、WeekGridSupport
    Month/                         MonthView、MonthGridSupport
    Editor/                        TaskEditorView、TaskEditorHost、CalendarSlotPickerView、EditorSupport
    Voice/                         VoiceCaptureView 等
    Settings/                      SettingsView、TagManagerView
  Resources/Assets.xcassets/        AccentColor、AppIcon（1024×1024）
  DayFlow.entitlements             CloudKit / Push / Background entitlements
DayFlowTests/                      XCTest 纯逻辑测试
.github/workflows/build-unsigned-ipa.yml  GitHub macOS 免费构建 → 未签名 IPA（本地版）
tools/generate_xcodeproj.py        重新生成工程与共享 scheme
tools/build_unsigned_ipa.sh        在 Mac 上手动生成未签名本地版 IPA（可选）
tools/make_app_icon.py             重新渲染 App 图标（Pillow）
docs/验收清单.md                    需求 → 文件/行为 → 验证方式
docs/Windows免费AppleID安装指南.md   无 Mac、免费 Apple ID 的 Windows 安装路线
README.md
```

### 分层约定

- **Domain** 不依赖 SwiftUI，`ScheduleEntry` 是跨视图使用的值快照；`TimelineBuilder`、`WeekBuilder`、`MonthCounts`、`RecurrenceEngine`、`ReminderPlanner` 都是纯函数，可单元测试。
- **Data** 的 `TaskRepository` 是 `@MainActor @Observable`，负责：创建/编辑/删除、完成/恢复、重复生成与去重、拖拽重排、标签维护、重建本地通知、查询排序。
- **Views** 通过 `@Query` 读取 SwiftData，再通过环境注入的 `TaskRepository` 写入；所有子视图共享 `AppState.selectedDate` 与 `selectedTab`，因此周/月点击会切到日视图中的同一天。View 类型整体标注 `@MainActor`，兼容 Xcode 15.4（仅 `body` 是主 actor）与 Xcode 16（`View` 协议整体主 actor）。
- **CloudKit 安全**：全模型无唯一约束、无关系、无 Codable 数组；编辑在本地保存后才异步排程通知。删除后对 `@Query` 残留的已失效模型用 `modelContext != nil` 过滤，避免 SwiftData 失效实例访问崩溃。
- **Key 安全**：`KeychainStore` 使用通用密码项；任何网络错误映射不包含 Key；不打印请求头或音频正文。

---

## 八、测试与静态校验

`DayFlowTests` 包含以下纯逻辑测试（在 Xcode 选 iPhone 模拟器后按 ⌘U）：

- `ScheduleLogicTests`：时间轴重叠合并/不合并、跨优先级分列、手动顺序、周一起始、周网格分栏、月计数、重复推算（包含逾期、结束日、半个月、非法间隔）
- `TaskDraftTests`：表单/AI 草稿归一化（trim、夹紧、标签去重、重复结束日、常驻提醒规则）
- `CalendarAndFormatTests`：周一/月初计算、ISO 日解析、中文日期/小时格式、标签 codec 与目录
- `ReminderPlannerTests`：提前 5 分钟/自由提前量、过去时间跳过、完成/关闭/无时段过滤、常驻 7 天批次、已完成当天跳过、提醒标识唯一性
- `AIParsingTests`：DeepSeek JSON 围栏/字段夹紧/标签映射/日期与提醒默认值、Groq multipart 与错误信息脱敏
- `OverviewSupportTests`：月历首日空白、5/6 行约束、日期映射、周网格分栏几何与可访问性文案
- `TimelineSupportTests`：时间轴表头/列对齐公式、块位置与高度、自动滚动目标、合并块无障碍文案
- `TaskEditorFactoryTests`：编辑器路由默认开始小时、新建草稿默认值、已排期/常驻任务的完整回填与边界修正
- `EditorCalendarTests`：EventKit 事件小时取整与跨日夹紧、全天/零时长不可套用、拖拽 payload 与卡片中点

在作者环境（Windows）能做的静态校验有限：

- 用 tree-sitter Swift grammar 对全部 `.swift` 做语法解析（`0 syntax errors`，不替代类型检查）。
- 用 `xcode` npm parser 解析 `project.pbxproj`，核对 target、sources、resources、scheme XML 结构。
- 用 Pillow 实际渲染并检查了 AppIcon；JSON/entitlements/scheme 用标准解析器校验。
- **未做**：`xcodebuild` 编译、SwiftUI Preview、模拟器 UI 测试、真机录音/通知/CloudKit/EventKit 测试。首次打开项目请把这些列入验收。

更细的逐条验收步骤见 [`docs/验收清单.md`](docs/验收清单.md)。

---

## 九、已知限制与后续可选项

1. **真实编译/签名**：工程文件是脚本手工生成的，虽然结构上符合 Xcode 15/16，但作者环境无法执行 `xcodebuild`。第一次打开若出现编译错误，多为小拼写/API 重载问题；请把 Xcode 报错贴回即可快速修复。
2. **iCloud 需要付费账号**：CloudKit 配置无法在没有 Apple Developer 账号的机器上端到端验证；App 提供本地回退。
3. **打开 App 同步不是手动拉取**：依赖 SwiftData/CloudKit 自动机制；不提供强制“立即同步”按钮。
4. **语音播报仅前台**：见“提醒与语音播报”；后台 TTS 需要更重的推送扩展架构，未实现。
5. **半个月 = 15 天**：没有实现按自然月 1 日/16 日切换的语义，如需要可以新增一种重复类型。
6. **常驻任务完成历史**：只记录最近一次完成日，不保留多日历史；这满足“当天隐藏、次日恢复”，但无法回看“上周二是否完成”。
7. **月总览任务数量包含已完成和常驻任务**：是总量口径；若更想显示“剩余待办”，改 `MonthCounts` 的输入过滤即可。
8. **重复任务只预先生成“下一次”**：不会一次性铺满未来多天，因此周/月总览只显示已存在的实例；完成一次才出现下一次。若希望在未完成时也预览未来重复，需要另做虚拟展开层。
9. **拖拽手感**：iOS 拖拽是系统长按手势；当前列表用横向滚动。实机需要重点验收“长按进入拖拽”和横向滚动不冲突，以及边缘/滚动时的自动滚动体验。
10. **键盘与深色模式**：表单和设置做了自适应，但首次真机仍建议检查小屏（iPhone SE 尺寸）与最大动态字体下的截断/遮挡。
11. **没有上架所需资源**：未提供隐私清单 `PrivacyInfo.xcprivacy`、App Store 元数据或审核截图；本项目定位自用不上架。如未来上架，需要补充隐私清单并审视第三方 API 数据传输声明。
12. **本地 Store 命名**：CloudKit 与本地回退使用同一个 store 文件名 `DayFlow`；若你曾用旧版本的不同 Schema 运行，可能需要删 App 重装以清理开发期数据。
13. **跨时区漂移**：`date` 以设备当前时区当地的绝对零点存储，`startHour` 则作为整点字段单独保存。同一个时区里日期/小时始终稳定；若带着设备跨多个时区长期使用，原来的“12 月 24 日”可能按新时区落到 12 月 23 日或 25 日，提醒触发日也会跟着变。作为自用 App 的当前实现，默认你在常用时区使用；如需旅行场景，应把日期改为不随绝对时刻漂移的 `DayKey` 并在显示时按当前时区物化（这是下一轮架构改造）。测试全部显式使用 `Asia/Shanghai` 避免环境差异。
14. **修改重复规则不会回收已生成的实例**：如果完成一次生成明天实例后撤销，再把间隔从每天改成每周并再次完成，原来的明天实例仍会保留，同时生成一周后的新实例。规则、结束日期与下一次实例之间没有级联删除；修改后请检查未来日期，必要时手动删除旧的未来实例。重复生成本身按 `seriesID + 日期` 去重，不会重复创建同一天实例。
15. **本地保存失败的极端情况**：`TaskRepository.persist()` 现在会在 `save()` 失败时记录 `lastPersistenceError`、调用 `rollback()` 并向编辑页返回失败；但部分完成/恢复操作没有单独的失败弹窗，只会在日志/设置状态中体现。磁盘写满等极端情况请在真机上验收。`TaskRepository` 与 `NotificationCoordinator` 的持久化/通知集成没有独立 XCTest（当前测试覆盖纯逻辑与请求构造），相关流程已列入验收清单手动步骤。

---

## 十、隐私与费用摘要

- 日程数据：本机 SwiftData；开启 iCloud 后只进入**你的私有 CloudKit 数据库**，不使用公共数据库、不共享给他人。
- 语音：录到临时 `.m4a`，发送给 Groq 转写后删除临时文件；转写文字与当前日期一起发给 DeepSeek 做结构化解析。未配置 API Key 时不会录音或上传。
- Key：只存本机 Keychain（`AfterFirstUnlockThisDeviceOnly`），不随 iCloud 同步，不写日志，不写源码。
- 系统日历：只读所选日期的日历事项；不写回系统日历，不缓存到磁盘。
- Groq Whisper 免费档约 28,800 秒/天（8 小时/天）；DeepSeek 按官方 token 价格单独计费。费用以各自官网为准。
