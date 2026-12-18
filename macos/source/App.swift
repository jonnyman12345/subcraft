import SwiftUI
import AppKit
@main @MainActor final class Application:NSObject,NSApplicationDelegate,NSWindowDelegate {
 static func main(){let app=NSApplication.shared;let delegate=Application();app.delegate=delegate;app.setActivationPolicy(.regular);withExtendedLifetime(delegate){app.run()}}
 let e=Editor();var window:NSWindow!
 func applicationDidFinishLaunching(_ n:Notification){let menu=NSMenu();let main=NSMenu();let item=menu.addItem(withTitle:"SubCraft",action:nil,keyEquivalent:"");item.submenu=main;main.addItem(withTitle:"隐藏 SubCraft",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h");main.addItem(withTitle:"退出 SubCraft",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");let edit=NSMenu(title:"编辑");menu.addItem(withTitle:"编辑",action:nil,keyEquivalent:"").submenu=edit
 for (title,cmd,key) in [("剪切","cut:","x"),("拷贝","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] {edit.addItem(withTitle:title,action:NSSelectorFromString(cmd),keyEquivalent:key)}
 let win=NSMenu(title:"窗口");menu.addItem(withTitle:"窗口",action:nil,keyEquivalent:"").submenu=win;win.addItem(withTitle:"关闭",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w");NSApp.mainMenu=menu
 let screen=NSScreen.main?.visibleFrame.size ?? CGSize(width:1440,height:900);let frame=NSRect(x:0,y:0,width:min(1390,screen.width-50),height:min(846,screen.height-62));window=NSWindow(contentRect:frame,styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false);window.title="SubCraft  ·  字幕工作台";window.isReleasedWhenClosed=false;window.appearance=NSAppearance(named:.darkAqua);window.contentView=NSHostingView(rootView:Workspace(e:e));window.setContentSize(frame.size);window.delegate=self;window.center();window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)}
 func allowClose()->Bool{if e.busy{let alert=NSAlert();alert.messageText="正在导出，请稍候。";alert.runModal();return false};e.pause();return e.confirm()}
 func windowShouldClose(_ sender:NSWindow)->Bool{let ok=allowClose();if ok{e.dirty=false};return ok}
 func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
 func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply{allowClose() ? .terminateNow:.terminateCancel}
}
