import IncidentApple
import SwiftUI

struct CatalogueView: View {
    var body: some View {
        NavigationStack {
            List(Products.all) { product in
                HStack {
                    Text(product.name)
                    Spacer()
                    Text("$\(Int(product.price))").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Catalogue")
        }
        .onAppear { IncidentSDK.screen("Catalogue") }
    }
}
