import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

/// The native store owns checkout and its localized price. No account ID,
/// cycle data, receipt storage, or app entitlement is involved in a tip.
const coffeeProductId = 'cara_coffee';

final coffeeStoreProvider = Provider<InAppPurchase?>((ref) =>
    Platform.isAndroid || Platform.isIOS ? InAppPurchase.instance : null);

final coffeePlayProvider = Provider<InAppPurchaseAndroidPlatformAddition?>(
  (ref) => Platform.isAndroid
      ? ref
          .watch(coffeeStoreProvider)
          ?.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>()
      : null,
);

/// Only request the catalog when a support surface is visible.
final coffeeProductProvider =
    FutureProvider.autoDispose<ProductDetails?>((ref) async {
  final store = ref.watch(coffeeStoreProvider);
  if (store == null || !await store.isAvailable()) return null;
  final catalog = await store.queryProductDetails({coffeeProductId});
  if (catalog.error != null) return null;
  return catalog.productDetails
      .where(
          (item) => item.id == coffeeProductId && item.price.trim().isNotEmpty)
      .firstOrNull;
});

enum CoffeeStatus { ready, pending, thanked, canceled, failed, unfinished }

final coffeePurchasesProvider =
    NotifierProvider<CoffeePurchases, CoffeeStatus>(CoffeePurchases.new);

/// One subscription for the whole app so leaving a tab during checkout
/// doesn't abandon an order. No purchase can begin from the recovery path.
class CoffeePurchases extends Notifier<CoffeeStatus> {
  final _finished = <String>{};
  Future<void> _queue = Future.value();
  PurchaseDetails? _unfinished;

  @override
  CoffeeStatus build() {
    final store = ref.watch(coffeeStoreProvider);
    if (store == null) return CoffeeStatus.ready;
    final play = ref.watch(coffeePlayProvider);
    final subscription = store.purchaseStream.listen(
      _enqueue,
      onError: (Object _) {
        if (state == CoffeeStatus.pending) state = CoffeeStatus.failed;
      },
    );
    ref.onDispose(subscription.cancel);

    // StoreKit redelivers unfinished orders on its stream. On Play, explicitly
    // query unconsumed orders, including those approved while Cara was closed.
    if (play != null) {
      Future<void> recover() async {
        try {
          final orders = await play.queryPastPurchases();
          if (ref.mounted && orders.error == null) {
            _enqueue(orders.pastPurchases);
          }
        } catch (_) {
          // Offline. Leave pending orders for the next resume.
        }
      }

      final listener = AppLifecycleListener(onResume: recover);
      ref.onDispose(listener.dispose);
      unawaited(recover());
    }
    return CoffeeStatus.ready;
  }

  Future<void> buy(ProductDetails product) async {
    final store = ref.read(coffeeStoreProvider);
    if (store == null ||
        product.id != coffeeProductId ||
        state == CoffeeStatus.pending ||
        state == CoffeeStatus.unfinished) {
      return;
    }
    state = CoffeeStatus.pending;
    try {
      final started = await store.buyConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
        // Play's automatic consumption list doesn't survive a restart.
        autoConsume: ref.read(coffeePlayProvider) == null,
      );
      if (started) return;
    } catch (_) {
      // Only the store's transaction stream can report success.
    }
    if (ref.mounted && state == CoffeeStatus.pending) {
      state = CoffeeStatus.failed;
    }
  }

  void retryCompletion() {
    final purchase = _unfinished;
    if (purchase == null || state != CoffeeStatus.unfinished) return;
    state = CoffeeStatus.pending;
    _enqueue([purchase]);
  }

  // Stream delivery and Play recovery can overlap. Process them in order.
  void _enqueue(List<PurchaseDetails> purchases) {
    for (final purchase in purchases) {
      _queue = _queue.then((_) => _handle(purchase));
    }
  }

  Future<void> _handle(PurchaseDetails purchase) async {
    if (!ref.mounted) return;
    final status = purchase.status;
    // Play may omit product IDs on canceled or failed billing dialogs.
    if (purchase.productID != coffeeProductId) {
      if (purchase.productID.isEmpty && state == CoffeeStatus.pending) {
        if (status == PurchaseStatus.canceled) state = CoffeeStatus.canceled;
        if (status == PurchaseStatus.error) state = CoffeeStatus.failed;
      }
      return;
    }
    final id = purchase.purchaseID;
    if (id != null && id.isNotEmpty && _finished.contains(id)) return;
    if (status == PurchaseStatus.pending) {
      state = CoffeeStatus.pending;
      return;
    }
    final paid =
        status == PurchaseStatus.purchased || status == PurchaseStatus.restored;
    final play = ref.read(coffeePlayProvider);
    try {
      if (play != null && paid) {
        // A successful Play consume also acknowledges the purchase.
        final result = await play.consumePurchase(purchase);
        if (result.responseCode != BillingResponse.ok) {
          throw StateError('Coffee consumption failed');
        }
      } else if (play == null && purchase.pendingCompletePurchase) {
        await ref.read(coffeeStoreProvider)!.completePurchase(purchase);
      }
    } catch (_) {
      if (ref.mounted) {
        _unfinished = purchase;
        state = CoffeeStatus.unfinished;
      }
      return;
    }
    if (!ref.mounted) return;
    if (paid && id != null && id.isNotEmpty) _finished.add(id);
    _unfinished = null;
    state = paid
        ? CoffeeStatus.thanked
        : status == PurchaseStatus.canceled
            ? CoffeeStatus.canceled
            : CoffeeStatus.failed;
  }
}
