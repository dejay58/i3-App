import SwiftUI

/// Last successful server fetch, not the timestamp of an individual BMW measurement.
struct LastFetchStatusView: View {
    @EnvironmentObject private var store: VehicleStore
    let snapshot: VehicleSnapshot?
    var body: some View {
        if store.cockpitDisplay.showLastFetch != false, let snapshot, !snapshot.isDemoData {
            Text((store.cockpitDisplay.lastFetchLabel ?? "Letzter erfolgreicher Abruf") + ": " + snapshot.fetchedAt.formatted(date: .abbreviated, time: .standard))
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("lastSuccessfulVehicleFetch")
        }
    }
}
