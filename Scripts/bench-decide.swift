import CoreGraphics
import Foundation

let blocked: [UInt32] = [
    CGEventType.keyDown.rawValue,
    CGEventType.keyUp.rawValue,
    CGEventType.flagsChanged.rawValue,
    14,
]

@inline(never)
func containsDecide(_ typeRaw: UInt32) -> Int {
    if typeRaw == CGEventType.tapDisabledByTimeout.rawValue
        || typeRaw == CGEventType.tapDisabledByUserInput.rawValue
    {
        return 2
    }
    if blocked.contains(typeRaw) {
        return 0
    }
    return 1
}

let mask: UInt64 = blocked.reduce(0) { partial, type in
    partial | (1 << type)
}

@inline(never)
func bitDecide(_ typeRaw: UInt32) -> Int {
    if typeRaw == CGEventType.tapDisabledByTimeout.rawValue
        || typeRaw == CGEventType.tapDisabledByUserInput.rawValue
    {
        return 2
    }
    if typeRaw < 64, (mask & (1 << typeRaw)) != 0 {
        return 0
    }
    return 1
}

let types: [UInt32] = [
    CGEventType.keyDown.rawValue,
    CGEventType.keyUp.rawValue,
    CGEventType.flagsChanged.rawValue,
    14, 1, 5, 6, 22, 18, 29, 34, 64,
    CGEventType.tapDisabledByTimeout.rawValue,
    CGEventType.tapDisabledByUserInput.rawValue,
]
let rounds = 5_000_000

@inline(never)
func time(_ name: String, _ body: (UInt32) -> Int) {
    var acc = 0
    let start = Date()
    for _ in 0 ..< rounds {
        for raw in types {
            acc &+= body(raw)
        }
    }
    let calls = rounds * types.count
    let ns = Date().timeIntervalSince(start) * 1_000_000_000 / Double(calls)
    print("\(name) calls=\(calls) ns_per_call=\(String(format: "%.1f", ns)) acc=\(acc)")
}

print("keyDown=\(CGEventType.keyDown.rawValue) timeout=\(CGEventType.tapDisabledByTimeout.rawValue)")
time("swift-contains", containsDecide)
time("swift-bit", bitDecide)
