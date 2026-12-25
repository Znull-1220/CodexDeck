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
        setAccessibilityLabel("CodexDeck · "+language.text("悬浮按钮"))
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
    override func mouseEntered(with event:NSEvent) {window?.alphaValue=1}
    override func mouseExited(with event:NSEvent) {if start==nil {window?.alphaValue=0.68}}
    override func draw(_ dirtyRect:NSRect) {
        guard let context=NSGraphicsContext.current?.cgContext else {return}
        context.saveGState()
        defer {context.restoreGState()}
        context.scaleBy(x:bounds.width/42,y:bounds.height/42)
        let box=CGRect(x:1,y:1,width:40,height:40)
        let rim=NSBezierPath(ovalIn:box)
        NSGradient(starting:NSColor(srgbRed:0.08,green:0.58,blue:1,alpha:1),
                   ending:NSColor(srgbRed:0.39,green:0.23,blue:0.9,alpha:1))?.draw(in:rim,angle:-65)
        NSColor.white.withAlphaComponent(0.5).setStroke()
        rim.lineWidth=1;rim.stroke()
        let mark=NSBezierPath()
        mark.lineWidth=2.35;mark.lineCapStyle = .round;mark.lineJoinStyle = .round
        mark.move(to:CGPoint(x:30,y:25));mark.line(to:CGPoint(x:11.5,y:25))
        mark.move(to:CGPoint(x:16,y:29.5));mark.line(to:CGPoint(x:11.5,y:25));mark.line(to:CGPoint(x:16,y:20.5))
        mark.move(to:CGPoint(x:12,y:17));mark.line(to:CGPoint(x:30.5,y:17))
        mark.move(to:CGPoint(x:26,y:21.5));mark.line(to:CGPoint(x:30.5,y:17));mark.line(to:CGPoint(x:26,y:12.5))
        NSColor.white.setStroke();mark.stroke()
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
        window?.alphaValue=0.68
    }
    override func rightMouseDown(with event:NSEvent) {
        start=nil
        let menu=NSMenu()
        for (name,action) in [("重置悬浮位置",#selector(resetPosition)),("隐藏悬浮按钮",#selector(hideFloating))] {
            let item=menu.addItem(withTitle:language.text(name),action:action,keyEquivalent:"")
            item.target=self
        }
        NSMenu.popUpContextMenu(menu,with:event,for:self)
    }
    @objc private func hideFloating(){hideButton?()}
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
        window.contentView=button;window.alphaValue=0.68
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
