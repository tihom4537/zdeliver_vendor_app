import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mapbox;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'dart:io' show Platform;
import 'package:permission_handler/permission_handler.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;

// Initialize Mapbox access token early in your app
Future<void> setupMapbox() async {
  String ACCESS_TOKEN = const String.fromEnvironment("ACCESS_TOKEN");
  mapbox.MapboxOptions.setAccessToken(ACCESS_TOKEN);
}

// WebSocket Service for Vendor
class VendorWebSocketService extends ChangeNotifier {
  IO.Socket? socket;



  // Tracking data
  Position? userLocation;
  Position? vendorLocation;
  String? currentBookingId;
  bool isConnected = false;
  bool isJoinedTracking = false;

  // Callbacks
  Function(Position)? onUserLocationReceived;
  Function(String)? onStatusUpdate;

  Future<void> connectToTracking({
    required String bookingId,
    required String vendorId,
    required Position vendorPosition,
  }) async {
    try {
      currentBookingId = bookingId;
      vendorLocation = vendorPosition;

      socket = IO.io(
        'http://10.0.2.2:8000', // Replace with your server URL
        IO.OptionBuilder()
            .setTransports(['websocket', 'polling'])
            .enableAutoConnect()
            .setQuery({
          'bookingId': bookingId,
          'userId': vendorId,
          'userType': 'vendor',
        })
            .build(),
      );

      _setupEventListeners();
      socket!.connect();

    } catch (e) {
      print('Connection error: $e');
      notifyListeners();
    }
  }

  void _setupEventListeners() {
    socket!.on('connect', (_) {
      print('🚚 Vendor WebSocket connected');
      isConnected = true;
      _joinTrackingRoom();
      notifyListeners();
    });

    socket!.on('connection_success', (data) {
      print('✅ Vendor connection confirmed: $data');
    });

    socket!.on('joined_tracking', (data) {
      print('✅ Vendor joined tracking: $data');
      isJoinedTracking = true;
      notifyListeners();
    });

    socket!.on('user_location_update', (data) {
      _handleUserLocationUpdate(data);
    });

    socket!.on('disconnect', (_) {
      print('❌ Vendor WebSocket disconnected');
      isConnected = false;
      isJoinedTracking = false;
      notifyListeners();
    });

    socket!.on('tracking_error', (data) {
      print('❌ Tracking error: $data');
    });
  }

  void _joinTrackingRoom() {
    if (currentBookingId != null) {
      socket!.emit('join_tracking', {
        'bookingId': currentBookingId,
      });
    }
  }

  void _handleUserLocationUpdate(dynamic data) {
    try {
      userLocation = Position(
        latitude: data['latitude'].toDouble(),
        longitude: data['longitude'].toDouble(),
        timestamp: DateTime.now(),
        accuracy: 0,
        altitude: 0,
        heading: 0,
        speed: 0,
        speedAccuracy: 0,
        altitudeAccuracy: 0,
        headingAccuracy: 0,
      );

      print('📍 Customer location update received: ${userLocation!.latitude}, ${userLocation!.longitude}');
      onUserLocationReceived?.call(userLocation!);
      notifyListeners();
    } catch (e) {
      print('Error parsing user location: $e');
    }
  }

  void updateVendorLocation(Position newLocation) {
    vendorLocation = newLocation;

    if (socket != null && isConnected && isJoinedTracking) {
      socket!.emit('vendor_location_update', {
        'bookingId': currentBookingId,
        'location': {
          'latitude': newLocation.latitude,
          'longitude': newLocation.longitude,
        },
        'heading': newLocation.heading,
        'speed': newLocation.speed,
      });
      print('📤 Vendor location sent: ${newLocation.latitude}, ${newLocation.longitude}');
    }
  }

  void disconnect() {
    if (socket != null) {
      socket!.emit('leave_tracking', {'bookingId': currentBookingId});
      socket!.disconnect();
      socket!.dispose();
      socket = null;
    }

    isConnected = false;
    isJoinedTracking = false;
    notifyListeners();
  }

  @override
  void dispose() {
    disconnect();
    super.dispose();
  }
}

class MapScreen extends StatefulWidget {
  final double containerHeight;
  final bool isEmbedded;
  final int? wareHouseId;
  final Position? wareHousePosition;
  final Position? vendorPosition;

  // Add order-related parameters
  final String? bookingId;
  final double? customerLatitude;
  final double? customerLongitude;
  final String? vendorId;

  const MapScreen({
    Key? key,
    this.containerHeight = double.infinity,
    this.isEmbedded = false,
    this.wareHouseId,
    this.wareHousePosition,
    this.vendorPosition,
    this.bookingId,
    this.customerLatitude,
    this.customerLongitude,
    this.vendorId,
  }) : super(key: key);

  @override
  _MapScreenState createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  mapbox.MapboxMap? mapboxMap;
  mapbox.PointAnnotationManager? userLocationManager;
  mapbox.PointAnnotationManager? warehouseManager;
  mapbox.PointAnnotationManager? cartAnnotationManager;
  mapbox.PolylineAnnotationManager? routeLineManager;
  bool mapInitialized = false;
  bool hasLocationPermission = false;
  String? currentAddress;
  final GlobalKey _mapKey = GlobalKey();
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();

  // Number of carts to place at warehouse
  final int numberOfCarts = 4;
  int _debugLocationOffset = 0;
  // Image data for markers
  Uint8List? locationIconData;
  Uint8List? cartIconData;
  Uint8List? warehouseIconData;
  Uint8List? customerIconData;

  // Warehouse and user locations
  Position? userPosition;
  CoordinatePair? warehousePosition;

  // Order tracking variables
  VendorWebSocketService? _webSocketService;
  Timer? _locationUpdateTimer;
  Position? customerLocation;
  String? currentBookingId;
  mapbox.PointAnnotationManager? customerLocationManager;
  bool isInDeliveryMode = false;

  @override
  void initState() {
    super.initState();
    _loadMarkerImages();
    _checkAndRequestLocationPermission();

    // Check if we have order data from notification
    _checkForOrderNotification();
  }

  void _checkForOrderNotification() {
    // If we have booking data, we're in delivery mode
    if (widget.bookingId != null &&
        widget.customerLatitude != null &&
        widget.customerLongitude != null) {
      isInDeliveryMode = true;
      currentBookingId = widget.bookingId;

      // Create customer location from notification data
      customerLocation = Position(
        latitude: widget.customerLatitude!,
        longitude: widget.customerLongitude!,
        timestamp: DateTime.now(),
        accuracy: 0,
        altitude: 0,
        heading: 0,
        speed: 0,
        speedAccuracy: 0,
        altitudeAccuracy: 0,
        headingAccuracy: 0,
      );

      print('📦 Order notification received - Booking ID: $currentBookingId');
      print('👤 Customer location: ${customerLocation!.latitude}, ${customerLocation!.longitude}');
    }
  }

  Future<void> _initializeOrderTracking() async {
    if (!isInDeliveryMode || userPosition == null) return;

    print('🚀 Initializing order tracking...');

    // Initialize WebSocket
    _webSocketService = VendorWebSocketService();

    _webSocketService!.onUserLocationReceived = (location) {
      _updateCustomerLocation(location);
    };

    // Connect to WebSocket
    await _webSocketService!.connectToTracking(
      bookingId: currentBookingId!,
      vendorId: widget.vendorId ?? '1', // Get from your auth
      vendorPosition: userPosition!,
    );

    // Start sending vendor location updates
    _startLocationUpdates();

    // Display customer on map
    await _displayCustomerOnMap();
  }

  Future<void> _displayCustomerOnMap() async {
    if (mapboxMap == null || customerLocation == null) return;

    try {
      print('📍 Displaying customer on map...');

      // Create customer location manager if not exists
      if (customerLocationManager == null) {
        customerLocationManager =
        await mapboxMap!.annotations.createPointAnnotationManager();
      }

      // Clear existing customer markers
      await customerLocationManager!.deleteAll();

      // Create customer marker
      mapbox.PointAnnotationOptions customerOptions =
      mapbox.PointAnnotationOptions(
        geometry: mapbox.Point(
          coordinates: mapbox.Position(
            customerLocation!.longitude,
            customerLocation!.latitude,
          ),
        ),
        image: customerIconData ?? locationIconData!, // Use customer icon
        iconSize: 1.2,
      );

      await customerLocationManager!.create(customerOptions);

      // Draw route from vendor to customer
      await _createRouteToCustomer();

      print('✅ Customer displayed on map');

    } catch (e) {
      print('❌ Error displaying customer: $e');
    }
  }

  Future<void> _createRouteToCustomer() async {
    if (userPosition == null || customerLocation == null || routeLineManager == null) return;

    try {
      print('🛣️ Creating route to customer...');

      // Clear existing routes
      await routeLineManager!.deleteAll();

      // Get route coordinates
      List<List<double>> routeCoordinates = await _getDirections(
        CoordinatePair(userPosition!.latitude, userPosition!.longitude),
        CoordinatePair(customerLocation!.latitude, customerLocation!.longitude),
      );

      if (routeCoordinates.isNotEmpty) {
        List<mapbox.Position> positions = routeCoordinates
            .map((coord) => mapbox.Position(coord[0], coord[1]))
            .toList();

        mapbox.PolylineAnnotationOptions routeOptions =
        mapbox.PolylineAnnotationOptions(
          geometry: mapbox.LineString(coordinates: positions),
          lineColor: 0xFF4CAF50, // Green for active delivery
          lineWidth: 4.0,
          lineOpacity: 0.8,
        );

        await routeLineManager!.create(routeOptions);
        print('✅ Route created');
      }

      // Adjust camera to show both vendor and customer
      await _adjustCameraForDelivery();

    } catch (e) {
      print('❌ Error creating route: $e');
    }
  }

  Future<void> _adjustCameraForDelivery() async {
    if (userPosition == null || customerLocation == null || mapboxMap == null) return;

    double centerLat = (userPosition!.latitude + customerLocation!.latitude) / 2;
    double centerLng = (userPosition!.longitude + customerLocation!.longitude) / 2;

    double distance = _calculateDistanceInKm(
      userPosition!.latitude,
      userPosition!.longitude,
      customerLocation!.latitude,
      customerLocation!.longitude,
    );

    double zoom = 14.0;
    if (distance < 1.0) zoom = 15.0;
    else if (distance < 2.0) zoom = 14.5;
    else if (distance < 3.0) zoom = 14.0;
    else if (distance < 5.0) zoom = 13.5;
    else zoom = 13.0;

    await mapboxMap!.flyTo(
      mapbox.CameraOptions(
        center: mapbox.Point(
          coordinates: mapbox.Position(centerLng, centerLat),
        ),
        zoom: zoom,
        bearing: 0,
        pitch: 45.0,
      ),
      mapbox.MapAnimationOptions(duration: 2000),
    );
  }

  void _startLocationUpdates() {
    print('📡 Starting location updates...');

    _locationUpdateTimer = Timer.periodic(Duration(seconds: 10), (_) async { // Increased from 5 to 10
      if (_webSocketService != null && _webSocketService!.isConnected) {
        try {
          // Use lower accuracy for better performance
          Position currentPos = await Geolocator.getCurrentPosition(
            desiredAccuracy: LocationAccuracy.medium, // Changed from high
            timeLimit: Duration(seconds: 5),
          );

          // Batch updates
          userPosition = currentPos;

          // if (kDebugMode) {  // Only in debug mode
          //   // Simulate movement by adding small offsets
          //   _debugLocationOffset++;
          //   double latOffset = (_debugLocationOffset * 30) % 0.30;
          //   double lngOffset = (_debugLocationOffset * 20) % 0.30;
          //
          //   currentPos = Position(
          //     latitude: currentPos.latitude + latOffset,
          //     longitude: currentPos.longitude + lngOffset,
          //     timestamp: currentPos.timestamp,
          //     accuracy: currentPos.accuracy,
          //     altitude: currentPos.altitude,
          //     heading: currentPos.heading,
          //     speed: 20.0, // Simulate some speed
          //     speedAccuracy: currentPos.speedAccuracy,
          //     altitudeAccuracy: currentPos.altitudeAccuracy,
          //     headingAccuracy: currentPos.headingAccuracy,
          //   );
          //
          //   print('🔧 Debug: Simulated position - ${currentPos.latitude}, ${currentPos.longitude}');
          // }

          // Update UI less frequently
          if (mounted) {
            await _updateVendorMarker();
            _webSocketService!.updateVendorLocation(currentPos);

            // Only update route every other update
            if (DateTime.now().second % 20 == 0) {
              await _createRouteToCustomer();
            }
          }

          print('📍 Location update sent');
        } catch (e) {
          print('❌ Error updating location: $e');
        }
      }
    });
  }

  Future<void> _updateVendorMarker() async {
    if (userLocationManager == null || userPosition == null || locationIconData == null) return;

    await userLocationManager!.deleteAll();

    print('---------vendor updated on map-------');
    mapbox.PointAnnotationOptions vendorOptions =
    mapbox.PointAnnotationOptions(
      geometry: mapbox.Point(
        coordinates: mapbox.Position(
          userPosition!.longitude,
          userPosition!.latitude,
        ),
      ),
      image: cartIconData!,
      iconSize: 1,
    );

    await userLocationManager!.create(vendorOptions);
  }

  void _updateCustomerLocation(Position newLocation) async {
    print('📍 Customer location updated: ${newLocation.latitude}, ${newLocation.longitude}');
    customerLocation = newLocation;
    await _displayCustomerOnMap();
  }

  // Method to convert coordinates to address using Mapbox Geocoding API
  Future<String?> _getAddressFromCoordinates(
      double latitude,
      double longitude,
      ) async {
    String ACCESS_TOKEN = const String.fromEnvironment("ACCESS_TOKEN");
    final url =
        'https://api.mapbox.com/geocoding/v5/mapbox.places/'
        '$longitude,$latitude.json?access_token=$ACCESS_TOKEN';

    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        // Check if features exist and are not empty
        if (data['features'] != null && data['features'].isNotEmpty) {
          // You can customize the address format as needed
          // This example uses the most complete place name
          final placeNames =
          data['features']
              .map((feature) => feature['place_name'] as String)
              .toList();

          String? _currentAddress =
          placeNames.isNotEmpty ? placeNames.first : null;
          print('adressssss');
          print(_currentAddress);
          await _secureStorage.write(
            key: 'saved_address',
            value: _currentAddress!,
          );

          return placeNames.isNotEmpty ? placeNames.first : null;
        }
      }
      return null;
    } catch (e) {
      print('Error fetching address: $e');
      return null;
    }
  }

  // Add this method to fetch directions
  Future<List<List<double>>> _getDirections(
      CoordinatePair start,
      CoordinatePair end,
      ) async {
    String ACCESS_TOKEN = const String.fromEnvironment("ACCESS_TOKEN");
    final url =
        'https://api.mapbox.com/directions/v5/mapbox/driving/'
        '${start.longitude},${start.latitude};'
        '${end.longitude},${end.latitude}'
        '?geometries=geojson&overview=full&access_token=$ACCESS_TOKEN';

    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        // Extract coordinates from the route
        final List<dynamic> coordinates =
        data['routes'][0]['geometry']['coordinates'];
        return coordinates
            .map<List<double>>(
              (coord) => [coord[0].toDouble(), coord[1].toDouble()],
        )
            .toList();
      } else {
        print('Failed to get directions: ${response.statusCode}');
        return [];
      }
    } catch (e) {
      print('Error fetching directions: $e');
      return [];
    }
  }

  Future<void> _loadMarkerImages() async {
    try {
      // Use compute to load images in background
      final results = await Future.wait([
        _loadImageInBackground('assets/images/Frame 784.png'),
        _loadImageInBackground('assets/images/562f42a9-1836-4cf7-8132-2a97588a62fb-removebg-preview 2.png'),
        _loadImageInBackground('assets/images/home8.png'),
        _loadImageInBackground('assets/images/Frame 784.png'),
      ]);

      locationIconData = results[0];
      cartIconData = results[1];
      warehouseIconData = results[2];
      customerIconData = results[3];

      print('Marker images loaded successfully');
    } catch (e) {
      print('Error loading marker images: $e');
    }
  }

  Future<Uint8List> _loadImageInBackground(String path) async {
    final ByteData data = await rootBundle.load(path);
    return data.buffer.asUint8List();
  }

  Future<void> _checkAndRequestLocationPermission() async {
    final permission = await Geolocator.checkPermission();

    if (mounted) {
      setState(() {
        hasLocationPermission =
            permission == LocationPermission.whileInUse ||
                permission == LocationPermission.always;
      });
    }

    if (hasLocationPermission) {
      print('Initializing location features');
      _initializeLocationFeatures();
    } else {
      print('No location permission yet, will initialize when granted');
      _requestLocationPermission();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Use customer location as center if in delivery mode
    final centerLat = isInDeliveryMode && customerLocation != null
        ? customerLocation!.latitude
        : widget.wareHousePosition?.latitude ?? 26.8500;
    final centerLng = isInDeliveryMode && customerLocation != null
        ? customerLocation!.longitude
        : widget.wareHousePosition?.longitude ?? 80.949997;

    final mapbox.CameraOptions camera = mapbox.CameraOptions(
      center: mapbox.Point(
        coordinates: mapbox.Position(centerLng, centerLat),
      ),
      padding: mapbox.MbxEdgeInsets(
        top: widget.isEmbedded ? 80.0 : 40.0,
        left: 5.0,
        bottom: widget.isEmbedded ? 100.0 : 80.0,
        right: 5.0,
      ),
      zoom: 14.0,
      bearing: 30,
      pitch: 45,
    );

    final mapWidget = mapbox.MapWidget(
      key: _mapKey,
      cameraOptions: camera,
      styleUri: mapbox.MapboxStyles.MAPBOX_STREETS,
      onMapCreated: _onMapCreated,
      onTapListener: _onMapTap,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final mapContainer = SizedBox(
          height:
          widget.containerHeight != double.infinity
              ? widget.containerHeight
              : constraints.maxHeight,
          width: constraints.maxWidth,
          child: Stack(
            children: [
              mapWidget,
              // Add delivery info overlay if in delivery mode
              if (isInDeliveryMode)
                Positioned(
                  top: 10,
                  left: 10,
                  right: 10,
                  child: Container(
                    padding: EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.1),
                          blurRadius: 10,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Delivery in Progress',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.green,
                          ),
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Booking ID: ${currentBookingId ?? "N/A"}',
                          style: TextStyle(fontSize: 14),
                        ),
                        if (_webSocketService != null)
                          Text(
                            'Status: ${_webSocketService!.isConnected ? "Connected" : "Connecting..."}',
                            style: TextStyle(
                              fontSize: 12,
                              color: _webSocketService!.isConnected
                                  ? Colors.green
                                  : Colors.orange,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );

        return widget.isEmbedded
            ? mapContainer
            : Scaffold(
          appBar: AppBar(
            title: Text(isInDeliveryMode ? 'Delivery Tracking' : 'Map'),
            backgroundColor: isInDeliveryMode ? Colors.green : null,
          ),
          body: mapContainer,
          floatingActionButton: FloatingActionButton(
            heroTag: 'mapScreenFab',
            onPressed: isInDeliveryMode
                ? _refreshDeliveryRoute
                : _regenerateWarehouseAndRoute,
            child: const Icon(Icons.refresh),
          ),
        );
      },
    );
  }

  Future<void> _onMapCreated(mapbox.MapboxMap mapboxMap) async {
    if (mapInitialized) return;

    print('MAP CREATED SUCCESSFULLY');
    this.mapboxMap = mapboxMap;

    // Defer heavy operations
    await Future.delayed(Duration(milliseconds: 100));

    await mapboxMap.gestures.updateSettings(
      mapbox.GesturesSettings(
        rotateEnabled: true,
        pinchToZoomEnabled: true,
        scrollEnabled: true,
        doubleTapToZoomInEnabled: true,
        doubleTouchToZoomOutEnabled: true,
        quickZoomEnabled: true,
        pitchEnabled: true,
      ),
    );

    if (mounted) {
      setState(() {
        mapInitialized = true;
      });
    }

    // Initialize features after a delay
    Future.delayed(Duration(milliseconds: 500), () {
      if (hasLocationPermission) {
        _initializeLocationFeatures();
      }
    });
  }

  Future<void> _initializeLocationFeatures() async {
    if (mapboxMap == null) return;

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        print('LOCATION SERVICES DISABLED');
        _showLocationServiceDisabledDialog();
        return;
      }

      await mapboxMap!.location.updateSettings(
        mapbox.LocationComponentSettings(enabled: true),
      );

      print('GETTING CURRENT LOCATION...');
      Position geoPosition = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 10),
      );
      print(
        'CURRENT LOCATION: ${geoPosition.latitude}, ${geoPosition.longitude}',
      );

      userPosition = geoPosition;

      // Fetch address for the current location
      String? address = await _getAddressFromCoordinates(
        geoPosition.latitude,
        geoPosition.longitude,
      );

      // Update the address in the state
      if (mounted) {
        setState(() {
          currentAddress = address ?? 'Address not found';
        });
      }

      // Initialize annotation managers
      await _initializeAnnotationManagers();

      // Check if we're in delivery mode
      if (isInDeliveryMode) {
        await _initializeOrderTracking();
      } else {
        await _createWarehouseAndCircularRoute();
      }
    } catch (e) {
      print("Error in location handling: $e");
      if (mounted) {
        _showErrorDialog(
          "Location Error",
          "Could not access your location. Please check your settings.",
        );
      }
    }
  }

  Future<void> _initializeAnnotationManagers() async {
    if (mapboxMap == null) return;

    try {
      // Create separate annotation managers for different elements
      userLocationManager =
      await mapboxMap!.annotations.createPointAnnotationManager();
      warehouseManager =
      await mapboxMap!.annotations.createPointAnnotationManager();
      cartAnnotationManager =
      await mapboxMap!.annotations.createPointAnnotationManager();
      routeLineManager =
      await mapboxMap!.annotations.createPolylineAnnotationManager();

      print('Annotation managers initialized successfully');
    } catch (e) {
      print("Error creating annotation managers: $e");
    }
  }

  Future<void> _createWarehouseAndCircularRoute() async {
    if (mapboxMap == null ||
        userPosition == null ||
        userLocationManager == null ||
        warehouseManager == null ||
        cartAnnotationManager == null ||
        routeLineManager == null ||
        locationIconData == null ||
        cartIconData == null ||
        warehouseIconData == null) {
      print("Cannot create warehouse and route - initialization incomplete");
      return;
    }

    try {
      // Clear existing annotations
      await userLocationManager!.deleteAll();
      await warehouseManager!.deleteAll();
      await cartAnnotationManager!.deleteAll();
      await routeLineManager!.deleteAll();

      // Create user location annotation
      mapbox.PointAnnotationOptions userLocationOptions =
      mapbox.PointAnnotationOptions(
        geometry: mapbox.Point(
          coordinates: mapbox.Position(
            userPosition!.longitude,
            userPosition!.latitude,
          ),
        ),
        image: locationIconData!,
        iconSize: 1,
      );
      await userLocationManager!.create(userLocationOptions);

      // Create warehouse at a sensible distance (1-3km away)
      warehousePosition = CoordinatePair(
        widget.wareHousePosition?.latitude ?? 26.8500,
        widget.wareHousePosition?.longitude ?? 80.949997,
      );

      // Create warehouse annotation
      mapbox.PointAnnotationOptions warehouseOptions =
      mapbox.PointAnnotationOptions(
        geometry: mapbox.Point(
          coordinates: mapbox.Position(
            warehousePosition!.longitude,
            warehousePosition!.latitude,
          ),
        ),
        image: warehouseIconData!,
        iconSize: 0.7,
      );
      await warehouseManager!.create(warehouseOptions);

      // Create cart annotations clustered near warehouse
      List<mapbox.PointAnnotationOptions> cartAnnotations = [];

      for (int i = 0; i < numberOfCarts; i++) {
        // Generate position near warehouse (within ~50-100 meters)
        final offset = _getRandomOffsetInMeters(50, 100);
        final cartPosition = _getPositionWithOffset(
          warehousePosition!.latitude,
          warehousePosition!.longitude,
          offset.first,
          offset.second,
        );

        // Create cart annotation
        mapbox.PointAnnotationOptions cartOptions =
        mapbox.PointAnnotationOptions(
          geometry: mapbox.Point(
            coordinates: mapbox.Position(
              cartPosition.longitude,
              cartPosition.latitude,
            ),
          ),
          image: cartIconData!,
          iconSize: 0.5,
        );

        cartAnnotations.add(cartOptions);
      }

      await cartAnnotationManager!.createMulti(cartAnnotations);

      // Adjust camera to fit the warehouse
      await mapboxMap!.flyTo(
        mapbox.CameraOptions(
          center: mapbox.Point(
            coordinates: mapbox.Position(
              warehousePosition!.longitude,
              warehousePosition!.latitude,
            ),
          ),
          zoom: 15,
          bearing: 30,
          pitch: 45,
        ),
        mapbox.MapAnimationOptions(duration: 2000),
      );
      print('Created warehouse, carts, and circular route successfully');
    } catch (e) {
      print("Error creating warehouse and route: $e");
    }
  }

  void _refreshDeliveryRoute() async {
    if (userPosition != null && customerLocation != null) {
      await _createRouteToCustomer();
    }
  }

  // Helper method to regenerate warehouse and route
  void _regenerateWarehouseAndRoute() async {
    if (!hasLocationPermission || !mapInitialized) {
      _showErrorDialog(
        "Not Ready",
        "Please wait for map initialization and location permissions.",
      );
      return;
    }

    try {
      // Update current position
      userPosition = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 5),
      );

      // Create new warehouse and route
      await _createWarehouseAndCircularRoute();
    } catch (e) {
      print("Error regenerating warehouse and route: $e");
      _showErrorDialog("Error", "Failed to refresh the map.");
    }
  }

  // Helper method to get random location within a specific distance range
  CoordinatePair _getRandomLocationWithinDistance(
      double lat,
      double lng, {
        required double minDistanceKm,
        required double maxDistanceKm,
      }) {
    // Earth's radius in kilometers
    final double earthRadius = 6371.0;

    // Generate a random distance in meters (within specified range)
    final double distance =
        minDistanceKm +
            math.Random().nextDouble() * (maxDistanceKm - minDistanceKm);

    // Generate a random angle in radians
    final double angle = math.Random().nextDouble() * 2 * math.pi;

    // Convert distance to radians
    final double distRadians = distance / earthRadius;

    // Convert lat/lng to radians
    final double latRad = lat * math.pi / 180;
    final double lngRad = lng * math.pi / 180;

    // Calculate new position
    final double newLatRad = math.asin(
      math.sin(latRad) * math.cos(distRadians) +
          math.cos(latRad) * math.sin(distRadians) * math.cos(angle),
    );

    final double newLngRad =
        lngRad +
            math.atan2(
              math.sin(angle) * math.sin(distRadians) * math.cos(latRad),
              math.cos(distRadians) - math.sin(latRad) * math.sin(newLatRad),
            );

    // Convert back to degrees
    final double newLat = newLatRad * 180 / math.pi;
    final double newLng = newLngRad * 180 / math.pi;

    return CoordinatePair(newLat, newLng);
  }

  // Helper method to get random offset in meters
  Pair<double, double> _getRandomOffsetInMeters(
      double minOffsetMeters,
      double maxOffsetMeters,
      ) {
    final double randomDistance =
        minOffsetMeters +
            math.Random().nextDouble() * (maxOffsetMeters - minOffsetMeters);
    final double randomAngle = math.Random().nextDouble() * 2 * math.pi;

    // Convert to lat/lng offsets (approximation)
    // 1 degree latitude ≈ 111km
    // 1 degree longitude ≈ 111km * cos(latitude)
    final double latOffset = (randomDistance * math.cos(randomAngle)) / 111000;
    final double lngOffset =
        (randomDistance * math.sin(randomAngle)) /
            (111000 * math.cos(math.pi * warehousePosition!.latitude / 180));

    return Pair(latOffset, lngOffset);
  }

  // Helper method to get a position with an offset
  CoordinatePair _getPositionWithOffset(
      double lat,
      double lng,
      double latOffset,
      double lngOffset,
      ) {
    return CoordinatePair(lat + latOffset, lng + lngOffset);
  }

  // Calculate bearing between two points (in degrees)
  double _calculateBearing(double lat1, double lon1, double lat2, double lon2) {
    // Convert to radians
    lat1 = lat1 * math.pi / 180;
    lon1 = lon1 * math.pi / 180;
    lat2 = lat2 * math.pi / 180;
    lon2 = lon2 * math.pi / 180;

    double y = math.sin(lon2 - lon1) * math.cos(lat2);
    double x =
        math.cos(lat1) * math.sin(lat2) -
            math.sin(lat1) * math.cos(lat2) * math.cos(lon2 - lon1);

    double bearing = math.atan2(y, x);
    bearing = bearing * 180 / math.pi; // Convert to degrees
    bearing = (bearing + 360) % 360; // Normalize to 0-360

    return bearing;
  }

  // Calculate distance between two points (in km)
  double _calculateDistanceInKm(
      double lat1,
      double lon1,
      double lat2,
      double lon2,
      ) {
    const double earthRadius = 6371; // Radius of the earth in km

    double latDistance = _degreesToRadians(lat2 - lat1);
    double lonDistance = _degreesToRadians(lon2 - lon1);

    double a =
        math.sin(latDistance / 2) * math.sin(latDistance / 2) +
            math.cos(_degreesToRadians(lat1)) *
                math.cos(_degreesToRadians(lat2)) *
                math.sin(lonDistance / 2) *
                math.sin(lonDistance / 2);

    double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));

    return earthRadius * c;
  }

  double _degreesToRadians(double degrees) {
    return degrees * math.pi / 180;
  }

  void _onMapTap(mapbox.MapContentGestureContext context) async {
    if (mapboxMap == null) return;

    try {
      mapbox.Point mapPoint = context.point;
      print(
        'MAP TAPPED AT: ${mapPoint.coordinates.lat}, ${mapPoint.coordinates.lng}',
      );

      // You could use this for selecting destinations or other interactive features
    } catch (e) {
      print("Error handling map tap: $e");
    }
  }

  Future<void> _requestLocationPermission() async {
    print('REQUESTING LOCATION PERMISSION');

    try {
      if (Platform.isAndroid || Platform.isIOS) {
        LocationPermission geolocatorPermission =
        await Geolocator.requestPermission();
        print('GEOLOCATOR PERMISSION RESULT: $geolocatorPermission');

        if (geolocatorPermission == LocationPermission.denied) {
          _showPermissionDeniedDialog();
          return;
        } else if (geolocatorPermission == LocationPermission.deniedForever) {
          _showPermissionPermanentlyDeniedDialog();
          return;
        }

        if (mounted) {
          setState(() {
            hasLocationPermission = true;
          });
        }

        if (mapInitialized) {
          _initializeLocationFeatures();
        }
      }
    } catch (e) {
      print("Error requesting location permission: $e");
      _showErrorDialog(
        "Permission Error",
        "Failed to request location permission. Please try again.",
      );
    }
  }

  void _showPermissionDeniedDialog() {
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text("Location Permission Required"),
          content: Text(
            "This app needs location permission to show your position on the map.",
          ),
          actions: [
            TextButton(
              child: Text("Cancel"),
              onPressed: () => Navigator.pop(context),
            ),
            TextButton(
              child: Text("Try Again"),
              onPressed: () {
                Navigator.pop(context);
                _requestLocationPermission();
              },
            ),
          ],
        );
      },
    );
  }

  void _showPermissionPermanentlyDeniedDialog() {
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text("Location Permission Denied"),
          content: Text(
            "Location permission is permanently denied. Please enable it in app settings.",
          ),
          actions: [
            TextButton(
              child: Text("Cancel"),
              onPressed: () => Navigator.pop(context),
            ),
            TextButton(
              child: Text("Open Settings"),
              onPressed: () {
                Navigator.pop(context);
                openAppSettings();
              },
            ),
          ],
        );
      },
    );
  }

  void _showLocationServiceDisabledDialog() {
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text("Location Services Disabled"),
          content: Text(
            "Please enable location services in your device settings.",
          ),
          actions: [
            TextButton(
              child: Text("OK"),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        );
      },
    );
  }

  void _showErrorDialog(String title, String message) {
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              child: Text("OK"),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        );
      },
    );
  }

  @override
  void dispose() {
    _locationUpdateTimer?.cancel();
    _webSocketService?.dispose();
    super.dispose();
  }
}

// Helper class for latitude and longitude pairs
class CoordinatePair {
  final double latitude;
  final double longitude;

  CoordinatePair(this.latitude, this.longitude);
}

// Generic pair class for two values
class Pair<A, B> {
  final A first;
  final B second;

  Pair(this.first, this.second);
}