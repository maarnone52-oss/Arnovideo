// ArnoConvert: piccolo aiutante di ARNOCUT Prova.
// Chrome su Catalina non mostra i video HEVC dell'iPhone: questo programma li riceve dalla pagina (solo su questo Mac, 127.0.0.1),
// li converte in MP4 H.264 con il motore video di macOS e li restituisce. Niente esce dal computer.
import AVFoundation
import Foundation

let PORTA: UInt16 = 47821
let VERSIONE = 1
let ORIGINE = "https://maarnone52-oss.github.io"
signal(SIGPIPE, SIG_IGN)

final class Lavoro { var stato = "attesa"; var p = 0.0; var msg = ""; var annulla = false; let src: URL; let dst: URL
  init(_ s: URL, _ d: URL) { src = s; dst = d } }
let lucchetto = NSLock()
var lavori: [String: Lavoro] = [:]
var ultimo = DispatchTime.now().uptimeNanoseconds
func con<T>(_ f: () -> T) -> T { lucchetto.lock(); defer { lucchetto.unlock() }; return f() }
let coda = DispatchQueue(label: "conversioni")
let cartella = FileManager.default.temporaryDirectory.appendingPathComponent("ArnoConvert", isDirectory: true)

struct Guasto: Error { let m: String; init(_ m: String) { self.m = m } }

// ---------- conversione ----------
func converti(_ j: Lavoro) throws {
  let asset = AVURLAsset(url: j.src, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
  guard let vt = asset.tracks(withMediaType: .video).first else { throw Guasto("nel file non c'è il video") }
  let dur = asset.duration
  // misura finale: diritta, mai oltre il Full HD
  let r = CGRect(origin: .zero, size: vt.naturalSize).applying(vt.preferredTransform)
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
  let ins = AVMutableVideoCompositionInstruction(); ins.timeRange = CMTimeRange(start: .zero, duration: dur)
  let li = AVMutableVideoCompositionLayerInstruction(assetTrack: vt)
  li.setTransform(vt.preferredTransform.concatenating(CGAffineTransform(translationX: -r.minX, y: -r.minY)).concatenating(CGAffineTransform(scaleX: W / w0, y: H / h0)), at: .zero)
  ins.layerInstructions = [li]; comp.instructions = [ins]

  let reader = try AVAssetReader(asset: asset)
  let vo = AVAssetReaderVideoCompositionOutput(videoTracks: [vt], videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
  vo.videoComposition = comp; vo.alwaysCopiesSampleData = false
  guard reader.canAdd(vo) else { throw Guasto("video non leggibile") }
  reader.add(vo)
  var ao: AVAssetReaderTrackOutput?
  if let at = asset.tracks(withMediaType: .audio).first(where: { $0.isDecodable }) ?? asset.tracks(withMediaType: .audio).first {
    let o = AVAssetReaderTrackOutput(track: at, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
    if reader.canAdd(o) { reader.add(o); ao = o }
  }
  try? FileManager.default.removeItem(at: j.dst)
  let writer = try AVAssetWriter(outputURL: j.dst, fileType: .mp4)
  writer.shouldOptimizeForNetworkUse = true
  let bit = Int(min(40_000_000, max(4_000_000, Double(W * H) * min(60, passo.0) * 0.26)))
  let vi = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(W), AVVideoHeightKey: Int(H),
    AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bit, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoMaxKeyFrameIntervalKey: Int(passo.0.rounded() / 2), AVVideoExpectedSourceFrameRateKey: Int(passo.0.rounded())]])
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
          if avanza { let t = CMSampleBufferGetPresentationTimeStamp(b).seconds; con { j.p = min(0.99, t / tot) } }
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
    let r = con { (j.stato, j.p, j.msg) }; json(fd, ["s": r.0, "p": r.1, "m": r.2])
  case "/file":
    guard let j = con({ lavori[id] }), con({ j.stato }) == "fatto", let f = FileHandle(forReadingAtPath: j.dst.path) else { json(fd, ["errore": "file non pronto"], "404 Not Found"); return }
    let len = Int(f.seekToEndOfFile()); f.seek(toFileOffset: 0)
    if scrivi(fd, testa("200 OK", "video/mp4", len, true)) { while true { let b = autoreleasepool { f.readData(ofLength: 1 << 20) }; if b.isEmpty || !scrivi(fd, b) { break }; con { ultimo = DispatchTime.now().uptimeNanoseconds } } }
    f.closeFile()
  case "/fine": togli(id); json(fd, ["ok": true])
  default: json(fd, ["errore": "richiesta"], "404 Not Found")
  }
}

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
