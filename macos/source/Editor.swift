import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
struct History {var cues:[Cue];var style:Look;var selected:UUID?}
@MainActor final class Editor:ObservableObject {
 let speech=SpeechEngine()
 @Published var rows=example
 @Published var selected:UUID?=example[2].id
 @Published var time=8.0; @Published var duration=20.0; @Published var ratio=16.0/9
 @Published var movie:URL?; @Published var style=Look()
 @Published var playing=false; @Published var busy=false; @Published var loading=false; @Published var loadingNote="正在打开…"; @Published var dirty=false
 @Published var message=""; @Published var hasError=false; @Published var saveInfo=""; @Published var frames=[NSImage]()
 @Published var history=[History](); @Published var future=[History]()
 let player=AVPlayer();private var observer:Any?;private var task:Task<Void,Never>?
 var title:String {movie?.lastPathComponent=="Lake.mp4" && movie==Bundle.main.url(forResource:"Lake",withExtension:"mp4") ? "湖畔暮色 · 示例":movie?.deletingPathExtension().lastPathComponent ?? "未命名"}
 var active:Cue? {rows.first{$0.start<=time && time<$0.end}}
 var index:Int? {rows.firstIndex{$0.id==selected}}
 var snapshot:History {History(cues:rows,style:style,selected:selected)}
 func mark(){history.append(snapshot);if history.count>60 {history.removeFirst()};future=[];dirty=true;saveInfo=""}
 func undo(_ redo:Bool=false){guard let s=redo ? future.popLast():history.popLast() else{return};if redo{history.append(snapshot)}else{future.append(snapshot)};rows=s.cues;style=s.style;selected=s.selected;dirty=true;saveInfo="";if let i=index{seek(rows[i].start)}}
 func fail(_ m:String){message=m;hasError=true}
 func begin(){guard observer==nil else{return};observer=player.addPeriodicTimeObserver(forInterval:CMTime(seconds:1.0/24,preferredTimescale:600),queue:.main){[weak self] tm in
 MainActor.assumeIsolated{guard let self,self.playing else{return};self.time=tm.seconds;if let c=self.active{self.selected=c.id};if self.time>=self.duration-0.03{self.pause();self.time=self.duration}}
 };if let demo=Bundle.main.url(forResource:"Lake",withExtension:"mp4"){loadMovie(demo,demo:true)} }
 func pause(){player.pause();playing=false}
 func toggle(){guard movie != nil else{return};if playing{pause()}else{if time>=duration-0.04{seek(0)};playing=true;player.play()}}
 func seek(_ s:Double){time=min(duration,max(0,s));player.seek(to:CMTime(seconds:time,preferredTimescale:60000),toleranceBefore:.zero,toleranceAfter:.zero)}
 func select(_ c:Cue){pause();selected=c.id;seek(c.start+min(0.02,(c.end-c.start)/2))}
 func step(_ delta:Int){guard !rows.isEmpty else{return};select(rows[max(0,min(rows.count-1,(index ?? 0)+delta))])}
 func confirm()->Bool{guard dirty else{return true};let box=NSAlert();box.messageText="放弃尚未保存的修改？";box.informativeText="请先导出字幕文件。打开新视频将清空当前字幕。";box.addButton(withTitle:"取消");box.addButton(withTitle:"放弃修改");return box.runModal()==NSApplication.ModalResponse.alertSecondButtonReturn}
 func choose(_ subs:Bool){pause();let p=NSOpenPanel();p.allowsMultipleSelection=false;p.canChooseDirectories=false;p.allowedContentTypes=subs ? ["srt","vtt"].compactMap{UTType(filenameExtension:$0)}:([.movie]+["webm","mkv","avi","flv","ts"].compactMap{UTType(filenameExtension:$0)});p.prompt=subs ? "导入字幕":"打开视频";if p.runModal() == .OK,let u=p.url{ if subs{loadSubs(u)}else if confirm(){loadMovie(u)}}}
 func loadMovie(_ u:URL,demo:Bool=false){pause();loading=true;loadingNote="正在打开…";task?.cancel();task=Task {do{
 var a=AVURLAsset(url:u);var len=0.0
 do{len=try await probeMovie(a)}catch{if demo{throw error};loadingNote="正在转换视频（VP9 / WebM 等）…";let proxy=try await Task.detached(priority:.userInitiated){try ensurePreviewProxy(u)}.value;a=AVURLAsset(url:proxy);len=try await probeMovie(a)}
 guard let tr=try await a.loadTracks(withMediaType:.video).first else{throw Issue("无法播放这个视频。")};let sz=try await tr.load(.naturalSize);let transform=try await tr.load(.preferredTransform);let size=sz.applying(transform);try Task.checkCancellation();ratio=abs(size.width/size.height);if !ratio.isFinite || ratio<=0{ratio=16.0/9};movie=u;duration=len;rows=demo ? example:[];selected=demo ? example[2].id:nil;dirty=false;history=[];future=[];frames=[];saveInfo="";player.replaceCurrentItem(with:AVPlayerItem(asset:a));seek(demo ? 8:0);loading=false
 let thumb=AVAssetImageGenerator(asset:a);thumb.appliesPreferredTrackTransform=true;thumb.maximumSize=CGSize(width:200,height:112)
 for n in 0..<16 {if Task.isCancelled {return};if let cg=try? await thumb.image(at:CMTime(seconds:len*(Double(n)+0.5)/16,preferredTimescale:600)).image,!Task.isCancelled {frames.append(NSImage(cgImage:cg,size:.zero))}}
 }catch{if !Task.isCancelled{loading=false;fail(error.localizedDescription)}}}}
 func probeMovie(_ a:AVURLAsset) async throws->Double{let len=try await a.load(.duration).seconds;guard let _=try await a.loadTracks(withMediaType:.video).first,try await a.load(.isPlayable),len.isFinite,len>0 else{throw Issue("无法播放这个视频，请尝试其他格式。")};return len}
 func loadSubs(_ u:URL){do{guard let input=parseSubs(try String(contentsOf:u,encoding:.utf8)) else{throw Issue("未找到有效的 UTF-8 SRT / VTT 字幕。")};guard input.last!.end<=duration+0.1 else{throw Issue("字幕时长超过视频。请先打开对应视频。")};guard !zip(input,input.dropFirst()).contains(where:{$0.0.end>$0.1.start}) else{throw Issue("字幕存在时间重叠，请先校正后再导入。")};mark();rows=input;select(input[0]);saveInfo="已导入 \(rows.count) 条"}catch{fail(error.localizedDescription)}}
 func add(){pause();var start=time;if let c=active{start=c.end};let stop=min(duration,rows.first(where:{$0.start>=start})?.start ?? duration,start+3);guard stop-start>=0.1 else{fail("这里没有空位，请移动到空白处或缩短已有字幕。");return};let c=Cue(start,stop,"新字幕");mark();rows.append(c);rows.sort{$0.start<$1.start};select(c)}
 func remove(){guard let i=index else{return};pause();mark();rows.remove(at:i);if rows.isEmpty {selected=nil}else{select(rows[min(i,rows.count-1)])}}
 func update(_ c:Cue)->Bool{guard let i=rows.firstIndex(where:{$0.id==c.id}),!c.lines.isEmpty,c.start>=0,c.end>c.start,c.end<=duration+0.001,(i==0 || c.start>=rows[i-1].end),(i+1==rows.count || c.end<=rows[i+1].start) else{return false};mark();rows[i]=c;select(c);return true}
 func applySpeech(_ cues:[Cue],summary:String){guard !cues.isEmpty else{return};pause();mark();rows=cues;selected=cues.first?.id;seek(cues.first?.start ?? 0);dirty=true;saveInfo=summary}
 func save(_ ext:String){pause();guard let movie,!rows.isEmpty,!busy else{return};let panel=NSSavePanel();panel.nameFieldStringValue=title+"-字幕."+ext;panel.allowedContentTypes=[UTType(filenameExtension:ext) ?? .data];panel.canCreateDirectories=true;panel.prompt="导出";guard panel.runModal() == .OK,let dest=panel.url else{return};guard dest.standardizedFileURL != movie.standardizedFileURL else{fail("不能覆盖原视频");return};let body=encode(rows,format:ext=="mp4" ? "ass":ext,style:style,aspect:ratio)
 if ext=="mp4" {busy=true;Task {do{try await Task.detached(priority:.userInitiated){try renderVideo(movie,dest,body)}.value;saveInfo="已导出 MP4";NSWorkspace.shared.activateFileViewerSelecting([dest])}catch{fail(error.localizedDescription)};busy=false}}
 else {do{try body.write(to:dest,atomically:true,encoding:.utf8);saveInfo="已导出 "+ext.uppercased();if ext=="srt" || ext=="vtt"{dirty=false}}catch{fail(error.localizedDescription)}}
 }
}
