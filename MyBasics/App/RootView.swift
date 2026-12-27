import SwiftUI

/// Raíz: según la sesión muestra Login o la app. Al cambiar de usuario, la app se recrea
/// (`.id(userId)`), así no quedan datos de la cuenta anterior en memoria.
struct RootView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.light

    var body: some View {
        @Bindable var env = env
        Group {
            switch env.sessionState {
            case .loading:
                ThemedBackground()
                    .overlay { ProgressView().tint(Theme.accent) }
            case .signedOut:
                LoginView(environment: env)
                    .transition(.opacity)
            case .signedIn(let userId):
                SignedInView(environment: env)
                    .id(userId)
                    .transition(.opacity)
            }
        }
        .animation(Motion.isReduced ? nil : .smooth, value: env.sessionState)
        .task { await env.start() }
        .onOpenURL { url in
            Task { await env.handleOpenURL(url) }
        }
        .sheet(isPresented: $env.isRecoveringPassword) {
            NewPasswordView()
        }
        .errorAlert($env.linkMessage)
        // Una sola moneda para toda la app (y sus hojas), desde un único lugar.
        .environment(\.currency, env.currency)
        .tint(Theme.accent)
        .preferredColorScheme(appearance.colorScheme)
        .onAppear { Motion.isReduced = reduceMotion }
        .onChange(of: reduceMotion) { _, value in Motion.isReduced = value }
    }
}

/// La app con sesión iniciada: pestañas personalizadas + hoja de nuevo/editar gasto.
struct SignedInView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @State private var homeViewModel: HomeViewModel
    @State private var sharedViewModel: SharedViewModel
    @State private var subscriptionsViewModel: SubscriptionsViewModel
    @State private var tab: AppTab = .home
    @State private var editor: ExpenseEditorRoute?

    init(environment: AppEnvironment) {
        let auth = environment.authService
        _homeViewModel = State(initialValue: HomeViewModel(
            repository: environment.expenseRepository,
            subscriptions: environment.subscriptionRepository,
            cache: environment.expenseCache,
            userId: { auth.currentUserId }))
        _sharedViewModel = State(initialValue: SharedViewModel(repository: environment.expenseRepository))
        _subscriptionsViewModel = State(initialValue: SubscriptionsViewModel(
            repository: environment.subscriptionRepository, expenses: environment.expenseRepository))
        #if DEBUG
        // Capturas para el App Store: -screenshotTab shared|subscriptions|settings, -screenshotAddExpense.
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-screenshotTab"), i + 1 < args.count,
           let initial = AppTab.allCases.first(where: { "\($0)" == args[i + 1] }) {
            _tab = State(initialValue: initial)
        }
        if args.contains("-screenshotAddExpense") {
            _editor = State(initialValue: ExpenseEditorRoute(expense: nil))
        }
        #endif
    }

    var body: some View {
        Group {
            switch tab {
            case .home:
                HomeView(
                    viewModel: homeViewModel,
                    onEdit: { editor = ExpenseEditorRoute(expense: $0) },
                    onAdd: { editor = ExpenseEditorRoute(expense: nil) }
                )
            case .shared:
                SharedView(viewModel: sharedViewModel)
            case .subscriptions:
                SubscriptionsView(
                    viewModel: subscriptionsViewModel,
                    repository: env.subscriptionRepository, expenses: env.expenseRepository)
            case .settings:
                SettingsView()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            CustomTabBar(selection: $tab) {
                editor = ExpenseEditorRoute(expense: nil)
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            let subscriptionsChanged = await homeViewModel.syncSubscriptions()
            // Con Inicio listo, se adelanta lo demás para que abra al instante.
            async let categories: Void = refreshCategories()
            async let shared: Void = sharedViewModel.hasLoaded ? () : sharedViewModel.load()
            async let subscriptions: Void = subscriptionsChanged ? subscriptionsViewModel.load() : ()
            _ = await (categories, shared, subscriptions)
        }
        .sheet(item: $editor) { route in
            AddExpenseView(
                viewModel: AddExpenseViewModel(
                    editing: route.expense,
                    categoryRepository: env.categoryRepository,
                    currency: env.currency
                ),
                onSubmit: { expense, appliesToNextCharges in
                    // Guardado optimista: Inicio lo muestra ya y revierte si el servidor falla.
                    Task {
                        await homeViewModel.save(
                            expense, isNew: route.expense == nil, appliesToNextCharges: appliesToNextCharges)
                    }
                    // Las otras pestañas recargan al abrirse; si estás en una, volvemos a Inicio.
                    if tab != .home && route.expense == nil { tab = .home }
                }
            )
        }
    }
}

private extension SignedInView {
    func refreshCategories() async { _ = try? await env.categoryRepository.refreshCategories() }
}

/// Qué abre la hoja: nil = gasto nuevo, o el gasto a editar.
struct ExpenseEditorRoute: Identifiable {
    let id = UUID()
    let expense: Expense?
}
