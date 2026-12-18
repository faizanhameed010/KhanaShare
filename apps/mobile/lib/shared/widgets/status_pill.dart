import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    required this.backgroundColor,
    this.icon,
  });

  final String label;
  final Color color;
  final Color backgroundColor;
  final IconData? icon;

  factory StatusPill.forStatus(String status) {
    if (status == 'ACTIVE' ||
        status == 'COLLECTED' ||
        status == 'APPROVED' ||
        status == 'OPEN' ||
        status == 'DISTRIBUTED') {
      return StatusPill(
        label: status,
        color: KsColors.green,
        backgroundColor: KsColors.greenLight,
      );
    }
    if (status == 'RESERVED' ||
        status == 'READY' ||
        status == 'SUBMITTED' ||
        status == 'UNDER_REVIEW' ||
        status == 'APPROVED_SCHEDULED' ||
        status == 'PARTIALLY_ALLOCATED') {
      return StatusPill(
        label: status,
        color: KsColors.amber,
        backgroundColor: KsColors.amberBg,
      );
    }
    return StatusPill(
      label: status,
      color: KsColors.danger,
      backgroundColor: KsColors.dangerBg,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
