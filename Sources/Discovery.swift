import AppKit
import Foundation

enum ProxyMode:String,Codable,CaseIterable {case builtIn, external, off}

struct Preferences:Codable,Equatable {
    var cliPath=""
    var mode:ProxyMode = .builtIn
    var proxyPath=""
    var localPort=18317
    var externalPort=8317
    var port:Int {mode == .external ? externalPort : localPort}
    static let key="integrations.v1"
    static func load(_ defaults:UserDefaults = .standard) -> Self {
        if let data=defaults.data(forKey:key),let settings=try? JSONDecoder().decode(Self.self,from:data) {return settings}
        // Preserve an existing installation without touching unrelated proxy users.
        let h=fm.homeDirectoryForCurrentUser
        if defaults === UserDefaults.standard && Engine.managed(h.child(".local/bin/codex")) &&
            h.child("Library/Application Support/CodexDeck/selected-cli").exists && h.child(".cli-proxy-api").exists {
            let previous=Self(mode:.external)
            try? previous.save(defaults)
            return previous
        }
        return Self()
    }
    func save(_ defaults:UserDefaults) throws {
        defaults.set(try JSONEncoder().encode(self),forKey:Self.key)
    }
    func directory(_ home:URL)->URL {
        if mode == .builtIn {return home.child("Library/Application Support/CodexDeck/LocalProxy/credentials")}
        return proxyPath.isEmpty ? home.child(".cli-proxy-api") : URL(fileURLWithPath:proxyPath,isDirectory:true).standardizedFileURL
    }
    func validate(_ home:URL)throws {
        if !cliPath.isEmpty && (cliPath.contains(".app/Contents/") || !Discovery.validCLI(URL(fileURLWithPath:cliPath),home:home)) {throw DeckError("请选择可执行的 codex 文件，不能选择 CodexDeck 启动器。")}
        guard mode != .off else {return}
        guard (1...65535).contains(port) else {throw DeckError("端口范围为 1 至 65535。")}
        guard mode == .external else {return}
        let dir=directory(home)
        guard Self.validDirectory(dir,home:home) else {throw DeckError("请选择已有的专用代理认证文件夹，检查所有者与目录权限。")}
    }
    static func validDirectory(_ dir:URL,home:URL)->Bool {
        let actual=dir.resolvingSymlinksInPath().standardizedFileURL.path
        let root=home.resolvingSymlinksInPath().standardizedFileURL.path
        let reserved=["/.codex","/Library/Application Support/CodexDeck"]
        guard ![root,root+"/Desktop",root+"/Downloads",root+"/Documents",root+"/Library","/"].contains(actual),
              !reserved.contains(where:{actual==root+$0 || actual.hasPrefix(root+$0+"/")}) else {return false}
        var st=stat()
        return lstat(dir.path,&st)==0 && st.st_mode & S_IFMT == S_IFDIR && st.st_uid==getuid() && st.st_mode & 0o022==0 && fm.isReadableFile(atPath:dir.path) && fm.isWritableFile(atPath:dir.path)
    }
}

struct Discovery {
    static let bundleID="com.openai.codex"
    let app:URL?
    let bundled:URL?
    let standalone:URL?
    var login:URL? {bundled ?? standalone}
    static func isExecutable(_ url:URL) -> Bool {
        var st=stat()
        return stat(url.path,&st)==0 && st.st_mode & S_IFMT == S_IFREG && fm.isExecutableFile(atPath:url.path)
    }
    static func validCLI(_ url:URL,home:URL)->Bool {
        guard url.lastPathComponent=="codex",isExecutable(url) else{return false}
        let resolved=url.resolvingSymlinksInPath()
        guard resolved.path != home.child("Library/Application Support/CodexDeck/bin/codex").resolvingSymlinksInPath().path else {return false}
        if let bytes=try? safeRead(resolved,max:16384),String(decoding:bytes,as:UTF8.self).contains("# CodexDeck managed CLI selector") {return false}
        return true
    }
    static func find(_ home:URL,_ prefs:Preferences,system:Bool=true,searchPaths:[URL]=[]) -> Discovery {
        var apps=[URL]()
        if system {
            if let running=NSRunningApplication.runningApplications(withBundleIdentifier:bundleID).first(where:{!$0.isTerminated})?.bundleURL {apps.append(running)}
            for parent in [URL(fileURLWithPath:"/Applications"),home.child("Applications")] {
                for name in ["ChatGPT.app","Codex.app"] {apps.append(parent.child(name))}
            }
            if let installed=NSWorkspace.shared.urlForApplication(withBundleIdentifier:bundleID) {apps.append(installed)}
        }
        let app=apps.first{ Bundle(url:$0)?.bundleIdentifier==bundleID && $0.exists }
        let bundled=app.flatMap { url in
            ["codex-cli/bin/codex","codex","codex-cli/CodexCLI.app/Contents/MacOS/codex"].map{url.child("Contents/Resources/"+$0)}.first(where:isExecutable)
        }
        var dirs=searchPaths
        if system {
            let path=ProcessInfo.processInfo.environment["PATH"] ?? ""
            dirs+=path.split(separator:":").filter{$0.hasPrefix("/")}.map{URL(fileURLWithPath:String($0))}
            dirs+=["/opt/homebrew/bin","/usr/local/bin","/opt/local/bin"].map{URL(fileURLWithPath:$0)}
        }
        dirs+=[".local/bin",".local/node/bin",".npm-global/bin",".npm/bin",".bun/bin",".volta/bin",".asdf/shims",".local/share/mise/shims","Library/pnpm",".local/share/pnpm","bin"].map{home.child($0)}
        let nvm=home.child(".nvm/versions/node")
        if let versions=try? fm.contentsOfDirectory(atPath:nvm.path) {
            dirs+=versions.filter{$0.hasPrefix("v")}.sorted{$0.localizedStandardCompare($1) == .orderedDescending}.map{nvm.child($0+"/bin")}
        }
        let candidates=prefs.cliPath.isEmpty ? dirs.map{$0.child("codex")} : [URL(fileURLWithPath:prefs.cliPath)]
        let standalone=candidates.first { url in
            !url.path.contains(".app/Contents/") && validCLI(url,home:home)
        }
        return Discovery(app:app,bundled:bundled,standalone:standalone)
    }
}
