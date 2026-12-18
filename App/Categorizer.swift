import Foundation

enum Categorizer {
    private static let words: [(SpendCategory, [String])] = [
        (.food, ["shake", "smoothie", "coffee", "latte", "tea", "boba", "lunch", "dinner", "breakfast", "brunch",
                 "snack", "snacks", "burger", "pizza", "taco", "tacos", "burrito", "sushi", "sandwich", "salad",
                 "ramen", "noodles", "rice", "chicken", "fries", "cheese", "milk", "bread", "eggs", "fruit", "water",
                 "soda", "beer", "wine", "drinks", "dessert", "cake", "donut", "cookie", "chips", "chocolate",
                 "groceries", "grocery", "food", "restaurant", "cafe", "starbucks", "chipotle", "mcdonald's",
                 "doordash", "candy", "juice", "meal"]),
        (.transport, ["uber", "lyft", "taxi", "cab", "bus", "train", "metro", "subway", "gas", "fuel", "petrol",
                      "parking", "toll", "flight", "fare", "scooter", "ticket to"]),
        (.bills, ["rent", "electricity", "electric", "power", "internet", "wifi", "phone bill", "bill", "insurance",
                  "subscription", "utilities", "loan", "tuition", "icloud"]),
        (.fun, ["movie", "movies", "cinema", "game", "games", "concert", "netflix", "spotify", "party", "bowling",
                "arcade", "museum", "show", "book", "books"]),
        (.health, ["gym", "pharmacy", "medicine", "doctor", "dentist", "vitamins", "prescription", "haircut"]),
        (.shopping, ["shirt", "shoes", "clothes", "jeans", "jacket", "dress", "amazon", "target", "walmart", "ikea",
                     "charger", "headphones", "gift", "laptop", "bag", "makeup", "socks"])
    ]

    static func category(for title: String, learned: [String: SpendCategory]) -> SpendCategory {
        let text = title.lowercased()
        if let known = learned[text] { return known }
        let tokens = Set(text.split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init))
        for (category, list) in words {
            for word in list where word.contains(" ") ? text.contains(word) : tokens.contains(word) {
                return category
            }
        }
        return .other
    }
}
