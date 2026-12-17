import 'package:cloud_firestore/cloud_firestore.dart';

class OrderModel {
  const OrderModel({
    required this.id,
    required this.buyerUid,
    required this.orgId,
    required this.listingId,
    required this.qty,
    required this.status,
    required this.unitPricePaisa,
    required this.referencePricePaisa,
    required this.totalPaisa,
    required this.paymentStatus,
    required this.title,
    required this.unitLabel,
    required this.orgName,
    required this.pickupStartAt,
    required this.pickupEndAt,
    required this.effectiveCutoffAt,
    required this.cancelCutoffAt,
    required this.version,
    this.statusReason,
  });

  final String id;
  final String buyerUid;
  final String orgId;
  final String listingId;
  final int qty;
  final String status;
  final int unitPricePaisa;
  final int referencePricePaisa;
  final int totalPaisa;
  final String paymentStatus;
  final String title;
  final String unitLabel;
  final String orgName;
  final DateTime pickupStartAt;
  final DateTime pickupEndAt;
  final DateTime effectiveCutoffAt;
  final DateTime cancelCutoffAt;
  final int version;
  final String? statusReason;

  bool get isActive => status == 'RESERVED' || status == 'READY';
  bool get isCompleted => status == 'COLLECTED';
  bool get isCanceled =>
      status.startsWith('CANCELED') ||
      status == 'NO_SHOW' ||
      status == 'EXPIRED';

  factory OrderModel.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    final snap = Map<String, dynamic>.from(
      d['itemSnapshot'] as Map? ?? const {},
    );
    return OrderModel(
      id: doc.id,
      buyerUid: d['buyerUid'] as String? ?? '',
      orgId: d['orgId'] as String? ?? '',
      listingId: d['listingId'] as String? ?? '',
      qty: (d['qty'] as num?)?.toInt() ?? 1,
      status: d['status'] as String? ?? 'RESERVED',
      unitPricePaisa: (d['unitPricePaisa'] as num?)?.toInt() ?? 0,
      referencePricePaisa: (d['referencePricePaisa'] as num?)?.toInt() ?? 0,
      totalPaisa: (d['totalPaisa'] as num?)?.toInt() ?? 0,
      paymentStatus: d['paymentStatus'] as String? ?? 'UNPAID',
      title: snap['title'] as String? ?? 'Order',
      unitLabel: snap['unitLabel'] as String? ?? 'unit',
      orgName: snap['orgName'] as String? ?? 'Seller',
      pickupStartAt: (d['pickupStartAt'] as Timestamp).toDate(),
      pickupEndAt: (d['pickupEndAt'] as Timestamp).toDate(),
      effectiveCutoffAt: (d['effectiveCutoffAt'] as Timestamp).toDate(),
      cancelCutoffAt: (d['cancelCutoffAt'] as Timestamp).toDate(),
      version: (d['version'] as num?)?.toInt() ?? 1,
      statusReason: d['statusReason'] as String?,
    );
  }
}
