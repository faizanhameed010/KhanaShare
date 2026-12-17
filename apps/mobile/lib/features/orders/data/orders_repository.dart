import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/firebase_bootstrap.dart';
import '../domain/order_model.dart';

final ordersRepositoryProvider = Provider<OrdersRepository>((ref) {
  return FirebaseOrdersRepository();
});

class PickupTokenBundle {
  const PickupTokenBundle({
    required this.token,
    required this.fallbackCode,
    required this.expiresAt,
  });

  final String token;
  final String fallbackCode;
  final DateTime expiresAt;
}

abstract class OrdersRepository {
  Stream<List<OrderModel>> watchBuyerOrders(String uid);
  Stream<List<OrderModel>> watchOrgOrders(String orgId);
  Future<String> reserveOrder({
    required String listingId,
    required int qty,
    required int expectedVersion,
    required int expectedPricePaisa,
  });
  Future<void> cancelOrder(String orderId, String reason, int version);
  Future<void> markReady(String orderId, int version);
  Future<PickupTokenBundle> issuePickupToken(String orderId);
  Future<void> confirmPickup({
    required String orderId,
    required String token,
    required bool cashConfirmed,
    required int expectedVersion,
  });
}

class FirebaseOrdersRepository implements OrdersRepository {
  FirebaseOrdersRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  }) : _db = firestore ?? FirebaseFirestore.instance,
       _functions =
           functions ?? FirebaseFunctions.instanceFor(region: functionsRegion);

  final FirebaseFirestore _db;
  final FirebaseFunctions _functions;
  static const _uuid = Uuid();

  @override
  Stream<List<OrderModel>> watchBuyerOrders(String uid) {
    return _db
        .collection('orders')
        .where('buyerUid', isEqualTo: uid)
        .orderBy('createdAt', descending: true)
        .limit(30)
        .snapshots()
        .map((snap) => snap.docs.map(OrderModel.fromDoc).toList());
  }

  @override
  Stream<List<OrderModel>> watchOrgOrders(String orgId) {
    return _db
        .collection('orders')
        .where('orgId', isEqualTo: orgId)
        .orderBy('createdAt', descending: true)
        .limit(30)
        .snapshots()
        .map((snap) => snap.docs.map(OrderModel.fromDoc).toList());
  }

  @override
  Future<String> reserveOrder({
    required String listingId,
    required int qty,
    required int expectedVersion,
    required int expectedPricePaisa,
  }) async {
    final res = await _functions
        .httpsCallable('reserveOrder')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'listingId': listingId,
          'qty': qty,
          'expectedVersion': expectedVersion,
          'expectedPricePaisa': expectedPricePaisa,
        });
    return res.data['orderId'] as String;
  }

  @override
  Future<void> cancelOrder(String orderId, String reason, int version) async {
    await _functions.httpsCallable('cancelOrder').call<Map<String, dynamic>>({
      'requestId': _uuid.v4(),
      'orderId': orderId,
      'reason': reason,
      'expectedVersion': version,
    });
  }

  @override
  Future<void> markReady(String orderId, int version) async {
    await _functions.httpsCallable('markReady').call<Map<String, dynamic>>({
      'requestId': _uuid.v4(),
      'orderId': orderId,
      'expectedVersion': version,
    });
  }

  @override
  Future<PickupTokenBundle> issuePickupToken(String orderId) async {
    final res = await _functions
        .httpsCallable('issuePickupToken')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'resourceType': 'ORDER',
          'resourceId': orderId,
        });
    return PickupTokenBundle(
      token: res.data['token'] as String,
      fallbackCode: res.data['fallbackCode'] as String,
      expiresAt: DateTime.parse(res.data['expiresAt'] as String),
    );
  }

  @override
  Future<void> confirmPickup({
    required String orderId,
    required String token,
    required bool cashConfirmed,
    required int expectedVersion,
  }) async {
    await _functions.httpsCallable('confirmPickup').call<Map<String, dynamic>>({
      'requestId': _uuid.v4(),
      'resourceType': 'ORDER',
      'resourceId': orderId,
      'token': token,
      'cashConfirmed': cashConfirmed,
      'expectedVersion': expectedVersion,
    });
  }
}
