import SwiftUI

@main
struct PicaApp: App {
  @State private var appState = AppState()

  var body: some Scene {
    WindowGroup {
      ContentView(state: appState)
        .frame(minWidth: 960, minHeight: 620)
    }
    .defaultSize(width: 1200, height: 780)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("Import CSV…") {
          appState.presentCSVImporter()
        }
        .keyboardShortcut("i", modifiers: [.command])

        Button("Load Sample Data") {
          appState.loadSampleData()
        }
        .disabled(!appState.transactions.isEmpty)
      }

      CommandMenu("View") {
        Button(appState.privacyMode ? "Show Amounts" : "Hide Amounts") {
          withAnimation(.easeInOut(duration: 0.16)) {
            appState.privacyMode.toggle()
          }
        }
        .keyboardShortcut("p", modifiers: [.command])

        Divider()

        Button("Refresh Ledger") {
          appState.reload()
        }
        .keyboardShortcut("r", modifiers: [.command])

        Button("Reveal Data Folder in Finder") {
          appState.revealDataFolder()
        }
        .keyboardShortcut("d", modifiers: [.command, .shift])
      }
    }
  }
}
