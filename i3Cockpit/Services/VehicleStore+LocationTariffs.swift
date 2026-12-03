import Foundation

extension VehicleStore {
    func loadLocationTariffs() {
        guard let data = UserDefaults.standard.data(forKey: "i3cockpit.locationTariffs.v1") else { return }
        locationTariffs = (try? JSONDecoder().decode([RememberedChargingTariff].self, from: data)) ?? []
    }
    private func persistLocationTariffs() {
        if let data = try? JSONEncoder().encode(locationTariffs) {
            UserDefaults.standard.set(data, forKey: "i3cockpit.locationTariffs.v1")
        }
    }
    func rememberedTariff(for session: ChargingSessionItem) -> RememberedChargingTariff? {
        locationTariffs.filter { $0.matches(session) }.sorted { left, right in
            if let point = session.chargingCoordinate, let a = left.coordinate, let b = right.coordinate {
                let d1 = a.distance(to: point), d2 = b.distance(to: point)
                if d1 != d2 { return d1 < d2 }
            }
            return left.updatedAt > right.updatedAt
        }.first
    }
    func canRememberTariff(for session: ChargingSessionItem) -> Bool {
        session.chargingCoordinate?.isValid == true || !(session.chargingAddress ?? "").isEmpty
    }
    func estimatedCost(for session: ChargingSessionItem) -> ChargingCost {
        if let cost = session.costOverride, cost.isEstimate { return cost }
        if let tariff = rememberedTariff(for: session) {
            return ChargingCost(mode: .perKWh, amount: tariff.ratePerKWh, isEstimate: true, locationTariffID: tariff.id)
        }
        return ChargingCost(mode: .perKWh,
            amount: session.isDCFastCharge ? settings.dcPricePerKWh : settings.acPricePerKWh, isEstimate: true)
    }
    func forgottenTariffMatches(_ session: ChargingSessionItem) -> Bool {
        guard let data = UserDefaults.standard.data(forKey: "i3cockpit.forgottenLocationTariffs.v1"),
              let forgotten = try? JSONDecoder().decode([RememberedChargingTariff].self, from: data) else { return false }
        return forgotten.contains { $0.matches(session) }
    }
    func rememberTariff(for session: ChargingSessionItem, cost: ChargingCost) {
        guard canRememberTariff(for: session),
              let rate = RememberedChargingTariff.effectiveRate(cost: cost, energyKWh: session.gridEnergyKWh) else { return }
        if let data = UserDefaults.standard.data(forKey: "i3cockpit.forgottenLocationTariffs.v1"),
           var forgotten = try? JSONDecoder().decode([RememberedChargingTariff].self, from: data) {
            forgotten.removeAll { $0.matches(session) }
            if let encoded = try? JSONEncoder().encode(forgotten) { UserDefaults.standard.set(encoded, forKey: "i3cockpit.forgottenLocationTariffs.v1") }
        }
        let existing = rememberedTariff(for: session)
        let tariff = RememberedChargingTariff(id: existing?.id ?? UUID(), label: session.locationTitle,
            coordinate: session.chargingCoordinate, address: session.chargingAddress, provider: session.providerName,
            isDC: session.isDCFastCharge, ratePerKWh: rate, updatedAt: Date(), derivedFromTotal: cost.mode == .total)
        if let index = locationTariffs.firstIndex(where: { $0.id == tariff.id }) { locationTariffs[index] = tariff }
        else { locationTariffs.append(tariff) }
        persistLocationTariffs()
        logRuntime("Ladekosten", "Standorttarif gespeichert: \(rate) €/kWh")
    }
    func changeLocationTariff(id: UUID, rate: Double) {
        guard rate.isFinite, rate >= 0, let index = locationTariffs.firstIndex(where: { $0.id == id }) else { return }
        locationTariffs[index].ratePerKWh = rate
        locationTariffs[index].updatedAt = Date()
        locationTariffs[index].derivedFromTotal = false
        persistLocationTariffs()
    }
    func deleteLocationTariff(id: UUID) {
        if let tariff = locationTariffs.first(where: { $0.id == id }) {
            let old = UserDefaults.standard.data(forKey: "i3cockpit.forgottenLocationTariffs.v1")
            var forgotten = old.flatMap { try? JSONDecoder().decode([RememberedChargingTariff].self, from: $0) } ?? []
            forgotten.append(tariff)
            if let data = try? JSONEncoder().encode(forgotten) { UserDefaults.standard.set(data, forKey: "i3cockpit.forgottenLocationTariffs.v1") }
        }
        locationTariffs.removeAll { $0.id == id }
        persistLocationTariffs()
    }
}
