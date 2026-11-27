import Testing

/// Espera a condição ficar verdadeira, consultando a cada 5 ms; registra uma falha depois de `timeout` em consultas. O prazo conta
/// consultas, não o relógio: com o Mac ocupado a fila principal para por vários segundos, e o tempo parado não diz nada do teste.
func waitUntil(
    _ description: String, timeout: Duration = .seconds(30), sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: () async -> Bool
) async {
    for _ in 0..<Int(timeout / .milliseconds(5)) {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(5))
    }
    if await !condition() {
        Issue.record("Tempo esgotado esperando: \(description)", sourceLocation: sourceLocation)
    }
}
