import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

class ListingPhoto extends StatelessWidget {
  const ListingPhoto({
    super.key,
    required this.photoRefs,
    required this.type,
    this.height = 140,
  });

  final List<String> photoRefs;
  final String type;
  final double height;

  IconData _fallbackIcon() {
    switch (type) {
      case 'PACKAGED':
        return Icons.inventory_2_outlined;
      case 'PRODUCE':
        return Icons.eco_outlined;
      default:
        return Icons.fastfood_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final asset = photoRefs.where((r) => r.startsWith('assets/')).firstOrNull;
    return ClipRRect(
      borderRadius: BorderRadius.circular(KsSpacing.radius),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: asset != null
            ? Image.asset(
                asset,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _placeholder(),
              )
            : _placeholder(),
      ),
    );
  }

  Widget _placeholder() {
    return Container(
      color: KsColors.ivory,
      alignment: Alignment.center,
      child: Icon(_fallbackIcon(), size: 42, color: KsColors.green),
    );
  }
}
