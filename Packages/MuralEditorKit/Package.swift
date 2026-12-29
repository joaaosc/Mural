// swift-tools-version: 6.4

import PackageDescription

// O editor de texto do Mural, compartilhado pelo app e pelo Editor do Mural (o app auxiliar embutido). O que depende de cada
// app (a tira dos cartões embutidos, a busca de música, os lembretes, as medidas do tema) chega pelo ambiente, como
// `EditorServices`.
let editorSettings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("ApproachableConcurrency"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "MuralEditorKit",
    // Os textos nascem em português e vêm do catálogo do próprio alvo (`bundle: #bundle`).
    defaultLocalization: "pt-BR",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "MuralEditorKit", targets: ["MuralEditorKit"])
    ],
    dependencies: [
        .package(path: "../MuralKit"),
        .package(url: "https://github.com/joaaosc/StretchText.git", from: "1.1.0"),
        .package(url: "https://github.com/mgriebling/SwiftMath.git", from: "1.8.1"),
    ],
    targets: [
        .target(
            name: "MuralEditorKit",
            dependencies: [
                .product(name: "MuralKit", package: "MuralKit"),
                .product(name: "StretchText", package: "StretchText"),
                .product(name: "StretchTextUI", package: "StretchText"),
                .product(name: "SwiftMath", package: "SwiftMath"),
            ],
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: editorSettings
        ),
        .testTarget(
            name: "MuralEditorKitTests",
            dependencies: [
                "MuralEditorKit",
                .product(name: "MuralKit", package: "MuralKit"),
            ],
            swiftSettings: editorSettings
        ),
    ]
)
