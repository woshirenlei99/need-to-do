# 没有 Mac、只有免费 Apple ID：在 iPhone 上安装「日序」

这条路可以全程在 Windows 上完成，但需要接受三个现实限制：

1. **不能从 Windows 直接编译**。这里用 GitHub Actions 的免费 macOS 构建机编译出一个**未签名 IPA**，再在你的 Windows 电脑上用 Sideloadly 以免费 Apple ID 签名、装进 iPhone。
2. **没有 iCloud 同步**。免费 Apple ID 不能启用 CloudKit；构建脚本会去掉 CloudKit/Push 权限，App 自动使用本机存储（日视图/设置里会显示“本地存储”，这是正常的）。
3. **免费签名约 7 天过期**。过期后 App 打不开，但通常数据还在；用同一个 Apple ID 和同一个 Bundle ID 重新签名覆盖安装即可。免费账号同时最多装 3 个侧载 App。

需要的设备与账号：

- Windows 10/11 电脑、能传输数据的 USB 线
- **iOS 17 或更新**的 iPhone（App 最低要求 iOS 17）
- 免费 GitHub 账号、免费 Apple ID（需开启双重认证）
- 全程不需要把 Apple ID 密码填进 GitHub；GitHub 只负责编译，不接触你的 Apple ID

> 说明：本工程的代码目前只做过静态检查，**还没有在 Xcode 真正编译过**。因此 GitHub Actions 的第一次构建有可能爆出编译错误；如果失败，请把红色失败步骤的日志（从 `error:` 开始的行）发给开发者修复。第一次修好后，这个流水线以后就能反复直接出 IPA。

---

## 第 1 步：把工程放到 GitHub，让云端 macOS 编译

为什么这样做：公开仓库的标准 GitHub-hosted macOS runner 目前在免费账号下可用，私有仓库会按 10 倍消耗 Actions 免费分钟并可能需要账单方式。工程里**没有任何 API Key、个人任务或 Apple 凭据**；Key 只存在你手机 Keychain 里，所以公开源码不泄露个人数据。

1. 在 [GitHub](https://github.com/signup) 注册/登录免费账号；下载并安装 [GitHub Desktop](https://desktop.github.com/)，用它登录同一个 GitHub 账号。
2. 把交付的 `DayFlow-iOS.zip` 解压到一个新文件夹，例如 `C:\DayFlow`。确保这个文件夹下面一层就能看到 `DayFlow`、`DayFlow.xcodeproj`、`.github` 等。
3. 打开 GitHub Desktop → **File → Add Local Repository…** → 选择 `C:\DayFlow`。
   - 如果它提示“这不是 Git 仓库”，点 **create a repository**：名称填 `dayflow`，保持 **Public（公开）**（不要勾 Keep this code private），然后 **Create Repository**。
4. 在 GitHub Desktop 里填写一个提交说明（例如 `first version`），点 **Commit to main**，再点 **Publish repository**。如果出现 “Keep this code private”，保持**不勾选**。
5. 打开你的仓库网页 → **Actions** 标签页。
   - 一般推送后会自动出现一次名为 **Build unsigned IPA (free Apple ID / local only)** 的运行；
   - 若没有自动运行，选这个名字 → **Run workflow** → **Run workflow**。
6. 等待运行完成（通常几分钟，首次可能 5–10 分钟）。绿色 ✓ 后，点进这次运行，页面底部 **Artifacts** 下载 **DayFlow-unsigned-ipa**。
   - 下载的是一个外层 zip；解压后里面是 **`DayFlow-unsigned.ipa`**，把它放到例如 `C:\DayFlow-ipa\`。
7. 如果 Actions 运行是红色 ✗：点进失败的步骤，展开 “Build DayFlow without signing” 或 “Package unsigned IPA”，把从 `error:`、`fatal error:`、`xcodebuild: error:` 开始的几行复制出来。**先不要在 Windows 上继续安装**，拿到真实编译错误后才能修。

> 如果公开仓库的 Actions 也无法使用，检查仓库 **Settings → Actions → General** 是否允许 Actions；若你坚持使用私有仓库，可尝试把仓库改为 Private，但 macOS runner 的免费额度和“是否需要付款方式”取决于 GitHub 当时对免费账号的政策。对个人自用，Public 最省事。

> 也可以不用 GitHub Desktop：安装 [Git for Windows](https://gitforwindows.org/) 后在 PowerShell 里依次执行 `git init`、`git add .`、`git commit -m "first version"`、`git branch -M main`、`git remote add origin <你新建的 GitHub 仓库地址>`、`git push -u origin main`。新手更推荐 GitHub Desktop。

---

## 第 2 步：在 Windows 上准备签名安装工具

1. 打开 **[Sideloadly 官网](https://sideloadly.io/)（只从官网下载）**。下载 **Windows 64-bit** 安装包并安装。
2. 按 Sideloadly 官网底部的 “Before you install” 提示操作：
   - 如果电脑上装过 **Microsoft Store 版**的 iTunes 和 iCloud，先卸载它们；
   - 从 Sideloadly 页面底部提供的 Apple 官方链接重新安装 **桌面版（web version）iTunes 和 iCloud**，装好后按提示重启电脑。
3. iPhone 解锁，用 USB 线连接 Windows。手机上弹出“要信任此电脑吗？”时点 **信任** 并输入锁屏密码；电脑上若弹出“允许此设备访问照片和视频”点允许。
4. 在 iPhone 上检查开发者模式（iOS 17 通常需要）：
   - 打开 **设置 → 隐私与安全性 → 开发者模式**，把开关打开，按提示重启并在重启后再次确认打开；
   - 如果暂时看不到“开发者模式”，先做下一步的签名安装；当 Sideloadly 提示需要时再回到这里打开。重启后需要重新解锁并信任电脑。

> 隐私提醒：Sideloadly 是第三方签名工具，需要在本机填写 Apple ID 和密码/双重认证验证码。只使用 `sideloadly.io` 官方版本；不要把 Apple ID 填进 GitHub、聊天、网盘或任何陌生网站。非常介意第三方工具处理 Apple ID 凭据的话，只能改为借 Mac。

---

## 第 3 步：用 Sideloadly 签名并安装

1. 打开 Sideloadly，把 `DayFlow-unsigned.ipa` 拖进窗口的 **IPA** 位置，或者点 IPA 框选择它。
2. 确认 **Device** 下拉框显示你的 iPhone（通常显示设备名或 UDID）。
3. 在 **Apple ID** 填你的免费 Apple ID 邮箱。
   - 如工具提供 **Bundle ID** 修改选项，可保持默认 `com.personal.dayflow`；如果以后冲突，可改成例如 `com.你的名字.dayflow` 再装一次；
   - 不要勾选付费的 Anisette 相关付费选项；免费 Apple ID 即可。
4. 点 **Start**，输入 Apple ID 密码，按提示输入发送到你其他 Apple 设备上的双重认证验证码。若工具提示需要 App 专用密码，可到 [Apple ID 账号管理](https://account.apple.com/) 的“登录与安全”里生成一个，再填进去。
5. 等待出现 **Done** 或绿色成功提示。若中途失败，截图/复制 Sideloadly 底部日志发给开发者；常见原因见下方“排错”。
6. 手机上回到主屏幕，打开 **日序**：
   - 如果提示“不受信任的开发者”，去 **设置 → 通用 → VPN 与设备管理 → 开发者 App（或你的 Apple ID）→ 信任**，再回到主屏幕打开；
   - 如果提示需要开发者模式，按前面第 4 步打开并重启后重开；
   - 首次进入允许通知、麦克风、日历即可。通知权限只有用到时才会问，也可以在 App 设置里手动开启。
7. 打开 **日序 → 设置 → AI 语音录入**，填入你自己的 Groq 和 DeepSeek API Key，点保存。Key 存在手机 Keychain 里，不会上传到 GitHub。

安装成功后，日视图顶部一般不会出现 iCloud 提示；设置页的“iCloud 同步”卡片应显示 **本地存储**（因为免费 Apple ID 没有 CloudKit 权限）。这是免费路线的预期状态：日、周、月、任务、提醒、语音、日历选时段都能用，只是不跨设备同步。

---

## 第 4 步：7 天后怎么办

- 免费 Apple ID 签出的 App 约 **7 天**后打开会提示无法验证或直接闪退。**先不要删除 App**，数据通常还保留。
- 用同一根 USB 线连接电脑，打开 Sideloadly，再次拖入同一个 `DayFlow-unsigned.ipa`，用**同一个 Apple ID**、**同一个 Bundle ID** 点 Start 覆盖安装即可。
- Sideloadly 提供后台自动续签/重新签名功能（在它自己的设置里）；能正常运行的话可以省去每周手动操作。若自动续签失效，仍可每周手动重装。也可以每周让 GitHub Actions 重跑一次取新 IPA，但通常不必。
- 目前 App 没有云同步或导出备份。删除 App、换手机或刷机都会丢失本机任务数据；修好 iCloud 路线之前，请把“日序”当成只在这台手机上保存数据的本地 App。

---

## 排错

| 现象 | 处理 |
| --- | --- |
| Sideloadly 看不到 iPhone | 换一根能传数据的线/USB 口；解锁并点“信任”；确认安装的是 web 版 iTunes/iCloud 而不是 Microsoft Store 版，装完重启；Windows 设备管理器里确认 Apple Mobile Device 驱动正常 |
| Apple ID 登录失败 / 要求验证 | 确认邮箱和密码正确、已开启双重认证；按提示输入验证码；尝试升级/重开 Sideloadly；不要反复试错导致 Apple ID 被锁 |
| “Maximum App IDs” / 7 天内无法再签 | 免费账号 7 天内只能创建有限个 App ID（约 10 个）；把 Sideloadly 的 Bundle ID 改成没签过的，例如 `com.你的名字.dayflow2`；或等旧签名到期自动释放 |
| 已装过旧版/别人签的同一 Bundle ID，冲突 | 在 Sideloadly 里改 Bundle ID；不要贸然先删旧 App（会丢数据） |
| 打开提示“不受信任的开发者” | 设置 → 通用 → VPN 与设备管理 → 信任该开发者 |
| 提示需要开发者模式 / 无法打开 | 设置 → 隐私与安全性 → 开发者模式 → 开启并重启；重启后再信任电脑 |
| GitHub Actions 失败在 “Build DayFlow without signing” | 工程还没有在 Xcode 实编译过；把失败步骤中 `error:` 开头的行发回给开发者修复，修好后再重新 Run workflow |
| Actions 按钮灰色/提示不能使用 macOS runner | 确认仓库是 **Public**；确认 Settings → Actions → General 允许 Actions；私有仓库可先改为 Public（源码无个人数据/Key） |
| 7 天后 App 闪退/无法验证 | 重新用 Sideloadly 签名覆盖安装，保留 App 和数据 |

---

## 这条路和付费路线的区别

| 项目 | 免费 Apple ID（本指南） | 付费 Apple Developer（$99/年） |
| --- | --- | --- |
| 安装方式 | GitHub macOS 编译 + Windows Sideloadly | Mac + Xcode 直连，或 TestFlight |
| App 有效期 | 约 7 天，需续签 | 开发安装约 1 年 |
| iCloud / CloudKit 同步 | 不可用（本构建已自动降级本机） | 可用（按 README 配置容器/Team 后） |
| 需要 Mac | 不需要 | 需要 |
| 是否上架 | 不上架 | 不上架也能用 TestFlight 或 Ad Hoc |

如果以后能借到 Mac 或购买付费开发者账号，可以按 [README](../README.md) 里的 iCloud 路线构建；本指南的工作流文件只用于免费/本地路线。
