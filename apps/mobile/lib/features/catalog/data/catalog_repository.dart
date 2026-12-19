import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/firebase_bootstrap.dart';
import '../domain/public_listing.dart';

final catalogRepositoryProvider = Provider<CatalogRepository>((ref) {
  return FirebaseCatalogRepository();
});

abstract class CatalogRepository {
  Stream<List<PublicListing>> watchPublicListings({
    required String cityId,
    String? type,
    int limit = 20,
  });
  Future<PublicListing?> fetchPublicListing(String listingId);
  Stream<List<Map<String, dynamic>>> watchOrgListings(String orgId);
  Future<String> createAndPublishListing({
    required String orgId,
    required String type,
    required Map<String, dynamic> listingFields,
  });
  Future<void> pauseListing(String listingId, int version);
  Future<void> resumeListing(String listingId, int version);
}

class FirebaseCatalogRepository implements CatalogRepository {
  FirebaseCatalogRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  }) : _db = firestore ?? appFirestore,
       _functions = functions ?? appFunctions;

  final FirebaseFirestore _db;
  final FirebaseFunctions _functions;
  static const _uuid = Uuid();

  @override
  Stream<List<PublicListing>> watchPublicListings({
    required String cityId,
    String? type,
    int limit = 20,
  }) {
    Query<Map<String, dynamic>> q = _db
        .collection('publicListings')
        .where('cityId', isEqualTo: cityId);
    if (type != null) {
      q = q.where('type', isEqualTo: type);
    }
    return q
        .where('effectiveCutoffAt', isGreaterThan: Timestamp.now())
        .orderBy('effectiveCutoffAt')
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map(PublicListing.fromDoc).toList());
  }

  @override
  Future<PublicListing?> fetchPublicListing(String listingId) async {
    final snap = await _db.collection('publicListings').doc(listingId).get();
    if (!snap.exists) return null;
    return PublicListing.fromDoc(snap);
  }

  @override
  Stream<List<Map<String, dynamic>>> watchOrgListings(String orgId) {
    return _db
        .collection('listings')
        .where('orgId', isEqualTo: orgId)
        .orderBy('updatedAt', descending: true)
        .limit(20)
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => {'id': d.id, ...d.data()}).toList(),
        );
  }

  @override
  Future<String> createAndPublishListing({
    required String orgId,
    required String type,
    required Map<String, dynamic> listingFields,
  }) async {
    final created = await _functions
        .httpsCallable('createListing')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'orgId': orgId,
          'type': type,
          'listingFields': listingFields,
        });
    final listingId = created.data['listingId'] as String;
    final version = (created.data['version'] as num).toInt();

    await _functions.httpsCallable('publishListing').call<Map<String, dynamic>>(
      {
        'requestId': _uuid.v4(),
        'listingId': listingId,
        'expectedVersion': version,
      },
    );
    return listingId;
  }

  @override
  Future<void> pauseListing(String listingId, int version) async {
    await _functions.httpsCallable('pauseListing').call<Map<String, dynamic>>({
      'requestId': _uuid.v4(),
      'listingId': listingId,
      'expectedVersion': version,
    });
  }

  @override
  Future<void> resumeListing(String listingId, int version) async {
    await _functions.httpsCallable('resumeListing').call<Map<String, dynamic>>({
      'requestId': _uuid.v4(),
      'listingId': listingId,
      'expectedVersion': version,
    });
  }
}
