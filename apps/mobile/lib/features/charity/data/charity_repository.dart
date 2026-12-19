import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/firebase_bootstrap.dart';

final charityRepositoryProvider = Provider<CharityRepository>((ref) {
  return FirebaseCharityRepository();
});

abstract class CharityRepository {
  Stream<List<Map<String, dynamic>>> watchOffers(String orgId);
  Stream<List<Map<String, dynamic>>> watchAllocations(String orgId);
  Future<void> acceptDonation({
    required String donationId,
    required String charityOrgId,
    required int qty,
    required DateTime eta,
    required int expectedVersion,
  });
  Future<void> confirmPickup(
    String allocationId,
    int actualCollectedQty,
    int version,
  );
  Future<void> recordDistribution({
    required String allocationId,
    required int distributedQty,
    required int discardedQty,
    required String coarseArea,
    String? reason,
    required int version,
  });
}

class FirebaseCharityRepository implements CharityRepository {
  FirebaseCharityRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  }) : _db = firestore ?? appFirestore,
       _functions = functions ?? appFunctions;

  final FirebaseFirestore _db;
  final FirebaseFunctions _functions;
  static const _uuid = Uuid();

  @override
  Stream<List<Map<String, dynamic>>> watchOffers(String orgId) {
    return _db
        .collection('charityOffers')
        .doc(orgId)
        .collection('items')
        .where('effectiveCutoffAt', isGreaterThan: Timestamp.now())
        .orderBy('effectiveCutoffAt')
        .limit(20)
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => {'id': d.id, ...d.data()}).toList(),
        );
  }

  @override
  Stream<List<Map<String, dynamic>>> watchAllocations(String orgId) {
    return _db
        .collection('allocations')
        .where('charityOrgId', isEqualTo: orgId)
        .orderBy('scheduledAt')
        .limit(20)
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => {'id': d.id, ...d.data()}).toList(),
        );
  }

  @override
  Future<void> acceptDonation({
    required String donationId,
    required String charityOrgId,
    required int qty,
    required DateTime eta,
    required int expectedVersion,
  }) async {
    await _functions.httpsCallable('acceptDonation').call<Map<String, dynamic>>(
      {
        'requestId': _uuid.v4(),
        'donationId': donationId,
        'charityOrgId': charityOrgId,
        'qty': qty,
        'eta': eta.toUtc().toIso8601String(),
        'expectedVersion': expectedVersion,
      },
    );
  }

  @override
  Future<void> confirmPickup(
    String allocationId,
    int actualCollectedQty,
    int version,
  ) async {
    await _functions
        .httpsCallable('confirmCharityPickup')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'allocationId': allocationId,
          'actualCollectedQty': actualCollectedQty,
          'expectedVersion': version,
        });
  }

  @override
  Future<void> recordDistribution({
    required String allocationId,
    required int distributedQty,
    required int discardedQty,
    required String coarseArea,
    String? reason,
    required int version,
  }) async {
    await _functions
        .httpsCallable('recordDistribution')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'allocationId': allocationId,
          'distributedQty': distributedQty,
          'discardedQty': discardedQty,
          'coarseArea': coarseArea,
          if (reason != null && reason.isNotEmpty) 'reason': reason,
          'expectedVersion': version,
        });
  }
}
