import SwiftUI

@main
struct PicaApp: App {
  @State private var appState = AppState()

  var body: some Scene {
    WindowGroup {
      ContentView(state: appState)
        .frame(minWidth: 960, minHeight: 620)
    }
    .windowStyle(.hiddenTitleBar)
    .windowBackgroundDragBehavior(.enabled)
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

        Button(appState.showSidebar ? "Hide Sidebar" : "Show Sidebar") {
          withAnimation(.spring(duration: 0.24, bounce: 0.1)) {
            appState.showSidebar.toggle()
          }
        }
        .keyboardShortcut("s", modifiers: [.command, .control])

        Divider()

        Button("Refresh Ledger") {
          appState.reload()
        }
        .keyboardShortcut("r", modifiers: [.command])

        Button("Reveal Data Folder in Finder") {
          appState.revealDataFolder()
        }
        .keyboardShortcut("d", modifiers: [.command, .shift])

        Divider()

        Button("Keyboard Shortcuts") {
          appState.showShortcutsSheet = true
        }
        .keyboardShortcut("/", modifiers: [.command])
      }
    }
  }
}
