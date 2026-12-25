import Foundation
import Darwin
import Security

/// One loopback server per running app. No external proxy installation or management key.
final class LocalProxy {
    static var helper:URL {Bundle.main.bundleURL.child("Contents/Helpers/cli-proxy-api")}
    static var supported:Bool {
        if #available(macOS 15.0, *) {return Discovery.isExecutable(helper)}
        return false
    }
    static func secret() throws -> String {
        var bytes=[UInt8](repeating:0,count:32)
        guard SecRandomCopyBytes(kSecRandomDefault,bytes.count,&bytes)==errSecSuccess else {throw DeckError("无法创建代理密钥。")}
        return "cd-"+bytes.map{String(format:"%02x",$0)}.joined()
    }
    static func prepare(_ root:URL,port:Int,key:String)throws -> URL {
        try privateDir(root)
        let folder=root.child("credentials")
        try privateDir(folder)
        let path=String(decoding:try JSONSerialization.data(withJSONObject:folder.path,options:[.fragmentsAllowed,.withoutEscapingSlashes]),as:UTF8.self)
        let config="""
        config-version: 8
        server:
          host: "127.0.0.1"
          port: \(port)
        management:
          allow-remote: false
          secret-key: ""
          disable-control-panel: true
          disable-auto-update-panel: true
        access:
          api-keys: ["\(key)"]
        routing:
          strategy: "round-robin"
        oauth:
          auth-dir: \(path)
        observability:
          logs:
            logging-to-file: false
            request-log: false
            error-logs-max-files: 1

        """
        let file=root.child("config.yaml")
        try atomic(Data(config.utf8),file)
        return file
    }
    static func process(_ root:URL,_ config:URL,_ login:Bool,helper:URL=helper)->Process {
        let p=Process()
        p.executableURL=helper
        p.arguments=["-local-model","-config",config.path]+(login ? ["-codex-login"] : [])
        p.currentDirectoryURL=root
        p.environment=["PATH":"/usr/bin:/bin:/usr/sbin:/sbin","HOME":root.path,"TMPDIR":NSTemporaryDirectory(),"LANG":"en_US.UTF-8"]
        p.standardOutput=FileHandle.nullDevice;p.standardError=FileHandle.nullDevice
        p.standardInput=login ? Pipe() : FileHandle.nullDevice
        return p
    }
    static func login(_ root:URL)throws -> Process {
        guard supported else {throw DeckError("内置代理需要 macOS 15 或更新版本。")}
        return process(root,try prepare(root,port:18317,key:secret()),true)
    }
    static func loginFile(_ root:URL)throws -> URL {
        if root.child("auth.json").exists {return root.child("auth.json")}
        let files=try fm.contentsOfDirectory(at:root.child("credentials"),includingPropertiesForKeys:nil).filter{$0.pathExtension=="json"}
        guard files.count==1,let first=files.first else {throw DeckError("登录未完成。请重试或导入 JSON。")}
        return first
    }
    static func available(_ port:Int)->Bool {
        guard (1...65535).contains(port) else{return false}
        let fd=socket(AF_INET,SOCK_STREAM,0)
        guard fd>=0 else{return false}
        defer {close(fd)}
        var addr=sockaddr_in()
        addr.sin_len=UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family=sa_family_t(AF_INET)
        addr.sin_port=in_port_t(port).bigEndian
        addr.sin_addr.s_addr=inet_addr("127.0.0.1")
        return withUnsafePointer(to:&addr){p in
            p.withMemoryRebound(to:sockaddr.self,capacity:1){Darwin.bind(fd,$0,socklen_t(MemoryLayout<sockaddr_in>.size))==0}
        }
    }
    private(set) var child:Process?
    private(set) var endpoint=""
    private(set) var key=""
    var helperURL=LocalProxy.helper
    var onExit:(()->Void)?
    var running:Bool {child?.isRunning==true}
    func start(_ engine:Engine,id:String)throws {
        guard engine.config.mode == .builtIn,!running else {throw DeckError("请先停止内置代理。")}
        guard #available(macOS 15.0,*),Discovery.isExecutable(helperURL) else {throw DeckError("内置代理需要 macOS 15 或更新版本。")}
        let port=engine.config.port
        guard Self.available(port) else {throw DeckError("本机端口已占用，请在连接设置中更换端口。")}
        let root=engine.base.child("LocalProxy")
        try privateDir(engine.base);try privateDir(root)
        let saved=root.child("api-key")
        let token:String
        if saved.exists {
            token=String(decoding:try safeRead(saved,max:128),as:UTF8.self)
            guard token.count==67,token.hasPrefix("cd-"),token.dropFirst(3).allSatisfy({"0123456789abcdef".contains($0)}) else {throw DeckError("无法加载本地代理密钥，请重置密钥。")}
        } else {
            token=try Self.secret();try atomic(Data(token.utf8),saved)
        }
        let file=try Self.prepare(root,port:port,key:token)
        engine.serving=true
        do {
            try engine.reconcile()
            try engine.change(.proxy,id)
            let p=Self.process(root,file,false,helper:helperURL)
            p.terminationHandler={ [weak self,weak engine] proc in
                DispatchQueue.main.async {
                    guard let self,self.child===proc else {return}
                    self.child=nil;self.key="";self.endpoint="";engine?.serving=false;self.onExit?()
                }
            }
            try p.run()
            child=p;key=token;endpoint="http://127.0.0.1:\(port)/v1"
        } catch {engine.serving=false;throw error}
    }
    func stop(_ engine:Engine) {
        let task=child
        child=nil;key="";endpoint=""
        if let task,task.isRunning {
            task.terminate()
            let deadline=Date().addingTimeInterval(1.5)
            while task.isRunning && Date()<deadline {Thread.sleep(forTimeInterval:0.02)}
            if task.isRunning {kill(task.processIdentifier,SIGKILL)}
        }
        if engine.serving {try? engine.reconcile()}
        engine.serving=false
    }
    func reset(_ engine:Engine)throws {
        guard !running else {throw DeckError("请先停止内置代理。")}
        let root=engine.base.child("LocalProxy")
        try privateDir(engine.base);try privateDir(root)
        let token=try Self.secret()
        try atomic(Data(token.utf8),root.child("api-key"))
        _=try Self.prepare(root,port:engine.config.localPort,key:token)
    }
}
