import Foundation
import SwiftData

/// Seeds illustrative SAMPLE data exactly once per dataset version.
///
/// Your upcoming trips (Japan, then New York) have fixed dates, so everyone who opens Atlas sees
/// the same plans still ahead. Past trips and friends' trips are relative to the first launch, so
/// there is always travel history and a friend traveling now. Every record is flagged `isSample`;
/// flight numbers and schedules are illustrative, not verified live information.
enum SampleDataSeeder {
    static let datasetVersion = 1
    static let defaultsKey = "atlas.sampleDataVersion"
    /// Wednesday, May 19, 2027: after Swift Student Challenge judging. Change this one line to move
    /// both upcoming trips; keep it a Wednesday so the weekdays in the docs stay right.
    static let japanStart = DayKey(year: 2027, month: 5, day: 19)

    /// The fixed start date. Once that has passed, the same plans about a year later (52 weeks, so
    /// the weekdays match), because a sample trip that already began couldn't show what's ahead.
    static func upcomingJapanStart(today: DayKey) -> DayKey {
        var start = japanStart
        while start <= today { start = start.adding(days: 364) }
        return start
    }

    @discardableResult
    static func seedIfNeeded(context: ModelContext, today: DayKey = .today(), defaults: UserDefaults = .standard) -> Bool {
        if defaults.integer(forKey: defaultsKey) >= datasetVersion { return false }
        // The store may have survived a defaults reset; never duplicate sample trips.
        let existing = (try? context.fetchCount(FetchDescriptor<Trip>(predicate: #Predicate { $0.isSample }))) ?? 0
        if existing > 0 {
            defaults.set(datasetVersion, forKey: defaultsKey)
            return false
        }
        seed(context: context, today: today)
        try? context.save()
        defaults.set(datasetVersion, forKey: defaultsKey)
        return true
    }

    /// Removes every sample record (used by "Reset Sample Data").
    static func removeSampleData(context: ModelContext, defaults: UserDefaults = .standard) {
        for trip in (try? context.fetch(FetchDescriptor<Trip>(predicate: #Predicate { $0.isSample }))) ?? [] {
            context.delete(trip)
        }
        for friend in (try? context.fetch(FetchDescriptor<FriendProfile>(predicate: #Predicate { $0.isSample }))) ?? [] {
            context.delete(friend)
        }
        try? context.save()
        defaults.removeObject(forKey: defaultsKey)
    }

    static func seed(context: ModelContext, today: DayKey) {
        let b = Builder(context: context)
        seedJapan(b, today: today)
        seedNewYork(b, today: today)
        seedPacificCoast(b, today: today)
        seedLondonParis(b, today: today)
        seedGreece(b, today: today)
        seedFriends(b, today: today)
    }

    // MARK: Japan — the next trip, on fixed dates

    private static func seedJapan(_ b: Builder, today: DayKey) {
        let s = upcomingJapanStart(today: today)
        let d = { (n: Int) in s.adding(days: n) }
        let trip = b.trip("Japan Discovery", start: s, end: d(9), key: "japan",
                          destinations: ["city-tokyo", "city-kyoto", "city-osaka"])

        let outbound = b.journey(trip, .flight, "apt-IAH", "apt-NRT", day: d(0), dep: (10, 50), arr: (1, 14, 25),
                                 op: "United", number: "UA 7", status: .booked)
        outbound.aircraft = "Boeing 787-10"; outbound.cabin = "Premium Economy"; outbound.seat = "21A"
        outbound.departureTerminal = "E"; outbound.arrivalTerminal = "1"
        outbound.bookingReference = "K7Q2LM"

        let tokyoStay = b.stay(trip, "stay-park-hyatt-tokyo", in: d(1), out: d(4), inTime: (17, 0), outTime: (10, 0), status: .booked)
        tokyoStay.roomDetails = "Park Deluxe King, 47th floor"; tokyoStay.confirmationCode = "PH-58821"
        tokyoStay.price = 312_000; tokyoStay.currencyCode = "JPY"

        b.dine(trip, "dine-omoide-yokocho", day: d(1), time: (19, 30))
        b.visit(trip, "poi-sensoji", day: d(2), time: (9, 0))
        b.visit(trip, "poi-tokyo-skytree", day: d(2), time: (11, 30))
        b.dine(trip, "dine-ichiran-shibuya", day: d(2), time: (13, 0))
        b.visit(trip, "poi-teamlab-planets", day: d(2), time: (15, 30))
        b.dine(trip, "dine-gonpachi", day: d(2), time: (19, 0), party: 2, reference: "GP-2219", price: 3, notes: "Ask for the upstairs counter seats.")

        b.dine(trip, "dine-sushi-dai", day: d(3), time: (7, 0), party: 2, price: 3, notes: "Queue opens early; arrive by 5:30.")
        b.visit(trip, "poi-tsukiji-outer", day: d(3), time: (9, 30))
        b.visit(trip, "poi-shinjuku-gyoen", day: d(3), time: (13, 0))
        b.visit(trip, "poi-shibuya-crossing", day: d(3), time: (16, 30))
        b.dine(trip, "dine-afuri-ebisu", day: d(3), time: (19, 30), party: 2, price: 1)

        let shinkansen = b.journey(trip, .train, "stn-tokyo-station", "stn-kyoto-station", day: d(4), dep: (11, 0), arr: (0, 13, 15),
                                   op: "JR Central", number: "Nozomi 225", status: .booked,
                                   extra: [(35.6285, 139.7387), (35.5079, 139.6175), (35.256, 139.155), (35.104, 139.077), (34.98, 138.39), (34.70, 137.73), (35.1709, 136.8815), (35.32, 136.68), (35.31, 136.29)])
        shinkansen.platform = "16"; shinkansen.carriage = "7"; shinkansen.seat = "12E"
        let ryokan = b.stay(trip, "stay-hiiragiya", in: d(4), out: d(6), inTime: (15, 0), outTime: (10, 0))
        ryokan.roomDetails = "Garden-view tatami room"; ryokan.confirmationCode = "HRG-0412"
        ryokan.arrivalRule = ArrivalRule(minutes: 18 * 60, line: "Please tell us in advance if you will arrive after 6:00 PM.")
        b.visit(trip, "poi-kiyomizudera", day: d(4), time: (16, 0))
        b.dine(trip, "dine-kikunoi", day: d(4), time: (19, 0), party: 2, reference: "KKN-88412", price: 4)

        b.visit(trip, "poi-fushimi-inari", day: d(5), time: (7, 30))
        b.dine(trip, "dine-arabica-higashiyama", day: d(5), time: (10, 0), price: 1)
        b.visit(trip, "poi-arashiyama", day: d(5), time: (11, 30))
        b.visit(trip, "poi-kinkakuji", day: d(5), time: (14, 30))
        b.visit(trip, "poi-gion", day: d(5))
        b.dine(trip, "dine-menbaka", day: d(5), time: (19, 0), party: 2, price: 2)

        b.journey(trip, .train, "stn-kyoto-station", "stn-osaka-station", day: d(6), dep: (11, 30), arr: (0, 12, 0),
                  op: "JR West", number: "Special Rapid", status: .planned, extra: [(34.85, 135.62), (34.77, 135.54)])
        // The Osaka nights have no stay on purpose: it is what Check My Plan finds first.
        b.visit(trip, "poi-osaka-castle", day: d(6), time: (13, 0))
        b.visit(trip, "poi-dotonbori", day: d(6), time: (18, 0))
        b.dine(trip, "dine-mizuno", day: d(6), time: (19, 30), party: 2, price: 2)
        b.visit(trip, "poi-nara-park", day: d(7))
        b.dine(trip, "dine-kuromon", day: d(7), time: (12, 0), price: 2)
        b.visit(trip, "poi-shinsekai", day: d(7), time: (16, 0))
        b.dine(trip, "dine-daruma-shinsekai", day: d(7), time: (18, 30), price: 1)
        b.visit(trip, "poi-usj", day: d(8), time: (9, 0))
        b.dine(trip, "dine-kani-doraku", day: d(8), time: (19, 0), party: 2, reference: "KD-5531", price: 3)

        b.journey(trip, .flight, "apt-ITM", "apt-HND", day: d(9), dep: (12, 0), arr: (0, 13, 10), op: "JAL", number: "JL 112", status: .booked)
        b.journey(trip, .flight, "apt-HND", "apt-IAH", day: d(9), dep: (18, 50), arr: (0, 16, 40), op: "ANA", number: "NH 114", status: .booked)
    }

    // MARK: New York — upcoming, four weeks after Japan

    private static func seedNewYork(_ b: Builder, today: DayKey) {
        let s = upcomingJapanStart(today: today).adding(days: 29)
        let d = { (n: Int) in s.adding(days: n) }
        let trip = b.trip("New York Long Weekend", start: s, end: d(4), key: "newyork", destinations: ["city-newyork"])
        let f = b.journey(trip, .flight, "apt-IAH", "apt-LGA", day: d(0), dep: (8, 15), arr: (0, 12, 40), op: "United", number: "UA 1985", status: .booked)
        f.cabin = "Economy"; f.seat = "14C"; f.aircraft = "Boeing 737 MAX 9"
        let hotel = b.stay(trip, "stay-standard-high-line", in: d(0), out: d(4), inTime: (15, 0), outTime: (11, 0), status: .booked)
        hotel.confirmationCode = "STD-77310"; hotel.roomDetails = "Hudson River view King"
        b.visit(trip, "poi-high-line", day: d(0), time: (16, 30))
        b.dine(trip, "dine-joes-pizza", day: d(0), time: (20, 0), price: 1)
        b.visit(trip, "poi-the-met", day: d(1), time: (10, 0))
        b.visit(trip, "poi-central-park", day: d(1), time: (14, 0))
        b.dine(trip, "dine-le-bernardin", day: d(1), time: (19, 30), party: 2, reference: "LB-40921", price: 4)
        b.journey(trip, .ferry, "port-battery-park-ferry", "port-liberty-island-dock", day: d(2), dep: (9, 30), arr: (0, 9, 50),
                  op: "Statue City Cruises", number: "", status: .booked, extra: [(40.6965, -74.0300)])
        b.visit(trip, "poi-statue-of-liberty", day: d(2), time: (10, 0))
        b.visit(trip, "poi-brooklyn-bridge", day: d(2), time: (15, 0))
        b.dine(trip, "dine-katz", day: d(2), time: (13, 0), price: 2)
        b.visit(trip, "poi-moma", day: d(3), time: (11, 0))
        b.visit(trip, "poi-top-of-the-rock", day: d(3), time: (18, 30))
        b.dine(trip, "dine-levain", day: d(3), price: 1)
        b.journey(trip, .flight, "apt-LGA", "apt-IAH", day: d(4), dep: (14, 0), arr: (0, 17, 5), op: "United", number: "UA 2203", status: .booked)
    }

    // MARK: Pacific Coast road trip — historical

    private static func seedPacificCoast(_ b: Builder, today: DayKey) {
        let s = today.adding(days: -430)
        let d = { (n: Int) in s.adding(days: n) }
        let trip = b.trip("Pacific Coast Highway", start: s, end: d(7), key: "pch",
                          destinations: ["city-sanfrancisco", "city-bigsur", "city-losangeles"])
        b.journey(trip, .flight, "apt-IAH", "apt-SFO", day: d(0), dep: (9, 0), arr: (0, 11, 5), op: "United", number: "UA 1170", status: .completed)
        b.stay(trip, "stay-hotel-zephyr", in: d(0), out: d(2), status: .completed)
        b.visit(trip, "poi-golden-gate", day: d(0), time: (16, 0), status: .visited)
        b.dine(trip, "dine-swan-oyster", day: d(0), time: (19, 0), status: .visited, rating: 5, dishes: ["Sicilian sashimi", "Crab back"], favorite: true)
        b.visit(trip, "poi-alcatraz", day: d(1), time: (10, 0), status: .visited)
        b.dine(trip, "dine-tartine", day: d(1), time: (8, 30), status: .visited, rating: 5, dishes: ["Morning bun", "Country loaf"])

        let sfMonterey = b.journey(trip, .drive, "city-sanfrancisco", "city-monterey", day: d(2), op: "", number: "Highway 1 South", status: .completed,
                                   extra: [(37.69, -122.47), (37.4636, -122.4286), (37.2552, -122.3830), (36.9741, -122.0308), (36.8044, -121.7869)])
        sfMonterey.vehicle = "Rental convertible"
        b.dine(trip, "dine-phils-fish", day: d(2), time: (13, 0), status: .visited, rating: 4, dishes: ["Cioppino"])
        b.stay(trip, "stay-monterey-plaza", in: d(2), out: d(3), status: .completed)
        b.visit(trip, "poi-monterey-aquarium", day: d(2), time: (15, 30), status: .visited)
        b.visit(trip, "poi-seventeen-mile", day: d(3), time: (9, 0), status: .visited)

        b.journey(trip, .drive, "city-monterey", "city-bigsur", day: d(3), op: "", number: "Highway 1 South", status: .completed,
                  extra: [(36.5552, -121.9233), (36.3715, -121.9017)])
        let bixby = b.visit(trip, "poi-bixby-bridge", day: d(3), time: (12, 0), status: .visited)
        b.memory(trip, visit: bixby, "Bixby in the fog", "The bridge appeared out of the marine layer for exactly ninety seconds. Long enough.", day: d(3), art: ["coast-bridge"], favorite: true)
        b.stay(trip, "stay-big-sur-cabins", in: d(3), out: d(4), status: .completed)
        b.visit(trip, "poi-pfeiffer-beach", day: d(3), time: (16, 30), status: .visited)
        let nepenthe = b.dine(trip, "dine-nepenthe", day: d(3), time: (19, 0), status: .visited, party: 2, price: 3, rating: 5,
                              dishes: ["Ambrosia burger", "Basket of fries"], favorite: true)
        b.memory(trip, dining: nepenthe, "Sunset at Nepenthe", "Eight hundred feet above the Pacific with a burger. The sun went down in about four colors.", day: d(3), art: ["cliff-sunset"])
        b.dine(trip, "dine-big-sur-bakery", day: d(4), time: (8, 0), status: .visited, rating: 4)
        b.visit(trip, "poi-mcway-falls", day: d(4), time: (10, 0), status: .visited)

        b.journey(trip, .drive, "city-bigsur", "city-sanluisobispo", day: d(4), op: "", number: "Highway 1 South", status: .completed,
                  extra: [(36.1580, -121.6722), (35.9122, -121.4630), (35.7786, -121.3300), (35.6439, -121.1898), (35.5641, -121.0807), (35.3658, -120.8499)])
        b.visit(trip, "poi-hearst-castle", day: d(4), time: (13, 0), status: .visited)
        b.visit(trip, "poi-morro-rock", day: d(4), time: (16, 0), status: .visited)
        b.stay(trip, "stay-madonna-inn", in: d(4), out: d(5), status: .completed)
        b.dine(trip, "dine-firestone-grill", day: d(4), time: (19, 0), status: .visited, rating: 4, dishes: ["Tri-tip sandwich"])

        b.journey(trip, .drive, "city-sanluisobispo", "city-santabarbara", day: d(5), op: "", number: "US-101 South", status: .completed,
                  extra: [(35.1428, -120.6413), (34.9530, -120.4357), (34.6136, -120.1927), (34.4719, -120.2269), (34.4358, -119.8276)])
        b.stay(trip, "stay-hotel-californian", in: d(5), out: d(6), status: .completed)
        b.visit(trip, "poi-sb-mission", day: d(5), time: (14, 0), status: .visited)
        b.dine(trip, "dine-la-super-rica", day: d(5), time: (18, 30), status: .visited, rating: 5, dishes: ["Rajas", "Super-Rica Especial"], favorite: true)

        b.journey(trip, .drive, "city-santabarbara", "city-losangeles", day: d(6), op: "", number: "Highway 1 South", status: .completed,
                  extra: [(34.2746, -119.2290), (34.1975, -119.1771), (34.0259, -118.7798), (34.0195, -118.4912)])
        b.stay(trip, "stay-silver-lake-loft", category: .airbnb, in: d(6), out: d(7), status: .completed)
        b.visit(trip, "poi-santa-monica-pier", day: d(6), time: (13, 0), status: .visited)
        b.visit(trip, "poi-griffith", day: d(6), time: (18, 30), status: .visited)
        b.visit(trip, "poi-getty-center", day: d(7), time: (10, 0), status: .skipped)
        b.dine(trip, "dine-grand-central-market", day: d(7), time: (12, 0), status: .visited, rating: 4)
        b.journey(trip, .flight, "apt-LAX", "apt-IAH", day: d(7), dep: (16, 30), arr: (0, 22, 0), op: "United", number: "UA 2290", status: .completed)
    }

    // MARK: London & Paris — historical business trip

    private static func seedLondonParis(_ b: Builder, today: DayKey) {
        let s = today.adding(days: -215)
        let d = { (n: Int) in s.adding(days: n) }
        let trip = b.trip("London & Paris", start: s, end: d(6), key: "londonparis", purpose: .business,
                          destinations: ["city-london", "city-paris"])
        let f = b.journey(trip, .flight, "apt-IAH", "apt-LHR", day: d(0), dep: (17, 35), arr: (1, 8, 45), op: "British Airways", number: "BA 194", status: .completed)
        f.aircraft = "Boeing 787-9"; f.cabin = "Business"; f.seat = "7A"
        b.memory(trip, journey: f, "Sunrise over the Atlantic", "Woke up somewhere past Greenland with the whole wing lit orange. Breakfast could wait.", day: d(1), art: ["wing-sunrise"])
        b.stay(trip, "stay-kimpton-fitzroy", in: d(1), out: d(4), status: .completed)
        b.visit(trip, "poi-british-museum", day: d(1), time: (15, 0), status: .visited)
        let dishoom = b.dine(trip, "dine-dishoom-shoreditch", day: d(1), time: (20, 0), status: .visited, party: 2, price: 2, rating: 5,
                             dishes: ["Black daal", "Bacon naan roll"], notes: "Go early; the queue doubles after eight.", favorite: true)
        b.memory(trip, dining: dishoom, "Dinner under the lamps", "The whole room glowed amber. One pot of black daal, two spoons, and a conversation that outlasted the kitchen.", day: d(1), art: ["lantern-alley"], favorite: true)
        b.dine(trip, "dine-st-john", day: d(2), time: (19, 30), status: .visited, party: 4, price: 3, rating: 4, dishes: ["Roast bone marrow"])
        b.visit(trip, "poi-tate-modern", day: d(3), time: (17, 0), status: .visited)
        b.dine(trip, "dine-monmouth-borough", day: d(3), time: (8, 30), status: .visited, rating: 4)
        b.visit(trip, "poi-borough-market", day: d(3), time: (12, 0), status: .visited)
        let eurostar = b.journey(trip, .train, "stn-st-pancras", "stn-gare-du-nord", day: d(4), dep: (9, 31), arr: (0, 12, 47),
                                 op: "Eurostar", number: "9014", status: .completed, extra: [(51.44, 0.32), (51.14, 1.05), (50.93, 1.80), (50.63, 3.07), (49.85, 2.85)])
        eurostar.carriage = "11"; eurostar.seat = "61"
        b.stay(trip, "stay-pavillon-reine", in: d(4), out: d(6), status: .completed)
        b.visit(trip, "poi-orsay", day: d(4), time: (15, 0), status: .visited)
        b.dine(trip, "dine-comptoir-relais", day: d(4), time: (20, 0), status: .visited, rating: 4)
        b.dine(trip, "dine-du-pain", day: d(5), time: (8, 0), status: .visited, rating: 5, dishes: ["Escargot pistache-chocolat"])
        b.visit(trip, "poi-louvre", day: d(5), time: (10, 0), status: .visited)
        b.journey(trip, .flight, "apt-CDG", "apt-IAH", day: d(6), dep: (10, 25), arr: (0, 14, 5), op: "Air France", number: "AF 640", status: .completed)
    }

    // MARK: Greek Islands — historical, with a Frankfurt connection and ferries

    private static func seedGreece(_ b: Builder, today: DayKey) {
        let s = today.adding(days: -820)
        let d = { (n: Int) in s.adding(days: n) }
        let trip = b.trip("Greek Islands", start: s, end: d(9), key: "greece", destinations: ["city-athens", "city-santorini", "city-naxos"])
        b.journey(trip, .flight, "apt-IAH", "apt-FRA", day: d(0), dep: (16, 0), arr: (1, 8, 40), op: "Lufthansa", number: "LH 441", status: .completed)
        b.journey(trip, .flight, "apt-FRA", "apt-ATH", day: d(1), dep: (10, 30), arr: (0, 14, 10), op: "Lufthansa", number: "LH 1284", status: .completed)
        b.stay(trip, "stay-grande-bretagne", in: d(1), out: d(3), status: .completed)
        b.visit(trip, "poi-acropolis", day: d(2), time: (8, 0), status: .visited)
        b.visit(trip, "poi-acropolis-museum", day: d(2), time: (11, 0), status: .visited)
        b.dine(trip, "dine-karamanlidika", day: d(2), time: (20, 30), status: .visited, rating: 5, dishes: ["Pastourma", "Meze platter"], favorite: true)
        b.journey(trip, .ferry, "port-piraeus", "port-athinios", day: d(3), dep: (7, 0), arr: (0, 12, 15), op: "Blue Star Ferries", number: "", status: .completed,
                  extra: [(37.80, 23.80), (37.45, 24.30), (37.05, 24.85), (36.70, 25.20)]).vessel = "Blue Star Delos"
        b.stay(trip, "stay-canaves-oia", in: d(3), out: d(6), status: .completed)
        let oia = b.visit(trip, "poi-oia-castle", day: d(3), time: (19, 45), status: .visited)
        b.memory(trip, visit: oia, "Oia, golden hour", "Hundreds of strangers went silent at the same moment, then applauded the sun.", day: d(3), art: ["aegean-blue"], favorite: true)
        b.visit(trip, "poi-akrotiri", day: d(4), time: (10, 0), status: .visited)
        b.dine(trip, "dine-ammoudi", day: d(4), time: (20, 0), status: .visited, rating: 5, dishes: ["Grilled octopus", "Fava"], favorite: true)
        b.dine(trip, "dine-metaxi-mas", day: d(5), time: (20, 0), status: .visited, rating: 4)
        b.journey(trip, .ferry, "port-athinios", "port-naxos-port", day: d(6), dep: (9, 0), arr: (0, 11, 0), op: "SeaJets", number: "", status: .completed,
                  extra: [(36.55, 25.47), (36.85, 25.40)])
        b.stay(trip, "stay-chora-guesthouse", in: d(6), out: d(8), status: .completed)
        b.visit(trip, "poi-portara", day: d(6), time: (19, 0), status: .visited)
        b.dine(trip, "dine-naxos-taverna", day: d(7), time: (20, 0), status: .visited, rating: 4)
        b.journey(trip, .ferry, "port-naxos-port", "port-piraeus", day: d(8), dep: (13, 0), arr: (0, 18, 45), op: "Blue Star Ferries", number: "", status: .completed,
                  extra: [(37.25, 25.00), (37.55, 24.40), (37.80, 23.85)])
        b.stay(trip, "stay-grande-bretagne", in: d(8), out: d(9), status: .completed)
        b.journey(trip, .flight, "apt-ATH", "apt-FRA", day: d(9), dep: (6, 10), arr: (0, 8, 15), op: "Lufthansa", number: "LH 1283", status: .completed)
        b.journey(trip, .flight, "apt-FRA", "apt-IAH", day: d(9), dep: (10, 15), arr: (0, 14, 35), op: "Lufthansa", number: "LH 440", status: .completed)
    }

    // MARK: Friends (fictional sample profiles)

    private static func seedFriends(_ b: Builder, today: DayKey) {
        let maya = b.friend("Maya Chen", handle: "@maya.sample", home: "San Francisco", color: 0, key: "maya")
        let leo = b.friend("Leo Okafor", handle: "@leo.sample", home: "Houston", color: 1, key: "leo")
        let sofia = b.friend("Sofia Marín", handle: "@sofia.sample", home: "Madrid", color: 3, key: "sofia")

        // Maya — active now in Lisbon
        var s = today.adding(days: -1)
        let lisbon = b.trip("Lisbon Long Weekend", start: s, end: s.adding(days: 4), key: "maya-lisbon", destinations: ["city-lisbon"], owner: maya,
                            permissions: SharingPermissions(itinerary: true, stays: true, places: true, dining: true, memories: true))
        b.journey(lisbon, .flight, "apt-SFO", "apt-LIS", day: s, dep: (13, 0), arr: (1, 9, 5), op: "TAP Air Portugal", number: "TP 238", status: .completed)
        b.stay(lisbon, "stay-memmo-alfama", in: s.adding(days: 1), out: s.adding(days: 4), status: .booked)
        b.visit(lisbon, "poi-belem-tower", day: today, time: (10, 0), status: .visited)
        let pasteis = b.dine(lisbon, "dine-pasteis-belem", day: today, time: (11, 30), status: .visited, rating: 5, dishes: ["Pastel de nata"])
        b.memory(lisbon, dining: pasteis, "Still warm", "Cinnamon, powdered sugar, and a line around the block that moved surprisingly fast.", day: today, art: ["city-lights"])
        b.dine(lisbon, "dine-time-out-market", day: today.adding(days: 1), time: (13, 0))

        // Maya — Iceland ring road, last year
        s = today.adding(days: -300)
        let iceland = b.trip("Iceland South Coast", start: s, end: s.adding(days: 5), key: "maya-iceland", destinations: ["city-reykjavik", "city-vik"], owner: maya,
                             permissions: SharingPermissions(itinerary: true, stays: true, places: true, dining: true, memories: true))
        b.journey(iceland, .flight, "apt-SFO", "apt-KEF", day: s, dep: (15, 0), arr: (1, 6, 20), op: "Icelandair", number: "FI 864", status: .completed)
        b.stay(iceland, "stay-hotel-borg", in: s.adding(days: 1), out: s.adding(days: 2), status: .completed)
        b.visit(iceland, "poi-hallgrimskirkja", day: s.adding(days: 1), status: .visited)
        b.dine(iceland, "dine-baejarins", day: s.adding(days: 1), status: .visited, rating: 4)
        b.journey(iceland, .drive, "city-reykjavik", "city-vik", day: s.adding(days: 2), op: "", number: "Route 1", status: .completed,
                  extra: [(64.2559, -21.1299), (64.3271, -20.1199), (63.95, -20.50), (63.5321, -19.5114)])
        b.visit(iceland, "poi-thingvellir", day: s.adding(days: 2), status: .visited)
        b.visit(iceland, "poi-gullfoss", day: s.adding(days: 2), status: .visited)
        b.visit(iceland, "poi-skogafoss", day: s.adding(days: 2), status: .visited)
        b.stay(iceland, "stay-vik-guesthouse", in: s.adding(days: 2), out: s.adding(days: 3), status: .completed)
        b.visit(iceland, "poi-reynisfjara", day: s.adding(days: 3), status: .visited)
        b.journey(iceland, .drive, "city-vik", "city-hofn", day: s.adding(days: 3), op: "", number: "Route 1", status: .completed,
                  extra: [(63.79, -18.06), (64.0784, -16.2306)])
        b.visit(iceland, "poi-jokulsarlon", day: s.adding(days: 3), status: .visited)
        let aurora = b.stay(iceland, "stay-hofn-cottages", in: s.adding(days: 3), out: s.adding(days: 5), status: .completed)
        b.memory(iceland, stay: aurora, "Northern lights", "Green ribbons over the harbour at 1 a.m. Nobody slept.", day: s.adding(days: 4), art: ["aurora"], favorite: true)
        b.journey(iceland, .flight, "apt-KEF", "apt-SFO", day: s.adding(days: 5), dep: (17, 0), arr: (0, 19, 10), op: "Icelandair", number: "FI 863", status: .completed)

        // Leo — upcoming Mexico City (itinerary and places only)
        s = today.adding(days: 10)
        let cdmx = b.trip("Mexico City", start: s, end: s.adding(days: 5), key: "leo-cdmx", destinations: ["city-mexicocity"], owner: leo,
                          permissions: SharingPermissions(itinerary: true, stays: false, places: true, dining: false, memories: false))
        b.journey(cdmx, .flight, "apt-IAH", "apt-MEX", day: s, dep: (9, 40), arr: (0, 12, 5), op: "Aeroméxico", number: "AM 659", status: .booked)
        b.stay(cdmx, "stay-condesa-df", in: s, out: s.adding(days: 5), status: .booked)
        b.visit(cdmx, "poi-frida-kahlo", day: s.adding(days: 1), time: (10, 0))
        b.visit(cdmx, "poi-teotihuacan", day: s.adding(days: 2), time: (7, 0))
        b.dine(cdmx, "dine-contramar", day: s.adding(days: 1), time: (14, 0))
        b.journey(cdmx, .flight, "apt-MEX", "apt-IAH", day: s.adding(days: 5), dep: (15, 30), arr: (0, 18, 5), op: "Aeroméxico", number: "AM 660", status: .booked)

        // Leo — Seoul & Busan, earlier this year
        s = today.adding(days: -160)
        let korea = b.trip("Seoul & Busan", start: s, end: s.adding(days: 7), key: "leo-korea", destinations: ["city-seoul", "city-busan"], owner: leo,
                           permissions: SharingPermissions(itinerary: true, stays: false, places: true, dining: false, memories: false))
        b.journey(korea, .flight, "apt-IAH", "apt-ICN", day: s, dep: (11, 20), arr: (1, 16, 10), op: "Korean Air", number: "KE 950", status: .completed)
        b.visit(korea, "poi-gyeongbokgung", day: s.adding(days: 2), status: .visited)
        b.journey(korea, .train, "stn-seoul-station", "stn-busan-station", day: s.adding(days: 4), dep: (9, 0), arr: (0, 11, 40), op: "Korail", number: "KTX 107", status: .completed,
                  extra: [(36.33, 127.43), (35.88, 128.63)])
        b.visit(korea, "poi-gamcheon", day: s.adding(days: 5), status: .visited)
        b.journey(korea, .flight, "apt-PUS", "apt-ICN", day: s.adding(days: 7), dep: (8, 0), arr: (0, 9, 5), op: "Korean Air", number: "KE 1402", status: .completed)
        b.journey(korea, .flight, "apt-ICN", "apt-IAH", day: s.adding(days: 7), dep: (11, 0), arr: (0, 10, 5), op: "Korean Air", number: "KE 949", status: .completed)

        // Sofia — Amsterdam & Brussels by train, a few months ago
        s = today.adding(days: -75)
        let benelux = b.trip("Amsterdam & Brussels", start: s, end: s.adding(days: 4), key: "sofia-benelux", destinations: ["city-amsterdam", "city-brussels"], owner: sofia,
                             permissions: SharingPermissions(itinerary: true, stays: true, places: true, dining: true, memories: false))
        b.journey(benelux, .flight, "apt-MAD", "apt-AMS", day: s, dep: (7, 5), arr: (0, 9, 40), op: "KLM", number: "KL 1700", status: .completed)
        b.stay(benelux, "stay-pulitzer-amsterdam", in: s, out: s.adding(days: 2), status: .completed)
        b.visit(benelux, "poi-rijksmuseum", day: s.adding(days: 1), status: .visited)
        b.dine(benelux, "dine-foodhallen", day: s.adding(days: 1), status: .visited, rating: 4)
        b.journey(benelux, .train, "stn-amsterdam-centraal", "stn-bruxelles-midi", day: s.adding(days: 2), dep: (10, 15), arr: (0, 12, 7), op: "Eurostar", number: "9314", status: .completed,
                  extra: [(52.31, 4.76), (51.92, 4.47), (51.22, 4.42)])
        b.stay(benelux, "stay-hotel-amigo", in: s.adding(days: 2), out: s.adding(days: 4), status: .completed)
        b.visit(benelux, "poi-grand-place", day: s.adding(days: 2), status: .visited)
        b.journey(benelux, .flight, "apt-BRU", "apt-MAD", day: s.adding(days: 4), dep: (18, 0), arr: (0, 20, 15), op: "Iberia", number: "IB 3205", status: .completed)
    }

    // MARK: Builder

    @MainActor
    private struct Builder {
        let context: ModelContext
        let catalog = PlaceCatalog.shared
        /// Real roads and tracks for the sample drives and trains, keyed "from>to"
        /// (made by `Tools/trace_routes.py` from OpenStreetMap).
        private let tracedRoutes = Builder.loadTracedRoutes()

        private static func loadTracedRoutes() -> [String: [GeoCoordinate]] {
            struct File: Decodable { var routes: [String: [[Double]]] }
            guard let url = ResourceBundle.current.url(forResource: "sample_routes", withExtension: "json"),
                  let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(File.self, from: data) else { return [:] }
            return file.routes.mapValues { $0.filter { $0.count == 2 }.map { GeoCoordinate($0[0], $0[1]) } }
        }

        func place(_ id: String) -> Place? {
            guard let entry = catalog.entry(id: id) else {
                assertionFailure("Missing catalog entry \(id)")
                return nil
            }
            let place = PlaceResolver.place(for: entry, in: context)
            place.isSample = true
            return place
        }

        @discardableResult
        func trip(_ name: String, start: DayKey, end: DayKey, key: String, purpose: TripPurpose = .personal,
                  destinations: [String], owner: FriendProfile? = nil, permissions: SharingPermissions? = nil) -> Trip {
            let trip = Trip(name: name, start: start, end: end, purpose: purpose,
                            destinations: destinations.compactMap { catalog.entry(id: $0)?.destination })
            trip.isSample = true
            trip.sampleKey = key
            context.insert(trip)
            trip.owner = owner
            if let permissions { trip.sharedPermissions = permissions }
            return trip
        }

        @discardableResult
        func journey(_ trip: Trip, _ mode: TravelMode, _ from: String, _ to: String, day: DayKey,
                     dep: (Int, Int)? = nil, arr: (Int, Int, Int)? = nil, op: String, number: String,
                     status: JourneyStatus = .planned, extra: [(Double, Double)] = []) -> Journey {
            let origin = place(from), destination = place(to)
            let j = Journey(mode: mode, origin: origin, destination: destination, departureDay: day)
            context.insert(j)
            j.trip = trip
            if let dep { j.departureTime = day.date(hour: dep.0, minute: dep.1, in: j.departureTimeZone) }
            if let arr { j.arrivalTime = day.adding(days: arr.0).date(hour: arr.1, minute: arr.2, in: j.arrivalTimeZone) }
            j.operatorName = op
            j.serviceNumber = number
            j.status = status
            if !extra.isEmpty, let o = origin?.coordinate, let d = destination?.coordinate {
                // Sample geometry built from intermediate points: approximate by definition.
                let mids = extra.map { GeoCoordinate($0.0, $0.1) }
                if mode == .drive {
                    j.waypoints = mids.enumerated().map { Waypoint(name: "Stop \($0.offset + 1)", latitude: $0.element.latitude, longitude: $0.element.longitude) }
                } else {
                    j.storedRoute = [o] + mids + [d]
                    j.routeSource = .approximate
                }
            }
            if let traced = tracedRoutes["\(from)>\(to)"], traced.count > 1 {
                // Follows the real line, but it's still a likely path rather than a recorded one.
                j.storedRoute = traced
                j.routeSource = .approximate
            }
            j.refreshDistance()
            return j
        }

        @discardableResult
        func stay(_ trip: Trip, _ id: String, category: StayCategory? = nil, in checkIn: DayKey, out checkOut: DayKey,
                  inTime: (Int, Int)? = nil, outTime: (Int, Int)? = nil, status: BookingStatus = .booked) -> Stay {
            let p = place(id)
            let cat = category ?? StayCategory(rawValue: p?.categoryRaw ?? "") ?? .hotel
            let s = Stay(place: p, category: cat, checkIn: checkIn, checkOut: checkOut)
            context.insert(s)
            s.trip = trip
            let tz = p?.timeZone ?? .current
            if let inTime { s.checkInTime = checkIn.date(hour: inTime.0, minute: inTime.1, in: tz) }
            if let outTime { s.checkOutTime = checkOut.date(hour: outTime.0, minute: outTime.1, in: tz) }
            s.bookingStatus = status
            return s
        }

        @discardableResult
        func visit(_ trip: Trip, _ id: String, day: DayKey, time: (Int, Int)? = nil, status: VisitStatus = .planned) -> Visit {
            let p = place(id)
            let v = Visit(place: p, day: day, time: time.map { day.date(hour: $0.0, minute: $0.1, in: p?.timeZone ?? .current) }, status: status)
            context.insert(v)
            v.trip = trip
            return v
        }

        @discardableResult
        func dine(_ trip: Trip, _ id: String, day: DayKey, time: (Int, Int)? = nil, status: VisitStatus = .planned,
                  party: Int? = nil, reference: String = "", price: Int? = nil, rating: Int? = nil,
                  dishes: [String] = [], notes: String = "", favorite: Bool = false) -> DiningVisit {
            let p = place(id)
            let d = DiningVisit(place: p, day: day, time: time.map { day.date(hour: $0.0, minute: $0.1, in: p?.timeZone ?? .current) }, status: status)
            context.insert(d)
            d.trip = trip
            d.partySize = party
            d.reservationReference = reference
            d.priceLevel = price
            d.rating = rating
            d.favoriteDishes = dishes
            d.notes = notes
            d.isFavorite = favorite
            return d
        }

        @discardableResult
        func memory(_ trip: Trip, journey: Journey? = nil, stay: Stay? = nil, visit: Visit? = nil, dining: DiningVisit? = nil,
                    _ title: String, _ text: String, day: DayKey, art: [String], favorite: Bool = false) -> Memory {
            let m = Memory(title: title, text: text, day: day)
            context.insert(m)
            m.trip = trip
            m.journey = journey
            m.stay = stay
            m.visit = visit
            m.diningVisit = dining
            m.isFavorite = favorite
            let place = journey?.destination ?? stay?.place ?? visit?.place ?? dining?.place
            m.locationName = place?.name
            m.latitude = place?.latitude
            m.longitude = place?.longitude
            for key in art {
                let asset = MediaAsset(kind: .artwork, artworkKey: key, caption: "Sample illustration")
                context.insert(asset)
                asset.memory = m
            }
            return m
        }

        func friend(_ name: String, handle: String, home: String, color: Int, key: String) -> FriendProfile {
            let f = FriendProfile(name: name, handle: handle, homeCity: home, colorIndex: color)
            f.isSample = true
            f.sampleKey = key
            context.insert(f)
            return f
        }
    }
}
