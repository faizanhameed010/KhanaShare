import 'package:cloud_firestore/cloud_firestore.dart';

class PublicListing {
  const PublicListing({
    required this.listingId,
    required this.orgId,
    required this.orgName,
    required this.type,
    required this.title,
    required this.description,
    required this.unitLabel,
    required this.availableQty,
    required this.priceOriginalPaisa,
    required this.priceSalePaisa,
    required this.pickupStartAt,
    required this.pickupEndAt,
    required this.effectiveCutoffAt,
    required this.allergenStatus,
    required this.allergenList,
    required this.storageType,
    required this.storageDeclaration,
    required this.cityId,
    required this.areaId,
    required this.status,
    required this.version,
    this.photoRefs = const [],
    this.orgLogoRef,
    this.lat,
    this.lng,
    this.packWeightGrams,
    this.markedDateType,
    this.markedDateRaw,
    this.produceCondition,
  });

  final String listingId;
  final String orgId;
  final String orgName;
  final String type;
  final String title;
  final String description;
  final String unitLabel;
  final int? packWeightGrams;
  final int availableQty;
  final int priceOriginalPaisa;
  final int priceSalePaisa;
  final DateTime pickupStartAt;
  final DateTime pickupEndAt;
  final DateTime effectiveCutoffAt;
  final String allergenStatus;
  final List<String> allergenList;
  final String storageType;
  final String storageDeclaration;
  final String? markedDateType;
  final String? markedDateRaw;
  final String? produceCondition;
  final String cityId;
  final String areaId;
  final String status;
  final int version;
  final List<String> photoRefs;
  final String? orgLogoRef;
  final double? lat;
  final double? lng;

  factory PublicListing.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    return PublicListing(
      listingId: d['listingId'] as String? ?? doc.id,
      orgId: d['orgId'] as String? ?? '',
      orgName: d['orgName'] as String? ?? 'Verified Partner',
      type: d['type'] as String? ?? 'PREPARED',
      title: d['title'] as String? ?? '',
      description: d['description'] as String? ?? '',
      unitLabel: d['unitLabel'] as String? ?? 'unit',
      packWeightGrams: (d['packWeightGrams'] as num?)?.toInt(),
      availableQty: (d['availableQty'] as num?)?.toInt() ?? 0,
      priceOriginalPaisa: (d['priceOriginalPaisa'] as num?)?.toInt() ?? 0,
      priceSalePaisa: (d['priceSalePaisa'] as num?)?.toInt() ?? 0,
      pickupStartAt: (d['pickupStartAt'] as Timestamp).toDate(),
      pickupEndAt: (d['pickupEndAt'] as Timestamp).toDate(),
      effectiveCutoffAt: (d['effectiveCutoffAt'] as Timestamp).toDate(),
      allergenStatus: d['allergenStatus'] as String? ?? 'UNKNOWN',
      allergenList: List<String>.from(d['allergenList'] as List? ?? const []),
      storageType: d['storageType'] as String? ?? 'AMBIENT',
      storageDeclaration: d['storageDeclaration'] as String? ?? '',
      markedDateType: d['markedDateType'] as String?,
      markedDateRaw: d['markedDateRaw'] as String?,
      produceCondition: d['produceCondition'] as String?,
      cityId: d['cityId'] as String? ?? '',
      areaId: d['areaId'] as String? ?? '',
      status: d['status'] as String? ?? 'ACTIVE',
      version: (d['version'] as num?)?.toInt() ?? 1,
      photoRefs: List<String>.from(d['photoRefs'] as List? ?? const []),
      orgLogoRef: d['orgLogoRef'] as String?,
      lat: (d['lat'] as num?)?.toDouble(),
      lng: (d['lng'] as num?)?.toDouble(),
    );
  }
}
