import 'package:flutter/material.dart';

import '../../core/maps/maps.dart';

/// G4 [3]: lịch sử và tin thanh toán chỉ tải bản đồ khi người xem bấm địa chỉ.
class CashLocationLink extends StatelessWidget {
  const CashLocationLink({super.key, required this.place});

  final Place place;

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(alignment: Alignment.centerLeft, padding: EdgeInsets.zero),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Địa điểm nhận tiền'),
        content: SizedBox(
          width: 480,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 240,
                child: AppMap(center: place.point, markers: [MapMarker(place.point)], interactive: false),
              ),
              const SizedBox(height: 12),
              Text(place.addressText),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Đóng'))],
      ),
    ),
    child: Text('📍 ${place.addressText}'),
  );
}
