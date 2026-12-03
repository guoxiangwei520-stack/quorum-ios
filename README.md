# Quorum iOS（未签名 IPA）

多 Agent 群聊的 iPhone 客户端。一条消息发出去，多个模型按「规划 / 执行 / 审查 / 整合」角色依次接话，支持「执行 / 自动」两种模式和四档表达尺度。

App 本身不含模型，所有请求发到你自己跑的后端，API Key 只存在服务器上。

仓库结构：

```
Quorum/            SwiftUI 客户端（聊天 UI + SSE 流式 + 设置页）
server/            后端：零依赖 Python，多模型编排 + SSE
project.yml        xcodegen 工程描述
.github/workflows  自动编译出未签名 IPO
```

## 一、拿 IPA

推送后 GitHub Actions 自动编译，产物在 **Releases**：

```
https://github.com/guoxiangwei520-stack/quorum-ios/releases
```

文件名 `Quorum-unsigned.ipa`，**未签名**，用下面方式装。

## 二、安装

| 方式 | 适用 | 做法 |
|---|---|---|
| TrollStore | A12 及以下 + iOS 14.0–16.6.1 / 17.0 | 文件里点 IPA → 用 TrollStore 打开 → 安装（永久签名） |
| Sideloadly | 任意，电脑端 | 连数据线，拖入 IPA，填自己的 Apple ID → Start（7 天有效期） |
| AltStore / SideStore | 任意，手机端 | 「我的 App → +」选 IPA，同 WiFi 自动续签（7 天） |
| 企业签名 | 临时演示 | 交给签名商重签后再装，容易掉签 |

首次打开提示“未受信任的开发者”：设置 → 通用 → VPN与设备管理 → 信任。

## 三、配后端

```bash
cd server
python3 server.py          # 默认 8787，可用 PORT=9000 改端口
```

1. 改 `config.json`：每个成员的 `base_url` / `model` / `api_key_env` 填上，`mock` 改成 `false`。
2. `export OPENAI_API_KEY=...` 之类把 Key 给进程。
3. 手机和服务器同网时，App 右上角 ⚙️ 填 `http://<内网IP>:8787` → “测试并保存” → 看到“发现 N 个 Agent”。
4. 外网：前面挂 Caddy/Nginx 上 HTTPS，或用 Tailscale / ZeroTier 把手机和服务器放进同一个虚拟内网（最省事，不暴露端口）。

## 四、本地自己编译（有 Mac）

```bash
brew install xcodegen
xcodegen generate
open Quorum.xcodeproj      # 选自己的开发者账号直接 Run 到手机
```

只出未签名包：

```bash
xcodebuild -project Quorum.xcodeproj -scheme Quorum -configuration Release \
  -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
mkdir -p Payload && cp -R build/Build/Products/Release-iphoneos/Quorum.app Payload/
zip -qry Quorum-unsigned.ipa Payload
```

## 五、注意

- `NSAllowsArbitraryLoads` 开着（要连局域网 http 后端），上架 App Store 会被拒。
- 一轮群聊 = N 次模型调用，自动模式还乘轮数，成本自己盯。
- 手机切后台会断 SSE，回前台重发即可。
