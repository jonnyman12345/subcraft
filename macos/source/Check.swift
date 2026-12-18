import Foundation
@main struct Check {
 static func main() throws {
 let folder=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
 for kind in ["srt","vtt","ass"] {
 let data=encode(example,format:kind,style:Look(),aspect:16.0/9)
 try data.write(to:folder.appendingPathComponent("sample."+kind),atomically:true,encoding:.utf8)
 if kind != "ass" {guard let clips=parseSubs(data),clips.count==6,clips[2].start==6.9,clips[2].text=="湖面上，只剩下两片白帆。",clips.last?.end==20 else {fatalError("roundtrip")};print(kind,clips.count,clips[2].text,clips[2].sub)}else{try renderVideo(URL(fileURLWithPath:CommandLine.arguments[2]),folder.appendingPathComponent("example.mp4"),data);print("Rendered")}
 };precondition(parseSubs("00:00:09,100 --> 00:00:08,100\n倒序")==nil);precondition(stamp(59.9999)=="00:01:00,000");print("Checks OK")
 }
}
