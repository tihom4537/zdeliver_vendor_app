// lib/services/vendor_websocket_service.dart
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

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
        'http://10.0.2.2:8000', // Your server URL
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

    socket!.on('joined_tracking', (data) {
      print('✅ Vendor joined tracking: $data');
      isJoinedTracking = true;
      notifyListeners();
    });

    socket!.on('user_location_update', (data) {
      _handleUserLocationUpdate(data);
    });

    socket!.on('disconnect', (_) {
      isConnected = false;
      isJoinedTracking = false;
      notifyListeners();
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