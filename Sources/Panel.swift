import SwiftUI
import AppKit

let ocean=Color(red:0.08,green:0.45,blue:0.91)
let green=Color(red:0.04,green:0.63,blue:0.49)
let indigo=Color(red:0.46,green:0.34,blue:0.91)
struct Chip:ButtonStyle {
    var tint:Color = .primary
    var active=false
    var solid=false
    @State private var hover=false
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:11.5,weight:.medium))
            .foregroundStyle(solid ? Color.white : active || hover ? tint : Color.primary)
            .padding(.horizontal,6).frame(height:24)
            .background(RoundedRectangle(cornerRadius:6).fill(solid ? tint : active ? tint.opacity(0.14) : hover ? tint.opacity(0.11) : Color.primary.opacity(0.046)))
            .overlay(RoundedRectangle(cornerRadius:6).stroke(active && !solid ? tint.opacity(0.28) : Color.clear,lineWidth:1))
            .opacity(configuration.isPressed ? 0.54 : 1).onHover{hover=$0}
    }
}
struct Meter:View {
    let language:Language
    let title:String
    let value:Limit?
    let color:Color
    let placeholder:String
    var body:some View {
        VStack(alignment:.leading,spacing:3){
            HStack(alignment:.lastTextBaseline,spacing:4){
                Text(title).font(.system(size:11.5,weight:.medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength:2)
                if let v=value { Text("\(v.remaining)%").font(.system(size:12.5,weight:.semibold,design:.rounded)).monospacedDigit() }
                else { Text(placeholder).font(.system(size:11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85) }
            }.frame(height:15)
            GeometryReader { geo in
                Capsule().fill(Color.secondary.opacity(0.13))
                    .overlay(alignment:.leading) {
                        if let v=value, v.remaining>0 {
                            Capsule().fill(v.remaining<=10 ? Color.orange : color).frame(width:max(2,geo.size.width*CGFloat(v.remaining)/100))
                        }
                    }
            }.frame(height:4)
            if let limit=value {
                Text(limit.reset.map { language.reset($0) } ?? language.text("重置时间未知"))
                    .font(.system(size:10.5)).monospacedDigit()
                    .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.9)
            }
        }
    }
}
struct Account:View {
    @ObservedObject var model:Controller
    var lang:Language {model.language}
    let id:String
    var state:Snapshot {model.state}
    var color:Color {state.ids.first==id ? ocean : indigo}
    func pick(_ title:String,_ target:Target,_ chosen:Bool,_ tip:String)->some View {
        Button {model.switchTo(target,id)} label:{
            HStack(spacing:4){
                if chosen {Image(systemName:"checkmark").font(.system(size:10,weight:.bold))}
                Text(title).lineLimit(1).minimumScaleFactor(0.85)
            }.frame(maxWidth:.infinity)
        }.buttonStyle(Chip(tint:color,active:chosen)).help(tip)
    }
    var body:some View {
        let u=model.usages[id],err=model.errors[id]
        let place=err != nil ? lang.text("暂不可用") : u==nil ? lang.text("查询中") : lang.text("未提供")
        let proxyOn=state.active.contains(id)
        let single=state.active==Set([id])
        let e=model.engine
        let all=(!e.hasProxy || single) && (!e.hasDesktop || state.desktop==id) && (!e.hasCLI || state.cli==id)
        let login=state.best(id)
        VStack(alignment:.leading,spacing:7){
            HStack(spacing:6){
                Text(model.display(id)).font(.system(size:12,weight:.semibold)).lineLimit(1).truncationMode(.middle)
                    .help(model.display(id)+(u.map{" · "+lang.updated($0.at)} ?? ""))
                Text(login?.plan ?? "ChatGPT").font(.system(size:10,weight:.medium)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                Spacer(minLength:0)
                if model.querying.contains(id) {ProgressView().controlSize(.mini)}
                if e.count>1 {
                    Button {model.switchTo(.all,id)} label:{
                        Text(lang.text(all ? "已同步" : "全部切换")).font(.system(size:11.5,weight:.medium))
                            .foregroundStyle(all ? green : ocean).frame(height:20).contentShape(Rectangle())
                    }.buttonStyle(.plain).fixedSize().disabled(all)
                    .help(lang.text("切换已连接的客户端。代理运行时会停止轮询其他账号。"))
                }
            }
            HStack(spacing:14) {
                if u?.short != nil || u?.week == nil {
                    Meter(language:lang,title:lang.text("5 小时剩余"),value:u?.short,color:color,placeholder:place)
                }
                if u?.week != nil || u?.short == nil {
                    Meter(language:lang,title:lang.text("本周剩余"),value:u?.week,color:green,placeholder:place)
                }
            }
            if let err {Label((u==nil ? "" : lang.text("上次数据 · "))+lang.text(err),systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(.orange)}
            HStack(spacing:7) {
                if e.hasDesktop {
                    pick(lang.text("桌面端"),.desktop,state.desktop==id,lang.text("单独切换桌面登录。需要重开 ChatGPT，CLI 保持原账号。"))
                }
                if e.hasCLI {
                    pick("CLI",.cli,state.cli==id,lang.text("切换新启动的 codex，运行中的命令保持不变。"))
                }
                if e.hasProxy {
                    pick(proxyOn && !single ? lang.text("轮询中") : lang.text("代理"),.proxy,proxyOn,lang.text("只让 CLIProxyAPI 使用这个账号。"))
                } else if model.builtIn {
                    Button {model.startProxy(id)} label:{
                        HStack(spacing:4) {Image(systemName:"play.fill").font(.system(size:9))
                            Text(lang.text("启动代理")).lineLimit(1).minimumScaleFactor(0.8)
                        }.frame(maxWidth:.infinity)
                    }.buttonStyle(Chip(tint:color,solid:true))
                    .help(lang.text("使用这个账号启动仅限本机的代理。"))
                }
            }
        }.disabled(model.busy || model.signing)
        .padding(.horizontal,10).padding(.vertical,8).background(RoundedRectangle(cornerRadius:10).fill(Color(nsColor:.controlBackgroundColor).opacity(0.86)))
        .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.primary.opacity(0.07),lineWidth:1))
    }
}
struct Panel:View {
    @ObservedObject var model:Controller
    var lang:Language {model.language}
    var languagePicker:some View {
        Menu {
            Picker(lang.text("语言"),selection:$model.language) {
                ForEach(Language.allCases,id: \.self) { option in
                    Text(verbatim:option.title).tag(option)
                }
            }.pickerStyle(.inline).labelsHidden()
        } label: {
            Label(lang.title,systemImage:"globe")
        }
        .menuStyle(.button).menuIndicator(.visible).controlSize(.small)
        .fixedSize().accessibilityLabel(lang.text("语言") + " · " + lang.title)
        .help(lang.text("选择界面语言"))
    }
    var settings:some View {
        Menu {
            Button(lang.text("连接设置")) {model.connections=true}.disabled(model.busy || model.signing)
            Divider()
            Toggle(lang.text("显示悬浮按钮"),isOn:$model.floatingEnabled)
            Toggle(lang.text("显示额度环"),isOn:$model.floatingQuotaEnabled)
            Button(lang.text("重置悬浮位置")){model.resetFloating?()}
            Divider()
            Toggle(lang.text("隐藏邮箱"),isOn:$model.privacy)
            Toggle(lang.text("切换桌面时直接重开，不再确认"),isOn:$model.autoRestart)
            Divider()
            Button(lang.text("CLI 恢复使用默认登录")){model.switchTo(.follow)}.disabled(!model.engine.pointer.exists || model.busy || model.signing)
            Button(lang.text("打开本地配置目录")){
                try? privateDir(model.engine.base)
                NSWorkspace.shared.open(model.engine.base)
            }
            Button(lang.text("使用说明")){
                if let doc=Bundle.main.url(forResource:lang.guide,withExtension:"txt"){NSWorkspace.shared.open(doc)}
            }
            Divider()
            Button(lang.text("退出 CodexDeck")) {NSApp.terminate(nil)}.disabled(model.busy)
        } label:{Image(systemName:"ellipsis.circle").font(.system(size:16)).accessibilityLabel(lang.text("设置与退出"))}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(lang.text("设置与退出"))
    }
    @ViewBuilder var body:some View {
        if model.connections {Connections(model)} else {homePanel}
    }
    @ViewBuilder var homePanel:some View {
        let ids=model.state.ids
        VStack(alignment:.leading,spacing:8){
            HStack(spacing:9){
                Text("CodexDeck").font(.system(size:14,weight:.bold,design:.rounded)).help(lang.count(ids.count))
                Spacer(minLength:0)
                languagePicker
                Button {model.refresh(true)} label:{Image(systemName:"arrow.clockwise").font(.system(size:14,weight:.medium)).frame(width:26,height:26)}.buttonStyle(.plain).accessibilityLabel(lang.text("刷新额度和登录状态")).help(lang.text("刷新额度和登录状态")).disabled(!model.querying.isEmpty || model.busy)
                if !ids.isEmpty {
                    Menu {
                        Button(lang.text("登录新账号")) {model.signIn()}
                        Button(lang.text("导入 JSON")) {model.importFile()}
                    } label: {Image(systemName:"plus").accessibilityLabel(lang.text("添加账号"))}
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .disabled(model.busy || model.signing).help(lang.text("添加账号"))
                }
                settings
            }.padding(.horizontal,3)
            ProxyBar(model:model)
            if !ids.isEmpty {
                let cards=VStack(spacing:7){ForEach(ids,id:\.self){key in Account(model:model,id:key)}}
                if ids.count>2 || (NSScreen.main?.visibleFrame.height ?? 860)<465 && ids.count>1 {
                    ScrollView {cards.padding(.trailing,5)}.frame(height:max(145,min(265,(NSScreen.main?.visibleFrame.height ?? 860)-185)))
                } else {cards}
            }
            if ids.isEmpty && !model.signing {
                HStack(spacing:10){
                    Image(systemName:"person.badge.plus").font(.system(size:18)).foregroundStyle(ocean)
                    VStack(alignment:.leading,spacing:3) {
                        Text(lang.text("添加第一个账号")).font(.system(size:12,weight:.semibold))
                        Text(lang.text("通过浏览器登录或导入自己的认证文件。")).foregroundStyle(.secondary).font(.system(size:11))
                    }
                    Spacer()
                }.padding(13).background(RoundedRectangle(cornerRadius:13).strokeBorder(Color.secondary.opacity(0.32),style:StrokeStyle(lineWidth:1,dash:[4,3])))
            }
            if let issue=model.state.issues.first {Text(lang.text(issue)).foregroundStyle(.orange).font(.caption)}
            if !model.note.isEmpty {
                Label(lang.text(model.note),systemImage:model.warning ? "exclamationmark.circle" : "info.circle").font(.system(size:11.5)).foregroundStyle(model.warning ? Color.orange : Color.secondary).fixedSize(horizontal:false,vertical:true)
            }
            if model.signing || ids.isEmpty {
              HStack(spacing:8){
                if model.signing {
                    ProgressView().controlSize(.small)
                    Text(lang.text("等待浏览器登录")).font(.callout)
                    Spacer()
                    Button(lang.text("取消登录")){model.cancelLogin()}.buttonStyle(Chip())
                } else {
                    Button {model.importFile()} label:{Label(lang.text("导入 JSON"),systemImage:"square.and.arrow.down").frame(maxWidth:.infinity)}.buttonStyle(Chip(tint:ocean))
                    Button {model.signIn()} label:{Label(lang.text("登录新账号"),systemImage:"plus").frame(maxWidth:.infinity)}.buttonStyle(Chip(tint:ocean,solid:true))
                }
              }.disabled(model.busy)
            }
        }.padding(11).frame(width:328).background(Color(nsColor:.windowBackgroundColor).opacity(0.89)).fixedSize(horizontal:false,vertical:true)
        .environment(\.locale,lang.locale)
    }
}
