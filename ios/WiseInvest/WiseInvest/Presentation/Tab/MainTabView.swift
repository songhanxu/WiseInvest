import SwiftUI

struct MainTabView: View {
    @ObservedObject var coordinator: AppCoordinator
    @AppStorage("appearance") private var appearance = "dark"
    @State private var selectedTab: Tab = .home

    enum Tab: Int {
        case home = 0
        case investment = 1
        case chat = 2
        case profile = 3
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(coordinator: coordinator)
                .tabItem {
                    Label("首页", systemImage: selectedTab == .home ? "house.fill" : "house")
                }
                .tag(Tab.home)

            InvestmentView()
                .tabItem {
                    Label("研究库", systemImage: selectedTab == .investment ? "text.book.closed.fill" : "text.book.closed")
                }
                .tag(Tab.investment)

            ChatTabView(coordinator: coordinator)
                .tabItem {
                    Label("对话", systemImage: selectedTab == .chat
                          ? "bubble.left.and.bubble.right.fill"
                          : "bubble.left.and.bubble.right")
                }
                .tag(Tab.chat)

            ProfileView()
                .tabItem {
                    Label("我的", systemImage: selectedTab == .profile ? "person.circle.fill" : "person.circle")
                }
                .tag(Tab.profile)
        }
        .tint(.accentBlue)
        .toolbarBackground(Color.secondaryBackground, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .id(appearance)
        .onAppear { configureTabBar() }
        .onChange(of: appearance) { _, _ in configureTabBar() }
    }

    private func configureTabBar() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(Color.secondaryBackground)

        appearance.stackedLayoutAppearance.normal.iconColor = UIColor(Color.textTertiary)
        appearance.stackedLayoutAppearance.normal.titleTextAttributes = [
            .foregroundColor: UIColor(Color.textTertiary)
        ]
        appearance.stackedLayoutAppearance.selected.iconColor = UIColor(Color.accentBlue)
        appearance.stackedLayoutAppearance.selected.titleTextAttributes = [
            .foregroundColor: UIColor(Color.accentBlue)
        ]

        appearance.shadowColor = UIColor(white: 1, alpha: 0.08)

        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
}

struct SignInGate: View {
    @EnvironmentObject private var authState: AuthState
    let feature: String

    var body: some View {
        VStack(spacing: 13) {
            Image(systemName: "lock.shield")
                .font(.system(size: 25))
                .foregroundStyle(Color.accentBlue)
            Text("登录后才能使用\(feature)")
                .font(.subheadline)
                .foregroundStyle(Color.textSecondary)
            Button("登录账户") { authState.showLogin() }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentBlue)
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(Color.secondaryBackground, in: RoundedRectangle(cornerRadius: 14))
    }
}
