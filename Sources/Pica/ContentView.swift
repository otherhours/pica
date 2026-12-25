import PicaCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
  @Bindable var state: AppState

  var body: some View {
    NavigationSplitView {
      VStack(spacing: 0) {
        List(SidebarSection.allCases, selection: $state.selectedSection) { section in
          Label {
            HStack {
              Text(section.title)
              Spacer()
              if section == .triage && state.triageBadgeCount > 0 {
                Text("\(state.triageBadgeCount)")
                  .font(.caption2.weight(.semibold))
                  .monospacedDigit()
                  .padding(.horizontal, 6)
                  .padding(.vertical, 2)
                  .background(Capsule().fill(AppTheme.expenseColor.opacity(0.18)))
                  .foregroundStyle(AppTheme.expenseColor)
              }
            }
          } icon: {
            Image(systemName: section.systemImage)
          }
          .tag(section)
        }
        .listStyle(.sidebar)

        HStack(spacing: 6) {
          Image(systemName: "lock.shield.fill")
            .font(.caption)
            .foregroundStyle(AppTheme.incomeColor)
          Text("Offline · Local Only")
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
          Spacer()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .glassEffect(.regular.tint(AppTheme.incomeColor.opacity(0.10)), in: .capsule)
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .help("No network entitlement. Your data never leaves this Mac.")
      }
      .navigationSplitViewColumnWidth(min: 195, ideal: 215, max: 250)
    } detail: {
      ZStack(alignment: .bottom) {
        Group {
          if state.transactions.isEmpty && state.selectedSection != .settings && state.selectedSection != .amazon {
            EmptyLedgerView(state: state)
          } else {
            switch state.selectedSection {
            case .overview:
              OverviewView(state: state)
            case .spending:
              SpendingView(state: state)
            case .recurring:
              RecurringView(state: state)
            case .triage:
              TriageView(state: state)
            case .ledger:
              LedgerView(state: state)
            case .amazon:
              AmazonView(state: state)
            case .settings:
              RulesAndImportsView(state: state)
            }
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))

        if state.isDraggingFile {
          DropOverlayView()
        }

        if let toast = state.statusMessage {
          Text(toast)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: .capsule)
            .padding(.bottom, 20)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }
      .animation(.spring(duration: 0.28), value: state.statusMessage)
      .navigationTitle(state.selectedSection.title)
      .toolbar {
        if !state.accounts.isEmpty && state.selectedSection != .settings && state.selectedSection != .amazon {
          ToolbarItem(placement: .automatic) {
            Picker("Account", selection: $state.accountFilter) {
              Text("All Accounts").tag("")
              ForEach(state.accounts) { account in
                Text(account.name).tag(account.id)
              }
            }
            .frame(maxWidth: 165)
          }
        }

        if !state.availableMonths.isEmpty && (state.selectedSection == .overview || state.selectedSection == .spending || state.selectedSection == .ledger) {
          ToolbarItem(placement: .automatic) {
            Picker("Month", selection: $state.selectedMonth) {
              Text("All Months").tag("")
              ForEach(state.availableMonths, id: \.self) { ym in
                Text(DateHelpers.monthLabel(ym)).tag(ym)
              }
            }
            .frame(maxWidth: 130)
          }
        }

        ToolbarSpacer(.fixed, placement: .automatic)

        ToolbarItemGroup(placement: .automatic) {
          Button {
            withAnimation(.easeInOut(duration: 0.16)) {
              state.privacyMode.toggle()
            }
          } label: {
            Label(
              state.privacyMode ? "Show Amounts" : "Hide Amounts",
              systemImage: state.privacyMode ? "eye.slash" : "eye"
            )
          }
          .help("Hide or show dollar amounts (⌘P)")

          Button {
            state.presentCSVImporter()
          } label: {
            Label("Import CSV", systemImage: "square.and.arrow.down")
          }
          .buttonStyle(.glassProminent)
          .tint(AppTheme.incomeColor)
          .help("Import a bank CSV export (⌘I)")
        }
      }
    }
    .onDrop(of: [.fileURL], isTargeted: $state.isDraggingFile) { providers in
      guard let provider = providers.first else { return false }
      _ = provider.loadObject(ofClass: URL.self) { url, _ in
        guard let url else { return }
        Task { @MainActor in
          state.openCSV(url: url)
        }
      }
      return true
    }
    .sheet(item: $state.pendingImport) { pending in
      ImportSheet(state: state, pending: pending)
    }
    .sheet(item: $state.pendingAmazonImport) { pending in
      AmazonImportSheet(state: state, pending: pending)
    }
    .alert(
      "Something went wrong",
      isPresented: Binding(
        get: { state.errorMessage != nil },
        set: { if !$0 { state.errorMessage = nil } }
      )
    ) {
      Button("OK", role: .cancel) { state.errorMessage = nil }
    } message: {
      Text(state.errorMessage ?? "")
    }
  }
}

struct EmptyLedgerView: View {
  @Bindable var state: AppState

  var body: some View {
    ZStack {
      AmbientDropBackground()

      VStack(spacing: 22) {
        Image(systemName: "doc.text.magnifyingglass")
          .font(.system(size: 40, weight: .light))
          .foregroundStyle(AppTheme.incomeColor)
          .frame(width: 82, height: 82)
          .glassEffect(.regular.tint(AppTheme.incomeColor.opacity(0.10)), in: .rect(cornerRadius: 24))

        VStack(spacing: 7) {
          Text("Your finances stay on this Mac.")
            .font(.title.weight(.semibold))
          Text("Drop a bank CSV anywhere on this window to map it once and visualize locally.\nZero cloud calls, zero logins, zero third-party dependencies.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 460)
        }

        GlassEffectContainer(spacing: 12) {
          HStack(spacing: 12) {
            Button {
              state.presentCSVImporter()
            } label: {
              Label("Import Bank CSV…", systemImage: "square.and.arrow.down")
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
            }
            .buttonStyle(.glassProminent)
            .tint(AppTheme.incomeColor)
            .controlSize(.large)

            Button {
              state.loadSampleData()
            } label: {
              Label("Try Sample Data", systemImage: "sparkles")
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
          }
        }
        .padding(.top, 2)

        GlassEffectContainer(spacing: 8) {
          HStack(spacing: 8) {
            Label("No network entitlement", systemImage: "wifi.slash")
              .padding(.horizontal, 10)
              .padding(.vertical, 5)
              .glassEffect(.regular, in: .capsule)
            Label("Exact integer cents", systemImage: "number")
              .padding(.horizontal, 10)
              .padding(.vertical, 5)
              .glassEffect(.regular, in: .capsule)
            Label("Local SQLite file", systemImage: "internaldrive")
              .padding(.horizontal, 10)
              .padding(.vertical, 5)
              .glassEffect(.regular, in: .capsule)
          }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.top, 6)
      }
      .padding(44)
    }
  }
}

struct DropOverlayView: View {
  var body: some View {
    ZStack {
      Color.black.opacity(0.08)
        .ignoresSafeArea()
      VStack(spacing: 12) {
        Image(systemName: "tray.and.arrow.down.fill")
          .font(.system(size: 38))
          .foregroundStyle(AppTheme.incomeColor)
        Text("Drop bank CSV to import locally")
          .font(.title3.weight(.semibold))
        Text("Parsed offline · nothing leaves this Mac")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      .padding(.horizontal, 44)
      .padding(.vertical, 34)
      .glassEffect(.regular.tint(AppTheme.incomeColor.opacity(0.10)), in: .rect(cornerRadius: 26))
    }
    .allowsHitTesting(false)
  }
}
