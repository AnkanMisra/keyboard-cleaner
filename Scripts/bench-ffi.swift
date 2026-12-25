import CoreGraphics
import Foundation

@_silgen_name("kc_decide")
func kcDecide(_ typeRaw: UInt32, _ subtype: Int64) -> Int32

let types: [UInt32] = [
    CGEventType.keyDown.rawValue,
    CGEventType.keyUp.rawValue,
    CGEventType.flagsChanged.rawValue,
    14, 1, 5, 6, 22, 18, 29, 34, 64,
    CGEventType.tapDisabledByTimeout.rawValue,
    CGEventType.tapDisabledByUserInput.rawValue,
]
let rounds = 5_000_000
var acc: Int32 = 0
let start = Date()
for _ in 0 ..< rounds {
    for raw in types {
        acc &+= kcDecide(raw, 0)
    }
}
let calls = rounds * types.count
let ns = Date().timeIntervalSince(start) * 1_000_000_000 / Double(calls)
print("swift-calls-rust calls=\(calls) ns_per_call=\(String(format: "%.1f", ns)) acc=\(acc)")
print("keyDown=\(CGEventType.keyDown.rawValue) rust=\(kcDecide(CGEventType.keyDown.rawValue, 0)) pass=\(kcDecide(1, 0)) reenable=\(kcDecide(CGEventType.tapDisabledByTimeout.rawValue, 0))")
