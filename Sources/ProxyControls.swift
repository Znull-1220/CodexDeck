import AppKit
import SwiftUI

extension Controller {
    var builtIn:Bool {engine.config.mode == .builtIn}
    var localRunning:Bool {engine.serving && server.running}
    func saveConnections(_ config:Preferences)throws {
        guard !server.running else {throw DeckError("请先停止内置代理。")}
        try config.validate(engine.home)
        let new=Engine(engine.home,config:config)
        try new.updateLauncher()
        try config.save(defaults)
        proxyTask?.cancel();proxyTask=nil;proxyLive=false
        engine=new
        connections=false
        tell("连接设置已保存。")
        refresh(true)
    }
    func checkProxy() {
        let current=engine
        guard current.hasProxy else {proxyLive=false;return}
        if proxyTask != nil {return}
        let url=URL(string:"http://127.0.0.1:\(current.config.port)/")!
        var request=URLRequest(url:url,timeoutInterval:2)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let task=URLSession.shared.dataTask(with:request) { [weak self] _,response,_ in
            DispatchQueue.main.async {
                guard let self,self.engine===current else {return}
                self.proxyTask=nil
                self.proxyLive=current.hasProxy && (response as? HTTPURLResponse)?.statusCode==200
            }
        }
        proxyTask=task;task.resume()
    }
    func startProxy(_ id:String) {
        guard !busy,!signing,!test,!server.running else {return}
        do {
            server.onExit={ [weak self] in
                self?.proxyLive=false;self?.local();self?.tell("代理意外退出，请检查端口或重试。",true)
            }
            try server.start(engine,id:id)
            proxyLive=false;local();tell("正在启动本地代理…")
            let p=server.child
            for delay in [0.5,1.6,3.5,7.0] {
                DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self,weak p] in
                    guard let self,let p,self.server.child===p,p.isRunning else {return}
                    if !self.proxyLive {self.checkProxy()}
                    if delay>=1.6 && self.proxyLive && self.note=="正在启动本地代理…" {self.tell("")}
                    if delay>=7 && !self.proxyLive {self.stopProxy();self.tell("代理未能就绪，请检查端口。",true)}
                }
            }
        } catch {tell(msg(error),true)}
    }
    func stopProxy() {
        proxyTask?.cancel();proxyTask=nil
        server.stop(engine);proxyLive=false
        local();tell("本地代理已停止。")
    }
    func copyText(_ value:String,secret:Bool=false) {
        guard !value.isEmpty else {return}
        let pb=NSPasteboard.general
        pb.clearContents()
        if secret {
            pb.setData(Data(),forType:NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
            pb.setData(Data(),forType:NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        }
        guard pb.setString(value,forType:.string) else {tell("复制失败。",true);return}
        let change=pb.changeCount
        if secret {
            DispatchQueue.main.asyncAfter(deadline:.now()+60) {
                if pb.changeCount==change {pb.clearContents()}
            }
        }
        tell(secret ? "已复制本地 API 密钥，60 秒后尝试清除剪贴板。" : "已复制。")
    }
}

struct ProxyBar:View {
    @ObservedObject var model:Controller
    var lang:Language {model.language}
    var body:some View {
        let e=model.engine
        VStack(alignment:.leading,spacing:5) {
            HStack(spacing:5) {
                Circle().fill(e.hasProxy ? (model.proxyLive ? green : Color.orange) : Color.secondary).frame(width:7,height:7)
                if e.hasProxy {
                    Text(lang.text(model.builtIn ? "内置代理" : "外部代理")).fontWeight(.semibold)
                    Text(lang.text(model.proxyLive ? "在线" : "未连接")+" · \(e.config.port)").foregroundStyle(.secondary)
                    Spacer()
                    if model.state.active.count>1 {Text(lang.text("多账号轮询")).foregroundStyle(green)}
                    else if model.state.ids.count>1 {
                        Button(lang.text("开启全部轮询")){model.switchTo(.pool)}.buttonStyle(.link)
                    }
                } else {
                    Text(lang.text(model.builtIn ? "本地代理未启动" : "代理已关闭")).foregroundStyle(.secondary)
                    Spacer()
                    Button(lang.text("连接设置")) {model.connections=true}.buttonStyle(.link)
                }
            }.font(.system(size:11))
            if model.localRunning {
                HStack(spacing:4) {
                    Button {model.copyText(model.server.endpoint)} label:{
                        Label(model.server.endpoint.replacingOccurrences(of:"http://",with:""),systemImage:"doc.on.doc").font(.system(size:10.5,design:.monospaced))
                    }.fixedSize().help(lang.text("复制完整的 API 地址"))
                    Button {model.copyText(model.server.key,secret:true)} label:{Label(lang.text("复制密钥"),systemImage:"key")}
                    .disabled(!model.proxyLive)
                    Spacer(minLength:0)
                    Button(lang.text("停止")){model.stopProxy()}.foregroundStyle(.red)
                }.buttonStyle(Chip(tint:ocean)).lineLimit(1)
            }
        }.padding(.horizontal,3).disabled(model.busy || model.signing)
    }
}

struct Connections:View {
    @ObservedObject var model:Controller
    @State var draft:Preferences
    @State var port:String
    @State var error=""
    @State var copied=false
    var lang:Language {model.language}
    init(_ model:Controller) {
        self.model=model
        _draft=State(initialValue:model.engine.config)
        _port=State(initialValue:String(model.engine.config.port))
    }
    func path(_ url:URL?)->String {
        guard let path=url?.path else {return lang.text("未检测到")}
        return (path as NSString).abbreviatingWithTildeInPath
    }
    func choose(_ directory:Bool) {
        let panel=NSOpenPanel()
        panel.canChooseFiles = !directory;panel.canChooseDirectories=directory;panel.showsHiddenFiles=true
        panel.title=lang.text(directory ? "代理认证目录" : "选择 codex 可执行文件")
        panel.allowsMultipleSelection=false
        if panel.runModal() == .OK,let url=panel.url {
            if directory {draft.proxyPath=url.path} else {draft.cliPath=url.path}
        }
        model.reopen?()
    }
    func row(_ label:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:4) {
            Text(label).font(.system(size:12,weight:.semibold))
            Text(value).foregroundStyle(.secondary).font(.system(size:11,design:.monospaced)).lineLimit(2).truncationMode(.middle).help(value)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var body:some View {
        let e=model.engine
        let detected=Discovery.find(e.home,Preferences())
        VStack(alignment:.leading,spacing:9){
            HStack{
                Button {model.connections=false} label:{Image(systemName:"chevron.left")}.buttonStyle(Chip())
                Text(lang.text("连接设置")).font(.headline)
                Spacer()
                Button(lang.text("保存")) {
                    do {
                        if draft.mode != .off {
                            guard let n=Int(port),(1...65535).contains(n) else {throw DeckError("端口范围为 1 至 65535。")}
                            if draft.mode == .external {draft.externalPort=n} else {draft.localPort=n}
                        }
                        try model.saveConnections(draft)
                    } catch {self.error=msg(error)}
                }.buttonStyle(Chip(tint:ocean,solid:true)).disabled(model.localRunning)
            }
            row(lang.text("桌面端"),path(detected.app))
            row("Codex CLI",draft.cliPath.isEmpty ? path(detected.standalone) : draft.cliPath)
            HStack{
                Button(lang.text("选择文件")){choose(false)}
                Button(lang.text("自动识别")){draft.cliPath=""}
                if e.isolatedCLI && e.hasCLI {
                    Spacer()
                    Button(lang.text(copied ? "已复制。" : "复制 PATH 命令")){model.copyText(e.launcherHint);copied=true}
                }
            }.buttonStyle(Chip(tint:ocean))
            Divider()
            Text(lang.text("代理模式")).font(.system(size:12,weight:.semibold))
            Picker("",selection:$draft.mode) {
                Text(lang.text("内置代理")).tag(ProxyMode.builtIn)
                Text(lang.text("外部代理")).tag(ProxyMode.external)
                Text(lang.text("关闭")).tag(ProxyMode.off)
            }.pickerStyle(.segmented).labelsHidden().disabled(model.localRunning)
             .onChange(of:draft.mode) { _,_ in port=String(draft.port);error="" }
            if draft.mode != .off {
                HStack {
                    Text(lang.text("本机端口")).font(.callout)
                    Spacer()
                    Text("127.0.0.1").foregroundStyle(.secondary)
                    TextField(lang.text("端口"),text:$port).frame(width:72).disabled(model.localRunning)
                }
                if draft.mode == .external {
                    row(lang.text("代理认证目录"),path(draft.directory(e.home)))
                    HStack {
                        Button(lang.text("选择文件夹")) {choose(true)}
                        Button(lang.text("默认目录")) {draft.proxyPath=""}
                    }.buttonStyle(Chip(tint:ocean))
                    Text(lang.text("仅选择自己的 CLIProxyAPI 认证目录。代理客户端将能使用加入的账号。")).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(lang.text("登录后在账号卡片上启动代理。服务仅供本机使用，退出应用时停止。")).font(.caption).foregroundStyle(.secondary)
                    if !model.localRunning && e.base.child("LocalProxy/api-key").exists {
                        Button(lang.text("重置本地 API 密钥")) {
                            if ask(lang,"重置本地 API 密钥？","已连接的客户端需要更新密钥。","重置") {
                                do {try model.server.reset(e);error="密钥已重置。"} catch {self.error=msg(error)}
                            }
                            model.reopen?()
                        }.buttonStyle(.link)
                    }
                }
            }
            if model.localRunning {
                Button(lang.text("请先停止内置代理。")){model.stopProxy()}.buttonStyle(.link)
            }
            if !error.isEmpty {Text(lang.text(error)).foregroundStyle(.orange).font(.callout)}
        }.padding(13).frame(width:328).background(Color(nsColor:.windowBackgroundColor)).fixedSize(horizontal:false,vertical:true)
    }
}
