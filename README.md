# 纸上账本 PaperLedger

手账风格的 iOS 记账 App：每一笔账是贴在纸页上的一张卡片，页面上还能贴贴纸、照片、写字，最后导出成一张手账图片。

SwiftUI + SwiftData，iOS 18 起，全部数据存在本机。

## 功能

- **记账**：手动记一笔；也能从剪贴板、账单截图里识别金额（系统文字识别，本机完成），多币种，按本位币统计
- **预算与固定收支**：账期起始日、每月预算、每月自动记的固定收支
- **统计**：分类排行、名目统计
- **手账页**：
  - 账目卡片有多种样式；
  - 贴纸库收录 300 多款 Fluent Emoji 3D 贴纸；
  - 照片可以抠主体做贴纸，也能做成拍立得或原图贴纸，支持框选、裁剪、圆角；
  - 文字可选多种笔触字体、墨水颜色、描边和边框；
  - 支持多选后一起移动、缩放、旋转
- **导出**：把单页或手动拼接的多页导出成图片，可放日期（可选星期、农历日）

## 构建

需要 Xcode（iOS 18 SDK 以上）和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。工程文件由 `project.yml` 生成，不入库。

```bash
brew install xcodegen
xcodegen generate
open PaperLedger.xcodeproj
```

打无签名 IPA（自签或用 Sideloadly 装到手机）：

```bash
bash scripts/build-ipa.sh   # → dist/PaperLedger-<版本>-unsigned.ipa
```

版本号只有一个来源：`project.yml` 的 `MARKETING_VERSION`。

## 测试

```bash
# 单元测试（CI 跑这部分）
xcodebuild test -project PaperLedger.xcodeproj -scheme PaperLedger \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PaperLedgerTests

# 全量（含界面测试，约二十多分钟）
xcodebuild test -project PaperLedger.xcodeproj -scheme PaperLedger \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

## 开发流程

- 日常开发在 `develop` 分支进行：从 `develop` 拉 `feat/xxx`、`fix/xxx`、`chore/xxx` 分支，PR 合回 `develop`
- `main` 只接受来自 `develop` 的 PR（`branch-flow` 工作流会校验合并流向）
- PR 标题和提交信息遵循 [Conventional Commits](https://www.conventionalcommits.org/)：`feat(scope): 描述` / `fix(scope): 描述`
- CI 在 PR 和 `develop` / `main` 上跑构建与单元测试
- `main` 上的版本号一变，`release` 工作流就构建无签名 IPA，然后打 tag `v<版本>` 并建 Release；tag 已存在时跳过

## 第三方素材

| 素材 | 许可 | 许可证文件 |
|---|---|---|
| Fluent Emoji（贴纸） | MIT | `PaperLedger/Licenses/Fluent-Emoji-MIT.txt` |
| Phosphor Icons（分类图标） | MIT | `PaperLedger/Licenses/Phosphor-Icons-MIT.txt` |
| game-icons.net（火漆印徽记） | CC BY 3.0 | `PaperLedger/Licenses/game-icons-CC-BY-3.0.txt` |
| 霞鹜文楷 Lite、霞鹜漫黑、马善政、站酷小薇、站酷庆科黄油体、站酷快乐体、得意黑、思源宋体（印章子集） | SIL OFL 1.1 | `PaperLedger/Licenses/LXGWWenKai-OFL.txt`、`PaperLedger/Fonts/OFL-*.txt` |

## License

[MIT](./LICENSE) © VitaHsu
