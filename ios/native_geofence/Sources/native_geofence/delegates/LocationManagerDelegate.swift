import CoreLocation
import Flutter
import OSLog
import UIKit

// Singleton class
class LocationManagerDelegate: NSObject, CLLocationManagerDelegate {
    // A single CLLocationManager (and delegate) is shared by all Flutter engines to avoid duplicate triggers. It is
    // created at app launch by NativeGeofencePlugin.setPluginRegistrantCallback, so that geofence events which launch
    // the app in the background are delivered even if no Flutter engine is created (e.g. no UI scene is connected).
    static let shared = LocationManagerDelegate()
    
    // iOS can report a boundary crossing twice, seconds apart, when it launched the app for it (e.g. after a reboot).
    private static let duplicateEventInterval: TimeInterval = 30
    
    // iOS reports a geofence's first state right after its creation if it knows the location. A first state that comes
    // later than this is a boundary crossing, which iOS doesn't report as one because the state before was unknown.
    private static let initialStateTimeout: TimeInterval = 30
    
    // iOS reports whether monitoring a region started, so this is only a fallback in case it doesn't.
    private static let monitoringStartTimeout: TimeInterval = 10
    
    // The number of regions an app can monitor, which iOS does not expose.
    private static let maxMonitoredRegions = 20
    
    private let log = Logger(subsystem: Constants.PACKAGE_NAME, category: "LocationManagerDelegate")
    
    var flutterPluginRegistrantCallback: FlutterPluginRegistrantCallback? = nil
    let locationManager: CLLocationManager
    
    private var headlessFlutterEngine: FlutterEngine? = nil
    private var nativeGeofenceBackgroundApi: NativeGeofenceBackgroundApiImpl? = nil
    
    private struct PendingMonitoringStart {
        let id = UUID()
        let completion: (Result<Void, any Error>) -> Void
    }
    
    // createGeofence completions waiting for iOS to report whether monitoring started, by region ID.
    // Only accessed on the main thread, which the delegate methods are called on.
    private var pendingMonitoringStarts: [String: [PendingMonitoringStart]] = [:]
    
    // When each geofence was created and whether with `initialTrigger`, until iOS reports its first state.
    private var awaitingInitialState: [String: (initialTrigger: Bool, since: Date)] = [:]
    
    private var lastEvents: [String: (event: GeofenceEvent, date: Date)] = [:]
    
    // Keeps the app running in the background from when a geofence event arrives until all callbacks have completed.
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    
    private override init() {
        locationManager = CLLocationManager()
        
        super.init()
        locationManager.delegate = self
        
        log.debug("LocationManagerDelegate created.")
    }
    
    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        handleEvent(.enter, region: region)
    }
    
    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        handleEvent(.exit, region: region)
    }
    
    // Only used for a geofence's first state: iOS also reports the state after boundary crossings.
    func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        log.debug("didDetermineState: \(state.rawValue) for geofence ID: \(region.identifier)")
        
        // The state is unknown until iOS has determined the location, it is reported again afterwards.
        guard state != .unknown, let awaiting = awaitingInitialState.removeValue(forKey: region.identifier) else {
            return
        }
        let isInitialState = LocationManagerDelegate.isWithin(LocationManagerDelegate.initialStateTimeout, since: awaiting.since)
        if state == .inside, awaiting.initialTrigger || !isInitialState {
            handleEvent(.enter, region: region)
        }
    }
    
    // False if the clock was set back since the date.
    private static func isWithin(_ interval: TimeInterval, since date: Date) -> Bool {
        return (0..<interval).contains(Date().timeIntervalSince(date))
    }
    
    private func handleEvent(_ event: GeofenceEvent, region: CLRegion) {
        log.debug("Geofence event: \(String(describing: event)) for geofence ID: \(region.identifier)")
        
        guard let activeGeofence = ActiveGeofenceWires.fromRegion(region) else {
            log.error("Unknown CLRegion type: \(String(describing: type(of: region)))")
            return
        }
        
        if !activeGeofence.triggers.contains(event) {
            return
        }
        
        if let last = lastEvents[activeGeofence.id], last.event == event,
           LocationManagerDelegate.isWithin(LocationManagerDelegate.duplicateEventInterval, since: last.date) {
            log.debug("Ignoring duplicate event for geofence ID=\(activeGeofence.id).")
            return
        }
        lastEvents[activeGeofence.id] = (event, Date())
        
        guard let callbackHandle = NativeGeofencePersistence.getRegionCallbackHandle(id: activeGeofence.id) else {
            log.error("Callback handle for region \(activeGeofence.id) not found.")
            return
        }
        
        // iOS does not provide the location or time of the geofence trigger.
        let params = GeofenceCallbackParamsWire(geofences: [activeGeofence], event: event, location: nil, callbackHandle: callbackHandle, triggerTimestampMillis: nil)
        
        guard let backgroundApi = nativeGeofenceBackgroundApi ?? createFlutterEngine() else {
            return
        }
        
        beginBackgroundTask()
        
        // Shutdown the engine once the Geofence event is handled
        func cleanup() {
            nativeGeofenceBackgroundApi = nil
            headlessFlutterEngine?.destroyContext()
            headlessFlutterEngine = nil
            log.debug("Flutter engine cleanup complete.")
            endBackgroundTask()
        }
        
        backgroundApi.geofenceTriggered(params: params, cleanup: cleanup)
        log.debug("Geofence trigger event sent.")
    }
    
    private func beginBackgroundTask() {
        guard backgroundTask == .invalid else { return }
        // Without it, iOS can suspend the app before the callback completes. iOS terminates the app if the task is not
        // ended when its time runs out.
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: Constants.HEADLESS_FLUTTER_ENGINE_NAME) {
            self.log.error("Out of background time, iOS will suspend the app before its geofence callbacks complete.")
            self.endBackgroundTask()
        }
    }
    
    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
    
    func locationManager(_ manager: CLLocationManager, didStartMonitoringFor region: CLRegion) {
        log.debug("didStartMonitoringFor geofence ID: \(region.identifier)")
        completeMonitoringStart(regionId: region.identifier, result: .success(()))
    }
    
    func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: any Error) {
        log.error("monitoringDidFailFor: \(region?.identifier ?? "nil") withError: \(error)")
        guard let region else {
            return
        }
        
        guard let monitoringError = LocationManagerDelegate.monitoringError(error, region: region, manager: manager) else {
            // The region is monitored, only its setup or events are delayed.
            completeMonitoringStart(regionId: region.identifier, result: .success(()))
            return
        }
        if !manager.monitoredRegions.contains(where: { $0.identifier == region.identifier }) {
            NativeGeofencePersistence.removeRegionCallbackHandle(id: region.identifier)
        }
        completeMonitoringStart(regionId: region.identifier, result: .failure(monitoringError))
    }
    
    // Calls the completion once iOS reports whether monitoring the region started. Must be called before starting it.
    func awaitMonitoringStart(
        regionId: String, initialTrigger: Bool, completion: @escaping (Result<Void, any Error>) -> Void
    ) {
        lastEvents[regionId] = nil
        awaitingInitialState[regionId] = (initialTrigger, Date())
        
        let pending = PendingMonitoringStart(completion: completion)
        pendingMonitoringStarts[regionId, default: []].append(pending)
        
        DispatchQueue.main.asyncAfter(deadline: .now() + LocationManagerDelegate.monitoringStartTimeout) {
            guard var pendings = self.pendingMonitoringStarts[regionId],
                  let index = pendings.firstIndex(where: { $0.id == pending.id }) else {
                return
            }
            pendings.remove(at: index)
            self.pendingMonitoringStarts[regionId] = pendings.isEmpty ? nil : pendings
            self.log.warning("iOS did not report whether monitoring geofence ID=\(regionId) started, assuming it did.")
            pending.completion(.success(()))
        }
    }
    
    private func completeMonitoringStart(regionId: String, result: Result<Void, any Error>) {
        for pending in pendingMonitoringStarts.removeValue(forKey: regionId) ?? [] {
            pending.completion(result)
        }
    }
    
    // Maps an error monitoring a region to the error createGeofence fails with, or nil if the region is
    // still monitored and only its setup or events are delayed.
    private static func monitoringError(_ error: any Error, region: CLRegion, manager: CLLocationManager) -> PigeonError? {
        let details = String(describing: error)
        switch (error as? CLError)?.code {
        case .regionMonitoringSetupDelayed, .regionMonitoringResponseDelayed:
            return nil
        case .denied, .regionMonitoringDenied:
            return PigeonError(
                code: String(NativeGeofenceErrorCode.missingLocationPermission.rawValue),
                message: "Location permission is required to monitor geofences.",
                details: details
            )
        // iOS reports both a too large radius and too many regions as regionMonitoringFailure.
        case .regionMonitoringFailure where ((region as? CLCircularRegion)?.radius ?? 0) > manager.maximumRegionMonitoringDistance:
            return PigeonError(
                code: String(NativeGeofenceErrorCode.invalidArguments.rawValue),
                message: "The geofence radius exceeds the maximum of \(Int(manager.maximumRegionMonitoringDistance)) meters.",
                details: details
            )
        case .regionMonitoringFailure where manager.monitoredRegions.count >= maxMonitoredRegions:
            return PigeonError(
                code: String(NativeGeofenceErrorCode.geofenceLimitExceeded.rawValue),
                message: "iOS allows an app to monitor up to \(maxMonitoredRegions) regions, including those of other plugins or SDKs.",
                details: details
            )
        default:
            return PigeonError(
                code: String(NativeGeofenceErrorCode.pluginInternal.rawValue),
                message: "Failed to monitor the geofence: \(error.localizedDescription)",
                details: details
            )
        }
    }
    
    private func createFlutterEngine() -> NativeGeofenceBackgroundApiImpl? {
        guard let callbackDispatcherHandle = NativeGeofencePersistence.getCallbackDispatcherHandle() else {
            log.error("Callback dispatcher not found in UserDefaults.")
            return nil
        }
        
        guard let callbackDispatcherInfo = FlutterCallbackCache.lookupCallbackInformation(callbackDispatcherHandle) else {
            log.error("Callback dispatcher not found.")
            return nil
        }
        
        let engine = FlutterEngine(name: Constants.HEADLESS_FLUTTER_ENGINE_NAME, project: nil, allowHeadlessExecution: true)
        // Start the engine at the specified callback method.
        guard engine.run(withEntrypoint: callbackDispatcherInfo.callbackName, libraryURI: callbackDispatcherInfo.callbackLibraryPath) else {
            log.error("Failed to start the headless Flutter engine.")
            return nil
        }
        headlessFlutterEngine = engine
        // Once our headless runner has been started, we need to register the application's plugins
        // with the runner in order for them to work on the background isolate.
        // `flutterPluginRegistrantCallback` is a callback set from AppDelegate in the main application.
        // This callback should register all relevant plugins (excluding those which require UI).
        flutterPluginRegistrantCallback?(engine)
        log.debug("Flutter engine started and plugins registered.")
        
        let backgroundApi = NativeGeofenceBackgroundApiImpl(binaryMessenger: engine.binaryMessenger)
        nativeGeofenceBackgroundApi = backgroundApi
        NativeGeofenceBackgroundApiSetup.setUp(binaryMessenger: engine.binaryMessenger, api: backgroundApi)
        log.debug("NativeGeofenceBackgroundApi initialized.")

        return backgroundApi
    }
}
