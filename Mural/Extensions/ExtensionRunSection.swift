import ExtensionFoundation
import MuralExtensions
import SwiftUI

/// Executar: extensão, alcance e comando; o consentimento sai daqui, uma vez por execução.
struct ExtensionRunSection: View {
    @Bindable var model: MuralExtensionRunModel
    let catalog: MuralExtensionCatalog

    var body: some View {
        Section("Executar") {
            Picker("Extensão", selection: $model.selected) {
                Text("Escolha uma extensão").tag(nil as AppExtensionIdentity?)
                ForEach(catalog.identities) { identity in
                    Text(identity.localizedName).tag(identity as AppExtensionIdentity?)
                }
            }
            .disabled(model.running)
            .accessibilityIdentifier("extensions-run-extension")
            Picker("Conteúdo", selection: $model.scope) {
                ForEach(MuralExtensionContext.Scope.allCases) { scope in
                    Text(scope.rawValue).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .disabled(model.running)
            .accessibilityIdentifier("extensions-run-scope")
            if model.isLocked {
                Text("Compre a Nuvem de Palavras acima para executar.").foregroundStyle(.secondary)
            }
            ForEach(model.commands, id: \.id) { command in
                Button(command.title, systemImage: command.displaySymbol) { authorize(command) }
                    .disabled(model.running || model.isLocked || !model.supports(command, scope: model.scope))
                    .accessibilityIdentifier("extensions-run-command-\(command.id)")
            }
            if model.running {
                HStack {
                    if let progress = model.progress {
                        ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1))) {
                            Text("\(progress.done) de ^[\(progress.total) mural](inflect: true)")
                        }
                    } else {
                        ProgressView("Preparando…")
                    }
                    Button("Cancelar", systemImage: "xmark.circle", action: model.cancel)
                        .accessibilityIdentifier("extensions-run-cancel")
                }
                .accessibilityIdentifier("extensions-run-progress")
            }
            ExtensionRunResult(model: model)
            if let notice = model.notice {
                Text(notice).foregroundStyle(.secondary).textSelection(.enabled)
                    .accessibilityIdentifier("extensions-run-notice")
            }
            if let error = model.error {
                Text(error).foregroundStyle(.red).textSelection(.enabled)
                    .accessibilityIdentifier("extensions-run-error")
            }
        }
        .alert(
            "Compartilhar texto com a extensão?", isPresented: $model.isAskingConsent, presenting: model.authorization
        ) { authorization in
            Button("Compartilhar e executar") { model.start(authorization) }
            Button("Cancelar", role: .cancel) {}
        } message: { authorization in
            Text(authorization.message)
        }
    }

    private func authorize(_ command: ExtensionCommand) {
        Task { await model.requestAuthorization(command) }
    }
}
