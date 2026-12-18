# 家庭药箱（iOS）

一个原生 SwiftUI 的家庭药品记录 App，简体中文界面，大按钮，适合日常在家找药、记有效期。

**无限录入、无会员、无充值、无广告。** 数据只保存在手机本机，不需要账号，不做云同步。

## 功能

- 首页顶部显示「已过期」和「即将过期」数量，点一下就能筛选
- 搜索药名、规格、存放位置、分类、条码和备注
- 分类横向筛选，默认有感冒、退烧、肠胃、消炎、外用、其他；分类可以新增、改名、删除
- 药品卡片显示照片、药名、规格、存放位置、数量、有效期和「还有 X 天 / 已过期」
- 扫码录入：用相机扫描药盒条形码/二维码（EAN、UPC、Code 128、QR、DataMatrix 等系统支持的类型）
  - 第一次扫到某个条码时，由你确认药名和有效期后保存
  - 以后再扫同一个条码，App 能认出来，可以直接数量 +1 或打开已有记录
  - App 不联网查询药品数据库，不会编造药名
- 手动新增、编辑、删除，数量可以增减
- 有效期可以只填到年月，也可以填完整日期，或者先不填
- 可以从相册给药品加一张照片
- 本地通知提醒：到期前 30 天、7 天和到期当天上午 9 点（需要你在 App 里点开提醒并允许通知）
- 深色模式跟随系统

## 隐私

- 药品记录和照片只存在这台 iPhone 的 App 沙盒里
- 没有账号、没有云同步、没有广告和统计
- 相机只用于扫码；相册只用于你主动选择的那张照片
- 删除 App 会同时删除里面的药品数据，重要信息请另行备份

## 用药说明

这个 App 只帮你记录家里有什么药，不提供诊断、剂量或用药建议。用药请以药品说明书和医生/药师指导为准。

## 编译未签名 IPA

这个仓库带了 GitHub Actions 工作流 `.github/workflows/build-ipa.yml`：

1. 把本目录内容放到 GitHub 仓库根目录
2. 在 GitHub 的 Actions 页面手动运行 `Build unsigned IPA`，或推送到 `main` / `master` 分支自动运行
3. 运行完成后，在该次运行的 Artifacts 里下载 `FamilyMedicineCabinet-unsigned-ipa`
4. 里面有 `FamilyMedicineCabinet-unsigned.ipa` 和它的 SHA256 校验文件

产出的是**未签名 IPA**，不能直接安装，需要用你自己的证书/自签工具签名后再安装。签名和安装方式请按你所用工具的说明操作。

## 工程说明

- SwiftUI，iOS 16+
- 无第三方依赖
- 本地持久化：Codable + JSON 文件，照片存在 App 的 Documents 目录
- Bundle ID：`com.jie.familymedicinecabinet`（如需改，在 Xcode 工程的 Signing & Capabilities 里修改，或改 `project.pbxproj` 里的 `PRODUCT_BUNDLE_IDENTIFIER`）
