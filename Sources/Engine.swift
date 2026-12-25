import Foundation
import CryptoKit
import Darwin

typealias Dict = [String:Any]
let fm = FileManager.default
struct DeckError: LocalizedError {
    let message: String
    init(_ s:String) { message=s }
    var errorDescription: String? { message }
}
func msg(_ error: Error) -> String {
    (error as? DeckError)?.message ?? "操作失败，请检查文件访问权限与磁盘空间。"
}
extension URL {
    func child(_ name:String) -> URL { appendingPathComponent(name) }
    var exists: Bool { fm.fileExists(atPath:path) }
}
func encoded(_ obj:Any) throws -> Data { try JSONSerialization.data(withJSONObject:obj,options:[.sortedKeys,.withoutEscapingSlashes]) }
func object(_ data:Data) -> Dict { (try? JSONSerialization.jsonObject(with:data) as? Dict) ?? [:] }
func safeRead(_ url:URL, max:Int=1048576) throws -> Data {
    let fd = open(url.path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK)
    guard fd >= 0 else { throw DeckError("无法读取文件，请检查权限。") }
    let f=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
    var st=stat()
    guard fstat(fd,&st)==0, st.st_mode & S_IFMT == S_IFREG, st.st_size<=max else { try? f.close(); throw DeckError("需要普通的小型 JSON 文件。") }
    let d=try f.readToEnd() ?? Data()
    try f.close()
    return d
}
func privateDir(_ u:URL) throws {
    if !u.exists { try fm.createDirectory(at:u,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700]) }
    var st=stat()
    guard lstat(u.path,&st)==0, st.st_mode & S_IFMT == S_IFDIR, st.st_uid==getuid(), st.st_mode & 0o022==0 else { throw DeckError("目录权限不安全或是符号链接，未进行更改。") }
}
func atomic(_ data:Data, _ url:URL, mode:mode_t=0o600) throws {
    let parent=url.deletingLastPathComponent()
    try privateDir(parent)
    let tmp=parent.child(".deck-"+UUID().uuidString)
    let fd=open(tmp.path,O_CREAT|O_EXCL|O_WRONLY|O_CLOEXEC|O_NOFOLLOW,mode)
    guard fd>=0 else { throw DeckError("无法安全写入文件。") }
    defer { unlink(tmp.path) }
    let f=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
    try f.write(contentsOf:data)
    try f.synchronize()
    try f.close()
    guard rename(tmp.path,url.path)==0 else { throw DeckError("无法更新文件。") }
}
func stamp(_ str:String?) -> Double {
    guard let str else { return 0 }
    let f=ISO8601DateFormatter()
    if let d=f.date(from:str) {return d.timeIntervalSince1970}
    f.formatOptions.insert(.withFractionalSeconds)
    return f.date(from:str)?.timeIntervalSince1970 ?? 0
}
func iso(_ ts:Double) -> String { ISO8601DateFormatter().string(from:Date(timeIntervalSince1970:ts)) }
func digest(_ str:String) -> String {
    SHA256.hash(data:Data(str.utf8)).prefix(12).map{String(format:"%02x",$0)}.joined()
}
func claims(_ token:String) -> Dict {
    let parts=token.split(separator:".",omittingEmptySubsequences:false)
    guard parts.count==3 else{return [:]}
    var b=parts[1].replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/")
    b+=String(repeating:"=",count:(4-b.count%4)%4)
    return object(Data(base64Encoded:b) ?? Data())
}
func nonempty(_ value:Any?) -> String? {
    guard let v=value as? String,!v.isEmpty,v.rangeOfCharacter(from:.controlCharacters)==nil else {return nil}
    return v
}
struct Login {
    let id, account, email, plan, session, access, refresh, idToken:String
    let issued, expires, refreshed:Double
    let raw:Dict
    init(_ data:Data) throws {
        let d=object(data), t=(d["tokens"] as? Dict) ?? d
        guard let access=nonempty(t["access_token"]),let rt=nonempty(t["refresh_token"]),let it=nonempty(t["id_token"]) else {
            throw DeckError("需要完整的 Codex 登录 JSON，含 access_token、id_token 和 refresh_token。")
        }
        let a=claims(access),i=claims(it),key="https://api.openai.com/auth"
        guard a["iss"] as? String=="https://auth.openai.com",i["iss"] as? String=="https://auth.openai.com",
              let ac=a[key] as? Dict, let ic=i[key] as? Dict,
              let aid=nonempty(ac["chatgpt_account_id"]),aid==ic["chatgpt_account_id"] as? String,
              (t["account_id"]==nil || aid==t["account_id"] as? String),
              let uid=nonempty(ac["chatgpt_user_id"] ?? ac["user_id"]),uid==nonempty(ic["chatgpt_user_id"] ?? ic["user_id"]),
              let mail=nonempty(i["email"] ?? d["email"]),let exp=a["exp"] as? Double,
              let issued=a["iat"] as? Double else { throw DeckError("文件不是兼容的 ChatGPT 登录，或账号与工作区标识不匹配。") }
        self.raw=d;self.account=aid;self.email=mail;self.access=access;self.refresh=rt;self.idToken=it
        self.issued=issued;self.expires=exp
        self.refreshed=max(issued,stamp(d["last_refresh"] as? String))
        self.id=digest(uid+"|"+aid)
        self.session=digest(uid+"|"+aid+"|"+(nonempty(a["session_id"]) ?? rt))
        self.plan=(nonempty(ac["chatgpt_plan_type"]) ?? "ChatGPT").capitalized
    }
    var isExpired:Bool {expires<=Date().timeIntervalSince1970}
    func native() throws -> Data {
        try encoded(["auth_mode":"chatgpt","OPENAI_API_KEY":NSNull(),"last_refresh":iso(refreshed),
                     "tokens":["access_token":access,"account_id":account,"refresh_token":refresh,"id_token":idToken]] as Dict)
    }
    func proxy(disabled:Bool,base:Dict=[:]) throws -> Data {
        var d=base
        for (k,v) in ["type":"codex","email":email,"account_id":account,"access_token":access,"id_token":idToken,
                      "refresh_token":refresh,"last_refresh":iso(refreshed),"expired":iso(expires),"plan_type":plan.lowercased()] {d[k]=v}
        d["disabled"]=disabled
        return try encoded(d)
    }
}
enum Origin {case desktop,cli,vault,proxy}
struct Record {
    let url:URL, origin:Origin, data:Data, login:Login
    var enabled:Bool { (login.raw["disabled"] as? Bool) != true }
}
struct Snapshot {
    var records=[Record]()
    var issues=[String]()
    var badProxy=false
    var desktop:String? { records.first{$0.origin == .desktop}?.login.id }
    var pin:String?
    var cli:String? { pin ?? desktop }
    var proxies:[Record] { records.filter{$0.origin == .proxy} }
    var active:Set<String> { Set(proxies.filter{$0.enabled}.map{$0.login.id}) }
    var ids:[String] { Set(records.map{$0.login.id}).sorted { a,b in
        let x=best(a)?.email ?? "",y=best(b)?.email ?? ""
        return x==y ? a<b : x<y
    } }
    func best(_ id:String) -> Login? {
        records.filter{$0.login.id==id}.map{$0.login}.max { ($0.issued,$0.refreshed) < ($1.issued,$1.refreshed) }
    }
    func desktopNeeds(_ id:String) -> Bool {
        guard let current=records.first(where:{$0.origin == .desktop})?.login,current.id==id else {return true}
        if current.isExpired {return true}
        return records.contains{$0.origin == .vault && $0.login.id==id && $0.login.issued>current.issued && $0.login.session != current.session}
    }
    func name(_ id:String?) -> String {
        guard let id,let l=best(id) else {return "未连接"}
        return ids.filter{best($0)?.email==l.email}.count>1 ? l.email+" · "+id.prefix(4) : l.email
    }
}
struct Edit {
    let path:URL, before:Data?, after:Data?, mode:mode_t
}
final class Batch {
    var edits=[Edit]()
    func set(_ url:URL,_ before:Data?,_ after:Data?,_ mode:mode_t=0o600) throws {
        if before==after {return}
        if edits.contains(where:{$0.path==url}) {throw DeckError("同一文件出现两次更改，已停止。")}
        edits.append(Edit(path:url,before:before,after:after,mode:mode))
    }
    func commit() throws {
        var locks=[Int32](), done=[Edit]()
        defer { for fd in locks { _=close(fd) } }
        for e in edits.sorted(by:{$0.path.path<$1.path.path}) where e.path.pathExtension=="json" {
            try privateDir(e.path.deletingLastPathComponent())
            let fd=open(e.path.path+".lock",O_RDWR|O_CREAT|O_NOFOLLOW|O_CLOEXEC,0o600)
            if fd>=0 {locks.append(fd)}
            guard fd>=0,flock(fd,LOCK_EX|LOCK_NB)==0 else { throw DeckError("账号正在更新，请稍后再试。") }
        }
        do {
            for e in edits {
                let current:Data?=e.path.exists ? try safeRead(e.path) : nil
                guard current==e.before else { throw DeckError("检测到其他程序同时修改了配置，请刷新后再试。") }
                if let d=e.after {try atomic(d,e.path,mode:e.mode)} else {try fm.removeItem(at:e.path)}
                done.append(e)
            }
        } catch {
            var failed=false
            for e in done.reversed() {
                do {
                    let current:Data?=e.path.exists ? try safeRead(e.path) : nil
                    guard current==e.after else {failed=true;continue}
                    if let d=e.before { try atomic(d,e.path,mode:e.mode) } else {try fm.removeItem(at:e.path)}
                } catch {failed=true}
            }
            if failed {throw DeckError("外部程序同时更改了认证，部分文件未能回滚。请核对三端状态。")}
            throw error
        }
    }
}
enum Target {case all,desktop,cli,proxy,pool,follow}
final class Engine {
    let home,base,desktop,proxyDir,wrapper:URL
    let config:Preferences
    let found:Discovery
    var hasCLI:Bool {found.standalone != nil}
    var hasDesktop:Bool {found.app != nil}
    var serving=false
    var hasProxy:Bool {config.mode == .external || (config.mode == .builtIn && serving)}
    var count:Int {[hasDesktop,hasCLI,hasProxy].filter{$0}.count}
    var isolatedCLI:Bool {hasDesktop || pointer.exists}
    var launcherHint:String {
        wrapper.deletingLastPathComponent().path==home.child(".local/bin").path
          ? "export PATH=\"$HOME/.local/bin:$PATH\""
          : "export PATH=\"$HOME/Library/Application Support/CodexDeck/bin:$PATH\""
    }
    init(_ h:URL=fm.homeDirectoryForCurrentUser,config:Preferences = .load(),discovery:Discovery?=nil) {
        home=h;base=h.child("Library/Application Support/CodexDeck")
        self.config=config
        found=discovery ?? Discovery.find(h,config)
        desktop=h.child(".codex/auth.json");proxyDir=config.directory(h)
        let standard=h.child(".local/bin/codex"),alternative=base.child("bin/codex")
        let occupied=standard.exists || (try? fm.destinationOfSymbolicLink(atPath:standard.path)) != nil
        wrapper=alternative.exists || (occupied && !Self.managed(standard)) ? alternative : standard
    }
    var pointer:URL {base.child("selected-cli")}
    func cliHome(_ id:String)->URL {base.child("cli/"+id)}
    func vault(_ id:String)->URL {base.child("accounts/"+id+"/auth.json")}
    static var legacy:Data {Data("""
    #!/bin/bash
    # CodexDeck managed CLI selector v1
    set -u
    base="$HOME/Library/Application Support/CodexDeck"
    if [[ -z "${CODEX_HOME:-}" && -f "$base/selected-cli" && "${1:-}" != "app" ]]; then
      IFS= read -r login < "$base/selected-cli" || exit 1
      if [[ ! "$login" =~ ^[0-9a-f]{24}$ || ! -f "$base/cli/$login/auth.json" ]]; then
        echo 'CodexDeck: selected CLI login is unavailable. Check the menu bar.' >&2
        exit 1
      fi
      export CODEX_HOME="$base/cli/$login"
    fi
    exec "$HOME/.local/node/bin/codex" "$@"

    """.utf8)}
    static var launcher:Data {
        let str=String(decoding:legacy,as:UTF8.self)
            .replacingOccurrences(of:"CLI selector v1",with:"CLI selector v2")
            .replacingOccurrences(of:"exec \"$HOME/.local/node/bin/codex\" \"$@\"",with:"""
            IFS= read -r program < "$base/cli-executable" || exit 1
            if [[ "$program" != /* || ! -x "$program" || "$program" -ef "$0" ]]; then
              echo 'CodexDeck: use Connections to locate the Codex executable.' >&2
              exit 1
            fi
            export PATH="${program%/*}:$PATH"
            exec "$program" "$@"
            """)
        return Data(str.utf8)
    }
    static func managed(_ path:URL) -> Bool {
        guard let d=try? safeRead(path,max:16384) else {return false}
        return d==legacy || d==launcher
    }
    var cliPathFile:URL {base.child("cli-executable")}
    func launcherBytes() throws -> Data {
        guard let real=found.standalone,Discovery.validCLI(real,home:home),
              real.path.rangeOfCharacter(from:.newlines)==nil,
              real.resolvingSymlinksInPath().path != wrapper.resolvingSymlinksInPath().path else {
            throw DeckError("未找到本机 Codex CLI。")
        }
        return Data((real.path+"\n").utf8)
    }
    func prepareLauncher(_ batch:Batch)throws {
        let old=wrapper.exists ? try safeRead(wrapper,max:16384) : nil
        guard old==nil || old==Self.legacy || old==Self.launcher else {throw DeckError("启动器路径已被占用，未覆盖。")}
        guard (try? fm.destinationOfSymbolicLink(atPath:wrapper.path))==nil else {throw DeckError("启动器路径已被占用，未覆盖。")}
        let path=try launcherBytes()
        try batch.set(cliPathFile,cliPathFile.exists ? try safeRead(cliPathFile) : nil,path)
        try batch.set(wrapper,old,Self.launcher,0o700)
    }
    func updateLauncher()throws {
        if pointer.exists && Self.managed(wrapper) && hasCLI {
            let b=Batch();try prepareLauncher(b);try b.commit()
        }
    }
    func valid(_ s:String)->Bool {s.count==24 && s.allSatisfy{"0123456789abcdef".contains($0)}}
    func snapshot()->Snapshot {
        var s=Snapshot()
        func add(_ p:URL,_ o:Origin,_ want:String?=nil) {
            guard p.exists else {return}
            do {
                let d=try safeRead(p)
                if o == .proxy {
                    if let kind=object(d)["type"] as? String,kind != "codex" {return}
                    if object(d)["type"]==nil && !p.lastPathComponent.hasPrefix("codex-"){return}
                }
                let l=try Login(d)
                if let want,want != l.id {throw DeckError("身份冲突")}
                s.records.append(Record(url:p,origin:o,data:d,login:l))
            } catch {
                if o == .proxy {s.badProxy=true}
                s.issues.append(o == .proxy ? "有代理认证无法识别，暂停更改代理。" : o == .desktop ? "桌面登录无法识别，不会覆盖。" : "有本地账号文件无法识别，请检查。")
            }
        }
        add(desktop,.desktop)
        if hasProxy {
            if (config.mode == .builtIn || Preferences.validDirectory(proxyDir,home:home)),let files=try? fm.contentsOfDirectory(at:proxyDir,includingPropertiesForKeys:nil,options:[.skipsHiddenFiles]) {
                for p in files where p.pathExtension=="json" {add(p,.proxy)}
            } else {
                s.badProxy=true
                s.issues.append("请检查代理认证目录，或在连接设置中关闭代理。")
            }
        }
        for dir in ["accounts","cli"] {
            for id in (try? fm.contentsOfDirectory(atPath:base.child(dir).path)) ?? [] where valid(id) {
                add(base.child(dir+"/"+id+"/auth.json"),dir=="cli" ? .cli : .vault,id)
            }
        }
        if pointer.exists {
            if let data=try? safeRead(pointer),let id=String(data:data,encoding:.utf8)?.trimmingCharacters(in:.whitespacesAndNewlines),valid(id), Self.managed(wrapper),s.records.contains(where:{$0.origin == .cli && $0.login.id==id}) {
                s.pin=id
            } else {s.issues.append("CLI 启动器或所选账号异常，请重新选择。")}
        }
        return s
    }
    func save(_ l:Login, _ b:Batch) throws {
        let u=vault(l.id), old=u.exists ? try safeRead(u) : nil
        if let old {
            let previous=try Login(old)
            guard previous.id==l.id else {throw DeckError("账号存储冲突。")}
            if previous.issued>l.issued || previous.access==l.access && previous.refresh==l.refresh {return}
        }
        try b.set(u,old,try l.native())
    }
    func store(_ data:Data)throws -> String {
        let l=try Login(data)
        guard !l.isExpired else {throw DeckError("这份认证已过期，请通过官方登录重新授权。")}
        let b=Batch();try save(l,b);try b.commit()
        return l.id
    }
    func setCLI(_ id:String, _ s:Snapshot, _ b:Batch)throws {
        try prepareLauncher(b)
        guard let login=s.best(id) else {throw DeckError("CLI 账号不可用。")}
        let dir=cliHome(id)
        try privateDir(dir)
        let auth=dir.child("auth.json")
        let cur=auth.exists ? try safeRead(auth) : nil
        if let cur {
            let previous=try Login(cur)
            guard previous.id==id else {throw DeckError("CLI 目录对应的账号已变，请恢复后再试。")}
            if previous.isExpired || login.issued>previous.issued && (login.session==previous.session || s.records.contains(where:{$0.origin == .vault && $0.login.access==login.access})) {
                try b.set(auth,cur,try login.native())
            }
        } else {try b.set(auth,nil,try login.native())}
        for file in ["config.toml","AGENTS.md","rules","skills","plugins","vendor_imports","hooks.json"] {
            let source=home.child(".codex/"+file), dest=dir.child(file)
            if source.exists && !dest.exists && (try? fm.destinationOfSymbolicLink(atPath:dest.path))==nil {
                try fm.createSymbolicLink(at:dest,withDestinationURL:source)
            }
        }
        try b.set(pointer,pointer.exists ? try safeRead(pointer) : nil,Data((id+"\n").utf8))
    }
    func change(_ target:Target,_ id:String="", expectedDesktop:String?=nil)throws {
        let s=snapshot(),b=Batch()
        if target == .follow {
            if pointer.exists {try b.set(pointer,try safeRead(pointer),nil)}
            if wrapper.exists && Self.managed(wrapper) { try b.set(wrapper,try safeRead(wrapper),nil,0o700) }
            if cliPathFile.exists {try b.set(cliPathFile,try safeRead(cliPathFile),nil)}
            try b.commit();return
        }
        guard count>0 && !(target == .desktop && !hasDesktop) && !(target == .cli && !hasCLI) && !((target == .pool || target == .proxy) && !hasProxy) else {throw DeckError("请先在连接设置中启用所需的客户端。")}
        let desktopChange=(hasDesktop && (target == .all || target == .desktop)) ||
                          (!isolatedCLI && hasCLI && (target == .cli || target == .all))
        if let expectedDesktop,desktopChange && s.desktop != expectedDesktop {throw DeckError("桌面登录刚刚发生变化，已取消。")}
        if target != .pool {
            guard let chosen=s.best(id),!chosen.isExpired else {throw DeckError("账号不可用或已过期，请重新登录。")}
            try save(chosen,b)
            if desktopChange && s.desktopNeeds(id) {
                let old=s.records.first{$0.origin == .desktop}
                if old==nil && desktop.exists {throw DeckError("无法识别桌面登录，未覆盖原文件。")}
                if let old,old.login.id != id {
                    try save(old.login,b)
                    if target == .desktop && hasCLI && s.pin==nil {try setCLI(old.login.id,s,b)}
                }
                try b.set(desktop,old?.data,try chosen.native())
            }
            if hasCLI && isolatedCLI && (target == .cli || target == .all) { try setCLI(id,s,b) }
        }
        if hasProxy && (target == .all || target == .proxy || target == .pool) {
            guard !s.badProxy,proxyDir.exists,(try? fm.contentsOfDirectory(atPath:proxyDir.path)) != nil else {throw DeckError("请检查代理认证目录，或在连接设置中关闭代理。")}
            let selected=target == .pool ? Set(s.ids) : Set([id])
            guard !selected.isEmpty else {throw DeckError("请先添加账号。")}
            for key in selected {
                guard let login=s.best(key),!login.isExpired else { throw DeckError("所选账号中有过期认证，请先重新登录。") }
                let known=s.proxies.filter{$0.login.id==key}
                if known.isEmpty {
                    let u=proxyDir.child("codex-deck-"+key+".json")
                    try b.set(u,nil,try login.proxy(disabled:false))
                } else {
                    for p in known {
                        if p.login.isExpired || (p.login.session==login.session && p.login.issued<login.issued) {
                            try b.set(p.url,p.data,try login.proxy(disabled:false,base:p.login.raw))
                        } else if !p.enabled {
                            var d=p.login.raw;d["disabled"]=false;try b.set(p.url,p.data,try encoded(d))
                        }
                    }
                }
            }
            for p in s.proxies where !selected.contains(p.login.id) && p.enabled {
                var d=p.login.raw;d["disabled"]=true;try b.set(p.url,p.data,try encoded(d))
            }
        }
        try b.commit()
    }
    // Only propagate a newer rotation of the same OAuth session. Never merge independent sign-ins.
    func reconcile() throws {
        if !base.child("accounts").exists && !pointer.exists {return}
        let s=snapshot(),b=Batch()
        let managed=Set(s.records.filter{$0.origin == .vault || $0.origin == .cli}.map{$0.login.id})
        for r in s.records where managed.contains(r.login.id) {
            guard let fresh=s.records.map({$0.login}).filter({$0.session==r.login.session}).max(by:{$0.issued<$1.issued}),
                  fresh.issued>r.login.issued,!fresh.isExpired else {continue}
            let data=try r.origin == .proxy ? fresh.proxy(disabled:!r.enabled,base:r.login.raw) : fresh.native()
            try b.set(r.url,r.data,data)
        }
        try b.commit()
    }
}
