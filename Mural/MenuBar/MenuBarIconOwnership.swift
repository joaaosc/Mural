import AppKit
import Foundation

/// Uma cópia do Buvard aberta, resumida ao que decide quem fica com o ícone da barra de menus.
nonisolated struct RunningMural: Equatable, Sendable {
    let processID: pid_t
    let launchDate: Date?
    let bundleURL: URL?
}

/// Qual cópia do Buvard mostra o ícone da barra de menus quando há mais de uma aberta (o app instalado e uma cópia de
/// desenvolvimento ou de teste têm o mesmo identificador).
nonisolated enum MenuBarIconOwnership {
    /// O processo que fica com o ícone, ou `nil` sem nenhum Mural aberto.
    ///
    /// A ordem: o instalado antes das cópias de outros lugares (DerivedData, uma pasta de testes); entre iguais, o que abriu
    /// primeiro (sem data vai para o fim); no empate, o menor `processID`. É uma ordem total sobre dados que toda cópia lê do
    /// mesmo jeito, e por isso as cópias chegam à mesma resposta sem conversar entre si.
    static func owner(among running: [RunningMural]) -> pid_t? {
        running.min(by: isPreferred)?.processID
    }

    /// O `.app` está numa pasta chamada `Applications` (`/Applications` ou `~/Applications`)?
    static func isInstalled(_ bundleURL: URL?) -> Bool {
        bundleURL?.deletingLastPathComponent().lastPathComponent == "Applications"
    }

    /// `lhs` vem antes de `rhs` na ordem de preferência.
    private static func isPreferred(_ lhs: RunningMural, over rhs: RunningMural) -> Bool {
        let lhsInstalled = isInstalled(lhs.bundleURL)
        let rhsInstalled = isInstalled(rhs.bundleURL)
        if lhsInstalled != rhsInstalled { return lhsInstalled }

        switch (lhs.launchDate, rhs.launchDate) {
        case (let lhsDate?, let rhsDate?) where lhsDate != rhsDate: return lhsDate < rhsDate
        case (.some, .none): return true
        case (.none, .some): return false
        default: break
        }
        return lhs.processID < rhs.processID
    }
}

/// Deixa o ícone da barra de menus só na cópia que é a dona dele, e passa o ícone adiante quando ela fecha.
///
/// Cada cópia avalia por conta própria, toda vez que uma cópia abre ou fecha, com a mesma regra (`MenuBarIconOwnership`):
/// a dona mostra o ícone e as outras o escondem. Quando a dona fecha, a que sobra reavalia e assume.
@MainActor
final class MenuBarIconCoordinator {
    /// Chave da preferência "Mostrar ícone na barra de menus" (guardada ao contrário: `true` esconde o ícone).
    static let iconHiddenKey = "menuBarIconHidden"

    static let shared = MenuBarIconCoordinator(
        isIconHidden: { AppearancePreferences.appDefaults.bool(forKey: iconHiddenKey) },
        setOwner: { PanelHotKeyCenter.shared.setOwner($0) },
        setIconVisible: { MenuBarController.shared.setStatusItemVisible($0) },
        iconHiddenChanged: { DockPresence.menuBarIconHiddenDidChange($0) }
    )

    private let bundleIdentifier: String
    private let processID: pid_t
    private let notificationCenter: NotificationCenter
    private let runningMurals: @MainActor () -> [RunningMural]
    private let isIconHidden: @MainActor () -> Bool
    private let setOwner: @MainActor (Bool) -> Void
    private let setIconVisible: @MainActor (Bool) -> Void
    private let iconHiddenChanged: @MainActor (Bool) -> Void
    private var observers: [any NSObjectProtocol] = []
    private var preferenceObserver: (any NSObjectProtocol)?
    private var runningApplicationsObservation: NSKeyValueObservation?
    /// A preferência na última avaliação: só uma mudança dela reavalia.
    private var lastIconHidden = false

    /// - Parameters:
    ///   - bundleIdentifier: o identificador das cópias que disputam o ícone; só avisos dele reavaliam.
    ///   - processID: o processo desta cópia.
    ///   - notificationCenter: de onde vêm os avisos de aplicativo aberto e fechado.
    ///   - runningMurals: as cópias abertas agora; por padrão, o que o sistema diz (`systemMurals(bundleIdentifier:)`).
    ///   - isIconHidden: se a pessoa pediu para esconder o ícone; esconder não tira a posse nem o atalho.
    ///   - setOwner: dá ou tira desta cópia o atalho global, que só a dona registra, com o ícone à mostra ou não.
    ///   - setIconVisible: mostra ou esconde o ícone desta cópia (só aparece se for a dona e a preferência permitir).
    ///   - iconHiddenChanged: a preferência de esconder mudou desde a última avaliação; o Dock usa para não deixar o app invisível.
    init(
        bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "com.joaocosta.Mural",
        processID: pid_t = getpid(),
        notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        runningMurals: (@MainActor () -> [RunningMural])? = nil,
        isIconHidden: @escaping @MainActor () -> Bool = { false },
        setOwner: @escaping @MainActor (Bool) -> Void = { _ in },
        setIconVisible: @escaping @MainActor (Bool) -> Void,
        iconHiddenChanged: @escaping @MainActor (Bool) -> Void = { _ in }
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.processID = processID
        self.notificationCenter = notificationCenter
        self.runningMurals = runningMurals ?? { Self.systemMurals(bundleIdentifier: bundleIdentifier) }
        self.isIconHidden = isIconHidden
        self.setOwner = setOwner
        self.setIconVisible = setIconVisible
        self.iconHiddenChanged = iconHiddenChanged
    }

    isolated deinit {
        observers.forEach(notificationCenter.removeObserver)
        if let preferenceObserver { NotificationCenter.default.removeObserver(preferenceObserver) }
        runningApplicationsObservation?.invalidate()
    }

    /// Decide agora e passa a reavaliar sempre que uma cópia do Buvard abre ou fecha. Uma segunda chamada só reavalia.
    func start() {
        if runningApplicationsObservation == nil {
            runningApplicationsObservation = NSWorkspace.shared.observe(\.runningApplications, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.runningApplicationsDidChange() }
            }
        }
        if observers.isEmpty {
            observers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification].map { name in
                notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                    // Só valores simples passam para o ator principal: `Notification` não é `Sendable`.
                    let identifier = Self.bundleIdentifier(of: notification)
                    let ended = Self.endedProcessID(of: notification)
                    MainActor.assumeIsolated { self?.handleApplication(withBundleIdentifier: identifier, excluding: ended) }
                }
            }
        }
        if preferenceObserver == nil {
            // Mudar a preferência nos Ajustes vale na hora. O aviso vem a cada gravação de qualquer preferência: só uma
            // mudança desta reavalia.
            preferenceObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.isIconHidden() != self.lastIconHidden else { return }
                    self.evaluate()
                }
            }
        }
        evaluate()
    }

    /// A lista pode mudar sem avisos de ciclo de vida do app em modo `.accessory`.
    func runningApplicationsDidChange() {
        evaluate()
    }

    /// Define a dona e o atalho; o ícone só aparece se esta cópia é a dona e a pessoa não o escondeu.
    func evaluate(excluding ended: pid_t? = nil) {
        // O aviso de término pode chegar antes de a lista do sistema esquecer a cópia que fechou: ela não conta mais.
        let running = runningMurals().filter { $0.processID != ended }
        let isOwner = MenuBarIconOwnership.owner(among: running) == processID
        let hidden = isIconHidden()
        if hidden != lastIconHidden { iconHiddenChanged(hidden) }
        lastIconHidden = hidden
        setOwner(isOwner)
        setIconVisible(isOwner && !hidden)
    }

    /// Um aplicativo abriu ou fechou: reavalia se for uma cópia do Buvard (outra ou esta).
    func handle(_ notification: Notification) {
        handleApplication(withBundleIdentifier: Self.bundleIdentifier(of: notification), excluding: Self.endedProcessID(of: notification))
    }

    private func handleApplication(withBundleIdentifier identifier: String?, excluding ended: pid_t?) {
        guard identifier == bundleIdentifier else { return }
        evaluate(excluding: ended)
    }

    private nonisolated static func bundleIdentifier(of notification: Notification) -> String? {
        (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
    }

    /// O processo que acabou de fechar, num aviso de término; `nil` nos outros avisos.
    private nonisolated static func endedProcessID(of notification: Notification) -> pid_t? {
        guard notification.name == NSWorkspace.didTerminateApplicationNotification else { return nil }
        return (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
    }

    /// As cópias do Buvard abertas agora, segundo o sistema, mais esta cópia se o sistema ainda não a listar (logo depois de
    /// abrir) e sem as que já terminaram.
    static func systemMurals(bundleIdentifier: String) -> [RunningMural] {
        var applications = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .filter { !$0.isTerminated }
        let current = NSRunningApplication.current
        if !applications.contains(where: { $0.processIdentifier == current.processIdentifier }) {
            applications.append(current)
        }
        return applications.map {
            RunningMural(processID: $0.processIdentifier, launchDate: $0.launchDate, bundleURL: $0.bundleURL)
        }
    }
}
