//
//  worse_queryApp.swift
//  worse_query
//
//  Created by Taj C on 8/20/26.
//

import SwiftUI

@main
struct worse_queryApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
        }
    }
}
