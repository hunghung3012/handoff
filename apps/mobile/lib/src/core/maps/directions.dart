import 'package:url_launcher/url_launcher.dart';

import 'geo_point.dart';

/// Link chỉ đường Google Maps (Maps URLs, không cần API key): mở app Google Maps hoặc trình duyệt.
Uri googleMapsDirectionsUri(GeoPoint to) =>
    Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': '${to.lat},${to.lng}'});

Future<bool> openDirections(GeoPoint to) => launchUrl(googleMapsDirectionsUri(to), mode: LaunchMode.externalApplication);
