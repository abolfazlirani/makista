import Foundation

struct SecretRecipe: Codable, Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable { case words, characters, digits }
    var kind = Kind.words
    var wordCount = 8
    var separator = "-"
    var capitalizes = false
    var addsNumber = false
    var length = 20
    var usesUppercase = true
    var usesDigits = true
    var usesSymbols = true
    /// Leaves out characters that look alike, such as l, I, 1, O and 0.
    var avoidsLookAlikes = true
    var pinLength = 6

    /// The sets that a random password draws from; each appears at least once.
    var characterSets: [[Character]] {
        let look = Set("lI1O0o|")
        func set(_ s: String) -> [Character] { s.filter { !avoidsLookAlikes || !look.contains($0) } }
        return [set("abcdefghijklmnopqrstuvwxyz")] + (usesUppercase ? [set("ABCDEFGHIJKLMNOPQRSTUVWXYZ")] : [])
            + (usesDigits ? [set("0123456789")] : []) + (usesSymbols ? [set("!@#$%^&*()-_=+[]{};:,.?/|")] : [])
    }
}

enum SecretStrength: Int, Comparable, CaseIterable, Sendable {
    case weak, fair, good, strong, excellent
    init(bits: Double) { self = bits < 40 ? .weak : bits < 60 ? .fair : bits < 75 ? .good : bits < 100 ? .strong : .excellent }
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    @MainActor var title: String {
        switch self {
        case .weak: t("Weak", "ضعیف")
        case .fair: t("Fair", "متوسط")
        case .good: t("Good", "خوب")
        case .strong: t("Strong", "قوی")
        case .excellent: t("Excellent", "عالی")
        }
    }
}

struct MadeSecret: Equatable, Sendable {
    var text: String
    /// How many yes-or-no guesses it is worth, counted from the recipe and not from the text.
    var bits: Double
    var strength: SecretStrength { SecretStrength(bits: bits) }
}

enum SecretMaker {
    /// The system generator is the one Apple provides for cryptography.
    static func make(_ recipe: SecretRecipe) -> MadeSecret {
        var random = SystemRandomNumberGenerator()
        return make(recipe, using: &random)
    }

    static func make<R: RandomNumberGenerator>(_ recipe: SecretRecipe, using random: inout R) -> MadeSecret {
        switch recipe.kind {
        case .words:
            let count = min(max(recipe.wordCount, 1), 20)
            var parts = (0..<count).map { _ in words[Int.random(in: 0..<words.count, using: &random)] }
            if recipe.capitalizes { parts = parts.map(\.capitalized) }
            var bits = Double(count) * log2(Double(words.count))
            if recipe.addsNumber {
                parts[Int.random(in: 0..<count, using: &random)] += String(Int.random(in: 0...9, using: &random))
                bits += log2(10 * Double(count))
            }
            return MadeSecret(text: parts.joined(separator: recipe.separator), bits: bits)
        case .digits:
            let count = min(max(recipe.pinLength, 3), 32)
            return MadeSecret(text: String((0..<count).map { _ in Character(String(Int.random(in: 0...9, using: &random))) }), bits: Double(count) * log2(10))
        case .characters:
            let sets = recipe.characterSets, pool = sets.flatMap { $0 }
            let count = min(max(recipe.length, sets.count), 128)
            // Drawing again until every set appears keeps each valid password equally likely.
            while true {
                let picked = (0..<count).map { _ in pool[Int.random(in: 0..<pool.count, using: &random)] }
                if sets.allSatisfy({ set in picked.contains { set.contains($0) } }) {
                    return MadeSecret(text: String(picked), bits: bits(sets: sets.map(\.count), length: count))
                }
            }
        }
    }

    /// The exact number of passwords that contain every set, by inclusion and exclusion.
    static func bits(sets: [Int], length: Int) -> Double {
        let total = Double(sets.reduce(0, +))
        var share = 0.0
        for mask in 0..<(1 << sets.count) {
            let missing = sets.indices.filter { mask >> $0 & 1 == 1 }.reduce(0) { $0 + sets[$1] }
            share += (mask.nonzeroBitCount % 2 == 0 ? 1 : -1) * pow((total - Double(missing)) / total, Double(length))
        }
        return Double(length) * log2(total) + log2(share)
    }

    /// A rough upper guess for text someone typed. Runs, repeats and few different characters count for less.
    static func estimatedBits(_ text: String) -> Double {
        let scalars = Array(text.unicodeScalars)
        guard !scalars.isEmpty else { return 0 }
        var pool = 0.0
        if scalars.contains(where: { ("a"..."z").contains($0) }) { pool += 26 }
        if scalars.contains(where: { ("A"..."Z").contains($0) }) { pool += 26 }
        if scalars.contains(where: { ("0"..."9").contains($0) }) { pool += 10 }
        if scalars.contains(where: { $0.isASCII && !CharacterSet.alphanumerics.contains($0) }) { pool += 33 }
        if scalars.contains(where: { !$0.isASCII }) { pool += 40 }
        var useful = 1.0
        for i in scalars.indices.dropFirst() {
            let step = Int(scalars[i].value) - Int(scalars[i - 1].value)
            useful += abs(step) <= 1 ? 0.25 : 1
        }
        let unique = Double(Set(scalars).count)
        return min(useful * log2(pool), unique * 1.5 * log2(pool))
    }

    /// Short, common, easily told apart English words, picked for Makista.
    static let words: [String] = Array(Set("""
    acorn actor adult agent alarm album alley almond amber anchor angle ankle apple apron arch arena arrow artist atlas attic autumn avenue bacon badge \
    bagel baker balcony ballet bamboo banana banjo banner barber bargain barley barn barrel basil basin basket bath battery beach beacon beaver bed bee \
    beetle bell belt bench berry bicycle bike birch bird biscuit bison blanket blender blossom blouse blue board boat bobcat bonfire bonnet book boot \
    border bottle boulder bowl box bracelet brass brave bread breeze brick bridge bright brook broom brown brush bubble bucket buckle buffalo bugle builder \
    bundle bunny burrow bus bush butter button cabin cabinet cable cactus cake calendar camel camera camp canal candle candy canoe canvas canyon cape captain \
    caramel caravan card cargo carnival carpet carrot castle cat cattle cave cedar cello cement center ceramic cereal chain chair chalk channel chapter charcoal \
    cheese chef cherry chess chest chicken chimney chin chip chisel choir cider cinema cinnamon circle circus citrus city clam clarinet clay clean clever cliff \
    clock cloth cloud clover clown coach coal coast coat cobalt cobra cocoa coconut coffee coin collar color comb comet comic compass concert cookie copper \
    coral cork corn corner cotton couch cougar country cousin cow coyote crab cradle crane crater crayon cream creek cricket crimson crisp crocus crow crown \
    crystal cube cucumber cup curtain curve cushion cycle cypress daisy dance dawn deer delta dentist desert desk diamond diary dinner dish diver doctor dolphin \
    domino donkey door dough dove dragon drawer dream dress drift drill drum duck dune dusk eagle early earth easel east echo eclipse eel egg elbow elephant elk \
    elm ember emerald engine envelope evening falcon family farmer feast feather fence fern ferry fiddle field fig finch finger fire fish flag flame flamingo \
    flannel flask flour flower flute foam fog forest fork fossil fountain fox frame freckle fresh friend frog frost fruit galaxy gallery garage garden garlic \
    garnet gate gazelle gecko gentle geyser ghost giant ginger giraffe glacier glass glider globe glove glue goat gold goose gorilla grain granite grape \
    graph grass gravel gravy green grill grocery ground guitar gull hail hair hammer hammock hamster happy harbor harp harvest hat hawk hazel heart heater \
    hedge helmet herb heron hill hinge hippo hobby hockey holiday hollow honey hood hook horizon horn horse hotel house hut ice igloo indigo ink inlet \
    insect iron island ivory ivy jacket jaguar jam jar jasmine jazz jeans jelly jersey jewel jigsaw journal judge juggle juice jungle juniper kangaroo kayak \
    kettle key kingdom kitchen kite kitten kiwi knee knight knot koala label lace ladder lagoon lake lamb lamp lantern laptop large lasso laundry lava lavender \
    lawn leaf leather lemon lentil leopard letter lettuce lever library lighthouse lilac lily lime linen lion lizard llama lobster locket log lotus lucky lumber \
    lunar lunch lynx machine magnet mammoth mango mantle maple marble march margin market maroon marsh mask mason meadow medal melody melon mentor merry metal \
    meteor midnight milk mill mint mirror mitten model mole monkey month moon moose morning mosaic moss moth motor mountain mouse muffin mug mulberry mural museum \
    mushroom music mustard napkin narrow nature navy nectar needle nephew nest night noodle north notebook nutmeg oak oasis oat ocean octopus office olive onion \
    opal opera orange orbit orchard orchid oregano organ ostrich otter outdoor oval oven owl oyster paddle painter palace palm pancake panda panel panther paper \
    parade parcel park parrot parsley party pasta pastry patch path patio peach peacock peanut pear pearl pebble pecan pedal pelican pencil penguin pepper \
    perch perfume piano pickle picnic picture pigeon pillow pilot pine pink pioneer pirate pistachio pitcher pizza planet plank plant plate plaza plum pocket \
    poem polar pond pony poplar poppy porch postcard potato pottery powder prairie present pretzel prism puddle pudding puffin pulley pumpkin puppet puppy \
    purple puzzle pyramid quail quartz queen quick quiet quilt quiver rabbit raccoon radio radish raft railway rain raisin ranch rapid raven recipe reef \
    ribbon rice riddle river road robin robot rocket roof rooster root rope rose rowboat royal ruby rug ruler saddle saffron sage sailor salad salmon salt sand \
    sandal sapphire sardine satin saturn saucer sauna savanna scarf scarlet school scissors scooter scout seal season seed sesame shadow shark sheep shelf shell \
    shepherd shield ship shirt shoe shovel shower shrimp signal silk silver singer sketch ski skirt sky sled sleeve slipper sloth slow smile smoke snack snail snow \
    soap soccer sock sofa soil solar song soup south spark sparrow spice spider spinach spiral sponge spoon spring spruce square squash squid squirrel stable \
    stadium stamp star statue steam steel stem stone stool stork storm story stove straw stream street string sugar suitcase summer sunset surf swallow swan \
    sweater swift swing syrup table tablet tailor tangerine tango tapestry taxi teacher teapot temple tennis tent theater thimble thistle thread throne thunder \
    ticket tiger tile timber toast toffee tomato topaz torch tortoise toucan towel tower town toy tractor trail train tray treasure tree triangle trophy trout \
    truck trumpet trunk tulip tuna tundra tunnel turkey turnip turtle twig twilight ukulele umbrella unicorn uniform valley vanilla vase velvet village vine \
    vinegar violet violin visitor volcano voyage waffle wagon walnut walrus water wave weasel weather weaver wheat wheel whistle willow window winter wizard \
    wolf wombat wood wool world wren wrist writer yacht yarn yellow yogurt zebra zenith zero zigzag zinc zipper \
    abacus airport almanac antler apricot aquarium archer armor aspen axle bandana bayou beanbag bedrock beehive bellows bishop bluebell bobbin \
    bookcase boomerang boulevard bracket bramble breakfast broccoli bronze buckwheat bulldog bumblebee butterfly buzzard cabbage calculator campfire \
    canary candlestick cantaloupe cardinal cartoon cashew catfish cauliflower celery centaur chameleon chariot checkers cheetah chestnut chimpanzee \
    chipmunk chopstick citadel clipboard cloak clockwork cobbler cockatoo compost conductor corridor cottage courtyard cowboy crescent crossbow \
    crossroad cufflink cupcake currant cutlery cyclone daffodil dahlia dairy dandelion dashboard daylight decoder detective dewdrop diagram dinosaur \
    doorbell dormouse doorway dragonfly drizzle drummer eggplant elevator emblem embroidery emperor escalator espresso estuary eucalyptus explorer \
    fable factory fairway farmhouse festival firefly fireplace fisherman fjord flagpole flashlight foghorn foothill footpath foundry foxglove gardener \
    gargoyle gazebo gemstone giggle gingerbread glimmer goblet goldfish gondola gourd grapefruit grasshopper greenhouse griffin guava gumdrop gymnast \
    hallway hamlet handbook harmonica harpoon haystack headlight hedgehog heirloom hexagon hibiscus highway hornet hourglass hummingbird hydrant \
    iceberg icicle iguana inkwell jackal jellyfish jewelry jukebox kerchief keyboard kingfisher knapsack ladybug lantana lark lattice lemonade licorice \
    lifeboat limestone locomotive lollipop lullaby mackerel magician magpie mandolin marigold marmalade marmot meadowlark meatball merchant microscope \
    millstone minnow minstrel moonbeam mountaineer nectarine nightingale nomad nozzle nugget nursery
    """.split { $0 == " " || $0 == "\n" }.map(String.init))).sorted()
}
