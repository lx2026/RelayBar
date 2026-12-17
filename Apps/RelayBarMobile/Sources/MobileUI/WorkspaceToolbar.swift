import SwiftUI

extension EnvironmentValues {
  /// The system follows display, pose and window changes, including Split View.
  var prefersSideToolbar: Bool {
    #if os(iOS)
      #if targetEnvironment(simulator)
        // The sized iPad fixture can exercise the inner layout, even without a physical hinge.
        if CommandLine.arguments.contains("--demo-host") && CommandLine.arguments.contains("--resize-demo")
          && CommandLine.arguments.contains("--demo-side-layout") { return true }
      #endif
      if #available(iOS 27.1, *) { return toolbarVerticalEdge != nil }
    #endif
    return false
  }
}

struct WorkspaceToolbar: ViewModifier {
  let workspace: HostWorkspace
  let route: Route?
  var sidebarVisible = false

  func body(content: Content) -> some View {
    #if os(iOS)
      let visible = workspace.sideToolbar && !workspace.go && !workspace.searchingReader
      let localTools = route.map { workspace.homeActions(for: $0) != nil } ?? false
      let customBack = workspace.showingHome || workspace.usesPadLayout || route?.kind == "service"
      content
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(customBack)
        .toolbarVisibility(visible ? .visible : .hidden, for: .navigationBar)
        .toolbar {
          if #available(iOS 27.1, *), visible {
            // The compact stack supplies its own Back except on websites, which
            // need to go through their web history before popping the route.
            if customBack, let route {
              ToolbarItem(placement: .cancellationAction) {
                Button(workspace.showingHome ? "Return" : "Back",
                       systemImage: workspace.showingHome ? "chevron.down" : "chevron.backward") {
                  workspace.sideBack(from: route)
                }
              }.axisBehavior(.verticalPreferred).visibilityPriority(.high)
            }
            ToolbarItem(placement: .topBarTrailing) {
              Button("Search", systemImage: "magnifyingglass", action: workspace.openLocationFromBar)
                .accessibilityLabel(workspace.searchLabel(route))
            }.axisBehavior(.verticalPreferred)
            // A file or folder has its own menu. Home keeps the workspace tools one tap away.
            if workspace.showingHome || !localTools {
              ToolbarItemGroup(placement: .topBarTrailing) {
                workspace.serverViewers(placement: .side)
                if !sidebarVisible {
                  Button("Settings", systemImage: "gearshape", action: workspace.settings)
                }
              }.axisBehavior(.verticalPreferred)
            }
          }
        }
    #else
      content
    #endif
  }
}
