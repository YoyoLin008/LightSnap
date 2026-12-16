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
struct Reader:View {
    @State var content:String
    @State var config:TranslationSession.Configuration?
    @State var result=""
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Text("文字识别").font(.title2.bold())
            TextEditor(text:$content).font(.system(size:15)).padding(7).background(Color(nsColor:.textBackgroundColor)).cornerRadius(9)
            HStack {
                SwiftUI.Button("复制文字"){copyText(content)}.keyboardShortcut(.defaultAction)
                SwiftUI.Button("去掉换行"){content=content.replacingOccurrences(of:"\n",with:" ")}
                SwiftUI.Button("继续截图"){hub.ocrWindow?.orderOut(nil);hub.capture("select")}
                Spacer()
                ForEach(["zh-Hans","en"],id:\.self){lang in
                    SwiftUI.Button(lang=="en" ? "译成英语" : "译成中文"){
                        result="翻译中…"
                        if config?.target == Locale.Language(identifier:lang) {config?.invalidate()}
                        else {config = .init(source:nil,target:Locale.Language(identifier:lang))}
                    }
                }
            }
            if !result.isEmpty {
                TextEditor(text:$result).font(.system(size:15)).padding(7)
                SwiftUI.Button("复制翻译"){copyText(result)}
            }
        }.padding(20).frame(minWidth:560,minHeight:340)
        .translationTask(config){session in
            do {result=try await session.translate(content).targetText}
            catch {result="无法翻译。请检查语言包和原文语言。\n"+error.localizedDescription}
        }
    }
}
extension Hub {
    func pin(_ img:CGImage){
        let p=Pin(img)
        pins.append(p)
        pinLibrary.removeAll{$0===img}
        pinLibrary.insert(img,at:0)
        while pinLibrary.count>18 || (pinLibrary.count>1 && pinLibrary.reduce(0,{$0+$1.width*$1.height})>65_000_000) {pinLibrary.removeLast()}
        p.orderFrontRegardless()
    }
    func recognize(_ img:CGImage){
        let p=NSWindow(contentRect:CGRect(x:0,y:0,width:640,height:430),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        p.isReleasedWhenClosed=false;p.title="LightSnap   ·   识别与翻译"
        p.contentView=NSHostingView(rootView:ProgressView("正在本机识别…").frame(width:640,height:430))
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
                if text.isEmpty {text="没有识别到文字或二维码。"}
            }catch{text=error.localizedDescription}
            let output=text
            DispatchQueue.main.async {p.contentView=NSHostingView(rootView:Reader(content:output))}
        }
    }
}
