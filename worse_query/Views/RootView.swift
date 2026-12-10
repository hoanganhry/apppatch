//
//  RootView.swift
//  worse_query
//
//  Five-tab shell: overview, system information, containers, escape console, logs.
//

import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView(selection: $model.selectedTab) {
            DashboardView(store: model.containers)
                .tabItem { Label(RootTab.overview.title, systemImage: RootTab.overview.symbol) }
                .tag(RootTab.overview)

            SystemInfoView(store: model.containers)
                .tabItem { Label(RootTab.system.title, systemImage: RootTab.system.symbol) }
                .tag(RootTab.system)

            ContainersView(store: model.containers)
                .tabItem { Label(RootTab.containers.title, systemImage: RootTab.containers.symbol) }
                .tag(RootTab.containers)

            SandboxToolView()
                .tabItem { Label(RootTab.sandbox.title, systemImage: RootTab.sandbox.symbol) }
                .tag(RootTab.sandbox)

            LogsView()
                .tabItem { Label(RootTab.logs.title, systemImage: RootTab.logs.symbol) }
                .tag(RootTab.logs)
        }
        .onAppear {
            model.log.startCapture()
            model.log.log("worse_query \(AppConfig.versionDescription) · \(model.osSummary)", level: .info)
        }
    }
}
