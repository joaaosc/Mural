// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "MuralKit",
    // Os textos nascem em português; cada alvo com texto para a pessoa leva o próprio catálogo (`bundle: #bundle`).
    defaultLocalization: "pt-BR",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "MuralKit", targets: ["MuralKit"]),
        .library(name: "MuralSync", targets: ["MuralSync"]),
        .library(name: "MuralSearch", targets: ["MuralSearch"]),
        .library(name: "MuralBook", targets: ["MuralBook"]),
        .library(name: "MuralDiagram", targets: ["MuralDiagram"]),
    ],
    dependencies: [
        // Dependência remota da dobra do texto das notas (segmentar e montar), sem o modelo do aparelho: a frase curta é a
        // primeira de cada parágrafo, ou a que já estava guardada no cartão.
        .package(url: "https://github.com/joaaosc/StretchText.git", from: "1.1.0")
    ],
    targets: [
        // As mensagens de erro do Mermaid aparecem para a pessoa: o alvo tem catálogo próprio.
        .target(
            name: "MuralDiagram",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")],
        ),
        .testTarget(
            name: "MuralDiagramTests",
            dependencies: ["MuralDiagram"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")],
        ),
        .target(
            name: "MuralKit",
            dependencies: [
                "MuralBook",
                "MuralDiagram",
                .product(name: "StretchText", package: "StretchText"),
            ],
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")],
        ),
        .target(
            name: "MuralSync",
            dependencies: ["MuralKit", "MuralDiagram"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")],
        ),
        .target(
            name: "MuralSearch",
            dependencies: ["MuralKit", "MuralBook", "MuralDiagram"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")],
        ),
        // Leitor de zip e de EPUB: só Foundation e Compression, sem depender do domínio do mural.
        .target(
            name: "MuralBook",
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")],
        ),
        .testTarget(
            name: "MuralKitTests",
            dependencies: ["MuralKit", "MuralBook"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")],
        ),
        .testTarget(
            name: "MuralSyncTests",
            dependencies: ["MuralSync", "MuralKit", "MuralDiagram"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")],
        ),
        .testTarget(
            name: "MuralSearchTests",
            dependencies: ["MuralSearch", "MuralKit", "MuralBook", "MuralDiagram"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")],
        ),
        .testTarget(
            name: "MuralBookTests",
            dependencies: ["MuralBook"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")],
        ),
    ]
)
