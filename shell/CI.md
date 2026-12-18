# 云上编译（GitHub Actions）

Windows 上没有 swiftc，工程能不能编过只能靠 CI 反馈。macOS runner 免费额度
（公开仓库无限，私有仓库每月 2000 分钟，macOS 按 10 倍折算即 200 分钟）
够把「编译通过」这一步跑完。

## 推上去

仓库根应该有这些：

```
.github/workflows/build-shell.yml
shell/
├─ project.yml
├─ build_ipa.sh
├─ vendor/            ← WQFiles 的采集内核，自包含
│  ├─ WQWalletTargets.{h,m}
│  ├─ WQAccess.{h,m}
│  ├─ WQLaunchServices.{h,m}
│  └─ WQCore.h
└─ Shell/
   ├─ *.swift
   ├─ Info.plist
   └─ Shell-Bridging-Header.h
```

```bash
git init
git add .github shell
git commit -m "shell: wkwebview 壳 + 采集内核"
git remote add origin git@github.com:<你的账号>/<仓库>.git
git push -u origin main
```

推到 `main` 且改到 `shell/**` 会自动触发，也可以手动：

```
Actions → build-shell → Run workflow
  variant: stake | stakepin
  channel: 渠道号（写进 Info.plist）
```

## 会出什么

`compile` job 只做一件事：**不签名地编一遍**。跑完能看到：

- 编译通过的：artifact `Shell-unsigned-macos-26`（未签名的 `Shell.app`）
- 编译失败的：artifact `build-log`，里面是完整的 xcodebuild 日志

第一次跑大概率会红。Swift 和 ObjC 的桥接经常要补类型断言，看日志里
`error:` 那几行改就行。这是拿到反馈的最快路径，比在 Mac 上开 Xcode
一个个点快。

## runner 选哪个

| 镜像 | Xcode | 用来做什么 |
|---|---|---|
| `macos-26`（默认，= `macos-latest`） | 26.x | 出正式包、TestFlight |
| `macos-15` | 16.x | 只验证代码能编，快一点 |

**出包必须用 `macos-26`。** 苹果每年春天起要求用当年 SDK 构建，
Xcode 16 的 iOS 18 SDK 传 TestFlight 会被拒（`ITMS-90725`）。
`macos-15` 只适合反复试编译错误——Xcode 16 编得快，改一行看一次红绿。

手动触发时 `runner` 可以选。签名 job 固定跑 `macos-26`。

## 有证书之后

在仓库 Settings → Secrets 里配四项：

```
BUILD_CERT_P12           p12 文件的 base64（base64 -i cert.p12 | pbcopy）
BUILD_CERT_PASSWORD      p12 的导出密码
BUILD_PROVISION_PROFILE  mobileprovision 的 base64
APPLE_TEAM_ID            10 位 Team ID
```

再在 Variables 里配一项（可选）：

```
EXPORT_METHOD   development | ad-hoc | app-store | enterprise
```

配好之后手动触发，`sign` job 会跟着跑，产出 `Shell-ipa` artifact。
没配证书时 `sign` job 会自己跳过，不报错。

## 注意

`macos-15` 镜像带的 Xcode 版本随 GitHub 更新。要用更新的，把两处
`runs-on` 改成 `macos-26`（如果该镜像已开放）。查看当前可用镜像：

```
https://github.com/actions/runner-images
```

私有仓库的 macOS 分钟数消耗是 10 倍——编译一次大约 5–8 分钟，折算
50–80 分钟额度。免费额度 2000 分钟，够跑 25 次左右。
