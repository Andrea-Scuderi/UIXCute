import SwiftUI
import MapKit
import CoreLocation

@Observable
final class LocationManager: NSObject, CLLocationManagerDelegate {
    var authorizationStatus: CLAuthorizationStatus = .notDetermined
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        authorizationStatus = manager.authorizationStatus
    }

    func requestWhenInUse() {
        manager.requestWhenInUseAuthorization()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
    }
}

struct TrackOrderView: View {
    @State private var locationManager = LocationManager()

    // Simulated delivery location (Apple Park)
    private let deliveryCoordinate = CLLocationCoordinate2D(latitude: 37.3346, longitude: -122.0090)

    var body: some View {
        Group {
            switch locationManager.authorizationStatus {
            case .notDetermined:
                VStack(spacing: 20) {
                    Image(systemName: "location.circle")
                        .font(.system(size: 64))
                        .foregroundStyle(.blue)
                    Text("Location Access Needed")
                        .font(.title2.bold())
                        .accessibilityIdentifier("location_access_title")
                    Text("Allow location access to see your delivery on the map.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Button("Allow Location Access") {
                        locationManager.requestWhenInUse()
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("allow_location_button")
                }
                .padding()

            case .denied, .restricted:
                VStack(spacing: 16) {
                    Image(systemName: "location.slash")
                        .font(.system(size: 64))
                        .foregroundStyle(.secondary)
                    Text("Location Denied")
                        .font(.title2.bold())
                        .accessibilityIdentifier("location_denied_title")
                    Text("Enable location access in Settings to track your order.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .accessibilityIdentifier("open_settings_button")
                }
                .padding()

            case .authorizedWhenInUse, .authorizedAlways:
                Map(initialPosition: .region(MKCoordinateRegion(
                    center: deliveryCoordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
                ))) {
                    Marker("Your Delivery", coordinate: deliveryCoordinate)
                        .tint(.orange)
                }
                .accessibilityIdentifier("order_map")

            @unknown default:
                EmptyView()
            }
        }
        .navigationTitle("Track Order")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        TrackOrderView()
    }
}
