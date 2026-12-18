import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icns"
let iconset = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    .appendingPathComponent("KeyboardCleaner.iconset", isDirectory: true)
let fileManager = FileManager.default
try? fileManager.removeItem(at: iconset)
try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)

let images: [(String, CGFloat)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

func draw(in rect: NSRect) {
    let ink = NSColor(srgbRed: 0.09, green: 0.16, blue: 0.20, alpha: 1)
    let paper = NSColor.white
    let inset = rect.insetBy(dx: rect.width * 0.04, dy: rect.width * 0.04)
    ink.setFill()
    NSBezierPath(roundedRect: inset, xRadius: rect.width * 0.22, yRadius: rect.width * 0.22).fill()

    let body = NSRect(
        x: rect.width * 0.16,
        y: rect.height * 0.28,
        width: rect.width * 0.68,
        height: rect.height * 0.44
    )
    paper.setFill()
    NSBezierPath(roundedRect: body, xRadius: rect.width * 0.07, yRadius: rect.width * 0.07).fill()

    ink.setFill()
    let columns = 6
    let rows = 3
    let gap = body.width * 0.035
    let keyWidth = (body.width - gap * CGFloat(columns + 1)) / CGFloat(columns)
    let keyHeight = (body.height - gap * CGFloat(rows + 1)) / CGFloat(rows)
    for row in 0 ..< rows {
        let count = row == rows - 1 ? 3 : columns
        let rowWidth = CGFloat(count) * keyWidth + CGFloat(count + 1) * gap
        let originX = body.minX + (body.width - rowWidth) / 2 + gap
        for column in 0 ..< count {
            let key = NSRect(
                x: originX + CGFloat(column) * (keyWidth + gap),
                y: body.minY + gap + CGFloat(rows - 1 - row) * (keyHeight + gap),
                width: keyWidth,
                height: keyHeight
            )
            NSBezierPath(roundedRect: key, xRadius: keyHeight * 0.25, yRadius: keyHeight * 0.25).fill()
        }
    }
}

for (name, size) in images {
    let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
        draw(in: rect)
        return true
    }
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let data = rep.representation(using: .png, properties: [:])
    else {
        fputs("could not draw \(name)\n", stderr)
        exit(1)
    }
    try data.write(to: iconset.appendingPathComponent(name))
}

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", output]
try task.run()
task.waitUntilExit()
if task.terminationStatus != 0 {
    fputs("iconutil failed\n", stderr)
    exit(task.terminationStatus)
}
print(output)
