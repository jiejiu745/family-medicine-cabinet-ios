import SwiftUI

@main
struct FamilyMedicineCabinetApp: App {
    @StateObject private var store = MedicineStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
        }
    }
}
