import Cocoa
import Vision
import SwiftUI
import Translation

func decorate(_ img:CGImage,_ shell:Bool)->CGImage {
    let pad:CGFloat=shell ? max(16,CGFloat(img.width)*0.021) : 0
    let w=CGFloat(img.width),h=CGFloat(img.height)
    let inset=pad*3+34
    return raster(Int(w+inset*2),Int(h+inset*2)) {ctx in
        let r=CGRect(x:inset,y:inset,width:w,height:h)
        ctx.saveGState()
        ctx.setShadow(offset:CGSize(width:0,height:-7),blur:22,color:NSColor.black.withAlphaComponent(0.47).cgColor)
        if !shell {
            ctx.beginTransparencyLayer(auxiliaryInfo:nil)
            NSBezierPath(roundedRect:r,xRadius:22,yRadius:22).addClip()
            ctx.draw(img,in:r)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
            return
        }
        roundBox(r.insetBy(dx:-pad,dy:-pad),pad*0.77,.black)
        ctx.restoreGState()
        if shell {
            roundBox(CGRect(x:17,y:inset-pad*1.45,width:w+2*inset-34,height:pad*0.55),pad/4,.lightGray)
            roundBox(CGRect(x:inset+w*0.41,y:inset-pad*1.25,width:w*0.18,height:pad*0.35),pad/6,.darkGray)
        }
        NSBezierPath(roundedRect:r,xRadius:shell ? 8 : 22,yRadius:shell ? 8 : 22).addClip()
        ctx.draw(img,in:r)
    }
}
private struct ReadingProgress: View {
    @AppStorage(AppLanguage.key) private var language: AppLanguage = .system
    var body: some View {
        ProgressView(tr("正在本机识别…", "Recognizing text on this Mac…"))
            .frame(width: 640, height: 430)
            .environment(\.locale, language.locale)
    }
}

struct Reader:View {
    @AppStorage(AppLanguage.key) private var language: AppLanguage = .system
    @State var content:String
    @State var config:TranslationSession.Configuration?
    @State var result=""
    @State private var translating = false
    @State private var translationError: String?

    @ViewBuilder private var textActions: some View {
        SwiftUI.Button(tr("复制文字", "Copy Text")) { copyText(content) }
            .keyboardShortcut(.defaultAction).disabled(content.isEmpty)
        SwiftUI.Button(tr("去掉换行", "Remove Line Breaks")) { content=content.replacingOccurrences(of:"\n",with:" ") }
        SwiftUI.Button(tr("继续截图", "New Capture")) { hub.ocrWindow?.orderOut(nil);hub.capture("select") }
    }
    private var translationActions: some View {
        ForEach(["zh-Hans","en"],id:\.self){lang in
            SwiftUI.Button(lang=="en" ? tr("译成英语", "To English") : tr("译成中文", "To Chinese")){
                result=""
                translationError=nil
                translating=true
                if config?.target == Locale.Language(identifier:lang) {config?.invalidate()}
                else {config = .init(source:nil,target:Locale.Language(identifier:lang))}
            }
            .disabled(translating || content.isEmpty)
        }
    }

    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Text(tr("文字识别", "Recognized Text")).font(.title2.bold())
            TextEditor(text:$content).font(.system(size:15)).padding(7).background(Color(nsColor:.textBackgroundColor)).cornerRadius(9)
                .overlay(alignment:.topLeading) {
                    if content.isEmpty {
                        Text(tr("没有识别到文字或二维码。", "No text or QR codes found."))
                            .foregroundStyle(.secondary).padding(12).allowsHitTesting(false)
                    }
                }
            ViewThatFits(in: .horizontal) {
                HStack { textActions; Spacer(); translationActions }
                VStack(alignment: .leading) {
                    HStack { textActions }
                    HStack { translationActions }
                }
            }
            if translating {
                ProgressView(tr("翻译中…", "Translating…")).controlSize(.small)
            } else if let translationError {
                Text(tr("无法翻译。请检查语言包和原文语言。\n", "Check the source language and installed language packs.\n") + translationError)
                    .foregroundStyle(.secondary)
            } else if !result.isEmpty {
                TextEditor(text:$result).font(.system(size:15)).padding(7)
                SwiftUI.Button(tr("复制翻译", "Copy Translation")){copyText(result)}
            }
        }.padding(20).frame(minWidth:560,minHeight:340)
        .environment(\.locale, language.locale)
        .translationTask(config){session in
            do {result=try await session.translate(content).targetText}
            catch {translationError=error.localizedDescription}
            translating=false
        }
    }
}
extension Hub {
    func pin(_ img:CGImage, at rect:CGRect? = nil, on display:NSScreen? = nil){
        let p=Pin(img, at:rect, on:display ?? screen)
        pins.append(p)
        pinLibrary.removeAll{$0===img}
        pinLibrary.insert(img,at:0)
        while pinLibrary.count>18 || (pinLibrary.count>1 && pinLibrary.reduce(0,{$0+$1.width*$1.height})>65_000_000) {pinLibrary.removeLast()}
        p.orderFrontRegardless()
        p.surface.showPinFeedback()
    }
    func recognize(_ img:CGImage){
        let p=NSWindow(contentRect:CGRect(x:0,y:0,width:640,height:430),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        p.isReleasedWhenClosed=false;p.title=tr("LightSnap   ·   识别与翻译","LightSnap   ·   Text & Translation")
        p.contentView=NSHostingView(rootView:ReadingProgress())
        ocrWindow?.close();ocrWindow=p;p.center();NSApp.activate();p.makeKeyAndOrderFront(nil)
        DispatchQueue.global(qos:.userInitiated).async {
            var text="",codes=[String](),lines=[String]()
            do {
                for y in stride(from:0,to:img.height,by:2600) {
                    let piece=img.rows(y,min(2750,img.height-y))
                    let scan=VNDetectBarcodesRequest()
                    let read=VNRecognizeTextRequest()
                    read.recognitionLevel = .accurate
                    read.recognitionLanguages=["zh-Hans","en-US","zh-Hant"]
                    read.usesLanguageCorrection=true
                    try VNImageRequestHandler(cgImage:piece).perform([scan,read])
                    for code in scan.results ?? [] {
                        if let value=code.payloadStringValue,!codes.contains(value){codes.append(value)}
                    }
                    for observation in read.results ?? [] {
                        let mid=(1-observation.boundingBox.midY)*CGFloat(piece.height)
                        if (y>0 && mid<75) || (y+2750<img.height && mid>=2675) {continue}
                        if let line=observation.topCandidates(1).first?.string {lines.append(line)}
                    }
                }
                text=(codes+lines).joined(separator:"\n")
            }catch{text=error.localizedDescription}
            let output=text
            DispatchQueue.main.async {p.contentView=NSHostingView(rootView:Reader(content:output))}
        }
    }
}
