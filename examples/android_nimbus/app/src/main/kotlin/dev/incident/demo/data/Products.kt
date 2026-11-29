package dev.incident.demo.data

data class Product(val name: String, val priceCents: Int)

val products = listOf(
    Product("Cloud hoodie", 5900),
    Product("Nimbus mug", 1400),
    Product("Sticker pack", 600),
)

fun Int.asPrice() = "$%d.%02d".format(this / 100, this % 100)

fun Product.label() = "$name  ${priceCents.asPrice()}"
