import Cocoa
import SwiftUI
import UniformTypeIdentifiers

func ask(_ lang:Language,_ title:String,_ detail:String,_ action:String)->Bool {
    let prompt=NSAlert()
    prompt.messageText=lang.text(title);prompt.informativeText=lang.text(detail)
    prompt.addButton(withTitle:lang.text(action))
    prompt.addButton(withTitle:lang.text("取消")).keyEquivalent="\u{1b}"
    NSApp.activate(ignoringOtherApps:true)
    return prompt.runModal() == .alertFirstButtonReturn
}
final class Controller:ObservableObject {
    @Published var engine:Engine
    @Published var connections=false
    let server=LocalProxy()
    var proxyTask:URLSessionDataTask?
    let defaults:UserDefaults
    var floatingChanged:((Bool)->Void)?
    var resetFloating:(()->Void)?
    @Published var floatingQuotaEnabled:Bool {
        didSet {defaults.set(floatingQuotaEnabled,forKey:"floatingQuota")}
    }
    @Published var floatingEnabled:Bool {
        didSet {
            defaults.set(floatingEnabled,forKey:"floatingButton")
            floatingChanged?(floatingEnabled)
        }
    }
    var languageChanged:((Language)->Void)?
    @Published var language:Language {
        didSet {
            defaults.set(language.rawValue,forKey:Language.preference)
            languageChanged?(language)
        }
    }
    @Published var state:Snapshot
    @Published var usages=[String:Usage]()
    @Published var errors=[String:String]()
    @Published var querying=Set<String>()
    @Published var note:String=""
    @Published var warning=false
    @Published var busy=false
    @Published var signing=false
    @Published var proxyLive=false
    @Published var autoRestart=UserDefaults.standard.bool(forKey:"restartOnSwitch") {
        didSet { UserDefaults.standard.set(autoRestart,forKey:"restartOnSwitch") }
    }
    @Published var privacy=UserDefaults.standard.bool(forKey:"privacy") {
        didSet { UserDefaults.standard.set(privacy,forKey:"privacy") }
    }
    var reopen:(()->Void)?
    var loginProcess:Process?
    var renewal=[String:Date]()
    var lastCheck=Date.distantPast
    var test=false
    init(engine:Engine=Engine(),defaults:UserDefaults = .standard) {
        self.floatingEnabled=defaults.object(forKey:"floatingButton") as? Bool ?? true
        self.floatingQuotaEnabled=defaults.object(forKey:"floatingQuota") as? Bool ?? true
        self.defaults=defaults;self.language=Language.saved(in:defaults)
        self.engine=engine;self.state=engine.snapshot()
    }
    func display(_ id:String)->String {
        if privacy {return language.text("账号 · ")+id.prefix(5).uppercased()}
        return language.text(state.name(id))
    }
    func tell(_ line:String,_ bad:Bool=false) {note=line;warning=bad}
    func local() {
        if !busy {
            do {try engine.reconcile()} catch {tell(msg(error),true)}
            state=engine.snapshot()
        }
    }
    func refresh(_ force:Bool=false) {
        if test {return}
        local()
        checkProxy()
        if !force && Date().timeIntervalSince(lastCheck)<240 {return}
        lastCheck=Date()
        for id in state.ids where !querying.contains(id) {
            guard let login=state.best(id) else {continue}
            if engine.found.login != nil && login.isExpired && engine.vault(id).exists && Date().timeIntervalSince(renewal[id] ?? Date.distantPast)>1800 {
                querying.insert(id);renewal[id]=Date()
                let e=engine
                DispatchQueue.global(qos:.utility).async { [weak self] in
                    try? Renew.run(e,id)
                    DispatchQueue.main.async { [weak self] in
                        self?.querying.remove(id);self?.refresh(true)
                    }
                }
                continue
            }
            querying.insert(id)
            Quota.shared.get(login) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self else {return}
                    self.querying.remove(id)
                    guard self.state.best(id)?.access==login.access else {self.refresh(true);return}
                    switch result {
                    case .success(let u): self.usages[id]=u;self.errors[id]=nil
                    case .failure(let e): self.errors[id]=msg(e)
                    }
                }
            }
        }
    }
    func importFile() {
        let panel=NSOpenPanel()
        panel.title=language.text("导入 Codex 或 CLIProxyAPI 认证")
        panel.message=language.text("仅选择你本人可信的 JSON。凭据将保存在本机，导入不会自动切号。")
        panel.prompt=language.text("导入")
        panel.allowedContentTypes=[.json];panel.allowsMultipleSelection=false;panel.showsHiddenFiles=true
        NSApp.activate(ignoringOtherApps:true)
        if panel.runModal() == .OK,let u=panel.url {
            do {try accept(safeRead(u))} catch {tell(msg(error),true)}
        }
        reopen?()
    }
    func accept(_ d:Data)throws {
        let id=try engine.store(d)
        tell(state.ids.contains(id) ? "已识别同一账号，保留较新的认证。" : "账号已添加，请选择要切换的端。")
        refresh(true)
    }
    func signIn() {
        guard !signing,!busy else {return}
        let dir=engine.base.child("login-"+UUID().uuidString)
        do {
            try privateDir(engine.base);try privateDir(dir)
            let p:Process
            if let cli=engine.found.login {
                p=Process();p.executableURL=cli
                p.arguments=["login","-c","cli_auth_credentials_store=\"file\""]
                p.currentDirectoryURL=dir
                p.environment=Renew.env(engine,dir)
                p.standardInput=FileHandle.nullDevice
                p.standardOutput=FileHandle.nullDevice;p.standardError=FileHandle.nullDevice
            } else {
                p=try LocalProxy.login(dir)
            }
            p.terminationHandler={ [weak self] proc in
                DispatchQueue.main.async {
                    defer {try? fm.removeItem(at:dir)}
                    guard let self,self.loginProcess===proc else {return}
                    self.signing=false;self.loginProcess=nil
                    do {
                        guard proc.terminationStatus==0 else {throw DeckError("登录未完成。请重试或导入 JSON。")}
                        try self.accept(safeRead(LocalProxy.loginFile(dir)))
                    } catch {self.tell(msg(error),true)}
                    self.reopen?()
                }
            }
            loginProcess=p;signing=true
            try p.run()
            tell("请在浏览器中选择要添加的账号，登录完成后会自动返回。")
            DispatchQueue.main.asyncAfter(deadline:.now()+360) { [weak self,weak p] in
                if let p,self?.loginProcess===p {self?.cancelLogin()}
            }
        } catch {signing=false;loginProcess=nil;try? fm.removeItem(at:dir);tell((error as? DeckError)?.message ?? "无法启动登录，请检查客户端或导入 JSON。",true)}
    }
    func cancelLogin() {
        if let p=loginProcess,p.isRunning {loginProcess=nil;p.terminate()}
        signing=false;tell("已取消本次登录。")
    }
    var desktopApp:NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier:Discovery.bundleID).first{!$0.isTerminated}
    }
    func switchTo(_ t:Target,_ id:String="") {
        guard !busy,!signing,!test else {return}
        let original=state.desktop
        let wantsDesktop=engine.hasDesktop && (t == .desktop || t == .all)
        let needsRestart=wantsDesktop && state.desktopNeeds(id)
        if t != .pool && t != .follow && state.best(id)?.isExpired != false {tell("认证过期，请在续期后再试。",true);return}
        if (t == .all || t == .proxy || t == .pool) && state.badProxy {tell("代理文件异常，已取消切换。",true);return}
        let app=needsRestart ? desktopApp : nil
        let path=app?.bundleURL
        if let app {
            if !autoRestart && !ask(language,"切换桌面账号并重开 ChatGPT？","正在进行的桌面任务可能中断。请先等任务完成。已运行的 CLI 会话不会被关闭。","切换并重开") {reopen?();return}
            if !app.terminate() {tell("客户端没有退出，已取消切换。",true);reopen?();return}
        }
        busy=true
        tell(app==nil ? "正在更新认证…" : "正在等待桌面端正常退出…")
        let finish={ [self] in
            do {
                if needsRestart && desktopApp != nil {throw DeckError("客户端仍在运行，请退出后再切换。")}
                try engine.change(t,id,expectedDesktop:original)
                switch t {
                case .cli: tell("已切换 CLI。请在新终端中运行 codex。")
                case .follow: tell("已移除 CLI 启动器。新终端将使用桌面登录。")
                case .desktop: tell("已更新桌面登录。")
                case .proxy: tell("代理已固定到所选账号，新请求生效。")
                case .all: tell(engine.hasCLI ? "已切换已连接的客户端。请在新终端中启动 CLI。" : "已切换已连接的客户端。")
                case .pool: tell("已启用全部账号，按代理的路由策略分配。")
                }
            } catch {tell(msg(error),true)}
            busy=false;refresh()
            if let path,desktopApp==nil {
                NSWorkspace.shared.openApplication(at:path,configuration:NSWorkspace.OpenConfiguration()) { [weak self] _,error in
                    if error != nil {DispatchQueue.main.async {self?.tell("请从应用程序中重新打开 ChatGPT。",true)}}
                }
            }
            if path != nil {reopen?()}
        }
        if let app {
            let deadline=Date().addingTimeInterval(35)
            Timer.scheduledTimer(withTimeInterval:0.35,repeats:true) { [weak self] timer in
                if app.isTerminated {timer.invalidate();finish()}
                else if Date()>deadline {timer.invalidate();self?.busy=false;self?.tell("桌面端仍在运行，未切换任何账号。",true);self?.reopen?()}
            }
        } else {finish()}
    }
}
