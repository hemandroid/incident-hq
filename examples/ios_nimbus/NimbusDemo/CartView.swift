import IncidentApple
import SwiftUI

struct CartView: View {
    // Always nil: the demo crash is paying after the session expired.
    var session: Session? = nil

    /// Force-unwraps the missing session on purpose: a Swift trap (SIGTRAP) on the main thread.
    func pay() {
        IncidentSDK.breadcrumb("Pay tapped")
        _ = session!.token
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("\(Products.all[0].name) x 1")
                Button("Pay") { pay() }.buttonStyle(.borderedProminent)
            }
            .navigationTitle("Cart")
        }
        .onAppear { IncidentSDK.screen("Cart") }
    }
}
