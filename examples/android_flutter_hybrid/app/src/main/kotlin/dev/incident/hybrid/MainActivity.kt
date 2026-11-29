package dev.incident.hybrid

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import dev.incident.android.IncidentSDK
import kotlin.concurrent.thread

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            MaterialTheme {
                Column(Modifier.statusBarsPadding().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    listOf<Pair<String, () -> Unit>>(
                        "Kotlin crash (main)" to { error("Kotlin main crash: null cart") },
                        "Kotlin crash (background)" to {
                            thread(name = "inventory-sync") { error("Inventory sync failed: null SKU") }
                        },
                        "Freeze main (ANR)" to { Thread.sleep(8_000) },
                        "Open Flutter screen" to { startActivity(HybridFlutterActivity.intent(this@MainActivity)) },
                    ).forEach { (label, action) ->
                        Button(
                            onClick = {
                                IncidentSDK.breadcrumb("Tapped $label")
                                action()
                            },
                            modifier = Modifier.fillMaxWidth(),
                        ) { Text(label) }
                    }
                }
            }
        }
    }
}

