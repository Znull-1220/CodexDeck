import Foundation

// Only a previously saved, expired, dormant login is eligible. Codex owns OAuth.
enum Renew {
    static func env(_ e:Engine,_ dir:URL) -> [String:String] {
        var env=ProcessInfo.processInfo.environment
        env["CODEX_HOME"]=dir.path
        env["PATH"]=([e.found.standalone?.deletingLastPathComponent().path,"/opt/homebrew/bin","/usr/local/bin","/usr/bin","/bin","/usr/sbin","/sbin"].compactMap{$0}).joined(separator:":")
        for k in ["CODEX_ACCESS_TOKEN","OPENAI_API_KEY","OPENAI_BASE_URL","CODEX_CLI_PATH","CODEX_API_KEY"] {env.removeValue(forKey:k)}
        return env
    }
    static func run(_ e:Engine,_ id:String) throws {
        let stored=e.vault(id)
        let dir=stored.deletingLastPathComponent()
        let snapshot=e.snapshot()
        guard let best=snapshot.best(id),best.isExpired,
              let old=try? Login(safeRead(stored)),old.id==id,old.access==best.access else {return}
        let p=Process(),input=Pipe(),output=Pipe()
        guard let cli=e.found.login else {return}
        p.executableURL=cli
        p.arguments=["app-server","--stdio","-c","cli_auth_credentials_store=\"file\""]
        p.environment=env(e,dir);p.currentDirectoryURL=dir
        p.standardInput=input;p.standardOutput=output;p.standardError=FileHandle.nullDevice
        try p.run()
        defer {
            try? input.fileHandleForWriting.close()
            if p.isRunning {p.terminate()}
            try? output.fileHandleForReading.close()
        }
        DispatchQueue.global().asyncAfter(deadline:.now()+25) { [weak p] in if let p,p.isRunning {p.terminate()} }
        func send(_ d:Dict) throws {try input.fileHandleForWriting.write(contentsOf:try encoded(d)+Data([10]))}
        var pending=Data()
        func wait(_ id:Int)throws {
            while pending.count<1048576 {
                if let pos=pending.firstIndex(of:10) {
                    let result=object(Data(pending[..<pos]))
                    pending.removeSubrange(...pos)
                    if result["id"] as? Int==id {
                        if result["error"] != nil {break}
                        return
                    }
                } else {
                    let part=output.fileHandleForReading.availableData
                    if part.isEmpty {break}
                    pending+=part
                }
            }
            throw DeckError("官方客户端未能续期，请检查网络或重新登录。")
        }
        try send(["method":"initialize","id":1,"params":["clientInfo":["name":"codexdeck","title":"CodexDeck","version":AppVersion.current]]])
        try wait(1)
        try send(["method":"initialized","params":Dict()])
        try send(["method":"account/read","id":2,"params":["refreshToken":true]])
        try wait(2)
    }
}
