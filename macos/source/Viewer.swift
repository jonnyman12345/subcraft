import SwiftUI
import AVFoundation
import AppKit
extension Color {
 init(rgb:String) {let v=UInt64(rgb,radix:16) ?? 0;self.init(red:Double(v>>16)/255,green:Double(v>>8&255)/255,blue:Double(v&255)/255)}
 static let base=Color(rgb:"191B20"),surface=Color(rgb:"212329"),dim=Color(rgb:"A5ABB7"),line=Color.white.opacity(0.095),blueInk=Color(rgb:"66ADFF"),focus=Color(rgb:"213B59")
}
struct Tool:View {
 let icon:String;let help:String;let action:()->Void
 init(_ icon:String,_ help:String,_ action:@escaping ()->Void){self.icon=icon;self.help=help;self.action=action}
 var body:some View{Button(action:action){Image(systemName:icon).font(.system(size:14,weight:.medium)).frame(width:27,height:26).contentShape(Rectangle())}.buttonStyle(.plain).help(help).accessibilityLabel(help)}
}
final class PlayerSurface:NSView {let av=AVPlayerLayer();override init(frame:NSRect){super.init(frame:frame);wantsLayer=true;layer=av;av.videoGravity = .resizeAspect};required init?(coder:NSCoder){fatalError()}}
struct Surface:NSViewRepresentable {var player:AVPlayer;func makeNSView(context:Context)->PlayerSurface{let v=PlayerSurface(frame:.zero);v.av.player=player;return v};func updateNSView(_ v:PlayerSurface,context:Context){v.av.player=player}}
struct Viewer:View {
 @ObservedObject var e:Editor;@State var visible=true
 var body:some View{VStack(spacing:0){HStack(spacing:9){Image(systemName:"play.rectangle");Text("预览").fontWeight(.medium);Spacer();Text(e.title).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.dim);Spacer();Tool(visible ? "captions.bubble.fill":"captions.bubble","显示或隐藏字幕"){visible.toggle()}.foregroundStyle(visible ? Color.blueInk:Color.dim)}.padding(.horizontal,16).frame(height:45)
 GeometryReader {g in let width=min(g.size.width,g.size.height*e.ratio);let h=width/e.ratio;let size=h/1080*e.style.pt*min(1,e.ratio/1.3)
 ZStack(alignment:.bottom){Surface(player:e.player).frame(width:width,height:h)
 if visible,let c=e.active {VStack(spacing:4){Text(c.text).font(e.style.serif ? .custom("Songti SC",size:size):.system(size:size,weight:e.style.bold ? .semibold:.regular)).foregroundStyle(Color(rgb:Look.colors[e.style.color]));if !c.sub.isEmpty{Text(c.sub).font(.system(size:size*0.68))}}.foregroundStyle(.white).multilineTextAlignment(.center).shadow(color:.black,radius:2,y:1).padding(.vertical,4).padding(.horizontal,9).background(e.style.box ? Color.black.opacity(0.68):.clear).frame(maxWidth:width*0.92).padding(.bottom,h*e.style.margin/100)}
 }.frame(width:width,height:h).clipped().position(x:g.size.width/2,y:g.size.height/2)}.background(Color.black).contentShape(Rectangle()).onTapGesture{e.toggle()}
 HStack(spacing:3){Text(stamp(e.time,"vtt")).foregroundStyle(Color.blueInk);Text(" / "+stamp(e.duration,"short")).foregroundStyle(Color.dim);Spacer();Tool("backward.end.fill","上一条"){e.step(-1)};Button{e.toggle()} label:{Image(systemName:e.playing ? "pause.fill":"play.fill").font(.system(size:18)).frame(width:40,height:34)}.buttonStyle(.plain).keyboardShortcut(.space,modifiers:[]);Tool("forward.end.fill","下一条"){e.step(1)};Spacer();Text("播放速度").font(.caption).foregroundStyle(Color.dim);Menu(String(format:"%g×",e.player.defaultRate)){ForEach([0.5,0.75,1,1.25,1.5,2],id:\.self){rate in Button(String(format:"%g×",rate)){e.player.defaultRate=Float(rate);if e.playing{e.player.rate=Float(rate)};e.objectWillChange.send()}}}.frame(width:63)}.font(.system(size:11,design:.monospaced)).padding(.horizontal,15).frame(height:56)
 }.background(Color.base)}
}
struct Timeline:View {
 @ObservedObject var e:Editor
 var body:some View{VStack(spacing:7){HStack{Label("时间轴",systemImage:"timeline.selection").fontWeight(.medium);Text("拖动定位").font(.caption).foregroundStyle(Color.dim);Spacer();Text(stamp(e.time,"vtt")).monospacedDigit().foregroundStyle(Color.blueInk)}.frame(height:26)
 GeometryReader {geo in let w=geo.size.width;let scale=w/max(e.duration,0.001)
 ZStack(alignment:.topLeading){VStack(spacing:6){HStack(spacing:0){ForEach(0..<11,id:\.self){n in if n>0{Spacer()};Text(stamp(e.duration*Double(n)/10,"short")).font(.system(size:10,design:.monospaced)).foregroundStyle(Color.dim)}}.frame(height:16)
 HStack(spacing:1){ForEach(e.frames.indices,id:\.self){i in Image(nsImage:e.frames[i]).resizable().scaledToFill().frame(width:max(1,(w-15)/16),height:43).clipped()};Spacer(minLength:0)}.frame(width:w,height:43).background(Color.black).clipShape(RoundedRectangle(cornerRadius:5))
 ZStack(alignment:.leading){Color.black.opacity(0.21);ForEach(e.rows){c in let width=max(1,(c.end-c.start)*scale-2);Text(c.text).font(.system(size:11)).lineLimit(1).padding(.horizontal,width>18 ? 8:0).frame(width:width,height:30,alignment:.leading).background(c.id==e.selected ? Color(rgb:"2573CF"):Color(rgb:"304969")).clipShape(RoundedRectangle(cornerRadius:4)).offset(x:c.start*scale)}}.frame(height:30)}
 Rectangle().fill(.white).frame(width:1.5,height:106).overlay(alignment:.top){Image(systemName:"bookmark.fill").foregroundStyle(.white).font(.system(size:12)).offset(y:-1)}.shadow(color:.black.opacity(0.45),radius:2).offset(x:min(w-1,e.time*scale))
 }.clipped().contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged{v in e.pause();e.seek(v.location.x/scale);e.selected=e.active?.id})
 }.frame(height:107)}.padding(.horizontal,19).padding(.vertical,12).background(Color.base)}
}
