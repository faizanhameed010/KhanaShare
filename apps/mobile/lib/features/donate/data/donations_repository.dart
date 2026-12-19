import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/firebase_bootstrap.dart';

final donationsRepositoryProvider = Provider<DonationsRepository>((ref) {
  return FirebaseDonationsRepository();
});

class PublicDonation {
  const PublicDonation({
    required this.donationId,
    required this.title,
    required this.foodType,
    required this.description,
    required this.cityId,
    required this.areaId,
    required this.designatedCollectionPoint,
    required this.availableQty,
    required this.maxPerClaim,
    required this.pickupStartAt,
    required this.pickupEndAt,
    required this.effectiveCutoffAt,
    required this.storageType,
    required this.allergenStatus,
    required this.allergenList,
    required this.version,
  });

  final String donationId;
  final String title;
  final String foodType;
  final String description;
  final String cityId;
  final String areaId;
  final String designatedCollectionPoint;
  final int availableQty;
  final int maxPerClaim;
  final DateTime pickupStartAt;
  final DateTime pickupEndAt;
  final DateTime effectiveCutoffAt;
  final String storageType;
  final String allergenStatus;
  final List<String> allergenList;
  final int version;

  factory PublicDonation.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    return PublicDonation(
      donationId: d['donationId'] as String? ?? doc.id,
      title: d['title'] as String? ?? '',
      foodType: d['foodType'] as String? ?? 'PREPARED',
      description: d['description'] as String? ?? '',
      cityId: d['cityId'] as String? ?? '',
      areaId: d['areaId'] as String? ?? '',
      designatedCollectionPoint:
          d['designatedCollectionPoint'] as String? ?? '',
      availableQty: (d['availableQty'] as num?)?.toInt() ?? 0,
      maxPerClaim: (d['maxPerClaim'] as num?)?.toInt() ?? 4,
      pickupStartAt: (d['pickupStartAt'] as Timestamp).toDate(),
      pickupEndAt: (d['pickupEndAt'] as Timestamp).toDate(),
      effectiveCutoffAt: (d['effectiveCutoffAt'] as Timestamp).toDate(),
      storageType: d['storageType'] as String? ?? 'AMBIENT',
      allergenStatus: d['allergenStatus'] as String? ?? 'UNKNOWN',
      allergenList: List<String>.from(d['allergenList'] as List? ?? const []),
      version: (d['version'] as num?)?.toInt() ?? 1,
    );
  }
}

abstract class DonationsRepository {
  Stream<List<PublicDonation>> watchPublicDonations(String cityId);
  Stream<List<Map<String, dynamic>>> watchMyDonations(String uid);
  Stream<List<Map<String, dynamic>>> watchMyClaims(String uid);
  Future<String> createAndSubmitDonation({
    required String mode,
    String? orgId,
    required Map<String, dynamic> eventFields,
    required Map<String, dynamic> donationFields,
    required List<String> evidenceIds,
  });
  Future<void> confirmAndOpen({
    required String donationId,
    required int actualPortions,
    required int expectedVersion,
  });
  Future<String> reserveDirectClaim({
    required String donationId,
    required int qty,
    required int expectedVersion,
  });
  Future<String> reserveCoordinatorBatch({
    required String donationId,
    required int qty,
    required int expectedVersion,
  });
}

class FirebaseDonationsRepository implements DonationsRepository {
  FirebaseDonationsRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  }) : _db = firestore ?? appFirestore,
       _functions = functions ?? appFunctions;

  final FirebaseFirestore _db;
  final FirebaseFunctions _functions;
  static const _uuid = Uuid();

  @override
  Stream<List<PublicDonation>> watchPublicDonations(String cityId) {
    return _db
        .collection('publicDonations')
        .where('cityId', isEqualTo: cityId)
        .where('effectiveCutoffAt', isGreaterThan: Timestamp.now())
        .orderBy('effectiveCutoffAt')
        .limit(20)
        .snapshots()
        .map((snap) => snap.docs.map(PublicDonation.fromDoc).toList());
  }

  @override
  Stream<List<Map<String, dynamic>>> watchMyDonations(String uid) {
    return _db
        .collection('donations')
        .where('donorUid', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(20)
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => {'id': d.id, ...d.data()}).toList(),
        );
  }

  @override
  Stream<List<Map<String, dynamic>>> watchMyClaims(String uid) {
    return _db
        .collection('directClaims')
        .where('claimantUid', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(20)
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => {'id': d.id, ...d.data()}).toList(),
        );
  }

  @override
  Future<String> createAndSubmitDonation({
    required String mode,
    String? orgId,
    required Map<String, dynamic> eventFields,
    required Map<String, dynamic> donationFields,
    required List<String> evidenceIds,
  }) async {
    final created = await _functions
        .httpsCallable('createDonation')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'mode': mode,
          'orgId': ?orgId,
          'eventFields': eventFields,
          'donationFields': donationFields,
        });
    final donationId = created.data['donationId'] as String;
    final version = (created.data['version'] as num).toInt();

    await _functions.httpsCallable('submitDonation').call<Map<String, dynamic>>(
      {
        'requestId': _uuid.v4(),
        'donationId': donationId,
        'evidenceIds': evidenceIds,
        'expectedVersion': version,
      },
    );
    return donationId;
  }

  @override
  Future<void> confirmAndOpen({
    required String donationId,
    required int actualPortions,
    required int expectedVersion,
  }) async {
    final conf = await _functions
        .httpsCallable('confirmActualFood')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'donationId': donationId,
          'actualPortions': actualPortions,
          'edibleSafeDeclaration': true,
          'packagingIntact': true,
          'expectedVersion': expectedVersion,
        });
    final nextVersion = (conf.data['version'] as num).toInt();
    await _functions.httpsCallable('openDonation').call<Map<String, dynamic>>({
      'requestId': _uuid.v4(),
      'donationId': donationId,
      'expectedVersion': nextVersion,
    });
  }

  @override
  Future<String> reserveDirectClaim({
    required String donationId,
    required int qty,
    required int expectedVersion,
  }) async {
    final res = await _functions
        .httpsCallable('reserveDirectClaim')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'donationId': donationId,
          'qty': qty,
          'expectedVersion': expectedVersion,
        });
    return res.data['claimId'] as String;
  }

  @override
  Future<String> reserveCoordinatorBatch({
    required String donationId,
    required int qty,
    required int expectedVersion,
  }) async {
    final res = await _functions
        .httpsCallable('reserveCoordinatorBatch')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'donationId': donationId,
          'qty': qty,
          'expectedVersion': expectedVersion,
        });
    return res.data['claimId'] as String;
  }
}
