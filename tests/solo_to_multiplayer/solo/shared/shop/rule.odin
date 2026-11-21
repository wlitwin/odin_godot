package shop

Stock :: struct {
    remaining, price: u8,
}

Bag :: struct {
    gems, torches: u8,
}

buy :: proc(stock: ^Stock, bag: ^Bag) -> bool {
    if stock.remaining == 0 || bag.gems < stock.price || bag.torches == max(u8) {
        return false
    }

    stock.remaining -= 1
    bag.gems -= stock.price
    bag.torches += 1
    return true
}
