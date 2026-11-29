package dev.incident.demo.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import dev.incident.demo.data.Product
import dev.incident.demo.data.asPrice
import dev.incident.demo.data.label

class Session(val token: String)

// Never assigned: the demo's "expired session" bug.
private lateinit var session: Session

fun payWithSession(): String = session.token

@Composable
fun CartScreen(cart: SnapshotStateList<Product>, modifier: Modifier = Modifier) {
    Column(modifier.padding(16.dp)) {
        cart.forEach { Text(it.label()) }
        Text("Total ${cart.sumOf { it.priceCents }.asPrice()}")
    }
}
