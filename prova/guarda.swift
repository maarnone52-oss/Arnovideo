import AVFoundation
for p in CommandLine.arguments.dropFirst(){let a=AVURLAsset(url:URL(fileURLWithPath:p));let s=DispatchSemaphore(value:0)
 Task{do{let ok=try await a.load(.isPlayable),d=try await a.load(.duration);var r="AV \(p.split(separator:"/").last!) riproducibile \(ok) durata \(d.seconds)"
  for t in try await a.load(.tracks){let (f,tr)=try await t.load(.nominalFrameRate,.timeRange);r+=" | \(t.mediaType.rawValue) \(f) \(tr.start.seconds) \(tr.duration.seconds)"};print(r)}catch{print("AV errore \(p) \(error)")};s.signal()};s.wait()}
