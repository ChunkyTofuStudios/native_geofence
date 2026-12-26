import CoreLocation
import Flutter
import OSLog
import UIKit

public class NativeGeofenceApiImpl: NSObject, NativeGeofenceApi {
    private let log = Logger(subsystem: Constants.PACKAGE_NAME, category: "NativeGeofenceApiImpl")
    
    private let locationManagerDelegate = LocationManagerDelegate.shared
    
    private static let regionQueue = DispatchQueue(label: "\(Constants.PACKAGE_NAME).regions", qos: .userInitiated)
    
    func initialize(callbackDispatcherHandle: Int64) throws {
        NativeGeofencePersistence.setCallbackDispatcherHandle(callbackDispatcherHandle)
    }
    
    func createGeofence(geofence: GeofenceWire, completion: @escaping (Result<Void, any Error>) -> Void) {
        let region = CLCircularRegion(
            center: CLLocationCoordinate2DMake(geofence.location.latitude, geofence.location.longitude),
            radius: geofence.radiusMeters,
            identifier: geofence.id
        )
        region.notifyOnEntry = geofence.triggers.contains(.enter)
        region.notifyOnExit = geofence.triggers.contains(.exit)
        
        NativeGeofencePersistence.setRegionCallbackHandle(id: geofence.id, handle: geofence.callbackHandle)
        
        // Completes once iOS reports whether monitoring started, so that failures (e.g. too many
        // regions) are returned to Dart.
        locationManagerDelegate.awaitMonitoringStart(
            regionId: geofence.id, initialTrigger: geofence.iosSettings.initialTrigger, completion: completion
        )
        locationManagerDelegate.locationManager.startMonitoring(for: region)
        if geofence.iosSettings.initialTrigger {
            locationManagerDelegate.locationManager.requestState(for: region)
        }
        
        log.debug("Requested monitoring of geofence ID=\(geofence.id).")
    }
    
    func reCreateAfterReboot(completion: @escaping (Result<Void, any Error>) -> Void) {
        log.info("Re-create after reboot called. iOS handles this automatically, nothing for us to do here.")
        completion(.success(()))
    }
    
    func getGeofenceIds(completion: @escaping (Result<[String], any Error>) -> Void) {
        readMonitoredRegions { regions in
            self.log.debug("getGeofenceIds() found \(regions.count) geofence(s).")
            completion(.success(regions.map(\.identifier)))
        }
    }
    
    func getGeofences(completion: @escaping (Result<[ActiveGeofenceWire], any Error>) -> Void) {
        readMonitoredRegions { regions in
            var geofences: [ActiveGeofenceWire] = []
            for region in regions {
                if let activeGeofence = ActiveGeofenceWires.fromRegion(region) {
                    geofences.append(activeGeofence)
                } else {
                    self.log.error("Unknown region type: \(region)")
                }
            }
            self.log.debug("getGeofences() found \(geofences.count) geofence(s).")
            completion(.success(geofences))
        }
    }
    
    func removeGeofenceById(id: String, completion: @escaping (Result<Void, any Error>) -> Void) {
        stopMonitoring(id: id)
        log.debug("Removed geofence with ID=\(id).")
        completion(.success(()))
    }
    
    func removeAllGeofences(completion: @escaping (Result<Void, any Error>) -> Void) {
        // Doesn't wait for the monitored regions, which could then include geofences created in the meantime.
        let ids = NativeGeofencePersistence.getRegionIds()
        ids.forEach(stopMonitoring)
        readMonitoredRegions { regions in
            // Regions without a callback, e.g. of other plugins.
            for region in regions where NativeGeofencePersistence.getRegionCallbackHandle(id: region.identifier) == nil {
                self.stopMonitoring(id: region.identifier)
            }
            self.log.debug("Removed all geofences.")
            completion(.success(()))
        }
    }
    
    private func stopMonitoring(id: String) {
        // iOS identifies the region to stop monitoring by its type and identifier, so there is no need to look it up.
        locationManagerDelegate.locationManager.stopMonitoring(
            for: CLCircularRegion(center: CLLocationCoordinate2D(), radius: 1, identifier: id)
        )
        NativeGeofencePersistence.removeRegionCallbackHandle(id: id)
    }
    
    /// Reads the monitored regions off the main thread, and calls the completion on it. The read waits for a synchronous
    /// reply from `locationd`, which can take seconds, e.g. at launch.
    private func readMonitoredRegions(completion: @escaping (Set<CLRegion>) -> Void) {
        let locationManager = locationManagerDelegate.locationManager
        NativeGeofenceApiImpl.regionQueue.async {
            let regions = locationManager.monitoredRegions
            DispatchQueue.main.async { completion(regions) }
        }
    }

    func setAndroidNotificationSettings(settings: AndroidNotificationSettingsWire) throws {
        // Android only.
    }
}
