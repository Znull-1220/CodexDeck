import SwiftUI
import AppKit
import Darwin
import Combine

final class App:NSObject,NSApplicationDelegate,NSPopoverDelegate {
    let model=Controller()
    let pop=NSPopover()
    var item:NSStatusItem!
    var timer:Timer?
    private lazy var floating=FloatingLauncher(defaults:model.defaults)
    private var quotaUpdates:AnyCancellable?
    private var fromFloat=false
    private func configureFloating() {
        let button=floating.button
        button.language=model.language
        button.toggleQuota={ [weak self] in self?.model.floatingQuotaEnabled.toggle() }
        quotaUpdates=model.$state.combineLatest(model.$usages,model.$errors,model.$floatingQuotaEnabled)
            .map { state,usages,errors,enabled in
                enabled ? FloatingQuota(state:state,usages:usages,errors:errors) : nil
            }
            .removeDuplicates()
            .sink { [weak button] in button?.quota=$0 }
        button.tapped={ [weak self] in
            guard let self else {return}
            if self.pop.isShown {self.dismiss()} else {self.show(useFloat:true)}
        }
        button.willMoveButton={ [weak self] in self?.dismiss() }
        button.hideButton={ [weak self] in self?.model.floatingEnabled=false }
        button.resetButton={ [weak self] in self?.resetPosition() }
        model.resetFloating=button.resetButton
        model.floatingChanged={ [weak self] enabled in
            guard let self else {return}
            if enabled {self.floating.show()} else {
                if self.fromFloat {self.dismiss()}
                self.floating.hide()
            }
        }
        if model.floatingEnabled {floating.show()}
    }
    private func resetPosition() {
        dismiss()
        if !model.floatingEnabled {model.floatingEnabled=true}
        floating.show(reset:true)
    }
    func applicationDidChangeScreenParameters(_ notification:Notification) {
        if model.floatingEnabled {floating.show()}
    }
    private var outsideClicks:Any?
    private var localEscape:Any?
    private var activeMenus=Set<ObjectIdentifier>()

    // Native menus run their own event loop and may extend beyond the popover.
    @objc private func menuBegan(_ note:Notification) {
        if let menu=note.object as? NSMenu {activeMenus.insert(ObjectIdentifier(menu))}
    }
    @objc private func menuEnded(_ note:Notification) {
        if let menu=note.object as? NSMenu {activeMenus.remove(ObjectIdentifier(menu))}
    }
    func popoverDidShow(_ notification:Notification) {
        stopWatching()
        let center=NotificationCenter.default
        center.addObserver(self,selector:#selector(menuBegan(_:)),name:NSMenu.didBeginTrackingNotification,object:nil)
        center.addObserver(self,selector:#selector(menuEnded(_:)),name:NSMenu.didEndTrackingNotification,object:nil)
        // Only observe button-down events delivered to other apps while this panel is visible.
        outsideClicks=NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] _ in
            guard let self,self.activeMenus.isEmpty,NSApp.modalWindow==nil else {return}
            self.dismiss()
        }
        localEscape=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self,event.keyCode==53,self.pop.isShown,self.activeMenus.isEmpty,
                  NSApp.modalWindow==nil,event.window === self.pop.contentViewController?.view.window else {return event}
            self.dismiss()
            return nil
        }
    }
    func applicationDidResignActive(_ notification:Notification) {
        if NSApp.modalWindow==nil {dismiss()}
    }
    private func dismiss() {
        if pop.isShown {pop.close()}
    }
    func popoverDidClose(_ notification:Notification) {
        stopWatching()
        if !model.floatingEnabled && fromFloat {floating.hide()}
    }
    private func stopWatching() {
        if let monitor=outsideClicks {NSEvent.removeMonitor(monitor);outsideClicks=nil}
        if let monitor=localEscape {NSEvent.removeMonitor(monitor);localEscape=nil}
        let center=NotificationCenter.default
        center.removeObserver(self,name:NSMenu.didBeginTrackingNotification,object:nil)
        center.removeObserver(self,name:NSMenu.didEndTrackingNotification,object:nil)
        activeMenus.removeAll()
    }
    func applicationDidFinishLaunching(_ n:Notification) {
        NSApp.setActivationPolicy(.accessory)
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        if let b=item.button {
            b.image=NSImage(systemSymbolName:"arrow.left.arrow.right.circle.fill",accessibilityDescription:"CodexDeck")
            b.title=" CD";b.font=NSFont.systemFont(ofSize:11,weight:.semibold)
            b.toolTip=model.language.text("CodexDeck · 账号与额度")
            model.languageChanged={ [weak b,weak self] language in
                b?.toolTip=language.text("CodexDeck · 账号与额度")
                self?.floating.button.language=language
            }
            b.target=self;b.action=#selector(toggle)
        }
        let host=NSHostingController(rootView:Panel(model:model))
        host.sizingOptions=[.preferredContentSize]
        pop.contentViewController=host;pop.behavior = .transient;pop.animates=false;pop.delegate=self
        configureFloating()
        model.reopen={ [weak self] in
            guard let self else {return}
            self.show(useFloat:self.fromFloat)
        }
        model.refresh()
        timer=Timer.scheduledTimer(withTimeInterval:12,repeats:true){[weak self] _ in
            guard let self else{return}
            if Date().timeIntervalSince(self.model.lastCheck)>295 { self.model.refresh() }
            else if (self.model.floatingEnabled && self.model.floatingQuotaEnabled) || self.model.engine.pointer.exists || self.pop.isShown || self.model.engine.base.child("accounts").exists {self.model.local()}
        }
        if CommandLine.arguments.contains("--show") {DispatchQueue.main.asyncAfter(deadline:.now()+0.4){self.show()}}
    }
    @objc func toggle(){if pop.isShown {dismiss()} else {show()}}
    func show(useFloat:Bool=false) {
        model.refresh()
        if !pop.isShown {
            NSApp.activate(ignoringOtherApps:true)
            fromFloat=useFloat || item?.button?.window?.isVisible != true
            if fromFloat {
                if !floating.window.isVisible {floating.show()}
                pop.show(relativeTo:floating.button.bounds,of:floating.button,preferredEdge:floating.edge)
            } else if let button=item?.button {
                pop.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
            }
            pop.contentViewController?.view.window?.makeKey()
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {show(useFloat:true);return true}
    func applicationWillTerminate(_ n:Notification) {stopWatching();model.cancelLogin();model.server.stop(model.engine)}
}
umask(0o077)
let app=NSApplication.shared
let delegate=App()
app.delegate=delegate
app.run()
