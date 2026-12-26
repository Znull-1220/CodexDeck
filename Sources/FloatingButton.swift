import AppKit

/// Normalized positions keep edge placement on displays with different scaling.
struct FloatingPosition:Codable {
    static let size:CGFloat=42
    static let key="floatingPosition.v1"
    let screen:UInt32
    let x:CGFloat
    let y:CGFloat
    static func limits(_ visible:CGRect)->CGRect {
        let inset=visible.insetBy(dx:7,dy:7)
        return CGRect(x:inset.minX,y:inset.minY,width:max(0,inset.width-size),height:max(0,inset.height-size))
    }
    static func clamp(_ point:CGPoint,in rect:CGRect,snap:Bool)->CGPoint {
        let limits=limits(rect)
        func fit(_ n:CGFloat,_ lo:CGFloat,_ hi:CGFloat)->CGFloat {
            if snap && n<=lo+22 {return lo}
            if snap && n>=hi-22 {return hi}
            return min(hi,max(lo,n.rounded()))
        }
        return CGPoint(x:fit(point.x,limits.minX,limits.maxX),y:fit(point.y,limits.minY,limits.maxY))
    }
    init(screen:UInt32,point:CGPoint,in frame:CGRect) {
        let box=Self.limits(frame)
        self.screen=screen
        x=(point.x-box.minX)/max(1,box.width)
        y=(point.y-box.minY)/max(1,box.height)
    }
    func point(in frame:CGRect)->CGPoint {
        let box=Self.limits(frame)
        return Self.clamp(CGPoint(x:box.minX+x*box.width,y:box.minY+y*box.height),in:frame,snap:false)
    }
}
private extension NSScreen {
    var deckID:UInt32 {(deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0}
}

/// Show a single account's limits, never an arbitrary member of a rotating pool.
struct FloatingQuota:Equatable {
    let short:Int?
    let week:Int?
    let status:String?
    var remaining:Int? {[short,week].compactMap{$0}.min()}

    init(state:Snapshot,usages:[String:Usage],errors:[String:String],now:Date=Date()) {
        let id=state.desktop ?? state.cli ?? (state.active.count==1 ? state.active.first : nil)
            ?? (state.ids.count==1 ? state.ids.first : nil)
        let usage=id.flatMap{usages[$0]}
        let failed=id.flatMap{errors[$0]} != nil
        let expired=[usage?.short?.reset,usage?.week?.reset].compactMap{$0}.contains{$0<=now}
        if id==nil {status="未选择账号"}
        else if failed {status="暂不可用"}
        else if expired {status="等待额度更新"}
        else if usage==nil {status="查询中"}
        else {status=nil}
        short=status==nil ? usage?.short?.remaining : nil
        week=status==nil ? usage?.week?.remaining : nil
    }
    func summary(_ language:Language)->String {
        if let status {return language.text(status)}
        var lines=[String]()
        if let short {
            let prefix=week==nil ? "" : language.text("外环")+" · "
            lines.append(prefix+language.text("5 小时剩余")+" \(short)%")
        }
        if let week {
            let prefix=short==nil ? "" : language.text("内环")+" · "
            lines.append(prefix+language.text("本周剩余")+" \(week)%")
        }
        return lines.joined(separator:"\n")
    }
}

private struct FloatingPalette {
    let face,ink,short,week,warning:NSColor

    init(dark:Bool) {
        func rgb(_ hex:Int)->NSColor {
            NSColor(srgbRed:CGFloat(hex >> 16)/255, green:CGFloat((hex >> 8) & 255)/255,
                    blue:CGFloat(hex & 255)/255, alpha:1)
        }
        face=rgb(dark ? 0x232724 : 0xFAF9F6)
        ink=rgb(dark ? 0xF6F8F4 : 0x222825)
        short=rgb(dark ? 0xE3E6DD : 0x343D38)
        week=rgb(dark ? 0x9FBDA8 : 0x5E826F)
        warning=rgb(dark ? 0xFF9475 : 0xAD3F2A)
    }
}

final class FloatingButton:NSView {
    private var start:NSPoint?
    private var initial=NSPoint.zero
    private var dragged=false
    private var tracking:NSTrackingArea?
    var tapped:(()->Void)?
    var willMoveButton:(()->Void)?
    var moved:((NSScreen,NSPoint)->Void)?
    var hideButton:(()->Void)?
    var resetButton:(()->Void)?
    var toggleQuota:(()->Void)?
    var quota:FloatingQuota? {
        didSet {
            updateLabels()
            needsDisplay=true
            if start==nil {window?.alphaValue=hovered ? 1 : idleAlpha}
        }
    }
    private var hovered=false
    private var idleAlpha:CGFloat {quota==nil ? 0.84 : 0.96}
    var language:Language = .english {
        didSet {updateLabels()}
    }
    override init(frame:NSRect) {
        super.init(frame:frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        updateLabels()
    }
    required init?(coder:NSCoder) {fatalError()}
    func updateLabels() {
        toolTip=quota?.summary(language)
        setAccessibilityLabel("CodexDeck · "+(toolTip ?? language.text("悬浮按钮")))
        setAccessibilityHelp(language.text("点按打开面板，拖动移位，右键可隐藏"))
    }
    override func accessibilityPerformPress()->Bool {tapped?();return true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override var mouseDownCanMoveWindow:Bool {false}
    override func updateTrackingAreas() {
        if let tracking {removeTrackingArea(tracking)}
        let area=NSTrackingArea(rect:bounds,options:[.activeAlways,.mouseEnteredAndExited,.inVisibleRect],owner:self,userInfo:nil)
        addTrackingArea(area);tracking=area
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event:NSEvent) {hovered=true;window?.alphaValue=1}
    override func mouseExited(with event:NSEvent) {hovered=false;if start==nil {window?.alphaValue=idleAlpha}}
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay=true
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let context=NSGraphicsContext.current?.cgContext else {return}
        context.saveGState()
        defer {context.restoreGState()}
        context.scaleBy(x:bounds.width/42,y:bounds.height/42)
        let palette=FloatingPalette(dark:effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua)
        let face=NSBezierPath(ovalIn:CGRect(x:0.5,y:0.5,width:41,height:41))
        palette.face.setFill();face.fill()
        palette.ink.withAlphaComponent(0.16).setStroke()
        face.lineWidth=0.55;face.stroke()
        if let quota {drawQuota(quota,palette);return}
        let mark=NSBezierPath()
        mark.lineWidth=2;mark.lineCapStyle = .round;mark.lineJoinStyle = .round
        mark.move(to:CGPoint(x:30,y:25));mark.line(to:CGPoint(x:11.5,y:25))
        mark.move(to:CGPoint(x:16,y:29.5));mark.line(to:CGPoint(x:11.5,y:25));mark.line(to:CGPoint(x:16,y:20.5))
        mark.move(to:CGPoint(x:12,y:17));mark.line(to:CGPoint(x:30.5,y:17))
        mark.move(to:CGPoint(x:26,y:21.5));mark.line(to:CGPoint(x:30.5,y:17));mark.line(to:CGPoint(x:26,y:12.5))
        palette.ink.setStroke();mark.stroke()
    }
    private func drawQuota(_ quota:FloatingQuota,_ palette:FloatingPalette) {
        let center=CGPoint(x:21,y:21)
        func ring(_ percent:Int?,radius:CGFloat,color:NSColor) {
            let track=NSBezierPath(ovalIn:CGRect(x:21-radius,y:21-radius,width:2*radius,height:2*radius))
            track.lineWidth=2.05
            palette.ink.withAlphaComponent(0.11).setStroke();track.stroke()
            guard let percent,percent>0 else {return}
            color.setStroke()
            if percent==100 {track.stroke();return}
            let arc=NSBezierPath()
            arc.lineWidth=track.lineWidth;arc.lineCapStyle = .round
            arc.appendArc(withCenter:center,radius:radius,startAngle:90,endAngle:90-3.6*CGFloat(percent),clockwise:true)
            arc.stroke()
        }
        if let short=quota.short {
            ring(short,radius:17.6,color:palette.short)
            if let week=quota.week {ring(week,radius:14.1,color:palette.week)}
        } else {
            ring(quota.week,radius:17.6,color:palette.week)
        }
        let value=quota.remaining
        let hasBoth=quota.short != nil && quota.week != nil
        let size:CGFloat=hasBoth ? (value==100 ? 8.5 : 10.5) : (value==100 ? 11 : 13)
        let font=NSFont.monospacedDigitSystemFont(ofSize:size,weight:.semibold)
        let ink=(value ?? 100)<=10 ? palette.warning : palette.ink
        let label=NSMutableAttributedString(string:value.map(String.init) ?? "–",
                                            attributes:[.font:font,.foregroundColor:ink])
        if value != nil {
            let unit=NSFont.systemFont(ofSize:size*0.68,weight:.semibold)
            label.append(NSAttributedString(string:"%",attributes:[.font:unit,.foregroundColor:ink]))
        }
        let extent=label.size()
        label.draw(at:CGPoint(x:21-extent.width/2,y:21-extent.height/2))
    }
    override func mouseDown(with event:NSEvent) {
        if event.modifierFlags.contains(.control) {rightMouseDown(with:event);return}
        guard let window else {return}
        start=window.convertPoint(toScreen:event.locationInWindow)
        initial=window.frame.origin;dragged=false;window.alphaValue=1
    }
    private func move(_ event:NSEvent,finished:Bool) {
        guard let start,let window else {return}
        let cursor=window.convertPoint(toScreen:event.locationInWindow)
        let dx=cursor.x-start.x,dy=cursor.y-start.y
        guard dragged || hypot(dx,dy)>=4 else {return}
        if !dragged {dragged=true;willMoveButton?()}
        guard let screen=NSScreen.screens.first(where:{$0.frame.contains(cursor)}) ?? window.screen ?? NSScreen.main else {return}
        let position=FloatingPosition.clamp(CGPoint(x:initial.x+dx,y:initial.y+dy),in:screen.visibleFrame,snap:finished)
        window.setFrameOrigin(position)
        if finished {moved?(screen,position)}
    }
    override func mouseDragged(with event:NSEvent) {move(event,finished:false)}
    override func mouseUp(with event:NSEvent) {
        guard start != nil else {return}
        move(event,finished:true)
        start=nil
        if !dragged {tapped?()}
        window?.alphaValue=hovered ? 1 : idleAlpha
    }
    override func rightMouseDown(with event:NSEvent) {
        start=nil
        let menu=NSMenu()
        let rings=menu.addItem(withTitle:language.text("显示额度环"),action:#selector(changeQuota),keyEquivalent:"")
        rings.target=self; rings.state=quota==nil ? .off : .on
        menu.addItem(.separator())
        for (name,action) in [("重置悬浮位置",#selector(resetPosition)),("隐藏悬浮按钮",#selector(hideFloating))] {
            let item=menu.addItem(withTitle:language.text(name),action:action,keyEquivalent:"")
            item.target=self
        }
        NSMenu.popUpContextMenu(menu,with:event,for:self)
    }
    @objc private func hideFloating(){hideButton?()}
    @objc private func changeQuota(){toggleQuota?()}
    @objc private func resetPosition(){resetButton?()}
}

final class FloatingLauncher {
    let window:NSPanel
    let button:FloatingButton
    let defaults:UserDefaults
    init(defaults:UserDefaults) {
        self.defaults=defaults
        let rect=NSRect(x:0,y:0,width:FloatingPosition.size,height:FloatingPosition.size)
        window=NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        button=FloatingButton(frame:rect)
        window.title="CodexDeck"
        window.isOpaque=false;window.backgroundColor = .clear;window.hasShadow=true
        window.level = .floating;window.isFloatingPanel=true;window.hidesOnDeactivate=false
        window.isReleasedWhenClosed=false;window.becomesKeyOnlyIfNeeded=true
        window.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        window.animationBehavior = .none
        window.contentView=button;window.alphaValue=0.84
        button.moved={ [weak self] screen,position in
            let placement=FloatingPosition(screen:screen.deckID,point:position,in:screen.visibleFrame)
            if let data=try? JSONEncoder().encode(placement) {self?.defaults.set(data,forKey:FloatingPosition.key)}
        }
    }
    func show(reset:Bool=false) {
        if reset {defaults.removeObject(forKey:FloatingPosition.key)}
        let saved=defaults.data(forKey:FloatingPosition.key).flatMap{try? JSONDecoder().decode(FloatingPosition.self,from:$0)}
        guard let screen=NSScreen.screens.first(where:{$0.deckID==saved?.screen}) ?? NSScreen.main ?? NSScreen.screens.first else {return}
        let frame=screen.visibleFrame
        let box=FloatingPosition.limits(frame)
        let home=CGPoint(x:box.maxX,y:(box.minY+box.height*0.58).rounded())
        window.setFrameOrigin(saved?.point(in:frame) ?? home)
        window.orderFrontRegardless()
    }
    func hide(){window.orderOut(nil)}
    var edge:NSRectEdge {
        guard let screen=window.screen else {return .minX}
        return window.frame.midX>=screen.visibleFrame.midX ? .minX : .maxX
    }
}
