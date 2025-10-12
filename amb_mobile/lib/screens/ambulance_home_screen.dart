import 'dart:async';
import 'package:amb_mobile/screens/settings_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

class AmbulanceHomeScreen extends StatefulWidget {
  const AmbulanceHomeScreen({super.key});

  @override
  State<AmbulanceHomeScreen> createState() => _AmbulanceHomeScreenState();
}

class _AmbulanceHomeScreenState extends State<AmbulanceHomeScreen> {
  final Completer<GoogleMapController> _controller = Completer();
  final TextEditingController _searchController = TextEditingController();

  static const LatLng _defaultLocation = LatLng(37.7749, -122.4194);
  LatLng _currentLocation = _defaultLocation;

  final Set<Marker> _markers = {};
  final Set<Polyline> _polylines = {};
  String? _encodedPolyline;
  LatLng? _destinationLatLng;
  String? _activeRideId;
  StreamSubscription<Position>? _locationSubscription;
  BitmapDescriptor _ambulanceIcon = BitmapDescriptor.defaultMarker;
  FlutterTts _flutterTts = FlutterTts();
  List<Map<String, dynamic>> _routeSteps = [];
  String _currentInstruction = '';
  int _currentStepIndex = 0;
  IconData _currentManeuverIcon = Icons.navigation;
  String _distanceToNextStep = '';

    @override
  void initState() {
    super.initState();
    _setCustomMarkerIcon();
    _getCurrentLocation();
    _flutterTts.setLanguage("en-US");
  }

  void _setCustomMarkerIcon() async {
    _ambulanceIcon = await BitmapDescriptor.fromAssetImage(
        const ImageConfiguration(size: Size(50, 50)), 'assets/ambulance_dot.png');
  }

  Future<void> _getCurrentLocation() async {
    LocationPermission permission;
    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        // Permissions are denied, handle appropriately.
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      // Permissions are denied forever, handle appropriately.
      return;
    }

    try {
      Position position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high);
            _moveCamera(position);
      setState(() {
        _currentLocation = LatLng(position.latitude, position.longitude);
        _markers.add(Marker(
          markerId: const MarkerId('current'),
          position: _currentLocation,
          icon: _ambulanceIcon,
          infoWindow: const InfoWindow(title: 'Ambulance Location'),
        ));
      });
    } catch (e) {
      // Handle location errors
    }
  }

    Future<void> _moveCamera(Position position) async {
    final GoogleMapController controller = await _controller.future;
    controller.animateCamera(CameraUpdate.newCameraPosition(
      CameraPosition(
        target: LatLng(position.latitude, position.longitude),
        zoom: 17.0, // Zoom in for navigation
        tilt: 0.0,   // Set to 0 for a 2D map view
        bearing: position.heading, // Rotate camera to match direction
      ),
    ));
  }

  Future<void> _getDirections(String destination) async {
    // TODO: Replace with your actual Google Directions API key
    const String apiKey = 'AIzaSyCp5erhOfUo6KgUopzS7CzKQGJT3XR8BAE';
    final String url = 
        'https://maps.googleapis.com/maps/api/directions/json?origin=${_currentLocation.latitude},${_currentLocation.longitude}&destination=$destination&key=$apiKey';

    final response = await http.get(Uri.parse(url));

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      if (data['routes'].isNotEmpty) {
        final route = data['routes'][0]['legs'][0];
        _routeSteps = List<Map<String, dynamic>>.from(route['steps']);

        final String encodedPolyline = data['routes'][0]['overview_polyline']['points'];
        final points = PolylinePoints().decodePolyline(encodedPolyline);
        
        if (points.isNotEmpty) {
          final polyline = Polyline(
            polylineId: const PolylineId('route'),
            points: points.map((point) => LatLng(point.latitude, point.longitude)).toList(),
            color: Colors.red,
            width: 5,
          );

          final endLocation = data['routes'][0]['legs'][0]['end_location'];
          _destinationLatLng = LatLng(endLocation['lat'], endLocation['lng']);
          _encodedPolyline = encodedPolyline;
          _currentStepIndex = 0;

          setState(() {
            _updateInstruction();
            _polylines.clear();
            _polylines.add(polyline);
            _markers.clear();
            _markers.add(Marker(
              markerId: const MarkerId('start'), 
              position: _currentLocation,
              icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
              infoWindow: const InfoWindow(title: 'Ambulance Location'),
            ));
            _markers.add(Marker(markerId: const MarkerId('end'), position: _destinationLatLng!));
          });
        }
      }
    }
  }

  Future<void> _publishRide() async {
    if (_encodedPolyline == null || _destinationLatLng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a destination first.')),
      );
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final rideRef = await FirebaseFirestore.instance.collection('rides').add({
      'driverId': user.uid,
      'startLocation': GeoPoint(_currentLocation.latitude, _currentLocation.longitude),
      'endLocation': GeoPoint(_destinationLatLng!.latitude, _destinationLatLng!.longitude),
      'polyline': _encodedPolyline,
      'timestamp': FieldValue.serverTimestamp(),
      'status': 'ongoing',
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ride published successfully!')),
      );
      _startRide(rideRef.id);
    }
  }

      void _startRide(String rideId) {
    setState(() {
      _activeRideId = rideId;
    });

    _locationSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10, // Update every 10 meters
      ),
    ).listen((Position position) {
      _currentLocation = LatLng(position.latitude, position.longitude);

      if (_activeRideId != null) {
        FirebaseFirestore.instance.collection('rides').doc(_activeRideId).update({
          'currentLocation': GeoPoint(position.latitude, position.longitude),
        });

        // Navigation logic
        if (_routeSteps.isNotEmpty && _currentStepIndex < _routeSteps.length) {
          final nextStepIndex = _currentStepIndex < _routeSteps.length - 1 ? _currentStepIndex + 1 : _currentStepIndex;
          final nextStep = _routeSteps[nextStepIndex];
          final nextStepLocation = nextStep['start_location'];
          final distance = Geolocator.distanceBetween(
            _currentLocation.latitude,
            _currentLocation.longitude,
            nextStepLocation['lat'],
            nextStepLocation['lng'],
          );

          setState(() {
            _distanceToNextStep = distance > 1000
                ? '${(distance / 1000).toStringAsFixed(1)} km'
                : '${distance.round()} m';
          });

          if (distance < 20) { // 20 meters threshold
            setState(() {
              _currentStepIndex++;
              _updateInstruction();
            });
          }
        }
      }

      setState(() {
        _markers.removeWhere((m) => m.markerId.value == 'current');
        _markers.add(Marker(
          markerId: const MarkerId('current'),
          position: _currentLocation,
          icon: _ambulanceIcon,
          infoWindow: const InfoWindow(title: 'Ambilance Location'),
          rotation: position.heading,
          anchor: const Offset(0.5, 0.5),
          flat: true,
        ));
      });

      _moveCamera(position);
    });
  }

  Future<void> _stopRide() async {
    await _locationSubscription?.cancel();
    if (_activeRideId != null) {
      await FirebaseFirestore.instance
          .collection('rides')
          .doc(_activeRideId)
          .update({'status': 'finished'});
    }
    setState(() {
      _activeRideId = null;
      _polylines.clear();
      _markers.removeWhere((m) => m.markerId.value != 'current');
      _routeSteps.clear();
      _currentInstruction = '';
      _currentStepIndex = 0;
      _distanceToNextStep = '';
      _currentManeuverIcon = Icons.navigation;
    });
  }

  void _updateInstruction() {
    if (_routeSteps.isNotEmpty && _currentStepIndex < _routeSteps.length) {
      final step = _routeSteps[_currentStepIndex];
      final instruction = (step['html_instructions'] as String).replaceAll(RegExp(r'<[^>]*>'), '');
      final maneuver = step['maneuver'] as String? ?? 'straight';

      setState(() {
        _currentInstruction = instruction;
        _currentManeuverIcon = _getManeuverIcon(maneuver);
      });

      final distanceText = _distanceToNextStep.isNotEmpty ? 'In $_distanceToNextStep, ' : '';
      _flutterTts.speak('$distanceText$instruction');
    }
  }

  IconData _getManeuverIcon(String maneuver) {
    switch (maneuver) {
      case 'turn-left':
        return Icons.turn_left;
      case 'turn-right':
        return Icons.turn_right;
      case 'turn-sharp-left':
        return Icons.turn_sharp_left;
      case 'turn-sharp-right':
        return Icons.turn_sharp_right;
      case 'uturn-left':
        return Icons.u_turn_left;
      case 'uturn-right':
        return Icons.u_turn_right;
      case 'turn-slight-left':
        return Icons.turn_slight_left;
      case 'turn-slight-right':
        return Icons.turn_slight_right;
      case 'merge':
        return Icons.merge_type;
      case 'roundabout-left':
        return Icons.roundabout_left;
      case 'roundabout-right':
        return Icons.roundabout_right;
      case 'fork-left':
        return Icons.fork_left;
      case 'fork-right':
        return Icons.fork_right;
      default:
        return Icons.straight;
    }
  }

    @override
  void dispose() {
    _locationSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AMBALERT'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const SettingsScreen()),
              );
            },
          ),
        ],
      ),
      body: Stack(children: [
        Column(children: [
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search Location...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
              onSubmitted: (value) {
                _getDirections(value);
              },
            ),
          ),
          Expanded(
            child: GoogleMap(
              initialCameraPosition: CameraPosition(
                target: _currentLocation,
                zoom: 12,
              ),
              onMapCreated: (GoogleMapController controller) {
                _controller.complete(controller);
              },
              markers: _markers,
              polylines: _polylines,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: ElevatedButton(
              onPressed: _activeRideId == null ? _publishRide : _stopRide,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 50), // Full width
              ),
              child: Text(_activeRideId == null ? 'PUBLISH' : 'FINISH RIDE'),
            ),
          ),
        ]),
        if (_activeRideId != null && _currentInstruction.isNotEmpty)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              color: Colors.black.withOpacity(0.7),
              padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 16.0),
              child: Row(
                children: [
                  Icon(_currentManeuverIcon, color: Colors.white, size: 40),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _currentInstruction,
                          style: const TextStyle(color: Colors.white, fontSize: 18.0),
                        ),
                        if (_distanceToNextStep.isNotEmpty)
                          Text(
                            _distanceToNextStep,
                            style: const TextStyle(color: Colors.white, fontSize: 16.0, fontWeight: FontWeight.bold),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ]),
    );
  }
}
