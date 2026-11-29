package dev.incident.demo.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import dev.incident.android.IncidentSDK
import kotlin.concurrent.thread

@Composable
fun ChaosScreen(modifier: Modifier = Modifier) {
    Column(modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ChaosButton("Pay with expired session") {
            payWithSession()
        }
        ChaosButton("Sync inventory in background") {
            thread(name = "inventory-sync") { error("Inventory sync failed: null SKU") }
        }
        ChaosButton("Freeze checkout (ANR)") {
            Thread.sleep(8_000)
        }
        ChaosButton("Report handled error") {
            IncidentSDK.report(IllegalStateException("Coupon service returned 500"))
        }
    }
}

@Composable
private fun ChaosButton(label: String, onClick: () -> Unit) {
    Button(
        onClick = {
            IncidentSDK.breadcrumb("Tapped $label")
            onClick()
        },
        modifier = Modifier.fillMaxWidth(),
    ) { Text(label) }
}
