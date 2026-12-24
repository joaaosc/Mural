import AppKit
import MuralEditorKit
import SwiftUI

/// A aba Geral dos Ajustes: abrir o Buvard ao iniciar a sessão, guardar as cópias no iCloud Drive, como abrir o editor de texto,
/// dobrar os parágrafos das notas e sair do app.
///
/// Sair fica aqui porque, sem janela aberta, o Buvard sai do Dock e da barra de menus do app: o ícone e esta janela são
/// os caminhos que sobram.
struct GeneralSettingsView: View {
    let loginItem: LoginItemModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var support = SupportStorefront()
    @State private var isShowingLegalNotices = false
    #if DEBUG
    /// As cópias no iCloud Drive; `nil` sem iCloud Drive (nos testes, ou sem o entitlement): a opção não aparece.
    var driveMirror: DriveMirrorController?
    #endif
    @AppStorage(HapticFeedback.enabledKey) private var hapticFeedback = true
    @AppStorage(VisualEffectsLevel.storageKey) private var effectsLevel = VisualEffectsLevel.default
    @AppStorage(BoardGridPreference.storageKey, store: AppearancePreferences.appDefaults) private var showsMagneticGrid = false
    @AppStorage(TutorialPreference.showsButtonKey) private var showsTutorialButton = true
    @AppStorage(FocusedBoardActions.foldsNoteParagraphsKey) private var foldsNoteParagraphs = true
    @AppStorage(InkToolbox.Key.letterShortcutsEnabled) private var inkLetterShortcutsEnabled = true
    /// Lida pelo mesmo leitor do lançador (`usesSeparateApp`), que entende também o "NO" dos argumentos de lançamento: o
    /// interruptor mostra o caminho que o painel e o menu Janela vão de fato seguir.
    @State private var editorAsSeparateApp = EditorHelperLauncher.usesSeparateApp()

    var body: some View {
        @Bindable var loginItem = loginItem
        Form {
            // Só quando a compra não foi validada ou foi reembolsada: com tudo certo a seção não tem o que dizer. Fica no alto
            // porque é um aviso: no fim de um formulário mais alto que a janela ninguém o veria.
            if AppPurchaseVerification.shared.hasNeededAttention {
                AppPurchaseSection()
            }

            Section {
                Toggle("Abrir ao Iniciar Sessão", isOn: $loginItem.isOn)
                    .accessibilityIdentifier("settings-login-item")
                // Se o macOS recusou o pedido, o interruptor volta sozinho, e o motivo aparece embaixo dele.
                if let message = loginItem.errorMessage {
                    Label {
                        Text(message)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                }
                // Registrado, mas a pessoa ainda precisa permitir o Buvard nos Ajustes do Sistema.
                if loginItem.needsApproval {
                    Button("Permitir nos Ajustes do Sistema…", action: loginItem.openSystemSettings)
                }
            } footer: {
                Text("Aberto assim, o Buvard fica só no ícone da barra de menus, sem janela.")
            }

            #if DEBUG
            if let driveMirror {
                Section {
                    Toggle("Guardar cópias no iCloud Drive", isOn: Bindable(driveMirror).isEnabled)
                        .accessibilityIdentifier("settings-drive-mirror")
                } footer: {
                    Text(
                        """
                        Os murais que você criou ganham uma cópia na pasta Buvard do iCloud Drive. Os recebidos de outras pessoas não. \
                        Desligar não apaga as cópias que já existem.
                        """
                    )
                }
            }
            #endif

            Section {
                AppAppearancePicker()
                ThemePalettePicker(selection: Bindable(ThemeStore.shared).defaultPalette)
                VisualEffectsLevelPicker(level: $effectsLevel)
            } header: {
                Text("Aparência")
            } footer: {
                Text(
                    """
                    Automática segue o claro e o escuro do macOS; Clara e Escura valem para o Buvard e o Editor do Buvard. \
                    O tema é a cor do mural, das páginas e do papel dos cartões: vale para os murais sem tema próprio, \
                    e cada mural pode ter o seu pela barra.
                    """
                )
            }

            Section {
                Toggle("Abrir o editor de texto como app separado", isOn: $editorAsSeparateApp)
                    .accessibilityIdentifier("settings-editor-separate-app")
                    .onChange(of: editorAsSeparateApp) { _, isOn in EditorHelperLauncher.setUsesSeparateApp(isOn) }
            } footer: {
                Text(
                    """
                    O Editor do Buvard tem ícone próprio no Dock, guarda o texto sozinho e fecha junto com o Buvard. \
                    Desligado, o editor abre numa janela do Buvard.
                    """
                )
            }

            Section {
                Toggle("Dobrar parágrafos longos nas notas", isOn: $foldsNoteParagraphs)
                    .accessibilityIdentifier("settings-fold-paragraphs")
            } footer: {
                Text("Mostra só a primeira frase de cada parágrafo até você abri-lo. Cada nota pode mudar isso no menu do cartão.")
            }

            Section {
                Toggle("Selecionar ferramentas de desenho com uma tecla", isOn: $inkLetterShortcutsEnabled)
                    .accessibilityIdentifier("settings-ink-letter-shortcuts")
            } footer: {
                Text("Letras como P e E ativam ferramentas no mural. Você também pode escolher pelo painel ou pelo menu Desenhar.")
            }

            Section {
                Toggle("Grade magnética", isOn: $showsMagneticGrid)
                    .accessibilityIdentifier("settings-magnetic-grid")
            } footer: {
                Text("Mostrar a grade e alinhar cartões ao arrastá-los")
            }

            Section {
                Toggle("Retorno tátil", isOn: $hapticFeedback)
                    .accessibilityIdentifier("settings-haptic-feedback")
            } footer: {
                Text("Toque no trackpad Force Touch ao encaixar proporções e liberar a pasta.")
            }

            Section {
                Toggle("Mostrar o botão de ajuda na barra", isOn: $showsTutorialButton)
                    .accessibilityIdentifier("settings-tutorial-button")
            } footer: {
                Text("O tutorial continua em Ajuda › Ajuda do Buvard.")
            }

            if scenePhase == .active && support.isAvailable {
                Section {
                    Button("Apoiar o Buvard no Ko-fi") {
                        Task {
                            if let url = await support.destination() { openURL(url) }
                        }
                    }
                    .accessibilityIdentifier("settings-support")
                } footer: {
                    Text("O apoio é opcional e abre no navegador. Todos os recursos são gratuitos.")
                        .accessibilityIdentifier("settings-support-footer")
                }
            }

            Section {
                Button("Sair do Buvard", action: quit)
                    .accessibilityIdentifier("settings-quit")
            } footer: {
                Text("Sem janela aberta, o Buvard continua no ícone da barra de menus; daqui ele fecha de vez.")
            }

            // A diretriz 5.1.1(i) da App Store pede o link da política de privacidade também dentro do app.
            Section {
                Link("Política de Privacidade", destination: AppLinks.privacyPolicy)
                    .accessibilityIdentifier("settings-privacy-policy")
                Button("Avisos Legais…") { isShowingLegalNotices = true }
                    .accessibilityIdentifier("settings-legal-notices")
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $isShowingLegalNotices) {
            LegalNoticesSheet()
        }
        // A pessoa pode ter mudado a opção nos Ajustes do Sistema desde a última vez.
        .onAppear(perform: loginItem.refresh)
        .task(id: scenePhase) {
            support.hide()
            if scenePhase == .active { await support.observe() }
        }
        .onDisappear { support.hide() }
    }

    private func quit() {
        NSApplication.shared.terminate(nil)
    }
}

/// "Efeitos visuais" (Completos, Sutis, Desligados) com a frase do que o nível escolhido faz.
private struct VisualEffectsLevelPicker: View {
    @Binding var level: VisualEffectsLevel

    var body: some View {
        Picker("Efeitos visuais", selection: $level) {
            ForEach(VisualEffectsLevel.allCases) { option in
                Text(option.title).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("settings-visual-effects")
        Text(level.explanation)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            // A frase num elemento só, que o teste de interface acha pelo id.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(level.explanation)
            // Sem papel o elemento único sai como "desconhecido"; é texto (e o teste passa a ler a frase como valor).
            .accessibilityAddTraits(.isStaticText)
            .accessibilityIdentifier("settings-visual-effects-explanation")
    }
}

#if DEBUG
extension GeneralSettingsView {
    init(loginItem: LoginItemModel, support: SupportStorefront) {
        self.init(loginItem: loginItem)
        _support = State(initialValue: support)
    }
}

#Preview("Geral") {
    GeneralSettingsView(loginItem: .shared)
        .frame(width: 500)
}
#endif
