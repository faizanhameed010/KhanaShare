import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/money/pkr.dart';
import '../../../shared/widgets/status_pill.dart';
import '../domain/public_listing.dart';

/// Relative normalized (0..1) coordinates for pilot areas in Islamabad & Rawalpindi.
const Map<String, Offset> _areaCoords = {
  // Islamabad sectors (west -> east, north -> south)
  'f11': Offset(0.20, 0.28),
  'f10': Offset(0.42, 0.30),
  'g9': Offset(0.66, 0.50),
  'g13': Offset(0.22, 0.68),
  // Rawalpindi areas
  'saddar': Offset(0.40, 0.45),
  'satellite_town': Offset(0.70, 0.35),
};

class NearbyPlacesMap extends StatefulWidget {
  const NearbyPlacesMap({
    super.key,
    required this.cityId,
    required this.userAreaId,
    required this.listings,
  });

  final String cityId;
  final String userAreaId;
  final List<PublicListing> listings;

  @override
  State<NearbyPlacesMap> createState() => _NearbyPlacesMapState();
}

class _NearbyPlacesMapState extends State<NearbyPlacesMap> {
  String? _selectedListingId;

  Offset _pinOffset(PublicListing item, int indexInArea) {
    final base = _areaCoords[item.areaId] ?? const Offset(0.50, 0.50);
    // Slight deterministic fan-out when multiple places share the same sector
    final dx = (indexInArea % 2 == 0 ? -1 : 1) * (indexInArea * 0.045);
    final dy = ((indexInArea ~/ 2) % 2 == 0 ? 1 : -1) * (indexInArea * 0.035);
    return Offset(
      (base.dx + dx).clamp(0.10, 0.90),
      (base.dy + dy).clamp(0.14, 0.84),
    );
  }

  Color _pinColor(String type) {
    switch (type) {
      case 'PACKAGED':
        return const Color(0xFF1E6F9F);
      case 'PRODUCE':
        return const Color(0xFF2E7D32);
      default:
        return KsColors.green;
    }
  }

  IconData _pinIcon(String type) {
    switch (type) {
      case 'PACKAGED':
        return Icons.inventory_2;
      case 'PRODUCE':
        return Icons.eco;
      default:
        return Icons.restaurant;
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected =
        widget.listings
            .where((l) => l.listingId == _selectedListingId)
            .firstOrNull ??
        widget.listings.firstOrNull;

    final userCenter =
        _areaCoords[widget.userAreaId] ?? const Offset(0.42, 0.30);
    final areaCounts = <String, int>{};

    return Column(
      children: [
        Container(
          height: 260,
          margin: const EdgeInsets.symmetric(horizontal: KsSpacing.gutter),
          decoration: BoxDecoration(
            color: const Color(0xFFEAF0E8),
            borderRadius: BorderRadius.circular(KsSpacing.radius),
            border: Border.all(color: KsColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final h = constraints.maxHeight;

              return Stack(
                children: [
                  InteractiveViewer(
                    minScale: 1.0,
                    maxScale: 2.4,
                    child: SizedBox(
                      width: w,
                      height: h,
                      child: Stack(
                        children: [
                          CustomPaint(
                            size: Size(w, h),
                            painter: _SectorGridPainter(cityId: widget.cityId),
                          ),
                          // Sector labels
                          for (final entry in _areaCoords.entries)
                            if (_isAreaInCity(entry.key, widget.cityId))
                              Positioned(
                                left: entry.value.dx * w - 20,
                                top: entry.value.dy * h + 18,
                                child: Text(
                                  entry.key.toUpperCase().replaceAll('_', ' '),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: KsColors.ink.withValues(alpha: 0.45),
                                  ),
                                ),
                              ),
                          // User current area indicator
                          Positioned(
                            left: userCenter.dx * w - 10,
                            top: userCenter.dy * h - 10,
                            child: Tooltip(
                              message:
                                  'Your area (${widget.userAreaId.toUpperCase()})',
                              child: Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: Colors.blue.withValues(alpha: 0.22),
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: Colors.blue.shade700,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Nearby place pins
                          for (final item in widget.listings)
                            Builder(
                              builder: (context) {
                                final count = areaCounts[item.areaId] ?? 0;
                                areaCounts[item.areaId] = count + 1;
                                final pos = _pinOffset(item, count);
                                final isSel =
                                    selected?.listingId == item.listingId;
                                final color = _pinColor(item.type);

                                return Positioned(
                                  left: (pos.dx * w - 42).clamp(6.0, w - 92),
                                  top: (pos.dy * h - 18).clamp(6.0, h - 40),
                                  child: GestureDetector(
                                    key: Key('map_pin_${item.listingId}'),
                                    onTap: () => setState(
                                      () => _selectedListingId = item.listingId,
                                    ),
                                    child: AnimatedScale(
                                      scale: isSel ? 1.08 : 1.0,
                                      duration: const Duration(
                                        milliseconds: 150,
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isSel ? KsColors.ink : color,
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                          border: Border.all(
                                            color: Colors.white,
                                            width: isSel ? 2.5 : 1.5,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(
                                                alpha: 0.18,
                                              ),
                                              blurRadius: 6,
                                              offset: const Offset(0, 2),
                                            ),
                                          ],
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              _pinIcon(item.type),
                                              size: 13,
                                              color: Colors.white,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              formatPaisaAsRs(
                                                item.priceSalePaisa,
                                              ),
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    top: 10,
                    left: 10,
                    child: StatusPill(
                      label:
                          '${widget.cityId.toUpperCase()} · ${widget.listings.length} nearby',
                      color: KsColors.ink,
                      backgroundColor: Colors.white.withValues(alpha: 0.92),
                      icon: Icons.near_me,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (selected != null) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KsSpacing.gutter),
            child: Card(
              child: InkWell(
                borderRadius: BorderRadius.circular(KsSpacing.radius),
                onTap: () => context.push(
                  '/listing/${selected.listingId}',
                  extra: selected,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      if (selected.orgLogoRef != null &&
                          selected.orgLogoRef!.startsWith('assets/'))
                        CircleAvatar(
                          radius: 20,
                          backgroundImage: AssetImage(selected.orgLogoRef!),
                        )
                      else
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: KsColors.greenLight,
                          child: Icon(
                            _pinIcon(selected.type),
                            color: KsColors.green,
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              selected.title,
                              style: Theme.of(context).textTheme.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${selected.orgName} · ${selected.areaId.toUpperCase()} · ${selected.availableQty} left',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            formatPaisaAsRs(selected.priceSalePaisa),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: KsColors.green,
                            ),
                          ),
                          const Text(
                            'View Deal →',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: KsColors.green,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  bool _isAreaInCity(String areaId, String cityId) {
    if (cityId == 'rawalpindi') {
      return areaId == 'saddar' || areaId == 'satellite_town';
    }
    return areaId == 'f10' ||
        areaId == 'f11' ||
        areaId == 'g9' ||
        areaId == 'g13';
  }
}

class _SectorGridPainter extends CustomPainter {
  const _SectorGridPainter({required this.cityId});
  final String cityId;

  @override
  void paint(Canvas canvas, Size size) {
    final roadPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.75)
      ..strokeWidth = 3;
    final avenuePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..strokeWidth = 6;
    final greenBeltPaint = Paint()..color = const Color(0xFFD5E5D2);

    // Subtle park/green belt strip
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.06, size.width, 16),
      greenBeltPaint,
    );

    // Sector grid roads
    for (final frac in [0.25, 0.50, 0.75]) {
      canvas.drawLine(
        Offset(size.width * frac, 0),
        Offset(size.width * frac, size.height),
        roadPaint,
      );
      canvas.drawLine(
        Offset(0, size.height * frac),
        Offset(size.width, size.height * frac),
        roadPaint,
      );
    }

    // Main avenue
    canvas.drawLine(
      Offset(0, size.height * 0.42),
      Offset(size.width, size.height * 0.42),
      avenuePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _SectorGridPainter oldDelegate) =>
      oldDelegate.cityId != cityId;
}
