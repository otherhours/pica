import PicaCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
  @Bindable var state: AppState
  @Namespace private var navNS
  @State private var sidebarWidth: CGFloat = 214
  @State private var dragStartWidth: CGFloat? = nil
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 0) {
      if state.showSidebar {
        editorialSidebar
          .frame(width: sidebarWidth)
          .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
          .accessibilityElement(children: .contain)
          .accessibilityLabel("Sidebar navigation")

        // Resizable hairline divider (190–280pt)
        Rectangle()
          .fill(EditorialPalette.hairline)
          .frame(width: 1)
          .padding(.horizontal, 2)
          .contentShape(Rectangle())
          .pointerStyle(.columnResize)
          .gesture(
            DragGesture(minimumDistance: 1)
              .onChanged { value in
                let base = dragStartWidth ?? sidebarWidth
                if dragStartWidth == nil { dragStartWidth = sidebarWidth }
                sidebarWidth = min(280, max(190, base + value.translation.width))
              }
              .onEnded { _ in
                dragStartWidth = nil
              }
          )
          .ignoresSafeArea()
          .padding(.horizontal, -2)
      }

      ZStack(alignment: .bottom) {
        VStack(spacing: 0) {
          topChromeBar

          Group {
            if state.transactions.isEmpty
              && state.snapshots.isEmpty
              && state.selectedSection != .settings
              && state.selectedSection != .amazon
              && state.selectedSection != .balances {
              EmptyLedgerView(state: state)
            } else {
              switch state.selectedSection {
              case .overview:
                OverviewView(state: state)
              case .balances:
                BalancesView(state: state)
              case .flows:
                FlowsView(state: state)
              case .spending:
                SpendingView(state: state)
              case .recurring:
                RecurringView(state: state)
              case .amazon:
                AmazonView(state: state)
              case .ledger:
                LedgerView(state: state)
              case .triage:
                TriageView(state: state)
              case .settings:
                RulesAndImportsView(state: state)
              }
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(EditorialPalette.canvasBase)

        if state.isDraggingFile {
          DropOverlayView()
        }

        if state.isParsingPDF {
          HStack(spacing: 12) {
            ProgressView()
              .controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
              Text("Reading PDF locally…")
                .font(EditorialType.control)
                .foregroundStyle(.primary)
              Text(state.parsingPDFFilename)
                .font(EditorialType.meta)
                .foregroundStyle(EditorialPalette.mutedText)
                .lineLimit(1)
            }
          }
          .padding(.horizontal, 18)
          .padding(.vertical, 12)
          .background(Capsule().fill(EditorialPalette.elevatedSurface))
          .overlay(Capsule().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
          .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
          .padding(.bottom, 22)
          .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }

        if let toast = state.statusMessage {
          HStack(spacing: 10) {
            Circle()
              .fill(EditorialPalette.emeraldBright)
              .frame(width: 6.5, height: 6.5)
              .accessibilityHidden(true)
            Text(toast)
              .font(EditorialType.body.weight(.medium))
            if let actionLabel = state.toastActionLabel, let action = state.toastAction {
              Button(actionLabel) {
                action()
                state.dismissToast()
              }
              .buttonStyle(.plain)
              .font(EditorialType.control)
              .foregroundStyle(EditorialPalette.terracottaText)
              .padding(.horizontal, 9)
              .padding(.vertical, 3)
              .background(Capsule().fill(AppTheme.expenseColor.opacity(0.16)))
            }
          }
          .padding(.horizontal, 16)
          .padding(.vertical, 10)
          .background(Capsule().fill(EditorialPalette.elevatedSurface))
          .overlay(Capsule().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
          .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
          .padding(.bottom, 22)
          .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
          .accessibilityElement(children: .combine)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .animation(editorialMotion(.spring(duration: 0.28), reduceMotion: reduceMotion), value: state.statusMessage)
    }
    .animation(editorialMotion(.spring(duration: 0.24, bounce: 0.1), reduceMotion: reduceMotion), value: state.showSidebar)
    .ignoresSafeArea(.container, edges: .top)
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
    .sheet(item: $state.pendingBalanceImport) { pending in
      BalanceImportSheet(state: state, pending: pending)
    }
    .sheet(item: $state.pendingStatementPDF) { pending in
      StatementPDFImportSheet(state: state, pending: pending)
    }
    .sheet(isPresented: $state.showShortcutsSheet) {
      KeyboardShortcutsSheet()
    }
    .alert(
      state.errorTitle,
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

  // MARK: - Bespoke Editorial Sidebar

  private var editorialSidebar: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Spacer()
      }
      .frame(height: 36)

      // SF Pro Rounded lowercase wordmark (echoes the chibi magpie + coin)
      HStack(alignment: .center, spacing: 5.5) {
        Text("pica")
          .font(.system(size: 22, weight: .black, design: .rounded))
          .tracking(-0.5)
          .foregroundStyle(.primary)
        Circle()
          .fill(EditorialPalette.terracottaBright)
          .frame(width: 5.5, height: 5.5)
          .offset(y: 2)
          .accessibilityHidden(true)
        Spacer()
      }
      .padding(.horizontal, 16)
      .padding(.bottom, 16)
      .accessibilityElement(children: .combine)
      .accessibilityLabel("Pica")

      VStack(spacing: 2) {
        ForEach(SidebarSection.primarySections) { section in
          SidebarRow(
            section: section,
            isSelected: state.selectedSection == section,
            badgeCount: 0,
            namespace: navNS
          ) {
            withAnimation(editorialMotion(.spring(duration: 0.24, bounce: 0.14), reduceMotion: reduceMotion)) {
              state.selectedSection = section
            }
          }
        }

        EditorialRule(opacity: 0.55)
          .padding(.horizontal, 8)
          .padding(.vertical, 10)

        HStack {
          Text("Inspect")
            .font(EditorialType.metaStrong)
            .foregroundStyle(EditorialPalette.mutedText.opacity(0.75))
          Spacer()
        }
        .padding(.horizontal, 11)
        .padding(.bottom, 2)

        ForEach(SidebarSection.secondarySections) { section in
          SidebarRow(
            section: section,
            isSelected: state.selectedSection == section,
            badgeCount: 0,
            namespace: navNS
          ) {
            withAnimation(editorialMotion(.spring(duration: 0.24, bounce: 0.14), reduceMotion: reduceMotion)) {
              state.selectedSection = section
            }
          }
        }
      }
      .padding(.horizontal, 10)

      Spacer()

      HStack(spacing: 7) {
        Circle()
          .fill(EditorialPalette.emeraldBright)
          .frame(width: 6, height: 6)
          .accessibilityHidden(true)
        Text("Offline · Local Only")
          .font(EditorialType.badge)
          .foregroundStyle(EditorialPalette.mutedText)
        Spacer()
        Image(systemName: "lock.fill")
          .font(.system(size: 11))
          .foregroundStyle(EditorialPalette.mutedText)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .background(Capsule().fill(EditorialPalette.subtleFill))
      .overlay(Capsule().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
      .padding(.horizontal, 12)
      .padding(.bottom, 14)
      .help("No network entitlement. Your data never leaves this Mac.")
      .accessibilityElement(children: .combine)
      .accessibilityLabel("Offline, local only. No network access.")
    }
    .background(EditorialPalette.sidebarBase.ignoresSafeArea())
  }

  // MARK: - Minimal Integrated Top Bar

  private var topChromeBar: some View {
    HStack(spacing: 10) {
      if !state.showSidebar {
        Spacer().frame(width: 62)
      }

      Button {
        withAnimation(editorialMotion(.spring(duration: 0.24, bounce: 0.1), reduceMotion: reduceMotion)) {
          state.showSidebar.toggle()
        }
      } label: {
        Image(systemName: "sidebar.left")
          .font(.system(size: 13, weight: .medium))
          .foregroundStyle(EditorialPalette.mutedText)
          .frame(width: 28, height: 28)
          .background(Circle().fill(EditorialPalette.subtleFill))
          .overlay(Circle().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
      }
      .buttonStyle(.plain)
      .help(state.showSidebar ? "Hide sidebar (⌃⌘S)" : "Show sidebar (⌃⌘S)")
      .accessibilityLabel(state.showSidebar ? "Hide sidebar" : "Show sidebar")

      Text(state.selectedSection.title)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(.primary)

      Spacer()

      if !state.accounts.isEmpty && state.selectedSection != .settings && state.selectedSection != .amazon {
        EditorialMenuPill(
          label: state.accountFilterLabel,
          isActive: !state.accountFilter.isEmpty,
          activeTint: state.accountScope == .creditCards ? AppTheme.expenseColor : AppTheme.incomeColor
        ) {
          Button {
            state.accountFilter = ""
          } label: {
            HStack {
              Text("All Accounts")
              if state.accountScope == .all { Image(systemName: "checkmark") }
            }
          }
          if state.hasCreditCardAccounts {
            Button {
              state.accountFilter = AccountScope.creditCardsToken
            } label: {
              HStack {
                Text("All Credit Cards")
                if state.accountScope == .creditCards { Image(systemName: "checkmark") }
              }
            }
          }
          if state.hasBankAccounts {
            Button {
              state.accountFilter = AccountScope.bankAccountsToken
            } label: {
              HStack {
                Text("Checking & Savings")
                if state.accountScope == .bankAccounts { Image(systemName: "checkmark") }
              }
            }
          }
          Divider()
          ForEach(state.accounts) { account in
            Button {
              state.accountFilter = account.id
            } label: {
              HStack {
                Text(account.name)
                if state.accountFilter == account.id { Image(systemName: "checkmark") }
              }
            }
          }
        }
      }

      if !state.availableYears.isEmpty && (state.selectedSection == .overview || state.selectedSection == .balances || state.selectedSection == .flows || state.selectedSection == .spending || state.selectedSection == .ledger) {
        EditorialMenuPill(
          label: state.selectedYear.isEmpty ? "All Years" : state.selectedYear,
          isActive: !state.selectedYear.isEmpty,
          activeTint: AppTheme.incomeColor
        ) {
          Button {
            state.selectedYear = ""
            state.selectedMonth = ""
          } label: {
            HStack {
              Text("All Years")
              if state.selectedYear.isEmpty { Image(systemName: "checkmark") }
            }
          }
          Divider()
          ForEach(state.availableYears, id: \.self) { yr in
            Button {
              state.selectedYear = yr
              if !state.selectedMonth.hasPrefix("\(yr)-") {
                state.selectedMonth = ""
              }
            } label: {
              HStack {
                Text(yr)
                if state.selectedYear == yr { Image(systemName: "checkmark") }
              }
            }
          }
        }
      }

      if !state.availableMonths.isEmpty && (state.selectedSection == .overview || state.selectedSection == .flows || state.selectedSection == .spending || state.selectedSection == .ledger) {
        EditorialMenuPill(
          label: state.selectedMonth.isEmpty
            ? "All Months"
            : DateHelpers.monthLabel(state.selectedMonth),
          isActive: !state.selectedMonth.isEmpty,
          activeTint: AppTheme.incomeColor
        ) {
          Button {
            state.selectedMonth = ""
          } label: {
            HStack {
              Text("All Months")
              if state.selectedMonth.isEmpty { Image(systemName: "checkmark") }
            }
          }
          Divider()
          ForEach(state.availableMonths, id: \.self) { ym in
            Button {
              state.selectedMonth = ym
            } label: {
              HStack {
                Text(DateHelpers.monthLabel(ym))
                if state.selectedMonth == ym { Image(systemName: "checkmark") }
              }
            }
          }
        }
      }

      Button {
        state.showShortcutsSheet = true
      } label: {
        Image(systemName: "command")
          .font(.system(size: 12, weight: .medium))
          .foregroundStyle(EditorialPalette.mutedText)
          .frame(width: 28, height: 28)
          .background(Circle().fill(EditorialPalette.subtleFill))
          .overlay(Circle().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
      }
      .buttonStyle(.plain)
      .help("Keyboard shortcuts (⌘/)")
      .accessibilityLabel("Keyboard shortcuts")

      Button {
        withAnimation(editorialMotion(.easeInOut(duration: 0.16), reduceMotion: reduceMotion)) {
          state.privacyMode.toggle()
        }
      } label: {
        Image(systemName: state.privacyMode ? "eye.slash" : "eye")
          .font(.system(size: 12.5, weight: .medium))
          .foregroundStyle(state.privacyMode ? EditorialPalette.terracottaText : EditorialPalette.mutedText)
          .frame(width: 28, height: 28)
          .background(
            Circle().fill(
              state.privacyMode
                ? AppTheme.expenseColor.opacity(0.14)
                : EditorialPalette.subtleFill
            )
          )
          .overlay(
            Circle().strokeBorder(
              state.privacyMode
                ? AppTheme.expenseColor.opacity(0.32)
                : EditorialPalette.hairline,
              lineWidth: 0.75
            )
          )
      }
      .buttonStyle(.plain)
      .help(state.privacyMode ? "Show amounts (⌘P)" : "Hide amounts (⌘P)")
      .accessibilityLabel(state.privacyMode ? "Show amounts" : "Hide amounts")

      Button {
        state.presentCSVImporter()
      } label: {
        HStack(spacing: 5) {
          Image(systemName: "plus")
            .font(.system(size: 11, weight: .bold))
          Text("Import")
            .font(EditorialType.control)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 13)
        .padding(.vertical, 6.5)
        .background(Capsule().fill(EditorialPalette.subtleFill))
        .overlay(Capsule().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
      }
      .buttonStyle(.plain)
      .help("Import a bank CSV, Amazon CSV, or PDF statement (⌘I)")
      .accessibilityLabel("Import CSV or PDF")
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 10)
    .background(EditorialPalette.canvasBase.opacity(0.88))
    .overlay(alignment: .bottom) {
      EditorialRule(opacity: 0.7)
    }
  }
}

private struct SidebarRow: View {
  let section: SidebarSection
  let isSelected: Bool
  let badgeCount: Int
  let namespace: Namespace.ID
  let action: () -> Void

  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: section.systemImage)
          .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
          .foregroundStyle(isSelected ? activeAccent : EditorialPalette.mutedText)
          .frame(width: 18)
          .accessibilityHidden(true)

        Text(section.title)
          .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
          .foregroundStyle(isSelected ? .primary : EditorialPalette.mutedText)

        Spacer()

        if badgeCount > 0 {
          Text("\(badgeCount)")
            .font(EditorialType.badge.weight(.semibold))
            .monospacedDigit()
            .padding(.horizontal, 7)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(AppTheme.expenseColor.opacity(0.18)))
            .foregroundStyle(EditorialPalette.terracottaText)
        }
      }
      .padding(.horizontal, 11)
      .padding(.vertical, 8.5)
      .background {
        if isSelected {
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(EditorialPalette.subtleFill.opacity(1.8))
            .overlay(
              RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(EditorialPalette.hairline, lineWidth: 0.6)
            )
            .matchedGeometryEffect(id: "sidebarSelection", in: namespace)
        } else if isHovered {
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(EditorialPalette.hoverFill)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    .accessibilityLabel(badgeCount > 0 ? "\(section.title), \(badgeCount) items need review" : section.title)
  }

  private var activeAccent: Color {
    switch section {
    case .amazon, .triage: return EditorialPalette.terracottaText
    case .overview, .balances, .recurring: return EditorialPalette.emeraldText
    case .flows, .spending, .ledger: return EditorialPalette.slateBright
    case .settings: return EditorialPalette.mutedText
    }
  }
}

struct EmptyLedgerView: View {
  @Bindable var state: AppState

  var body: some View {
    ZStack {
      AmbientDropBackground()

      VStack(spacing: 22) {
        EditorialIconTile(symbol: "doc.text.magnifyingglass", tint: EditorialPalette.emeraldText, size: 68)

        VStack(spacing: 8) {
          Text("Your finances stay on this Mac.")
            .font(.system(size: 30, weight: .semibold, design: .rounded))
            .tracking(-0.6)
          Text("Drop a bank CSV anywhere on this window to map it once and visualize locally.\nZero cloud calls, zero logins, zero third-party dependencies.")
            .font(.system(size: 14))
            .foregroundStyle(EditorialPalette.mutedText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 460)
        }

        HStack(spacing: 12) {
          EditorialActionPill(
            title: "Import Bank CSV…",
            icon: "square.and.arrow.down",
            tint: AppTheme.incomeColor
          ) {
            state.presentCSVImporter()
          }
          EditorialActionPill(
            title: "Try Sample Data",
            icon: "sparkles"
          ) {
            state.loadSampleData()
          }
        }
        .padding(.top, 2)

        HStack(spacing: 14) {
          Label("No network entitlement", systemImage: "wifi.slash")
          EditorialDot()
          Label("Exact integer cents", systemImage: "number")
          EditorialDot()
          Label("Local SQLite file", systemImage: "internaldrive")
        }
        .font(EditorialType.meta)
        .foregroundStyle(EditorialPalette.mutedText)
        .padding(.top, 6)
      }
      .padding(44)
    }
  }
}

struct DropOverlayView: View {
  var body: some View {
    ZStack {
      Color.black.opacity(0.28)
        .ignoresSafeArea()
      VStack(spacing: 12) {
        EditorialIconTile(symbol: "tray.and.arrow.down.fill", tint: EditorialPalette.emeraldText, size: 60)
        Text("Drop CSV or PDF statement to import locally")
          .font(.title3.weight(.semibold))
        Text("Parsed offline · nothing leaves this Mac")
          .font(EditorialType.meta)
          .foregroundStyle(EditorialPalette.mutedText)
      }
      .padding(.horizontal, 44)
      .padding(.vertical, 34)
      .background(
        RoundedRectangle(cornerRadius: 24, style: .continuous)
          .fill(EditorialPalette.elevatedSurface)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 24, style: .continuous)
          .strokeBorder(AppTheme.incomeColor.opacity(0.35), lineWidth: 1)
      )
      .shadow(color: .black.opacity(0.35), radius: 28, y: 12)
    }
    .allowsHitTesting(false)
  }
}
