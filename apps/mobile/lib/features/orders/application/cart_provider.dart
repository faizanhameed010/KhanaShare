import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:uuid/uuid.dart';

import '../../catalog/domain/public_listing.dart';

class CartItem {
  CartItem({required this.listing, required this.qty});

  // Keep the same receipt key across retries until the line is edited.
  final String requestId = const Uuid().v4();
  final PublicListing listing;
  final int qty;

  int get lineTotalPaisa => listing.priceSalePaisa * qty;

  CartItem copyWith({PublicListing? listing, int? qty}) =>
      CartItem(listing: listing ?? this.listing, qty: qty ?? this.qty);
}

class CartNotifier extends Notifier<List<CartItem>> {
  @override
  List<CartItem> build() => const [];

  static const int maxPerListing = 5;

  /// Adds [qty] of [listing] to the cart, clamped to available stock and [maxPerListing].
  void addItem(PublicListing listing, int qty) {
    final cap = listing.availableQty < maxPerListing
        ? listing.availableQty
        : maxPerListing;
    if (cap <= 0 || qty <= 0) return;

    final idx = state.indexWhere(
      (i) => i.listing.listingId == listing.listingId,
    );
    if (idx == -1) {
      final clamped = qty > cap ? cap : qty;
      state = [...state, CartItem(listing: listing, qty: clamped)];
    } else {
      final existing = state[idx];
      final nextQty = (existing.qty + qty) > cap ? cap : (existing.qty + qty);
      state = [
        for (int i = 0; i < state.length; i++)
          if (i == idx)
            existing.copyWith(listing: listing, qty: nextQty)
          else
            state[i],
      ];
    }
  }

  void setQty(String listingId, int qty) {
    if (qty <= 0) {
      removeItem(listingId);
      return;
    }
    state = [
      for (final item in state)
        if (item.listing.listingId == listingId)
          item.copyWith(
            qty:
                qty >
                    (item.listing.availableQty < maxPerListing
                        ? item.listing.availableQty
                        : maxPerListing)
                ? (item.listing.availableQty < maxPerListing
                      ? item.listing.availableQty
                      : maxPerListing)
                : qty,
          )
        else
          item,
    ];
  }

  void markReserved(CartItem item) {
    if (ref.mounted && state.contains(item)) removeItem(item.listing.listingId);
  }

  void removeItem(String listingId) {
    state = state.where((i) => i.listing.listingId != listingId).toList();
  }

  void clear() => state = const [];

  int get totalCount => state.fold(0, (sum, i) => sum + i.qty);

  int get totalPaisa => state.fold(0, (sum, i) => sum + i.lineTotalPaisa);
}

final cartProvider = NotifierProvider<CartNotifier, List<CartItem>>(
  CartNotifier.new,
);
