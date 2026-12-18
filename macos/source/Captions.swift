import Foundation
struct Cue: Identifiable, Equatable {
 var id = UUID(); var start: Double; var end: Double; var text: String; var sub: String = ""
 init(_ start:Double,_ end:Double,_ text:String,_ sub:String = "") {self.start=start; self.end=end; self.text=text; self.sub=sub}
 var lines:[String] { [text,sub].map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty} }
}
let example = [Cue(0,3.3,"翻过山口，风停了。","The wind died down beyond the pass."),Cue(3.5,6.7,"暮色沿着山脊慢慢落下。","Dusk settled along the ridge."),Cue(6.9,10.4,"湖面上，只剩下两片白帆。","Only two sails remained on the lake."),Cue(10.6,13.8,"我们把车停在路边。","We pulled over by the water."),Cue(14,16.9,"谁也没说要赶路。","Neither of us was in a hurry."),Cue(17.1,20,"直到最后一束光消失。","We stayed until the last light faded.")]
func stamp(_ time:Double,_ kind:String="srt")->String {
 let scale = kind=="ass" ? 100:1000, u = Int((max(0,time)*Double(scale)).rounded()), t=u/scale
 if kind=="short" { return String(format:"%02d:%02d",t/60,t%60) }
 return String(format:kind=="ass" ? "%d:%02d:%02d.%02d" : (kind=="srt" ? "%02d:%02d:%02d,%03d":"%02d:%02d:%02d.%03d"),t/3600,t/60%60,t%60,u%scale)
}
func parseTime(_ input:String)->Double? {
 let fields=input.replacingOccurrences(of:",",with:".").split(separator:":",omittingEmptySubsequences:false)
 guard !fields.isEmpty, fields.count<=3 else{return nil}; var time=0.0
 for (i,v) in fields.enumerated(){guard let f=Double(v), f.isFinite,f>=0,(i==0 || f<60) else{return nil};time=time*60+f};return time<360000 ? time:nil
}
func parseSubs(_ string:String) -> [Cue]? {
 var cues=[Cue]()
 let clean=string.replacingOccurrences(of:"\u{feff}",with:"").replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n").replacingOccurrences(of:"\n[ \\t]*\n+",with:"\n\n",options:.regularExpression)
 for block in clean.components(separatedBy:"\n\n") {
 let lines=block.components(separatedBy:"\n"); guard let i=lines.firstIndex(where:{$0.contains("-->")}) else {continue}
 let pair=lines[i].components(separatedBy:"-->").map{$0.trimmingCharacters(in:.whitespaces)}
 guard pair.count==2,let a=parseTime(pair[0]),let last=pair[1].split(separator:" ").first,let b=parseTime(String(last)),b>a else{return nil}
 let words=lines.dropFirst(i+1).filter{!$0.trimmingCharacters(in:.whitespaces).isEmpty};guard let first=words.first else {return nil};cues.append(Cue(a,b,first,words.dropFirst().joined(separator:"\n")))
 };return cues.isEmpty ? nil:cues.sorted{$0.start<$1.start}
}
struct Look:Equatable {
 var pt=54.0;var margin=9.0;var color=0;var box=false;var bold=true;var serif=false
 static let names=["电影白","暖阳黄","演讲底板","文艺宋体"]
 static let styles=[Look(),Look(pt:60,color:1),Look(pt:49,box:true,bold:false),Look(pt:54,margin:12,bold:false,serif:true)]
 static let colors=["FFFFFF","FFDC74","9AE9E0","F9B695"]
}
func encode(_ rows:[Cue],format:String,style:Look,aspect:Double)->String {
 if format != "ass" {return (format=="vtt" ? "WEBVTT\n\n":"")+rows.enumerated().map{i,c in "\(i+1)\n\(stamp(c.start,format)) --> \(stamp(c.end,format))\n"+c.lines.joined(separator:"\n")+"\n"}.joined(separator:"\n")}
 let col=Look.colors[style.color];let bgr=String(col.suffix(2))+String(col.dropFirst(2).prefix(2))+String(col.prefix(2))
 let size=Int(style.pt*min(1,aspect/1.3));let w=Int((1080*aspect).rounded());let side=Int(Double(w)*0.05)
 var s="""
 [Script Info]
 ScriptType: v4.00+
 PlayResX: \(w)
 PlayResY: 1080
 ScaledBorderAndShadow: yes
 WrapStyle: 0
 [V4+ Styles]
 Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
 Style: Main,\(style.serif ? "Songti SC":"PingFang SC"),\(size),&H00\(bgr),&H00FFFFFF,\(style.box ? "&H55000000":"&H30000000"),&H80000000,\(style.bold ? -1:0),0,0,0,100,100,0,0,\(style.box ? "3,7,0":"1,2,1"),2,\(side),\(side),\(Int(style.margin*10.8)),1
 [Events]
 Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
 """+"\n"
 for c in rows {let words=c.lines.map{$0.replacingOccurrences(of:"{",with:"｛").replacingOccurrences(of:"}",with:"｝").replacingOccurrences(of:"\\",with:"＼").replacingOccurrences(of:"\n",with:"\\N")};s+="Dialogue: 0,\(stamp(c.start,"ass")),\(stamp(c.end,"ass")),Main,,0,0,0,,"+words.joined(separator:"\\N{\\fs\(Int(Double(size)*0.68))\\c&HFFFFFF&\\b0}")+"\n"};return s
}
