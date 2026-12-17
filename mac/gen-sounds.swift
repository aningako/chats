// Chats sound effects, synthesised from scratch (no samples): receive = soft two-note chime, send = quick upward blip.
import Foundation
let SR = 44100.0
func wav(_ name: String, _ samples: [Double]) {
  var d = Data()
  func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
  func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
  d.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + samples.count * 2)); d.append("WAVEfmt ".data(using: .ascii)!)
  u32(16); u16(1); u16(1); u32(UInt32(SR)); u32(UInt32(SR) * 2); u16(2); u16(16)
  d.append("data".data(using: .ascii)!); u32(UInt32(samples.count * 2))
  for s in samples { u16(UInt16(bitPattern: Int16(max(-1, min(1, s)) * 32000))) }
  try! d.write(to: URL(fileURLWithPath: name))
}
func tone(_ f: Double, _ start: Double, _ dur: Double, _ amp: Double, into a: inout [Double]) {
  let s0 = Int(start * SR), n = Int(dur * SR)
  for i in 0..<n where s0 + i < a.count {
    let t = Double(i) / SR, env = min(1, t / 0.004) * exp(-t * 7.5)
    a[s0 + i] += amp * env * (sin(2 * .pi * f * t) + 0.25 * sin(4 * .pi * f * t) + 0.08 * sin(6 * .pi * f * t))
  }
}
var rx = [Double](repeating: 0, count: Int(0.75 * SR))          // E6 then B6: soft, bright, short
tone(1318.5, 0.00, 0.55, 0.30, into: &rx); tone(1975.5, 0.11, 0.62, 0.26, into: &rx)
wav("receive.wav", rx)
var tx = [Double](repeating: 0, count: Int(0.22 * SR)), ph = 0.0  // 520 -> 1560 Hz sweep with a fast fade
for i in 0..<tx.count {
  let t = Double(i) / SR, f = 520 + 1040 * pow(t / 0.16, 0.6)
  ph += 2 * .pi * min(f, 1560) / SR
  tx[i] = 0.32 * min(1, t / 0.003) * exp(-t * 16) * (sin(ph) + 0.2 * sin(2 * ph))
}
wav("send.wav", tx)
print("sounds ok")
