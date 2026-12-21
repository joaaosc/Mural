#!/usr/bin/swift
import AppKit

struct Palette: Decodable {
    struct Mural: Decodable {
        let index: Int
        let title: String
        let slug: String
        let wallpaperHex: String
    }
    let murals: [Mural]
}

let demos = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
    .deletingLastPathComponent().deletingLastPathComponent().appending(path: ".local_docs/appstore-demos")
let wallpapers = demos.appending(path: "wallpapers")

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("wp — \(message)\n".utf8))
    exit(1)
}

func image(for mural: Palette.Mural, solid: Bool) throws -> URL {
    var url = wallpapers.appending(component: "\(mural.slug)-wallpaper.png")
    if solid {
        let hex = mural.wallpaperHex.dropFirst()
        guard mural.wallpaperHex.first == "#", hex.count == 6, let rgb = UInt32(hex, radix: 16) else {
            fail("Cor inválida em \(mural.title).")
        }
        let directory = wallpapers.appending(path: "solids")
        url = directory.appending(component: "\(hex).png")
        if !FileManager.default.fileExists(atPath: url.path) {
            let color = NSColor(
                srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
            let image = NSImage(size: NSSize(width: 160, height: 100), flipped: false) { rect in
                color.setFill()
                rect.fill()
                return true
            }
            guard let tiff = image.tiffRepresentation,
                let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            else { fail("Não foi possível gerar \(mural.wallpaperHex).") }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try png.write(to: url, options: .atomic)
        }
    }
    guard NSImage(contentsOf: url)?.isValid == true else { fail("Imagem ausente ou inválida em \(url.path).") }
    return url
}

do {
    let data = try Data(contentsOf: demos.appending(path: "screenshots_palette.json"))
    let murals = try JSONDecoder().decode(Palette.self, from: data).murals
    var args = Array(CommandLine.arguments.dropFirst())
    if args == ["--check"] {
        for mural in murals {
            _ = try image(for: mural, solid: false)
            _ = try image(for: mural, solid: true)
        }
        print("\(murals.count) gradientes e \(murals.count) cores sólidas disponíveis.")
        exit(0)
    }
    if args.isEmpty || args == ["--list"] {
        for mural in murals {
            print(String(format: "%02d", mural.index), mural.wallpaperHex, mural.title)
        }
        if !args.isEmpty { exit(0) }
        print("Digite o número para gradiente ou número + solido para cor sólida. Enter cancela.")
        guard let line = readLine() else { exit(0) }
        args = line.split(whereSeparator: \.isWhitespace).map(String.init)
        if args.isEmpty { exit(0) }
    }
    let mode = args.count == 2 ? args[1].lowercased() : "gradiente"
    guard args.count <= 2, let index = Int(args[0]), let mural = murals.first(where: { $0.index == index }),
        ["gradiente", "solido", "sólido"].contains(mode)
    else { fail("Use wp N [gradiente|solido] ou wp --list.") }
    let url = try image(for: mural, solid: mode != "gradiente")
    guard let screen = NSScreen.screens.first else { fail("Nenhuma tela disponível.") }
    try NSWorkspace.shared.setDesktopImageURL(url, for: screen)
    print(mural.title, mode, mural.wallpaperHex)
} catch {
    fail(error.localizedDescription)
}
