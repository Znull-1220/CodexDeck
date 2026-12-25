import Foundation

struct Limit {
    let remaining:Int
    let reset:Date?
    let seconds:Int
    init?(_ value:Any?) {
        guard let d=value as? Dict,let n=d["used_percent"] as? Double else {return nil}
        remaining=Int((100-min(100,max(0,n))).rounded(.down))
        seconds=(d["limit_window_seconds"] as? Int) ?? 0
        if let t=d["reset_at"] as? Double,t>0 {reset=Date(timeIntervalSince1970:t)}
        else if let t=d["reset_after_seconds"] as? Double {reset=Date().addingTimeInterval(t)}
        else {reset=nil}
    }
}
struct Usage {
    let short:Limit?, week:Limit?
    let at=Date()
    init(_ data:Data)throws {
        let d=object(data)
        guard let limits=d["rate_limit"] as? Dict else {throw DeckError("当前套餐未返回额度")}
        let a=Limit(limits["primary_window"]), b=Limit(limits["secondary_window"])
        short=[a,b].compactMap{$0}.first{$0.seconds==18000} ?? ((a?.seconds ?? 0)==0 ? a : nil)
        week=[a,b].compactMap{$0}.first{$0.seconds==604800} ?? ((b?.seconds ?? 0)==0 ? b : nil)
        if short==nil && week==nil {throw DeckError("未返回 5 小时或每周额度")}
    }
}
final class Quota: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared=Quota()
    private lazy var session:URLSession = {
        let c=URLSessionConfiguration.ephemeral
        c.urlCache=nil;c.httpCookieStorage=nil;c.urlCredentialStorage=nil
        c.timeoutIntervalForRequest=15;c.timeoutIntervalForResource=22
        return URLSession(configuration:c,delegate:self,delegateQueue:nil)
    }()
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void) { completionHandler(nil) }
    func get(_ login:Login,done:@escaping(Result<Usage,Error>)->Void) {
        if login.isExpired {done(.failure(DeckError("认证已过期，请重新登录")));return}
        var r=URLRequest(url:URL(string:"https://chatgpt.com/backend-api/wham/usage")!)
        r.setValue("Bearer "+login.access,forHTTPHeaderField:"Authorization")
        r.setValue(login.account,forHTTPHeaderField:"ChatGPT-Account-Id")
        r.setValue("application/json",forHTTPHeaderField:"Accept")
        r.setValue("CodexDeck/\(AppVersion.current) (macOS; arm64)",forHTTPHeaderField:"User-Agent")
        session.dataTask(with:r){ data,response,error in
            guard let h=response as? HTTPURLResponse,error==nil,let data else {
                done(.failure(DeckError("连接失败，请检查网络")));return
            }
            switch h.statusCode {
            case 200: done(Result {try Usage(data)})
            case 401: done(.failure(DeckError("授权失效，请重新登录")))
            case 429: done(.failure(DeckError("查询频繁，请稍后再试")))
            default: done(.failure(DeckError("额度查询失败 HTTP \(h.statusCode)")))
            }
        }.resume()
    }
}
