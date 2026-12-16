// Home screen widget. Renders the values written by home_widget_service.dart.
import SwiftUI
import WidgetKit

private let appGroup = "group.com.mario.Aura"
private let orange = Color(red: 1.0, green: 0.54, blue: 0.36)
private let card = Color(red: 0.11, green: 0.094, blue: 0.086)
private let track = Color(red: 0.20, green: 0.17, blue: 0.157)
private let primaryText = Color(red: 0.96, green: 0.937, blue: 0.918)
private let secondaryText = Color(red: 0.66, green: 0.616, blue: 0.584)
private let overRing = Color(red: 0.886, green: 0.294, blue: 0.29)
private let overText = Color(red: 0.941, green: 0.584, blue: 0.584)

struct Macro {
    let name: String
    let eaten: Int
    let goal: Int
}

struct AuraEntry: TimelineEntry {
    let date: Date
    let loggedIn: Bool
    let eaten: Int
    let goal: Int
    let macros: [Macro]

    static func load(at date: Date) -> AuraEntry {
        let d = UserDefaults(suiteName: appGroup)
        let day = d?.string(forKey: "day") ?? ""
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        let today = day == f.string(from: date)
        func int(_ key: String) -> Int { d?.integer(forKey: key) ?? 0 }
        func eaten(_ key: String) -> Int { today ? int(key) : 0 }
        return AuraEntry(
            date: date,
            loggedIn: !day.isEmpty && int("calorie_goal") > 0,
            eaten: eaten("calories"),
            goal: int("calorie_goal"),
            macros: [
                Macro(name: "Protein", eaten: eaten("protein"), goal: int("protein_goal")),
                Macro(name: "Carbs", eaten: eaten("carbs"), goal: int("carbs_goal")),
                Macro(name: "Fat", eaten: eaten("fats"), goal: int("fats_goal")),
            ])
    }
}

struct AuraProvider: TimelineProvider {
    func placeholder(in context: Context) -> AuraEntry {
        AuraEntry(date: Date(), loggedIn: true, eaten: 1240, goal: 2480, macros: [
            Macro(name: "Protein", eaten: 92, goal: 160),
            Macro(name: "Carbs", eaten: 180, goal: 300),
            Macro(name: "Fat", eaten: 48, goal: 80),
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping (AuraEntry) -> Void) {
        completion(.load(at: Date()))
    }

    // A second entry at midnight resets the day without opening the app.
    func getTimeline(in context: Context, completion: @escaping (Timeline<AuraEntry>) -> Void) {
        let now = Date()
        let cal = Calendar.current
        let midnight = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: now)!)
        completion(Timeline(entries: [.load(at: now), .load(at: midnight)], policy: .atEnd))
    }
}

struct Ring: View {
    let entry: AuraEntry

    var body: some View {
        let left = entry.goal - entry.eaten
        let over = left < 0
        ZStack {
            Circle().stroke(track, lineWidth: 10)
            Circle()
                .trim(from: 0, to: min(1, CGFloat(entry.eaten) / CGFloat(max(entry.goal, 1))))
                .stroke(over ? overRing : orange, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(abs(left), format: .number)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundColor(over ? overText : primaryText)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(over ? "kcal over" : "kcal left")
                    .font(.system(size: 11))
                    .foregroundColor(secondaryText)
            }
            .padding(.horizontal, 12)
        }
        .padding(5)
        .aspectRatio(1, contentMode: .fit)
    }
}

struct AuraWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AuraEntry

    var body: some View {
        Group {
            if !entry.loggedIn {
                Text("Open Aura").font(.system(size: 14)).foregroundColor(primaryText)
            } else if family == .systemMedium {
                HStack(spacing: 16) {
                    Ring(entry: entry)
                    VStack(spacing: 8) {
                        ForEach(entry.macros, id: \.name) { m in
                            VStack(spacing: 3) {
                                HStack {
                                    Text(m.name).foregroundColor(secondaryText)
                                    Spacer()
                                    Text("\(m.eaten)/\(m.goal)g").foregroundColor(primaryText)
                                }
                                .font(.system(size: 11))
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(track)
                                        Capsule().fill(orange).frame(
                                            width: geo.size.width * min(1, CGFloat(m.eaten) / CGFloat(max(m.goal, 1))))
                                    }
                                }
                                .frame(height: 4)
                            }
                        }
                        Link(destination: URL(string: "aura://log?homeWidget")!) {
                            Text("+ Log meal")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Color(red: 0.29, green: 0.106, blue: 0.047))
                                .frame(maxWidth: .infinity, minHeight: 28)
                                .background(Capsule().fill(orange))
                        }
                    }
                }
            } else {
                Ring(entry: entry)
            }
        }
        .containerBackground(card, for: .widget)
    }
}

@main
struct AuraWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AuraWidget", provider: AuraProvider()) { entry in
            AuraWidgetView(entry: entry)
        }
        .configurationDisplayName("Aura")
        .description("Calories left today, with macros on the medium size.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
