import AppKit
import SwiftUI
import Foundation

let temp=fm.temporaryDirectory.child("deck-tests-"+UUID().uuidString)
try privateDir(temp)
defer {try? fm.removeItem(at:temp)}
let realCLI=temp.child(".local/node/bin/codex")
let tools=Discovery(app:temp.child("ChatGPT.app"),bundled:nil,standalone:realCLI)
let e=Engine(temp,config:Preferences(mode:.external),discovery:tools)
func require(_ ok:Bool,_ title:String) {
    if !ok {fatalError(title)}
    print("PASS",title)
}
func fixture(_ name:String,_ sid:String,_ dt:Double=0,_ account:String?=nil)throws -> Login {
    let t=Date().timeIntervalSince1970.rounded()+dt
    let aid=account ?? name
    func jwt(_ d:Dict)throws->String {
        let v=try encoded(d).base64EncodedString().replacingOccurrences(of:"=",with:"").replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_")
        return "fixture."+v+".test"
    }
    let payload:Dict=["iss":"https://auth.openai.com","exp":t+864000,"iat":t,"email":name+"@example.com","session_id":sid,
               "https://api.openai.com/auth":["chatgpt_account_id":aid,"chatgpt_user_id":name,"chatgpt_plan_type":name=="violet" ? "pro" : "plus"]]
    let token=try jwt(payload)
    return try Login(encoded(["account_id":aid,"refresh_token":"fake-"+sid,"id_token":token,"access_token":token]))
}
func runCLI(_ expected:String)throws {
    let p=Process(),pipe=Pipe()
    p.executableURL=e.wrapper;p.arguments=["login","status"]
    p.environment=["HOME":temp.path,"PATH":"/usr/bin:/bin"];p.standardOutput=pipe
    try p.run();p.waitUntilExit()
    let out=String(data:pipe.fileHandleForReading.readDataToEndOfFile(),encoding:.utf8)
    require(p.terminationStatus==0 && out==expected+"|login status","CLI path and argument forwarding")
}
let a=try fixture("amber","desktop"),b=try fixture("violet","browser")
try atomic(try a.native(),e.desktop)
let original=try safeRead(e.desktop)
try atomic(Data("#!/bin/bash\nprintf '%s|%s' \"$CODEX_HOME\" \"$*\"\n".utf8),realCLI,mode:0o700)
try atomic(Data("# sample\n".utf8),temp.child(".codex/config.toml"))
for idx in 1...2 {
    let d=try fixture("amber","proxy-\(idx)").proxy(disabled:false,base:["weight":7])
    try atomic(d,e.proxyDir.child("codex-a-\(idx).json"))
}
require(e.snapshot().ids.count==1 && e.snapshot().proxies.count==2,"deduplicate three sessions")
let c=try fixture("amber","team",0,"workspace2")
require(a.id != c.id,"preserve different workspace identities")
_ = try e.store(b.native())
require(e.snapshot().ids.count==2 && e.snapshot().active==[a.id],"import does not switch")
let bad=Data("{\"access_token\":\"fake\"}".utf8)
require((try? e.store(bad))==nil,"incomplete credential rejected")
try e.change(.cli,b.id)
var s=e.snapshot()
require(s.pin==b.id && s.cli==b.id && s.desktop==a.id && s.active==[a.id],"CLI-only B")
try runCLI(e.cliHome(b.id).path)
require(try safeRead(e.desktop)==original,"desktop bytes intact")
try e.change(.proxy,b.id)
s=e.snapshot()
require(s.active==[b.id] && s.proxies.count==3 && s.desktop==a.id && s.cli==b.id,"proxy only B; import new format")
require(s.proxies.filter{$0.login.id==a.id}.allSatisfy{$0.login.raw["weight"] as? Int==7},"proxy metadata preserved")
try e.change(.follow)
require(!e.wrapper.exists && e.snapshot().cli==a.id,"uninstall CLI selector")
try e.change(.desktop,b.id)
s=e.snapshot()
require(s.pin==a.id && s.desktop==b.id && s.active==[b.id],"desktop B pins former CLI A")
try e.change(.pool)
s=e.snapshot()
require(s.active==[a.id,b.id] && s.desktop==b.id && s.cli==a.id,"pool mode")
let rotating=s
try e.change(.all,a.id)
s=e.snapshot()
require(s.active==[a.id] && s.cli==a.id && s.desktop==a.id,"all A")
try e.change(.all,b.id)
s=e.snapshot()
require(s.active==[b.id] && s.cli==b.id && s.desktop==b.id,"all B")
let revived=try fixture("violet","browser",120)
try atomic(try revived.native(),e.desktop)
try e.reconcile()
s=e.snapshot()
require(s.records.filter{$0.login.id==b.id}.allSatisfy{$0.login.access==revived.access},"propagate rotated login from same session")
let old=try safeRead(e.desktop)
let rollback=Batch()
try rollback.set(e.desktop,old,try a.native());try rollback.set(e.pointer,Data("invalid".utf8),nil)
do {try rollback.commit();fatalError("missing conflict")} catch {}
require(try safeRead(e.desktop)==old,"rollback partial switch")
let conflict=e.proxyDir.child("codex-invalid.json")
try atomic(bad,conflict)
require((try? e.change(.all,a.id))==nil && e.snapshot().desktop==b.id,"unknown proxy aborts entire batch")
try fm.removeItem(at:conflict)
try e.change(.desktop,a.id)
try e.change(.proxy,a.id)
let quota=try Usage(encoded(["rate_limit":["primary_window":["limit_window_seconds":604800,"used_percent":26,"reset_at":Date().timeIntervalSince1970+347200]]]))
require(quota.short==nil && quota.week?.remaining==74,"weekly-only quota")
let two=try Usage(encoded(["rate_limit":["primary_window":["limit_window_seconds":18000,"used_percent":17,"reset_after_seconds":7420],"secondary_window":["limit_window_seconds":604800,"used_percent":51,"reset_after_seconds":184200]]]))
require(two.short?.remaining==83 && two.week?.remaining==49,"two quota windows")
let readings=[a.id:quota,b.id:two]
let split=FloatingQuota(state:s,usages:readings,errors:[:])
require(split.short==83 && split.week==49 && split.remaining==49,"show the tighter desktop limit")
let current=FloatingQuota(state:e.snapshot(),usages:readings,errors:[:])
require(current.short==nil && current.remaining==74,"weekly-only desktop takes priority over another client")
require(FloatingQuota(state:e.snapshot(),usages:readings,errors:[a.id:"offline"]).remaining==nil,"failed requests hide stale values")
require(FloatingQuota(state:s,usages:readings,errors:[:],now:Date().addingTimeInterval(8000)).remaining==nil,"do not display a window past its reset")
var pool=rotating
pool.records.removeAll{$0.origin == .desktop}
require(FloatingQuota(state:pool,usages:readings,errors:[:]).remaining==74,"CLI selection takes priority over rotating proxies")
pool.pin=nil
require(FloatingQuota(state:pool,usages:readings,errors:[:]).remaining==nil,"never pick an arbitrary account from a rotating pool")
pool.records.removeAll{$0.origin == .proxy && $0.login.id==a.id}
require(FloatingQuota(state:pool,usages:readings,errors:[:]).remaining==49,"single proxy fallback")
let exhausted=try Usage(encoded(["rate_limit":["primary_window":["used_percent":100,"limit_window_seconds":18000]]]))
require(FloatingQuota(state:pool,usages:[b.id:exhausted],errors:[:]).remaining==0,"zero is distinct from missing data")
require(FloatingQuota(state:Snapshot(),usages:readings,errors:[:]).remaining==nil,"no account is not zero")
let detached=Engine(temp,config:Preferences(mode:.off),discovery:tools)
let externalFiles=try e.snapshot().proxies.map {try safeRead($0.url)}
try detached.change(.all,b.id)
require(detached.snapshot().active.isEmpty && detached.snapshot().proxies.isEmpty,"off ignores all proxy records")
require((try? detached.change(.pool))==nil,"disabled proxy rejects writes")
try detached.change(.all,a.id)
require(try e.snapshot().proxies.map {try safeRead($0.url)}==externalFiles,"disabled mode keeps external files untouched")
try e.change(.cli,b.id)
let found=Discovery.find(temp,Preferences(),system:false)
require(found.standalone==realCLI,"automatic CLI detection ignores launcher")
let custom=temp.child("a folder/CLI 'quoted'/codex")
try atomic(try safeRead(realCLI),custom,mode:0o700)
let values=Preferences(cliPath:custom.path,mode:.off)
try values.validate(temp)
let alternative=Engine(temp,config:values,discovery:Discovery.find(temp,values,system:false))
try alternative.updateLauncher()
try runCLI(e.cliHome(b.id).path)
try e.updateLauncher()
require((try? Preferences(mode:.external,proxyPath:temp.path).validate(temp))==nil,"reject home as proxy folder")
let customDir=temp.child("Alternate proxy")
try privateDir(customDir)
let prefs=Preferences(mode:.external,proxyPath:customDir.path,externalPort:19001)
try prefs.validate(temp)
let customEngine=Engine(temp,config:prefs,discovery:tools)
try customEngine.change(.proxy,b.id)
require(customEngine.snapshot().active==[b.id] && e.snapshot().active==[a.id],"custom external proxy directory is isolated")
let noTools=Discovery(app:nil,bundled:nil,standalone:nil)
let clean=temp.child("new home")
let bare=Engine(clean,config:Preferences(),discovery:noTools)
_ = try bare.store(a.native())
require(bare.count==0 && bare.snapshot().ids==[a.id] && !bare.proxyDir.exists,"fresh Mac can store an account without CLI or proxy")
let standalone=Engine(clean,config:Preferences(mode:.off),discovery:Discovery(app:nil,bundled:nil,standalone:realCLI))
try standalone.change(.cli,a.id)
require(standalone.snapshot().cli==a.id && !standalone.wrapper.exists,"CLI-only uses native auth location")
let gui=Engine(clean,config:Preferences(mode:.off),discovery:Discovery(app:clean.child("ChatGPT.app"),bundled:nil,standalone:nil))
_=try gui.store(b.native())
try gui.change(.desktop,b.id)
require(gui.snapshot().desktop==b.id && !gui.wrapper.exists,"desktop-only without CLI")
let standard=clean.child(".local/bin/codex")
try atomic(try safeRead(realCLI),standard,mode:0o700)
let relocated=Engine(clean,config:Preferences(mode:.off),discovery:Discovery(app:tools.app,bundled:nil,standalone:standard))
try relocated.change(.cli,a.id)
require(relocated.wrapper != standard && !Engine.managed(standard),"preserve existing CLI executable")
func status(_ addr:String,key:String?=nil)->Int {
    let p=Process(),pipe=Pipe(),input=Pipe()
    p.executableURL=URL(fileURLWithPath:"/usr/bin/curl")
    p.arguments=["-q","--noproxy","*","-s","--max-time","2","-o","/dev/null","-w","%{http_code}","-K","-",addr]
    p.standardOutput=pipe;p.standardInput=input
    do {
        try p.run()
        if let key {input.fileHandleForWriting.write(Data(("header = \"Authorization: Bearer "+key+"\"\n").utf8))}
        try input.fileHandleForWriting.close();p.waitUntilExit()
        return Int(String(decoding:pipe.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)) ?? -1
    } catch {return -1}
}
let port=([18317]+Array(23001...23999)).first(where:LocalProxy.available)!
let live=Engine(temp,config:Preferences(localPort:port),discovery:tools)
let server=LocalProxy()
if CommandLine.arguments.count>2 {
    server.helperURL=URL(fileURLWithPath:CommandLine.arguments[2])
    try server.start(live,id:a.id)
    for _ in 0..<45 {
        if status(server.endpoint+"/models")==401 {break}
        Thread.sleep(forTimeInterval:0.1)
    }
    require(status(server.endpoint+"/models")==401,"anonymous requests rejected")
    require(status(server.endpoint+"/models",key:"not-a-key")==401,"wrong key rejected")
    require(status(server.endpoint+"/models",key:server.key)==200,"model list with local API key")
    require(status("http://127.0.0.1:\(port)/v8/management/credentials")==404,"management API disabled")
    let second=LocalProxy();second.helperURL=server.helperURL
    require((try? second.start(live,id:b.id))==nil,"reject occupied port")
    try live.change(.proxy,b.id)
    require(live.snapshot().active==[b.id] && e.snapshot().active==[a.id],"built-in proxy isolated from external credentials")
    try live.change(.proxy,a.id)
    let native=LocalProxy();native.helperURL=server.helperURL
    let plain=Engine(clean,config:Preferences(localPort:port+1100),discovery:noTools)
    try native.start(plain,id:b.id)
    Thread.sleep(forTimeInterval:0.9)
    let ok=status(native.endpoint+"/models",key:native.key)==200
    let addr=native.endpoint;let previous=native.key
    native.stop(plain)
    require(ok && status(addr+"/models")==0 && !plain.serving,"no-CLI proxy starts and stops")
    try native.reset(plain)
    try native.start(plain,id:b.id)
    Thread.sleep(forTimeInterval:0.9)
    let rotated=status(native.endpoint+"/models",key:previous)==401 && status(native.endpoint+"/models",key:native.key)==200
    native.stop(plain)
    require(rotated,"reset invalidates old local key")
}
defer {server.stop(live)}
if CommandLine.arguments.count>1 {
    let app=NSApplication.shared
    app.setActivationPolicy(.accessory)
    let suite="CodexDeck.Tests."+UUID().uuidString
    let defaults=UserDefaults(suiteName:suite)!
    defer {defaults.removePersistentDomain(forName:suite)}
    let m=Controller(engine:live,defaults:defaults)
    let frame=CGRect(x:-1600,y:45,width:1600,height:900)
    let edge=FloatingPosition.clamp(CGPoint(x:-1580,y:305),in:frame,snap:true)
    require(edge.x == -1593 && edge.y==305,"dock near the left edge on another display")
    let free=FloatingPosition.clamp(CGPoint(x:-900,y:378),in:frame,snap:true)
    require(free==CGPoint(x:-900,y:378),"free placement away from edges")
    let right=FloatingPosition.clamp(CGPoint(x:300,y:2000),in:frame,snap:true)
    require(right==CGPoint(x:-49,y:896),"clamp within visible frame")
    let saved=FloatingPosition(screen:8,point:right,in:frame)
    let roundtrip=try JSONDecoder().decode(FloatingPosition.self,from:JSONEncoder().encode(saved))
    require(roundtrip.screen==8 && roundtrip.point(in:frame)==right,"restore saved screen and position")
    require(roundtrip.point(in:CGRect(x:0,y:0,width:1200,height:700))==CGPoint(x:1151,y:651),"keep corner when screen size changes")
    require(m.floatingEnabled,"floating button visible by default")
    require(m.floatingQuotaEnabled,"quota mode by default")
    m.floatingQuotaEnabled=false
    require(!Controller(engine:e,defaults:defaults).floatingQuotaEnabled,"remember the arrow mode")
    m.floatingEnabled=false
    require(!Controller(engine:e,defaults:defaults).floatingEnabled,"hidden preference restored")
    m.floatingEnabled=true
    require(Controller(engine:e,defaults:defaults).floatingEnabled,"visible preference restored")
    let floating=FloatingLauncher(defaults:defaults)
    require(floating.window.frame.size==CGSize(width:42,height:42),"original 42-point launcher")
    let date=Date().addingTimeInterval(3600)
    for lang in Language.allCases {
        floating.button.language=lang
        require(floating.button.toolTip == nil,"no floating button tooltip "+lang.rawValue)
        require(floating.button.accessibilityHelp() == lang.text("点按打开面板，拖动移位，右键可隐藏"),"floating button accessibility help "+lang.rawValue)
        require(lang.reset(date).contains(lang.time(date)),"localized reset time "+lang.rawValue)
    }
    require(!floating.window.hidesOnDeactivate && floating.window.level == .floating,"launcher floats without stealing focus")
    floating.button.quota=split
    for lang in Language.allCases {
        floating.button.language=lang
        require(floating.button.toolTip?.contains("83%")==true && floating.button.accessibilityLabel()?.contains("49%")==true,"quota details in "+lang.rawValue)
    }
    floating.button.quota=nil
    require(floating.button.toolTip==nil,"switching back clears quota details")
    var hit=false
    floating.button.tapped={hit=true}
    require(floating.button.accessibilityPerformPress() && hit,"accessible floating button action")
    require(m.language == .english,"English by default")
    defaults.set("unknown",forKey:Language.preference)
    require(Language.saved(in:defaults) == .english,"unknown language falls back to English")
    require(Language.allCases.first == .english && Set(Language.allCases.map(\.title)).count==Language.allCases.count,"distinct menu choices with English first")
    m.language = .english
    require(Controller(engine:e,defaults:defaults).language == .english,"restores English")
    m.language = .chinese
    require(Controller(engine:e,defaults:defaults).language == .chinese,"restores Chinese")
    m.language = .japanese
    let ja=Language.japanese
    require(Controller(engine:e,defaults:defaults).language == ja && ja.title=="日本語","restores Japanese")
    require(Set(Language.japaneseTranslations.keys)==Set(Language.translations.keys) &&
            Language.japaneseTranslations.allSatisfy{!$0.value.isEmpty && ja.text($0.key)==$0.value},"Japanese translation coverage")
    require(ja.text("额度查询失败 HTTP 503")=="残量を取得できませんでした (HTTP 503)","Japanese HTTP error")
    require(ja.count(2)=="アカウント数：2" && ja.updated(date).contains("最終更新"),"Japanese account and refresh labels")
    require(ja.reset(Date().addingTimeInterval(86400*2)).contains("リセット") && ja.reset(.distantPast)=="残量の更新待ち","Japanese reset labels")
    for lang in Language.allCases {
        require(FileManager.default.fileExists(atPath:"Sources/"+lang.guide+".txt"),"bundled guide "+lang.rawValue)
    }
    require(Language.english.text("额度查询失败 HTTP 503")=="Usage request failed (HTTP 503)","localized HTTP error")
    require(Language.english.count(1)=="1 account" && Language.english.count(2)=="2 accounts","English plurals")
    m.server.helperURL=server.helperURL;m.test=true;m.usages=[a.id:quota,b.id:two];m.proxyLive=true
    server.stop(live)
    try m.server.start(live,id:a.id)
    m.state=live.snapshot()
    defer {m.server.stop(live)}
    for kind in ["online","settings","start"] {
    if kind=="settings" {m.server.stop(live);m.state=live.snapshot()}
    m.connections=kind=="settings"
    for lang in Language.allCases {
    m.language=lang
    let host=NSHostingView(rootView:Panel(model:m))
    let size=host.fittingSize
    let win=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.borderless],backing:.buffered,defer:false)
    win.contentView=host;host.frame=NSRect(origin:.zero,size:size)
    host.layoutSubtreeIfNeeded();host.display()
    require(size.width==328 && size.height<(kind=="settings" ? 475 : 355),"panel dimensions "+lang.rawValue+" "+String(describing:size))
    guard let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {fatalError("bitmap")}
    host.cacheDisplay(in:host.bounds,to:bitmap)
    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]).deletingPathExtension().appendingPathExtension(kind+"."+lang.rawValue+".png"))
    }
    }
}
