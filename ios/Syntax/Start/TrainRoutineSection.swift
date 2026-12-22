import SwiftUI

struct TrainRoutineSection: View {
  let names: [String]
  let routines: TrainRoutineStore
  let vaultURL: URL?
  let start: (String, RoutineFile?) -> Void
  let loaded: (String) -> Void
  var deleted: () -> Void = {}

  @Environment(\.workoutVault) private var workoutVault
  @State private var pendingDelete: String?

  var body: some View {
    let revision = routines.revision
    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
      ForEach(names, id: \.self) { name in
        TrainRoutineCard(
          slug: name, revision: revision, start: { start(name, $0) }, loaded: loaded,
          delete: { pendingDelete = name }
        )
      }
    }
    .confirmDeleteFlow(
      .routine, pending: $pendingDelete,
      perform: { slug in
        await routines.delete(slug, vaultURL: vaultURL, vault: workoutVault)
      },
      onDeleted: deleted)
  }
}
