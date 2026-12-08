import SwiftUI

/// Last successful server fetch, not the timestamp of an individual BMW measurement.
struct LastFetchStatusView: View {
    let snapshot: VehicleSnapshot?
    var body: some View {
        if let snapshot, !snapshot.isDemoData {
            Text("Letzter erfolgreicher Abruf: " + snapshot.fetchedAt.formatted(date: .abbreviated, time: .standard))
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("lastSuccessfulVehicleFetch")
        }
    }
}
