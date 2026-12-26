import Foundation

enum Language:String,CaseIterable {
    case english="en", chinese="zh-Hans", japanese="ja"
    static let preference="deckLanguage"
    static func saved(in defaults:UserDefaults = .standard) -> Language {
        defaults.string(forKey:preference).flatMap(Language.init(rawValue:)) ?? .english
    }
    var locale:Locale {
        switch self {
        case .english: return Locale(identifier:"en_US")
        case .chinese: return Locale(identifier:"zh_CN")
        case .japanese: return Locale(identifier:"ja_JP")
        }
    }
    var guide:String {self == .chinese ? "Guide" : "Guide-"+rawValue}
    var title:String {
        switch self {
        case .english: return "English"
        case .chinese: return "简体中文"
        case .japanese: return "日本語"
        }
    }
    func count(_ number:Int) -> String {
        if self == .japanese {return "アカウント数：\(number)"}
        if self == .chinese {return "已识别 \(number) 个账号"}
        return number == 1 ? "1 account" : "\(number) accounts"
    }
    func time(_ date:Date,format:String="HH:mm")->String {
        let f=DateFormatter();f.locale=locale;f.dateFormat=format;return f.string(from:date)
    }
    func updated(_ date:Date)->String {
        if self == .japanese {return "最終更新 "+time(date)}
        return self == .english ? "Updated "+time(date) : time(date)+" 更新"
    }
    func reset(_ dt:Date)->String {
        if dt<Date() {return text("等待额度更新")}
        let today=Calendar.current.isDateInToday(dt)
        if self == .english { return "Resets "+(today ? "today "+time(dt) : time(dt,format:"MMM d, HH:mm")) }
        if self == .japanese {
            return (today ? "今日 "+time(dt) : time(dt,format:"M/d HH:mm"))+" リセット"
        }
        return time(dt,format:today ? "今天 HH:mm" : "M 月 d 日 HH:mm")+" 重置"
    }
    func text(_ value:String)->String {
        if self == .chinese {return value}
        let httpPrefix="额度查询失败 HTTP "
        if value.hasPrefix(httpPrefix) {
            let message = self == .japanese ? "残量を取得できませんでした" : "Usage request failed"
            return message+" (HTTP "+value.dropFirst(httpPrefix.count)+")"
        }
        if self == .japanese, let translated=Self.japaneseTranslations[value] {return translated}
        return Self.translations[value] ?? value
    }
    static let translations:[String:String]=[
        "端口":"Port",
        "添加账号":"Add account",
        "悬浮按钮":"Floating button",
        "点按打开面板，拖动移位，右键可隐藏":"Click to open, drag to move, right-click to hide",
        "显示悬浮按钮":"Show floating button",
        "显示额度环":"Show quota rings",
        "外环":"Outer",
        "内环":"Inner",
        "未选择账号":"No active account",
        "隐藏悬浮按钮":"Hide floating button",
        "重置悬浮位置":"Reset floating position",
        "仅选择自己的 CLIProxyAPI 认证目录。代理客户端将能使用加入的账号。":"Use your own CLIProxyAPI credentials folder. Its clients can use any accounts you enable.",
        "代理已关闭":"Proxy disabled",
        "代理意外退出，请检查端口或重试。":"Proxy stopped unexpectedly. Check the port and try again.",
        "代理未能就绪，请检查端口。":"Proxy did not start. Check the port.",
        "代理模式":"Proxy mode",
        "代理认证目录":"Proxy credentials folder",
        "使用这个账号启动仅限本机的代理。":"Start a local-only proxy using this account.",
        "保存":"Save",
        "停止":"Stop",
        "全部切换":"Switch all",
        "关闭":"Off",
        "内置代理":"Built-in",
        "内置代理需要 macOS 15 或更新版本。":"The built-in proxy requires macOS 15 or later.",
        "切换已连接的客户端。代理运行时会停止轮询其他账号。":"Switch all connected clients. This stops rotation on an active proxy.",
        "勾选表示当前账号。可单独切换或全部切换。":"Checkmarks show which account each client uses.",
        "启动代理":"Start proxy",
        "启动器路径已被占用，未覆盖。":"The launcher path is in use. Existing files were kept.",
        "在线":"Online",
        "复制 PATH 命令":"Copy PATH",
        "复制失败。":"Could not copy to the clipboard.",
        "复制完整的 API 地址":"Copy the full API base URL",
        "复制密钥":"Copy key",
        "外部代理":"External",
        "密钥已重置。":"Key reset.",
        "已切换已连接的客户端。":"All connected clients switched.",
        "已切换已连接的客户端。请在新终端中启动 CLI。":"All connected clients switched. Start the CLI in a new terminal.",
        "已同步":"All in sync",
        "已复制。":"Copied",
        "已复制本地 API 密钥，60 秒后尝试清除剪贴板。":"Local key copied. The clipboard will clear in 60 seconds if unchanged.",
        "已更新桌面登录。":"Desktop login updated.",
        "已连接的客户端需要更新密钥。":"Update the key in your connected clients after resetting.",
        "无法创建代理密钥。":"Could not generate a proxy key.",
        "无法加载本地代理密钥，请重置密钥。":"Could not load the local API key. Reset the key in Connections.",
        "无法启动登录，请检查客户端或导入 JSON。":"Could not start sign-in. Check your client or import JSON.",
        "未检测到":"Not detected",
        "本地代理已停止。":"Local proxy stopped.",
        "本地代理未启动":"Local proxy off",
        "本机端口":"Local port",
        "本机端口已占用，请在连接设置中更换端口。":"Port in use. Choose a different port in Connections.",
        "正在启动本地代理…":"Starting local proxy…",
        "登录后在账号卡片上启动代理。服务仅供本机使用，退出应用时停止。":"Start the proxy from an account card after signing in. Only this Mac can connect. Quitting the app stops the proxy.",
        "端口范围为 1 至 65535。":"Enter a port between 1 and 65535.",
        "自动识别":"Auto-detect",
        "请先停止内置代理。":"Stop the built-in proxy first.",
        "请先在连接设置中启用所需的客户端。":"Enable a client in Connections first.",
        "请检查代理认证目录，或在连接设置中关闭代理。":"Check the credentials folder or disable the proxy in Connections.",
        "请选择可执行的 codex 文件，不能选择 CodexDeck 启动器。":"Choose a real codex executable. CodexDeck launchers cannot be selected.",
        "请选择已有的专用代理认证文件夹，检查所有者与目录权限。":"Select an existing proxy credentials folder that you own and can write to.",
        "连接设置":"Connections",
        "连接设置已保存。":"Connections saved.",
        "选择 codex 可执行文件":"Choose a codex executable",
        "选择文件":"Choose file",
        "选择文件夹":"Choose folder",
        "选择账号并启动代理，然后复制地址和密钥。":"Start a proxy on an account, then copy the URL and key.",
        "通过浏览器登录或导入自己的认证文件。":"Sign in with a browser or import your credentials.",
        "重置":"Reset",
        "重置本地 API 密钥":"Reset local API key",
        "重置本地 API 密钥？":"Reset the local API key?",
        "默认目录":"Default folder",
        "语言":"Language",
        "选择界面语言":"Choose language",
        "CodexDeck · 账号与额度":"CodexDeck · Accounts and usage",
        "刷新额度和登录状态":"Refresh usage and sign-in status",
        "设置与退出":"Settings and Quit",
        "隐藏邮箱":"Hide email addresses",
        "切换桌面时直接重开，不再确认":"Restart ChatGPT without asking when switching",
        "CLI 恢复使用默认登录":"Use the default login for the CLI",
        "打开本地配置目录":"Open settings folder",
        "使用说明":"User guide",
        "退出 CodexDeck":"Quit CodexDeck",
        "CLIProxyAPI 在线":"CLIProxyAPI online",
        "代理未连接":"Proxy offline",
        "多账号轮询":"Round robin",
        "开启全部轮询":"Rotate all accounts",
        "单账号":"Single account",
        "未连接":"Disconnected",
        "账号 · ":"Account · ",
        "三端一致":"All in sync",
        "三端切换":"Switch all",
        "将桌面端、CLI 和代理都切到这个账号。代理会停止轮询其他账号。":"Use this account for the desktop app, CLI, and proxy. Proxy rotation will stop.",
        "暂不可用":"Unavailable",
        "查询中":"Loading…",
        "未提供":"N/A",
        "5 小时剩余":"5h left",
        "本周剩余":"Weekly left",
        "等待额度更新":"Awaiting update",
        "重置时间未知":"Reset time unknown",
        "上次数据 · ":"Last reading · ",
        "桌面端":"Desktop",
        "轮询中":"Rotating",
        "代理":"Proxy",
        "单独切换桌面登录。需要重开 ChatGPT，CLI 保持原账号。":"Switch only the desktop account and restart ChatGPT. The CLI keeps its current account.",
        "切换新启动的 codex，运行中的命令保持不变。":"Use this account for new CLI sessions. Running commands are unaffected.",
        "只让 CLIProxyAPI 使用这个账号。":"Use only this account in CLIProxyAPI.",
        "添加第一个账号":"Add your first account",
        "添加第二个账号":"Add a second account",
        "登录一次或导入已有认证，然后分别选择三端。":"Sign in or import JSON, then pick where to use it.",
        "勾选表示当前登录。单独点选一端，或一键切换三端。":"Checks show active accounts. Switch one or all three.",
        "等待浏览器登录":"Waiting for browser sign-in",
        "取消登录":"Cancel sign-in",
        "导入 JSON":"Import JSON",
        "登录新账号":"Add account",
        "导入 Codex 或 CLIProxyAPI 认证":"Import Codex or CLIProxyAPI credentials",
        "仅选择你本人可信的 JSON。凭据将保存在本机，导入不会自动切号。":"Choose your own trusted JSON file. Credentials stay on this Mac. Importing keeps your current accounts active.",
        "导入":"Import",
        "取消":"Cancel",
        "已识别同一账号，保留较新的认证。":"This account already exists. The newer credentials have been kept.",
        "账号已添加，请选择要切换的端。":"Account added. Choose where to use it.",
        "登录未完成。请重试或导入 JSON。":"Sign-in did not finish. Try again or import JSON.",
        "请在浏览器中选择要添加的账号，登录完成后会自动返回。":"Choose an account in your browser. CodexDeck will reopen when you finish.",
        "无法启动官方 Codex 登录。":"Could not start the official Codex sign-in flow.",
        "已取消本次登录。":"Sign-in canceled.",
        "认证过期，请在续期后再试。":"Credentials expired. Try again after they refresh.",
        "代理文件异常，已取消切换。":"Could not read proxy credentials. Switch canceled.",
        "切换桌面账号并重开 ChatGPT？":"Switch desktop accounts and restart ChatGPT?",
        "正在进行的桌面任务可能中断。请先等任务完成。已运行的 CLI 会话不会被关闭。":"Wait for desktop tasks to finish before switching. Restarting may interrupt them. Running CLI sessions will stay open.",
        "切换并重开":"Switch and Restart",
        "客户端没有退出，已取消切换。":"ChatGPT did not quit. Switch canceled.",
        "正在更新认证…":"Updating credentials…",
        "正在等待桌面端正常退出…":"Waiting for ChatGPT to quit…",
        "客户端仍在运行，请退出后再切换。":"ChatGPT is still running. Quit it and try again.",
        "已切换 CLI。请在新终端中运行 codex。":"CLI account switched. Run codex in a new terminal.",
        "已移除 CLI 启动器。新终端将使用桌面登录。":"CLI launcher removed. New terminals will use the desktop login.",
        "已更新桌面登录。CLI 保留原账号。":"Desktop login updated. The CLI kept its previous account.",
        "代理已固定到所选账号，新请求生效。":"New proxy requests will use only this account.",
        "三端已选同一账号。请在新终端中启动 CLI。":"All three now use this account. Start the CLI in a new terminal.",
        "已启用全部账号，按代理的路由策略分配。":"All accounts enabled. The proxy will use its routing policy.",
        "请从应用程序中重新打开 ChatGPT。":"Open ChatGPT again from Applications.",
        "桌面端仍在运行，未切换任何账号。":"ChatGPT is still running. No accounts changed.",
        "操作失败，请检查文件访问权限与磁盘空间。":"Check file permissions and available disk space.",
        "无法读取文件，请检查权限。":"Cannot read the file. Check its permissions.",
        "需要普通的小型 JSON 文件。":"Choose a regular JSON file up to 1 MB.",
        "目录权限不安全或是符号链接，未进行更改。":"The directory is a symlink or has unsafe permissions. No changes made.",
        "无法安全写入文件。":"Could not write the file securely.",
        "无法更新文件。":"Could not update the file.",
        "需要完整的 Codex 登录 JSON，含 access_token、id_token 和 refresh_token。":"Choose a complete Codex JSON file containing access_token, id_token, and refresh_token.",
        "文件不是兼容的 ChatGPT 登录，或账号与工作区标识不匹配。":"The ChatGPT login is incompatible, or the account and workspace IDs do not match.",
        "同一文件出现两次更改，已停止。":"Two changes targeted the same file. Operation stopped.",
        "账号正在更新，请稍后再试。":"This account is being updated. Try again shortly.",
        "检测到其他程序同时修改了配置，请刷新后再试。":"Another app changed the configuration. Refresh and try again.",
        "外部程序同时更改了认证，部分文件未能回滚。请核对三端状态。":"Another app changed the credentials. Some files could not be restored. Check all three accounts.",
        "身份冲突":"Conflicting identities",
        "有代理认证无法识别，暂停更改代理。":"Some proxy credentials are unreadable. Proxy changes are paused.",
        "桌面登录无法识别，不会覆盖。":"Unrecognized desktop login. Existing credentials will be kept.",
        "有本地账号文件无法识别，请检查。":"Check your local account files. One or more could not be read.",
        "CLI 启动器或所选账号异常，请重新选择。":"Check the CLI launcher and select the account again.",
        "账号存储冲突。":"The stored account does not match.",
        "这份认证已过期，请通过官方登录重新授权。":"These credentials have expired. Sign in again through Codex.",
        "未找到本机 Codex CLI。":"Codex CLI was not found on this Mac.",
        "~/.local/bin/codex 已有其他程序，不会覆盖。":"Another program exists at ~/.local/bin/codex. It will be kept.",
        "CLI 账号不可用。":"The CLI account is unavailable.",
        "CLI 目录对应的账号已变，请恢复后再试。":"The CLI directory now points to a different account. Restore it and try again.",
        "桌面登录刚刚发生变化，已取消。":"The desktop login changed. Switch canceled.",
        "账号不可用或已过期，请重新登录。":"Account unavailable or expired. Sign in again.",
        "无法识别桌面登录，未覆盖原文件。":"Unrecognized desktop login. The original file is unchanged.",
        "请检查 ~/.cli-proxy-api 的目录及认证文件。":"Check the ~/.cli-proxy-api directory and its credentials.",
        "请先添加账号。":"Add an account first.",
        "所选账号中有过期认证，请先重新登录。":"One or more accounts have expired credentials. Sign in again first.",
        "官方客户端未能续期，请检查网络或重新登录。":"Codex could not renew the credentials. Check your connection or sign in again.",
        "当前套餐未返回额度":"No usage data for this plan",
        "未返回 5 小时或每周额度":"No 5-hour or weekly usage data",
        "认证已过期，请重新登录":"Credentials expired. Sign in again.",
        "连接失败，请检查网络":"Connection failed. Check your network.",
        "授权失效，请重新登录":"Authorization expired. Sign in again.",
        "查询频繁，请稍后再试":"Too many requests. Try again later."
    ]
}
