# CodexDeck

CodexDeck is a macOS menu bar app for checking ChatGPT usage limits and switching accounts. Use different accounts for Codex desktop, Codex CLI and your local proxy, or switch all connected clients at once.

[English guide](Docs/User-Guide.txt) · [中文使用说明](Docs/使用说明.txt) · [日本語ガイド](Docs/使い方.txt)

<img src="Docs/preview-en.png" width="328" alt="CodexDeck showing remaining usage, reset times and client selections for two example accounts">

## Features

- **Account switching** — Sign in through your browser or import an existing Codex or CLIProxyAPI JSON file. Checkmarks show which account each client uses.
- **Usage at a glance** — See the remaining percentage and local reset time for each available 5-hour or weekly limit. Usage refreshes about every five minutes. Click the refresh button to check sooner.
- **Optional proxy** — Run the bundled CLIProxyAPI service or connect to an existing one. Use a single account or rotate requests across accounts.
- **Floating button** — The outer ring tracks 5-hour quota and the sage green inner ring tracks weekly quota. The center shows the lower remaining percentage. Hover for details, click to open the panel, or right-click to switch back to arrows. The button follows the desktop account, then the CLI, a single active proxy account, or the only saved account.
- **Display preferences** — Hide email addresses from the **…** menu. Use the globe menu to choose English, 简体中文 or 日本語. English is the default, and the app remembers your choice.

## Get started

CodexDeck runs on Apple Silicon Macs with macOS 14 or later. The built-in proxy requires macOS 15 or later.

<details>
<summary>中文安装说明</summary>

**方式一 · 直接下载**

1. 从 [Releases](https://github.com/Znull-1220/CodexDeck/releases) 下载 `CodexDeck-v1-arm64.zip` 并解压。
2. 把 `CodexDeck.app` 拖到访达左侧的「应用程序」，然后双击打开。
3. 如果首次打开时提示「Apple 无法验证」，关闭提示，前往「系统设置 → 隐私与安全性」，找到 CodexDeck，点击「仍要打开」并确认。

**方式二 · 从源码运行**

如果还没安装 Xcode 命令行工具，先在终端运行 `xcode-select --install`。安装完成后，运行以下命令。已通过 **Code → Download ZIP** 下载源码的用户，解压并进入项目目录后，从第三行开始即可。

```bash
git clone https://github.com/Znull-1220/CodexDeck.git
cd CodexDeck
bash Scripts/build.sh
open .build/CodexDeck.app
```

启动后，点击菜单栏的 **⇄ CD** 或悬浮球打开账号面板。

</details>

### Option 1 · Download the app

1. Download `CodexDeck-v1-arm64.zip` from [Releases](https://github.com/Znull-1220/CodexDeck/releases) and unzip it.
2. Drag `CodexDeck.app` to **Applications** in Finder, then double-click it to open.
3. If macOS says Apple cannot verify the app, dismiss the alert. Go to **System Settings → Privacy & Security**, find CodexDeck and click **Open Anyway**.

### Option 2 · Build from source

If you need Xcode Command Line Tools, run `xcode-select --install` in Terminal and wait for installation to finish. If you used **Code → Download ZIP**, unzip the source, open Terminal in the project folder and start at line 3.

```bash
git clone https://github.com/Znull-1220/CodexDeck.git
cd CodexDeck
bash Scripts/build.sh
open .build/CodexDeck.app
```

See [Build and verify](Docs/Build.md) for Swift requirements, SDK troubleshooting and tests.

### Open the account panel

1. Click **⇄ CD** in the menu bar or click the floating button.
2. If your account is missing, click **Add account** and sign in through your browser. Use **+** to add another account.
3. On the account card, choose **Desktop**, **CLI** or **Proxy** to switch just that client. Choose **Switch all** to use that account for every connected client.

Switching the desktop account restarts ChatGPT. Let any running tasks finish first. After switching the CLI account, run `codex` in a new terminal. Existing CLI sessions keep their current account.

## Connect a proxy

Open **… → Connections** to review detected clients, choose a Codex CLI executable or change the proxy mode.

### Built-in

1. Click **Start proxy** on the account you want to use.
2. Once the status shows **Online**, click the address to copy the Base URL. The default is `http://127.0.0.1:18317/v1`.
3. Click **Copy key** and enter the URL and API key in an OpenAI-compatible client on the same Mac.

Closing the panel leaves the proxy running. Click **Stop** or quit CodexDeck to stop it.

### External or off

Choose **External** to use an existing CLIProxyAPI service. Set its local port and credentials folder. The defaults are `8317` and `~/.cli-proxy-api`. Start and stop the service separately.

Choose **Off** to hide proxy controls and keep using account switching and usage tracking.

CodexDeck stores credentials and the local API key as plain text on your Mac. Keep these files private and connect only trusted clients.
