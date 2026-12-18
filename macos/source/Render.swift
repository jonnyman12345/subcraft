import Foundation
struct Issue:LocalizedError {let message:String;init(_ m:String){message=m};var errorDescription:String?{message}}
func renderVideo(_ video:URL, _ output:URL, _ captions:String) throws {
 let fs=FileManager.default
 guard let path=["/opt/homebrew/bin/ffmpeg","/usr/local/bin/ffmpeg"].first(where:{fs.isExecutableFile(atPath:$0)}) else{throw Issue("本机未找到 FFmpeg。可以先导出 ASS 样式字幕。")}
 guard video.resolvingSymlinksInPath() != output.resolvingSymlinksInPath(),!fs.fileExists(atPath:output.path) else{throw Issue("请选择新文件名，避免覆盖已有视频。")}
 let dir=fs.temporaryDirectory.appendingPathComponent("SubCraft-"+UUID().uuidString,isDirectory:true);try fs.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? fs.removeItem(at:dir)}
 try captions.write(to:dir.appendingPathComponent("captions.ass"),atomically:true,encoding:.utf8)
 let temp=dir.appendingPathComponent("render.mp4");let p=Process();p.currentDirectoryURL=dir;p.executableURL=URL(fileURLWithPath:path);p.arguments=["-nostdin","-v","error","-n","-i",video.path,"-map","0:v:0","-map","0:a:0?","-vf","ass=captions.ass,pad=ceil(iw/2)*2:ceil(ih/2)*2","-c:v","libx264","-preset","fast","-crf","19","-pix_fmt","yuv420p","-c:a","aac","-b:a","192k","-movflags","+faststart",temp.path];let err=Pipe();p.standardError=err;try p.run();let data=err.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit();guard p.terminationStatus==0 else{throw Issue("视频导出失败："+String(decoding:data.prefix(350),as:UTF8.self))};try fs.moveItem(at:temp,to:output)
}
func ffmpegExecutable()->String? {
 let fs=FileManager.default
 return ["/opt/homebrew/bin/ffmpeg","/usr/local/bin/ffmpeg"].first(where:{fs.isExecutableFile(atPath:$0)})
}
func previewProxyURL(for source:URL)->URL {
 let fm=FileManager.default
 let dir=fm.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("SubCraft/Proxy",isDirectory:true)
 try? fm.createDirectory(at:dir,withIntermediateDirectories:true)
 var h:UInt64=0xcbf29ce484222325
 let attrs=try? fm.attributesOfItem(atPath:source.path)
 let size=(attrs?[.size] as? NSNumber)?.int64Value ?? 0
 let mtime=(attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
 for b in "\(source.path)|\(size)|\(Int(mtime))".utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
 return dir.appendingPathComponent(String(format:"%016llx.mp4",h))
}
func ensurePreviewProxy(_ source:URL) throws -> URL {
 let fm=FileManager.default
 let out=previewProxyURL(for:source)
 if fm.fileExists(atPath:out.path) {return out}
 guard let ffmpeg=ffmpegExecutable() else {throw Issue("本机未找到 FFmpeg，无法转换这个视频格式。")}
 let tmp=out.deletingLastPathComponent().appendingPathComponent(out.lastPathComponent+".\(UUID().uuidString).tmp.mp4")
 let p=Process();p.executableURL=URL(fileURLWithPath:ffmpeg)
 p.arguments=["-nostdin","-v","error","-y","-i",source.path,"-map","0:v:0","-map","0:a:0?","-c:v","libx264","-preset","veryfast","-crf","21","-pix_fmt","yuv420p","-c:a","aac","-b:a","160k","-movflags","+faststart",tmp.path]
 let err=Pipe();p.standardError=err
 do {try p.run()} catch {throw Issue("无法启动 FFmpeg：\(error.localizedDescription)")}
 let data=err.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit()
 guard p.terminationStatus==0,fm.fileExists(atPath:tmp.path) else {try? fm.removeItem(at:tmp);throw Issue("视频转换失败："+String(decoding:data.prefix(300),as:UTF8.self))}
 if fm.fileExists(atPath:out.path) {try? fm.removeItem(at:out)}
 do {try fm.moveItem(at:tmp,to:out)} catch {try? fm.removeItem(at:tmp);throw error}
 return out
}
