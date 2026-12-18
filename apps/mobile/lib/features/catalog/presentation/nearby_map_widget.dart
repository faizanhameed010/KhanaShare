import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:material_ui/material_ui.dart';

import '../../../core/money/pkr.dart';
import '../../../shared/widgets/listing_photo.dart';
import '../domain/public_listing.dart';

/// Real OpenStreetMap-powered map of nearby surplus food places in Islamabad/Rawalpindi.
class NearbyPlacesMap extends StatefulWidget {
  const NearbyPlacesMap({
    super.key,
    required this.cityId,
    required this.listings,
    this.userAreaId,
    this.onOpenListing,
  });

  final String cityId;
  final List<PublicListing> listings;
  final String? userAreaId;
  final ValueChanged<PublicListing>? onOpenListing;

  @override
  State<NearbyPlacesMap> createState() => _NearbyPlacesMapState();
}

class _NearbyPlacesMapState extends State<NearbyPlacesMap> {
  final MapController _mapController = MapController();
  String? _selectedId;

  static const _islamabadCenter = LatLng(33.7025, 73.0380);
  static const _rawalpindiCenter = LatLng(33.5973, 73.0479);

  static const _areaLatLng = <String, LatLng>{
    'f6': LatLng(33.7294, 73.0752),
    'f7': LatLng(33.7215, 73.0561),
    'f8': LatLng(33.7113, 73.0389),
    'f10': LatLng(33.6941, 73.0124),
    'f11': LatLng(33.6848, 72.9898),
    'g9': LatLng(33.6884, 73.0332),
    'g13': LatLng(33.6662, 72.9635),
    'blue_area': LatLng(33.7077, 73.0598),
    'i8': LatLng(33.6683, 73.0748),
    'saddar': LatLng(33.5973, 73.0479),
    'satellite_town': LatLng(33.6352, 73.0706),
  };

  LatLng _centerForCity(String cityId) =>
      cityId == 'rawalpindi' ? _rawalpindiCenter : _islamabadCenter;

  LatLng _latLngForListing(PublicListing item, int index) {
    if (item.lat != null && item.lng != null) {
      return LatLng(item.lat!, item.lng!);
    }
    final base = _areaLatLng[item.areaId] ?? _centerForCity(widget.cityId);
    // Small deterministic offset if multiple fallback listings share an area.
    final delta = (index % 4) * 0.0014;
    return LatLng(base.latitude + delta, base.longitude + delta);
  }

  @override
  void didUpdateWidget(covariant NearbyPlacesMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cityId != widget.cityId) {
      _mapController.move(_centerForCity(widget.cityId), 12.6);
      _selectedId = null;
    }
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  Color _pinColor(String type, ColorScheme scheme) => switch (type) {
    'PREPARED' => scheme.primary,
    'PACKAGED' => const Color(0xFF0284C7),
    'PRODUCE' => const Color(0xFFEA580C),
    _ => scheme.secondary,
  };

  IconData _pinIcon(String type) => switch (type) {
    'PREPARED' => Icons.restaurant_rounded,
    'PACKAGED' => Icons.local_grocery_store_rounded,
    'PRODUCE' => Icons.eco_rounded,
    _ => Icons.storefront_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final listings = widget.listings;
    PublicListing? selected;
    if (listings.isNotEmpty) {
      selected = listings.firstWhere(
        (l) => l.listingId == _selectedId,
        orElse: () => listings.first,
      );
    }

    final initialCenter = _centerForCity(widget.cityId);
    final userAreaPoint =
        _areaLatLng[widget.userAreaId] ??
        (widget.cityId == 'rawalpindi'
            ? _rawalpindiCenter
            : const LatLng(33.6941, 73.0124)); // F-10 Markaz demo user location

    final markers = <Marker>[
      Marker(
        point: userAreaPoint,
        width: 28,
        height: 28,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF2563EB).withValues(alpha: 0.22),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: const Color(0xFF2563EB),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.5),
            ),
          ),
        ),
      ),
      for (var i = 0; i < listings.length; i++)
        _buildListingMarker(
          item: listings[i],
          point: _latLngForListing(listings[i], i),
          isSelected: selected?.listingId == listings[i].listingId,
          scheme: scheme,
        ),
    ];

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Container(
        height: 290,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: initialCenter,
                initialZoom: 12.6,
                minZoom: 11.0,
                maxZoom: 17.5,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'pk.khanashare.app',
                  maxZoom: 18,
                ),
                MarkerLayer(markers: markers),
              ],
            ),

            // Top-left city badge
            Positioned(
              top: 10,
              left: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: scheme.surface.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 6,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.near_me_rounded,
                      size: 14,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      widget.cityId == 'rawalpindi'
                          ? 'Rawalpindi • ${listings.length} nearby'
                          : 'Islamabad • ${listings.length} nearby',
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ),

            // Top-right OSM attribution & recenter button
            Positioned(
              top: 10,
              right: 10,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: 0.88),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '© OpenStreetMap',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Material(
                    color: scheme.surface.withValues(alpha: 0.94),
                    shape: const CircleBorder(),
                    elevation: 2,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _mapController.move(initialCenter, 12.6),
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: Icon(
                          Icons.my_location_rounded,
                          size: 16,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Bottom selected deal preview card
            if (selected != null)
              Positioned(
                left: 10,
                right: 10,
                bottom: 10,
                child: Material(
                  color: scheme.surface.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(16),
                  elevation: 3,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      final cb = widget.onOpenListing;
                      if (cb != null) {
                        cb(selected!);
                      } else {
                        context.push(
                          '/listing/${selected!.listingId}',
                          extra: selected,
                        );
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox(
                              width: 52,
                              height: 52,
                              child: ListingPhoto(
                                photoRefs: selected.photoRefs,
                                type: selected.type,
                                height: 52,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    if (selected.orgLogoRef != null) ...[
                                      CircleAvatar(
                                        radius: 8,
                                        backgroundImage: AssetImage(
                                          selected.orgLogoRef!,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                    ],
                                    Expanded(
                                      child: Text(
                                        selected.orgName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  selected.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                Text(
                                  '${selected.areaId.toUpperCase().replaceAll('_', ' ')} • ${selected.availableQty} left',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              formatPaisaAsRs(selected.priceSalePaisa),
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    color: scheme.onPrimary,
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Marker _buildListingMarker({
    required PublicListing item,
    required LatLng point,
    required bool isSelected,
    required ColorScheme scheme,
  }) {
    final color = _pinColor(item.type, scheme);
    return Marker(
      point: point,
      width: 140,
      height: 54,
      alignment: Alignment.topCenter,
      child: GestureDetector(
        key: Key('map_pin_${item.listingId}'),
        onTap: () {
          setState(() => _selectedId = item.listingId);
          _mapController.move(point, _mapController.camera.zoom);
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: isSelected ? scheme.onSurface : color,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.22),
                    blurRadius: 6,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_pinIcon(item.type), size: 13, color: Colors.white),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      formatPaisaAsRs(item.priceSalePaisa),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            CustomPaint(
              size: const Size(10, 6),
              painter: _PinPointerPainter(
                color: isSelected ? scheme.onSurface : color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PinPointerPainter extends CustomPainter {
  const _PinPointerPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _PinPointerPainter oldDelegate) =>
      oldDelegate.color != color;
}
