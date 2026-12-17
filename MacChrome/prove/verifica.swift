// confronta il file convertito con l'originale: misura, fotogrammi, durata, colore e immagini
import AVFoundation
func img(_ a: AVAsset, _ t: Double) -> ([UInt8], Int, Int) { let g = AVAssetImageGenerator(asset: a); g.appliesPreferredTrackTransform = true; g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
  let c = try! g.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil); var b = [UInt8](repeating: 0, count: 64 * 64 * 4)
  let x = CGContext(data: &b, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; x.draw(c, in: CGRect(x: 0, y: 0, width: 64, height: 64)); return (b, c.width, c.height) }
let A = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1])), B = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[2]))
for (n, a) in [("originale", A), ("convertito", B)] { let v = a.tracks(withMediaType: .video)[0], f = v.formatDescriptions[0] as! CMFormatDescription; var k = 0
  let r = try! AVAssetReader(asset: a), o = AVAssetReaderTrackOutput(track: v, outputSettings: nil); r.add(o); r.startReading(); while let s = o.copyNextSampleBuffer() { k += CMSampleBufferGetNumSamples(s) }
  let c = CMFormatDescriptionGetMediaSubType(f), cc = String(bytes: [24, 16, 8, 0].map { UInt8((c >> $0) & 255) }, encoding: .ascii)!
  print("VERIFICA", n, cc, v.naturalSize, "fps", v.nominalFrameRate, "fot", k, "durata", a.duration.seconds, "curva", CMFormatDescriptionGetExtension(f, extensionKey: kCMFormatDescriptionExtension_TransferFunction) ?? "-", "audio", a.tracks(withMediaType: .audio).count) }
for t in [0.5, 1.0, 1.5, 4.0] where t < A.duration.seconds { let p = img(A, t), q = img(B, t); var d = 0, m = 0, n = 0; for i in 0..<p.0.count { d += abs(Int(p.0[i]) - Int(q.0[i])); m += Int(p.0[i]); n += Int(q.0[i]) }
  print("VERIFICA t", t, "immagine", p.1, p.2, "->", q.1, q.2, "differenza", Double(d) / Double(p.0.count), "luce", m / p.0.count, n / p.0.count) }
