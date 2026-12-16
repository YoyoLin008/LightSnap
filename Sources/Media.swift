import Cocoa
import ScreenCaptureKit
import AVFoundation

private let soundFormat:[String:Any]=[AVFormatIDKey:kAudioFormatMPEG4AAC,AVNumberOfChannelsKey:2,AVSampleRateKey:48000,AVEncoderBitRateKey:160000]
final class Microphone {
    let recorder:AVAudioRecorder
    init() throws {recorder=try AVAudioRecorder(url:folder.appendingPathComponent(fileName("m4a")),settings:soundFormat)}
    static func start(){
        Task { @MainActor in
            guard await AVCaptureDevice.requestAccess(for:.audio) else {alert("请允许麦克风访问。");return}
            do {
                let m=try Microphone()
                guard m.recorder.record() else {throw CocoaError(.fileWriteUnknown)}
                hub.mic=m;hub.status.button?.title=" 🔴 录音"
            } catch {alert(error.localizedDescription)}
        }
    }
    func stop(){
        recorder.stop()
        hub.mic=nil;hub.status.button?.title=""
        NSWorkspace.shared.activateFileViewerSelecting([recorder.url])
    }
}
extension Hub {
    func record(_ display:SCDisplay,_ rect:CGRect,_ ratio:CGFloat,_ sound:Bool){
        guard movie==nil && mic==nil else{return}
        let rec=Movie(sound:sound)
        movie=rec
        status.button?.title=" 准备中"
        Task { @MainActor in
            do {
                let filter=try await liveFilter(display)
                let c=configuration(display,rect,ratio)
                if !sound && prefs.bool(forKey:"mic") {
                    guard await AVCaptureDevice.requestAccess(for:.audio) else {rec.done("麦克风不可用");return}
                    c.captureMicrophone=true
                }
                let height=["1080p":1080,"720p":720][prefs.string(forKey:"quality") ?? ""] ?? 2304
                let k=min(1,4096/CGFloat(c.width),CGFloat(height)/CGFloat(c.height))
                c.width=sound ? 8 : max(2,Int(CGFloat(c.width)*k)/2*2)
                c.height=sound ? 8 : max(2,Int(CGFloat(c.height)*k)/2*2)
                c.minimumFrameInterval=CMTime(value:1,timescale:sound ? 1 : Int32(prefs.integer(forKey:"fps")))
                c.showsCursor=prefs.bool(forKey:"cursor") && !sound
                c.showMouseClicks=prefs.bool(forKey:"clicks") && !sound
                c.capturesAudio=sound || prefs.bool(forKey:"audio")
                c.excludesCurrentProcessAudio=true
                c.sampleRate=48000;c.channelCount=2
                guard self.movie===rec else {return}
                try await rec.begin(filter,c)
            }catch {rec.done(error.localizedDescription)}
        }
    }
}
final class Movie:NSObject,SCStreamDelegate,SCRecordingOutputDelegate,SCStreamOutput {
    let sound:Bool,url:URL
    var stream:SCStream?,output:SCRecordingOutput?
    var writer:AVAssetWriter?,input:AVAssetWriterInput?
    let queue=DispatchQueue(label:"LightSnap.audio")
    var stopping=false
    init(sound:Bool){self.sound=sound;url=folder.appendingPathComponent(fileName(sound ? "m4a" : "mp4"))}
    @MainActor func begin(_ filter:SCContentFilter,_ c:SCStreamConfiguration) async throws {
        let s=SCStream(filter:filter,configuration:c,delegate:self)
        stream=s
        if sound {
            let w=try AVAssetWriter(outputURL:url,fileType:.m4a)
            let a=AVAssetWriterInput(mediaType:.audio,outputSettings:soundFormat)
            a.expectsMediaDataInRealTime=true
            w.add(a);writer=w;input=a
            try s.addStreamOutput(self,type:.audio,sampleHandlerQueue:queue)
        } else {
            let opt=SCRecordingOutputConfiguration()
            opt.outputURL=url;opt.outputFileType = .mp4;opt.videoCodecType = .h264
            let out=SCRecordingOutput(configuration:opt,delegate:self)
            output=out
            try s.addRecordingOutput(out)
        }
        try await s.startCapture()
        if hub.movie===self {hub.status.button?.title=sound ? " 🔴 系统音" : " 🔴 录屏"}
    }
    func stream(_ stream:SCStream,didOutputSampleBuffer buffer:CMSampleBuffer,of type:SCStreamOutputType) {
        guard type == .audio,let w=writer,let a=input,buffer.isValid else {return}
        if w.status == .unknown {guard w.startWriting() else{return};w.startSession(atSourceTime:buffer.presentationTimeStamp)}
        if w.status == .writing && a.isReadyForMoreMediaData {_=a.append(buffer)}
    }
    func stream(_ stream:SCStream,didStopWithError error:Error){done(error.localizedDescription)}
    func recordingOutput(_ recordingOutput:SCRecordingOutput,didFailWithError error:Error){done(error.localizedDescription)}
    func recordingOutputDidFinishRecording(_ recordingOutput:SCRecordingOutput){done(nil)}
    func stop(){
        guard !stopping else{return}
        stopping=true
        guard let s=stream else {done("已取消");return}
        hub.status.button?.title=" 正在保存"
        s.stopCapture {error in
            if let error {self.done(error.localizedDescription);return}
            if self.sound {
                self.queue.async {
                    guard let w=self.writer,w.status == .writing else {self.done("没有捕获音频");return}
                    self.input?.markAsFinished()
                    w.finishWriting {self.done(w.error?.localizedDescription)}
                }
            }
        }
    }
    func done(_ message:String?){
        DispatchQueue.main.async {
            guard hub.movie===self else {return}
            hub.movie=nil;hub.status.button?.title=""
            self.output=nil
            if message != nil {self.stream?.stopCapture(completionHandler:{_ in})}
            self.stream=nil
            if let message {alert(message);return}
            NSWorkspace.shared.activateFileViewerSelecting([self.url])
            if !self.sound && prefs.bool(forKey:"gif") {
                let proc=Process()
                proc.executableURL=URL(fileURLWithPath:FileManager.default.isExecutableFile(atPath:"/opt/homebrew/bin/ffmpeg") ? "/opt/homebrew/bin/ffmpeg" : "/usr/local/bin/ffmpeg")
                proc.arguments=["-nostdin","-n","-i",self.url.path,"-vf","fps=12,scale='min(960,iw)':-1:flags=lanczos",self.url.deletingPathExtension().appendingPathExtension("gif").path]
                proc.terminationHandler={p in if p.terminationStatus != 0 {DispatchQueue.main.async{alert("GIF 导出失败，MP4 已保存。")}}}
                do {try proc.run()}catch{alert("无法启动 ffmpeg，已保留 MP4。")}
            }
        }
    }
}
