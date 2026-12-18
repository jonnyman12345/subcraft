import SwiftUI
import AppKit
import AVFoundation
@main struct WindowCheck {
 @MainActor static func main() async throws {
 let dir=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true), u=URL(fileURLWithPath:CommandLine.arguments[2]);let app=NSApplication.shared;app.setActivationPolicy(.accessory);app.finishLaunching();let e=Editor();let a=AVURLAsset(url:u);e.loadMovie(u,demo:true)
 for _ in 0..<80 {if !e.loading && e.frames.count==16 {break};try await Task.sleep(nanoseconds:100000000)}
 guard e.movie != nil, e.frames.count>0 else {throw Issue("Video did not load: "+e.message)};print("Video",e.duration,"frames",e.frames.count,"ratio",e.ratio)
 e.select(e.rows[1]);precondition(e.active?.text=="暮色沿着山脊慢慢落下。");e.toggle();try await Task.sleep(nanoseconds:650000000);e.pause();print("playhead",e.player.currentTime().seconds);precondition(e.player.currentTime().seconds>3.53)
 var c=e.rows[1];c.text="晚霞";c.start=3.6;guard e.update(c),e.active?.text=="晚霞" else{throw Issue("Edit failed")};c.end=7;precondition(!e.update(c));e.undo();precondition(e.rows[1].start==3.5);e.undo(true);precondition(e.rows[1].start==3.6);e.remove();precondition(e.rows.count==5);e.seek(3.5);e.add();precondition(e.rows.count==6);e.loadSubs(dir.appendingPathComponent("sample.srt"));precondition(e.rows.count==6 && e.rows[1].start==3.5);print("Seek/edit, reject overlap, undo/redo, delete/add, SRT import OK")
 e.select(e.rows[2]);e.seek(8);e.style=Look.styles[1];precondition(encode(e.rows,format:"ass",style:e.style,aspect:e.ratio).contains("&H0074DCFF"));e.style=Look();e.saveInfo="";e.history=[];e.future=[];e.dirty=false
 let img=try await AVAssetImageGenerator(asset:a).image(at:CMTime(seconds:8,preferredTimescale:600)).image
 let win=NSWindow(contentRect:NSRect(x:0,y:0,width:1360,height:810),styleMask:[.borderless],backing:.buffered,defer:false);win.appearance=NSAppearance(named:.darkAqua);let root=NSHostingView(rootView:Workspace(e:e));win.contentView=root;win.setContentSize(NSSize(width:1360,height:810));root.layoutSubtreeIfNeeded();try await Task.sleep(nanoseconds:400000000);root.layoutSubtreeIfNeeded()
 func surface(_ node:NSView)->NSView?{if node is PlayerSurface{return node};for child in node.subviews {if let result=surface(child){return result}};return nil}
 guard let screen=surface(root),let rep=root.bitmapImageRepForCachingDisplay(in:root.bounds) else{throw Issue("Missing video view")};let rect=root.convert(screen.bounds,from:screen);print("workspace",root.bounds,"player",rect);precondition(rect.width>400 && rect.height>200)
 root.cacheDisplay(in:root.bounds,to:rep);let base=NSImage(size:root.bounds.size);base.addRepresentation(rep);let result=NSImage(size:root.bounds.size);result.lockFocus();base.draw(in:root.bounds);let r=NSRect(x:rect.minX,y:root.isFlipped ? root.bounds.height-rect.maxY:rect.minY,width:rect.width,height:rect.height)
 let preview=ImageRenderer(content:ZStack(alignment:.bottom){Image(decorative:img,scale:1).resizable().frame(width:r.width,height:r.height);VStack(spacing:4){Text(e.rows[2].text).font(.system(size:r.height*0.05,weight:.semibold));Text(e.rows[2].sub).font(.system(size:r.height*0.034))}.foregroundStyle(.white).shadow(color:.black,radius:2,y:1).padding(.bottom,r.height*0.09+4)});preview.nsImage?.draw(in:r);result.unlockFocus();let png=NSBitmapImageRep(data:result.tiffRepresentation!)!.representation(using:.png,properties:[:])!;try png.write(to:dir.appendingPathComponent("SubCraft-preview.png"));print("SwiftUI layout render written",png.count)
 }
}
