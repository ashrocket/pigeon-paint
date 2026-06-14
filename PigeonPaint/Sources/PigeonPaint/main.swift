import Foundation

// CLI modes — must come before launching the SwiftUI run loop
if CommandLine.arguments.contains("--selftest") {
    runSelftest()
    exit(0)
}

if CommandLine.arguments.contains("--export") {
    let args = CommandLine.arguments
    let idx  = args.firstIndex(of: "--export")!
    guard idx + 1 < args.count else {
        fputs("usage: PigeonPaint --export <file.rpaint.json>\n", stderr)
        exit(1)
    }
    let path = args[idx + 1]
    do {
        let url     = URL(fileURLWithPath: path)
        let strokes = try loadStrokes(from: url)
        let png     = renderToPNG(strokes: strokes, size: CANVAS_SIZE)
        var base    = url.deletingPathExtension()
        if base.pathExtension.lowercased() == "rpaint" { base = base.deletingPathExtension() }
        let out     = base.appendingPathExtension("png")
        try png.write(to: out)
        print("exported \(out.lastPathComponent)")
    } catch {
        fputs("export error: \(error)\n", stderr)
        exit(1)
    }
    exit(0)
}

// Normal GUI launch
PigeonPaintApp.main()
