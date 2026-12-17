// ArnoConvert: piccolo aiutante di ARNOCUT Prova.
// Chrome su Catalina non mostra i video HEVC dell'iPhone: questo programma li riceve dalla pagina (solo su questo Mac, 127.0.0.1),
// li converte in MP4 H.264 con il motore video di macOS e li restituisce. Niente esce dal computer.
import AVFoundation
import Foundation
import VideoToolbox

let PORTA: UInt16 = 47821
let VERSIONE = 4
let ORIGINE = "https://maarnone52-oss.github.io"
signal(SIGPIPE, SIG_IGN)

final class Lavoro { var stato = "attesa"; var p = 0.0; var msg = ""; var modo = ""; var note = ""; var fase = ""; var dubbio = false; var annulla = false; let src: URL; let dst: URL
  init(_ s: URL, _ d: URL) { src = s; dst = d } }
let lucchetto = NSLock()
var lavori: [String: Lavoro] = [:]
var ultimo = DispatchTime.now().uptimeNanoseconds
func con<T>(_ f: () -> T) -> T { lucchetto.lock(); defer { lucchetto.unlock() }; return f() }
let coda = DispatchQueue(label: "conversioni")
let cartella = FileManager.default.temporaryDirectory.appendingPathComponent("ArnoConvert", isDirectory: true)

struct Guasto: Error { let m: String; init(_ m: String) { self.m = m } }

// ---------- conversione ----------
/* Su alcuni Mac (Catalina, schede grafiche Intel) una delle strade del motore video perde i colori. Per questo ce ne sono tre:
   si prova ognuna su un secondo di filmato, si confrontano i colori con l'originale e si usa la prima che li rispetta. */
let MODI = ["composizione", "esportazione", "composizione, codifica senza scheda grafica"]
// il figlio racconta a che punto è: una riga ogni tanto, così chi lo sorveglia sa che è vivo
let penna = DispatchQueue(label: "penna"); var ultimaRiga = 0.0
func racconta(_ t: String, sempre: Bool = false) { penna.sync { let n = ProcessInfo.processInfo.systemUptime; if sempre || n - ultimaRiga > 0.3 { ultimaRiga = n; print(t); fflush(stdout) } } }

func leggi(_ asset: AVAsset, _ vt: AVAssetTrack, _ dst: URL, _ j: Lavoro, _ limite: Double?, software: Bool) throws {
  let dur = limite.map { CMTime(seconds: min($0, asset.duration.seconds), preferredTimescale: 600) } ?? asset.duration
  let r = CGRect(origin: .zero, size: vt.naturalSize).applying(vt.preferredTransform)   // misura finale: diritta, mai oltre il Full HD
  let w0 = abs(r.width), h0 = abs(r.height)
  guard w0 > 1, h0 > 1 else { throw Guasto("misura del video sconosciuta") }
  let k = min(1, 1920 / max(w0, h0), 1088 / min(w0, h0))
  let W = max(2, (w0 * k / 2).rounded() * 2), H = max(2, (h0 * k / 2).rounded() * 2)
  let n = Double(vt.nominalFrameRate)
  let tab: [(Double, CMTime)] = [(24000.0 / 1001, CMTime(value: 1001, timescale: 24000)), (24, CMTime(value: 1, timescale: 24)), (25, CMTime(value: 1, timescale: 25)),
    (30000.0 / 1001, CMTime(value: 1001, timescale: 30000)), (30, CMTime(value: 1, timescale: 30)), (50, CMTime(value: 1, timescale: 50)), (60000.0 / 1001, CMTime(value: 1001, timescale: 60000)), (60, CMTime(value: 1, timescale: 60))]
  let passo = n <= 0 ? tab[4] : tab.min { abs($0.0 - n) < abs($1.0 - n) }!
  let comp = AVMutableVideoComposition()
  comp.renderSize = CGSize(width: W, height: H); comp.frameDuration = passo.1
  comp.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2; comp.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2; comp.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
  let ins = AVMutableVideoCompositionInstruction(); ins.timeRange = CMTimeRange(start: .zero, duration: asset.duration)
  let li = AVMutableVideoCompositionLayerInstruction(assetTrack: vt)
  li.setTransform(vt.preferredTransform.concatenating(CGAffineTransform(translationX: -r.minX, y: -r.minY)).concatenating(CGAffineTransform(scaleX: W / w0, y: H / h0)), at: .zero)
  ins.layerInstructions = [li]; comp.instructions = [ins]

  let reader = try AVAssetReader(asset: asset)
  if limite != nil { reader.timeRange = CMTimeRange(start: .zero, duration: dur) }
  // BGRA e non 4:2:0: è nel passaggio dei piani del colore che certe schede grafiche sbagliano
  let vo = AVAssetReaderVideoCompositionOutput(videoTracks: [vt], videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
  vo.videoComposition = comp; vo.alwaysCopiesSampleData = false
  guard reader.canAdd(vo) else { throw Guasto("video non leggibile") }
  reader.add(vo)
  var ao: AVAssetReaderTrackOutput?
  if let at = asset.tracks(withMediaType: .audio).first(where: { $0.isDecodable }) ?? asset.tracks(withMediaType: .audio).first {
    let o = AVAssetReaderTrackOutput(track: at, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
    if reader.canAdd(o) { reader.add(o); ao = o }
  }
  try? FileManager.default.removeItem(at: dst)
  let writer = try AVAssetWriter(outputURL: dst, fileType: .mp4)
  writer.shouldOptimizeForNetworkUse = true
  let bit = Int(min(40_000_000, max(4_000_000, Double(W * H) * min(60, passo.0) * 0.26)))
  var vs: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(W), AVVideoHeightKey: Int(H),
    AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bit, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoMaxKeyFrameIntervalKey: Int(passo.0.rounded() / 2), AVVideoExpectedSourceFrameRateKey: Int(passo.0.rounded())]]
  if software { vs[AVVideoEncoderSpecificationKey] = [kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder as String: false] }
  guard writer.canApply(outputSettings: vs, forMediaType: .video) else { throw Guasto("codifica non disponibile") }
  let vi = AVAssetWriterInput(mediaType: .video, outputSettings: vs)
  vi.expectsMediaDataInRealTime = false; writer.add(vi)
  var ai: AVAssetWriterInput?
  if ao != nil { let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 256000]); i.expectsMediaDataInRealTime = false; writer.add(i); ai = i }
  guard reader.startReading() else { throw Guasto(reader.error?.localizedDescription ?? "video non leggibile") }
  guard writer.startWriting() else { throw Guasto(writer.error?.localizedDescription ?? "non riesco a scrivere") }
  writer.startSession(atSourceTime: .zero)
  let g = DispatchGroup(), tot = max(0.01, dur.seconds)
  func travasa(_ o: AVAssetReaderOutput, _ i: AVAssetWriterInput, _ q: String, _ avanza: Bool) {
    g.enter(); var fine = false
    i.requestMediaDataWhenReady(on: DispatchQueue(label: q)) {
      while i.isReadyForMoreMediaData && !fine {
        if !con({ j.annulla }), reader.status == .reading, let b = o.copyNextSampleBuffer(), writer.status == .writing {
          if avanza { racconta("P \(min(0.99, CMSampleBufferGetPresentationTimeStamp(b).seconds / tot))") }
          if i.append(b) { continue }
        }
        fine = true; i.markAsFinished(); g.leave()
      }
    }
  }
  travasa(vo, vi, "video", true)
  if let o = ao, let i = ai { travasa(o, i, "audio", false) }
  g.wait()
  if con({ j.annulla }) { reader.cancelReading(); writer.cancelWriting(); throw Guasto("annullata") }
  if reader.status == .failed || writer.status == .failed { let e = reader.error ?? writer.error; writer.cancelWriting(); throw Guasto(e?.localizedDescription ?? "conversione non riuscita") }
  let s = DispatchSemaphore(value: 0); writer.finishWriting { s.signal() }; s.wait()
  guard writer.status == .completed else { throw Guasto(writer.error?.localizedDescription ?? "conversione non riuscita") }
}
// la stessa esportazione di QuickTime
func esporta(_ asset: AVAsset, _ vt: AVAssetTrack, _ dst: URL, _ j: Lavoro, _ limite: Double?) throws {
  let a = abs(vt.naturalSize.width), b = abs(vt.naturalSize.height)
  guard let x = AVAssetExportSession(asset: asset, presetName: max(a, b) > 1920 || min(a, b) > 1088 ? AVAssetExportPreset1920x1080 : AVAssetExportPresetHighestQuality) else { throw Guasto("esportazione non disponibile") }
  try? FileManager.default.removeItem(at: dst)
  x.outputURL = dst; x.outputFileType = .mp4; x.shouldOptimizeForNetworkUse = true
  if let l = limite { x.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: min(l, asset.duration.seconds), preferredTimescale: 600)) }
  let s = DispatchSemaphore(value: 0); x.exportAsynchronously { s.signal() }
  var pp: Float = -1; while s.wait(timeout: .now() + 0.3) == .timedOut { if x.progress > pp { pp = x.progress; racconta("P \(min(0.99, Double(pp)))") } }
  if con({ j.annulla }) { throw Guasto("annullata") }
  guard x.status == .completed else { throw Guasto(x.error?.localizedDescription ?? "esportazione non riuscita") }
}
// ---------- controllo dei colori ----------
// un fotogramma ridotto a 64×64, raddrizzato: luce e colore di ogni punto
struct Quadro { var y = [Double](), b = [Double](), r = [Double]()
  // quanto colore resta tolta la luce: in un'immagine grigia o di una sola tinta è quasi zero
  var ricchezza: Double { func resto(_ c: [Double]) -> Double { let n = Double(y.count), my = y.reduce(0, +) / n, mc = c.reduce(0, +) / n; var sy = 0.0, sc = 0.0, m = 0.0
      for i in 0..<y.count { m += (y[i] - my) * (c[i] - mc); sy += (y[i] - my) * (y[i] - my); sc += (c[i] - mc) * (c[i] - mc) }; return max(0, sc - (sy > 0 ? m * m / sy : 0)) / n }
    return (resto(b) + resto(r)).squareRoot() } }
let LATO = 64
func quadro(_ c: CGImage, _ t: CGAffineTransform) -> Quadro? {
  let n = LATO, p = UnsafeMutablePointer<UInt8>.allocate(capacity: n * n * 4); p.initialize(repeating: 0, count: n * n * 4); defer { p.deallocate() }
  guard let cs = CGColorSpace(name: CGColorSpace.sRGB), let x = CGContext(data: p, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
  x.interpolationQuality = .high; x.draw(c, in: CGRect(x: 0, y: 0, width: n, height: n)); x.flush()
  var q = Quadro(); q.y = [Double](repeating: 0, count: n * n); q.b = q.y; q.r = q.y
  func seg(_ v: CGFloat) -> Int { abs(v) < 0.1 ? 0 : v > 0 ? 1 : -1 }
  let ta = seg(t.a), tb = seg(t.b), tc = seg(t.c), td = seg(t.d), giro = ta * td - tb * tc != 0
  for j in 0..<n { for i in 0..<n { let k = (j * n + i) * 4, R = Double(p[k]), G = Double(p[k + 1]), B = Double(p[k + 2])
    let u = 2 * i + 1 - n, v = 2 * j + 1 - n, X = giro ? ta * u + tc * v : u, Y = giro ? tb * u + td * v : v, d = (Y + n - 1) / 2 * n + (X + n - 1) / 2
    q.y[d] = 0.2126 * R + 0.7152 * G + 0.0722 * B; q.b[d] = -0.1146 * R - 0.3854 * G + 0.5 * B; q.r[d] = 0.5 * R - 0.4542 * G - 0.0458 * B } }
  return q
}
func diretta(_ a: AVAsset, _ t: Double) -> Quadro? {   // fotogramma decodificato senza passare dalla composizione
  guard let v = a.tracks(withMediaType: .video).first, let r = try? AVAssetReader(asset: a) else { return nil }
  let o = AVAssetReaderTrackOutput(track: v, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]); guard r.canAdd(o) else { return nil }
  r.add(o); r.timeRange = CMTimeRange(start: CMTime(seconds: t, preferredTimescale: 600), duration: CMTime(seconds: 0.5, preferredTimescale: 600)); guard r.startReading() else { return nil }
  defer { r.cancelReading() }
  while let b = o.copyNextSampleBuffer() { if let p = CMSampleBufferGetImageBuffer(b) { var c: CGImage?; VTCreateCGImageFromCVPixelBuffer(p, options: nil, imageOut: &c); return c.flatMap { quadro($0, v.preferredTransform) } } }
  return nil
}
func generata(_ a: AVAsset, _ t: Double) -> Quadro? { let g = AVAssetImageGenerator(asset: a); g.appliesPreferredTrackTransform = true; g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10); return (try? g.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil)).flatMap { quadro($0, .identity) } }
// distanza media del colore punto per punto, e colore medio dell'originale
func scarto(_ o: Quadro, _ u: Quadro) -> (Double, Double) { var d = 0.0, c = 0.0; for i in 0..<o.b.count { d += hypot(o.b[i] - u.b[i], o.r[i] - u.r[i]); c += hypot(o.b[i], o.r[i]) }; let n = Double(o.b.count); return (d / n, c / n) }
// ok, quanto è lontano (più basso è meglio), testo
func giudica(_ src: AVAsset, _ dst: URL, _ t1: Double, _ t2: Double?) -> (Bool, Double, String) {
  let d = AVURLAsset(url: dst); var male = 0, visti = 0, testo = "", peggio = 0.0
  // due numeri e non un elenco: dentro una funzione che non ritorna l'elenco veniva liberato troppo presto e il giro non finiva più
  func guarda(_ t: Double) {
    // se i due modi di leggere l'originale non vanno d'accordo, fa fede quello che ha più colore
    let o1 = diretta(src, t); racconta("V", sempre: true); let o2 = generata(src, t); racconta("V", sempre: true)
    guard let o = [o1, o2].compactMap({ $0 }).max(by: { $0.ricchezza < $1.ricchezza }) else { return }
    let u1 = diretta(d, t), u2 = generata(d, t); racconta("V", sempre: true); let U = [u1, u2].compactMap { $0 }; guard !U.isEmpty else { return }
    visti += 1; let z = U.map { scarto(o, $0) }.max { $0.0 < $1.0 }!, ro = o.ricchezza, ru = U.map { $0.ricchezza }.min()!
    let ok = z.0 <= max(3.5, z.1 * 0.35) && (ro < 2 || ru > ro * 0.45); if !ok { male += 1 }
    peggio = max(peggio, z.0 / max(3.5, z.1 * 0.35) + (ro < 2 ? 0 : max(0, 1 - ru / ro)))
    testo += String(format: "[%.1f/%.1f %.1f→%.1f %@]", z.0, z.1, ro, ru, ok ? "ok" : "NO")
  }
  guarda(t1); if let t = t2 { guarda(t) }
  return (visti > 0 && male == 0, visti > 0 ? peggio : 99, testo.isEmpty ? "[senza immagini]" : testo)
}
// ---------- il figlio: un solo metodo, un solo file ----------
func lavora(_ m: Int, _ src: URL, _ dst: URL, _ limite: Double?) -> Int32 {
  do {
    if let g = ProcessInfo.processInfo.environment["ARNO_FINTO"] { if g == "\(m)blocca" { sleep(600) }; if g == "\(m)cade" { abort() }; if g == "\(m)gira" { racconta("C", sempre: true); while true { racconta("V", sempre: true); usleep(50000) } } }   // solo per le prove
    let j = Lavoro(src, dst), asset = AVURLAsset(url: src, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    guard let vt = asset.tracks(withMediaType: .video).first else { throw Guasto("nel file non c'è il video") }
    racconta("D \(asset.duration.seconds)", sempre: true)
    if m == 1 { try esporta(asset, vt, dst, j, limite) } else { try leggi(asset, vt, dst, j, limite, software: m == 2) }
    racconta("C", sempre: true); let dur = asset.duration.seconds, g = limite != nil ? giudica(asset, dst, min(limite!, dur) * 0.5, nil) : giudica(asset, dst, dur * 0.3, dur * 0.75)
    racconta("G \(g.0 ? 1 : 0) \(g.1) \(g.2)", sempre: true); return 0
  } catch { racconta("E " + ((error as? Guasto)?.m ?? error.localizedDescription), sempre: true); return 1 }
}
// ---------- chi sorveglia ----------
struct Esito { var ok = false, punti = 99.0, testo = "", fatto = false }
func figlio(_ j: Lavoro, _ m: Int, _ dst: URL, _ limite: Double?) -> Esito {
  let p = Process(), tubo = Pipe(); p.executableURL = URL(fileURLWithPath: Bundle.main.executablePath ?? CommandLine.arguments[0])
  p.arguments = ["--lavora", "\(m)", j.src.path, dst.path, "\(limite ?? 0)"]; p.standardOutput = tubo; p.standardError = FileHandle.nullDevice
  var controllo = 0.0, e = Esito(), resto = "", vivo = ProcessInfo.processInfo.systemUptime; let chiave = NSLock(), chiuso = DispatchSemaphore(value: 0)
  func riga(_ l: String) { vivo = ProcessInfo.processInfo.systemUptime; let v = l.dropFirst(2)
    switch l.prefix(1) { case "P": if limite == nil, let x = Double(v) { con { j.p = x } }
      case "C": controllo = vivo; con { j.fase = "controllo i colori" }
      case "G": let q = v.split(separator: " ", maxSplits: 2).map(String.init); if q.count == 3 { e.ok = q[0] == "1"; e.punti = Double(q[1]) ?? 99; e.testo = q[2]; e.fatto = true }
      case "E": e.testo = "[" + v + "]"
      default: break } }
  tubo.fileHandleForReading.readabilityHandler = { h in let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil; chiuso.signal(); return }
    chiave.lock(); resto += String(decoding: d, as: UTF8.self); while let i = resto.firstIndex(of: "\n") { riga(String(resto[..<i])); resto = String(resto[resto.index(after: i)...]) }; chiave.unlock() }
  con { j.fase = limite != nil ? "provo il metodo \(m + 1)" : "" ; if limite == nil { j.p = 0 } }
  do { try p.run() } catch { e.testo = "[non parte]"; return e }
  var fermo = false; let attesa = ProcessInfo.processInfo.environment["ARNO_ATTESA"].flatMap(Double.init) ?? 60
  while p.isRunning { usleep(200_000); chiave.lock(); let ora = ProcessInfo.processInfo.systemUptime, z = max(ora - vivo, controllo > 0 ? (ora - controllo) / 1.5 : 0); chiave.unlock()
    if con({ j.annulla }) { kill(p.processIdentifier, SIGKILL); break }; if z > attesa { fermo = true; kill(p.processIdentifier, SIGKILL); break } }
  p.waitUntilExit(); _ = chiuso.wait(timeout: .now() + 2); chiave.lock(); defer { chiave.unlock() }
  if fermo { e.fatto = false; e.ok = false; e.testo = "[fermo]" } else if !e.fatto && e.testo.isEmpty { e.testo = "[caduto \(p.terminationStatus)]" }
  return e
}
func converti(_ j: Lavoro) throws {
  let prova = j.dst.deletingPathExtension().appendingPathExtension("prova.mp4"); defer { try? FileManager.default.removeItem(at: prova) }
  var note = "", voti: [(Int, Double)] = [], ordine = [0, 1, 2]; let memoria = UserDefaults.standard, noto = memoria.object(forKey: "metodo4") as? Int
  if let f = ProcessInfo.processInfo.environment["ARNO_MODO"].flatMap(Int.init) { ordine = [f] } else if let b = noto, ordine.contains(b) { ordine.removeAll { $0 == b }; ordine.insert(b, at: 0) }
  func intero(_ m: Int) -> Esito { con { ultimo = DispatchTime.now().uptimeNanoseconds }; let e = figlio(j, m, j.dst, nil); note += "\(m + 1)\(e.testo) "; return e }
  func buono(_ m: Int, _ dubbio: Bool) { con { j.modo = "\(m + 1)"; j.note = note; j.dubbio = dubbio }; if !dubbio { memoria.set(m, forKey: "metodo4") } }
  for m in ordine {
    if m != noto { let e = figlio(j, m, prova, 1); note += "\(m + 1)\(e.testo) "; if con({ j.annulla }) { throw Guasto("annullata") }; if !e.fatto { continue }; if !e.ok { voti.append((m, e.punti)); continue } }   // prima un secondo di prova
    let e = intero(m); if con({ j.annulla }) { throw Guasto("annullata") }
    if e.ok { buono(m, false); return }; if e.fatto { voti.append((m, e.punti)) }
  }
  // nessuno convince del tutto: meglio il più fedele, con un avviso, che niente
  for (m, _) in voti.sorted(by: { $0.1 < $1.1 }) { let e = intero(m); if con({ j.annulla }) { throw Guasto("annullata") }; if e.fatto { buono(m, true); return } }
  try? FileManager.default.removeItem(at: j.dst); throw Guasto("nessun metodo è riuscito. Codice: " + note)
}
func togli(_ id: String) { if let j = con({ lavori.removeValue(forKey: id) }) { con { j.annulla = true }; try? FileManager.default.removeItem(at: j.src); try? FileManager.default.removeItem(at: j.dst) } }

// ---------- colloquio con la pagina ----------
func scrivi(_ fd: Int32, _ d: Data) -> Bool { d.withUnsafeBytes { p in var o = 0; while o < d.count { let n = write(fd, p.baseAddress! + o, d.count - o); if n <= 0 { return false }; o += n }; return true } }
func testa(_ c: String, _ tipo: String, _ len: Int, _ ok: Bool) -> Data {
  var s = "HTTP/1.1 \(c)\r\nContent-Type: \(tipo)\r\nContent-Length: \(len)\r\nCache-Control: no-store\r\nConnection: close\r\n"
  if ok { s += "Access-Control-Allow-Origin: \(ORIGINE)\r\nAccess-Control-Allow-Methods: POST, OPTIONS\r\nAccess-Control-Allow-Headers: content-type\r\nAccess-Control-Allow-Private-Network: true\r\nAccess-Control-Max-Age: 600\r\nVary: Origin\r\n" }
  return (s + "\r\n").data(using: .utf8)!
}
func json(_ fd: Int32, _ o: [String: Any], _ c: String = "200 OK") { let d = (try? JSONSerialization.data(withJSONObject: o)) ?? Data(); if scrivi(fd, testa(c, "application/json", d.count, true)) { _ = scrivi(fd, d) } }

func servi(_ fd: Int32) {
  defer { shutdown(fd, SHUT_RDWR); close(fd) }
  var tv = timeval(tv_sec: 60, tv_usec: 0); setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size)); setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
  var buf = [UInt8](repeating: 0, count: 1 << 18), d = Data(); let sep = Data("\r\n\r\n".utf8); var fine: Range<Data.Index>?
  while fine == nil { let n = read(fd, &buf, buf.count); if n <= 0 || d.count > 1 << 20 { return }; d.append(buf, count: n); fine = d.range(of: sep) }
  let righe = String(decoding: d[..<fine!.lowerBound], as: UTF8.self).components(separatedBy: "\r\n"), req = righe[0].split(separator: " ")
  var h: [String: String] = [:]; for r in righe.dropFirst() { if let i = r.firstIndex(of: ":") { h[r[..<i].lowercased()] = r[r.index(after: i)...].trimmingCharacters(in: .whitespaces) } }
  guard req.count >= 2, h["origin"] == ORIGINE else { _ = scrivi(fd, testa("403 Forbidden", "text/plain", 0, false)); return }   // risponde solo alla pagina di ARNOCUT
  if req[0] == "OPTIONS" { _ = scrivi(fd, testa("204 No Content", "text/plain", 0, true)); return }
  guard req[0] == "POST", let u = URLComponents(string: String(req[1])) else { json(fd, ["errore": "richiesta"], "400 Bad Request"); return }
  con { ultimo = DispatchTime.now().uptimeNanoseconds }
  let id = u.queryItems?.first { $0.name == "id" }?.value ?? ""
  switch u.path {
  case "/ciao": json(fd, ["v": VERSIONE])
  case "/carica":
    guard let len = Int(h["content-length"] ?? ""), len > 0 else { json(fd, ["errore": "file vuoto"], "411 Length Required"); return }
    let nuovo = UUID().uuidString, ext = (u.queryItems?.first { $0.name == "ext" }?.value ?? "mov").lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    let j = Lavoro(cartella.appendingPathComponent(nuovo + "." + (ext.isEmpty ? "mov" : String(ext.prefix(5)))), cartella.appendingPathComponent(nuovo + "-fatto.mp4"))
    try? FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
    let out = open(j.src.path, O_WRONLY | O_CREAT | O_EXCL, 0o600); if out < 0 { json(fd, ["errore": "non riesco a scrivere sul disco"], "507 Insufficient Storage"); return }
    var fatti = 0, buono = true; let resto = Data(d[fine!.upperBound...].prefix(len)); buono = scrivi(out, resto); fatti = resto.count
    while buono && fatti < len { let n = read(fd, &buf, min(buf.count, len - fatti)); if n <= 0 { break }; var o = 0; while o < n { let m = buf.withUnsafeBytes { write(out, $0.baseAddress! + o, n - o) }; if m <= 0 { buono = false; break }; o += m }; fatti += n; con { ultimo = DispatchTime.now().uptimeNanoseconds } }
    close(out)
    if !buono || fatti < len { try? FileManager.default.removeItem(at: j.src); json(fd, ["errore": buono ? "invio interrotto" : "spazio sul disco insufficiente"], "507 Insufficient Storage"); return }
    con { lavori[nuovo] = j }; json(fd, ["id": nuovo])
    coda.async {
      if con({ j.annulla }) { return }
      con { j.stato = "va" }
      do { try converti(j); con { j.p = 1; j.stato = "fatto" } } catch { con { j.msg = (error as? Guasto)?.m ?? error.localizedDescription; j.stato = "errore" } }
      try? FileManager.default.removeItem(at: j.src); if con({ j.annulla }) { try? FileManager.default.removeItem(at: j.dst) }
    }
  case "/stato":
    guard let j = con({ lavori[id] }) else { json(fd, ["s": "errore", "m": "lavoro sconosciuto"]); return }
    let r = con { (j.stato, j.p, j.msg, j.modo, j.note, j.fase, j.dubbio) }; json(fd, ["s": r.0, "p": r.1, "m": r.2, "modo": r.3, "note": r.4, "fase": r.5, "dubbio": r.6])
  case "/file":
    guard let j = con({ lavori[id] }), con({ j.stato }) == "fatto", let f = FileHandle(forReadingAtPath: j.dst.path) else { json(fd, ["errore": "file non pronto"], "404 Not Found"); return }
    let len = Int(f.seekToEndOfFile()); f.seek(toFileOffset: 0)
    if scrivi(fd, testa("200 OK", "video/mp4", len, true)) { while true { let b = autoreleasepool { f.readData(ofLength: 1 << 20) }; if b.isEmpty || !scrivi(fd, b) { break }; con { ultimo = DispatchTime.now().uptimeNanoseconds } } }
    f.closeFile()
  case "/fine": togli(id); json(fd, ["ok": true])
  default: json(fd, ["errore": "richiesta"], "404 Not Found")
  }
}

// uso da riga di comando, per le prove
let AR = CommandLine.arguments
if AR.count == 6, AR[1] == "--lavora" { let l = Double(AR[5]) ?? 0; exit(lavora(Int(AR[2]) ?? 0, URL(fileURLWithPath: AR[3]), URL(fileURLWithPath: AR[4]), l > 0 ? l : nil)) }
if AR.count == 4, AR[1] == "--converti" { let j = Lavoro(URL(fileURLWithPath: AR[2]), URL(fileURLWithPath: AR[3])); do { try converti(j); print("FATTO modo", j.modo, j.note); exit(0) } catch { print("ERRORE", (error as? Guasto)?.m ?? "\(error)"); exit(1) } }
if AR.count == 4, AR[1] == "--giudica" { let a = AVURLAsset(url: URL(fileURLWithPath: AR[2])); print("GIUDIZIO", giudica(a, URL(fileURLWithPath: AR[3]), 1, 3)); exit(0) }

let s = socket(AF_INET, SOCK_STREAM, 0); var uno: Int32 = 1
setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &uno, socklen_t(MemoryLayout<Int32>.size))
var a = sockaddr_in(); a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET); a.sin_port = PORTA.bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1")
let legato = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
if legato != 0 || listen(s, 16) != 0 { exit(0) }   // ce n'è già uno acceso
try? FileManager.default.removeItem(at: cartella)
// si spegne da solo quando la pagina non si fa sentire da venti minuti e non c'è lavoro in corso
let orologio = DispatchSource.makeTimerSource(queue: .global()); orologio.schedule(deadline: .now() + 60, repeating: 60)
orologio.setEventHandler { let fermo = con { DispatchTime.now().uptimeNanoseconds - ultimo > 1_200_000_000_000 && !lavori.values.contains { $0.stato == "va" || $0.stato == "attesa" } }; if fermo { try? FileManager.default.removeItem(at: cartella); exit(0) } }
orologio.resume()
while true { let c = accept(s, nil, nil); if c < 0 { if errno == EINTR { continue }; usleep(50000); continue }; Thread.detachNewThread { autoreleasepool { servi(c) } } }
