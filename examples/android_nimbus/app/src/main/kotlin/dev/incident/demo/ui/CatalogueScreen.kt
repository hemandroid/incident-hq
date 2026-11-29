package dev.incident.demo.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import dev.incident.android.IncidentSDK
import dev.incident.demo.data.Product
import dev.incident.demo.data.label
import dev.incident.demo.data.products

@Composable
fun CatalogueScreen(cart: SnapshotStateList<Product>, modifier: Modifier = Modifier) {
    LazyColumn(modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        items(products) { product ->
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                Text(product.label())
                Button(onClick = {
                    IncidentSDK.breadcrumb("Added ${product.name} to cart")
                    cart.add(product)
                }) { Text("Add") }
            }
        }
    }
}
