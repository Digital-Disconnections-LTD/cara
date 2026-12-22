import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sola/data/database/daos/settings_dao.dart';
import 'package:sola/features/settings/widgets/coffee_support.dart';
import 'package:sola/providers/coffee_providers.dart';
import 'package:sola/providers/database_provider.dart';

class _Store extends Mock implements InAppPurchase {}

class _Play extends Mock implements InAppPurchaseAndroidPlatformAddition {}

class _Settings extends Mock implements SettingsDao {}

class _Order extends Mock implements GooglePlayPurchaseDetails {}

void main() {
  final product = ProductDetails(
    id: coffeeProductId,
    title: 'Coffee',
    description: 'Tip',
    price: '2,99 €',
    rawPrice: 2.99,
    currencyCode: 'EUR',
  );
  final receipt = PurchaseVerificationData(
    localVerificationData: '',
    serverVerificationData: '',
    source: 'mock',
  );
  PurchaseDetails update(PurchaseStatus status,
          {String sku = coffeeProductId}) =>
      PurchaseDetails(
          productID: sku,
          purchaseID: 'mock-id',
          status: status,
          transactionDate: null,
          verificationData: receipt)
        ..pendingCompletePurchase = true;

  late _Store store;
  late _Settings settings;
  late StreamController<List<PurchaseDetails>> transactions;
  setUpAll(() {
    registerFallbackValue(PurchaseParam(productDetails: product));
    registerFallbackValue(update(PurchaseStatus.pending));
  });
  setUp(() {
    store = _Store();
    settings = _Settings();
    transactions = StreamController.broadcast();
    addTearDown(transactions.close);
    when(() => store.purchaseStream).thenAnswer((_) => transactions.stream);
    when(() => store.isAvailable()).thenAnswer((_) async => true);
    when(() => store.queryProductDetails({coffeeProductId})).thenAnswer(
        (_) async =>
            ProductDetailsResponse(productDetails: [product], notFoundIDs: []));
    when(() => settings.watchSetting('show_coffee_reminder'))
        .thenAnswer((_) => Stream.value(null));
  });

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
        overrides: [
          coffeeStoreProvider.overrideWithValue(store),
          coffeePlayProvider.overrideWithValue(null),
          settingsDaoProvider.overrideWithValue(settings),
        ],
        child: const MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child: Column(children: [
          CoffeeSupport(),
          CoffeeSupport.reminder(),
        ]))))));
    await tester.pumpAndSettle();
  }

  testWidgets('missing product leaves only the Settings explanation',
      (tester) async {
    when(() => store.queryProductDetails({coffeeProductId})).thenAnswer(
        (_) async => ProductDetailsResponse(
            productDetails: [], notFoundIDs: [coffeeProductId]));
    await show(tester);
    expect(find.text('Support Cara'), findsOneWidget);
    expect(find.textContaining('unavailable in this store'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(SwitchListTile), findsNothing);
    verifyNever(() => settings.watchSetting(any()));
    verifyNever(
        () => store.buyConsumable(purchaseParam: any(named: 'purchaseParam')));
  });

  testWidgets(
      'dismiss persists locally and the Settings switch brings the reminder back',
      (tester) async {
    final changes = StreamController<String?>();
    addTearDown(changes.close);
    when(() => settings.watchSetting('show_coffee_reminder'))
        .thenAnswer((_) => changes.stream);
    when(() => settings.setSetting('show_coffee_reminder', any()))
        .thenAnswer((call) async {
      changes.add(call.positionalArguments.last as String);
    });
    changes.add(null);
    await show(tester);
    expect(find.text('Buy us a coffee · 2,99 €'), findsNWidgets(2));
    await tester.tap(find.text('Hide this reminder'));
    await tester.pumpAndSettle();
    verify(() => settings.setSetting('show_coffee_reminder', '0')).called(1);
    expect(find.text('Support Cara'), findsOneWidget);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    verify(() => settings.setSetting('show_coffee_reminder', '1')).called(1);
    expect(find.text('Support Cara'), findsNWidgets(2));
    verifyNever(
        () => store.buyConsumable(purchaseParam: any(named: 'purchaseParam')));
  });

  testWidgets(
      'checkout waits for the store, ignores other products and cannot double-submit',
      (tester) async {
    when(() => store.buyConsumable(purchaseParam: any(named: 'purchaseParam')))
        .thenAnswer((_) async => true);
    when(() => store.completePurchase(any())).thenAnswer((_) async {});
    await show(tester);
    await tester.tap(find.text('Buy us a coffee · 2,99 €').first);
    await tester.tap(find.text('Buy us a coffee · 2,99 €').first);
    await tester.pumpAndSettle();
    final params = verify(() => store.buyConsumable(
            purchaseParam: captureAny(named: 'purchaseParam'))).captured.single
        as PurchaseParam;
    expect(params.productDetails.id, 'cara_coffee');
    expect(params.applicationUserName, isNull);
    transactions.add([
      update(PurchaseStatus.pending),
      update(PurchaseStatus.purchased, sku: 'unrelated')
    ]);
    await tester.pumpAndSettle();
    expect(find.textContaining('Waiting for store'), findsNWidgets(2));
    verifyNever(() => store.completePurchase(any()));
    final paid = update(PurchaseStatus.purchased);
    transactions.add([paid, paid]);
    await tester.pumpAndSettle();
    verify(() => store.completePurchase(paid)).called(1);
    expect(find.text('Thank you for supporting Cara!'), findsNWidgets(2));
  });

  testWidgets(
      'interrupted Play orders are consumed once without starting checkout',
      (tester) async {
    final play = _Play();
    final order = _Order();
    when(() => order.purchaseID).thenReturn('test-order');
    when(() => order.productID).thenReturn(coffeeProductId);
    when(() => order.status).thenReturn(PurchaseStatus.purchased);
    when(() => play.queryPastPurchases()).thenAnswer(
        (_) async => QueryPurchaseDetailsResponse(pastPurchases: [order]));
    when(() => play.consumePurchase(order)).thenAnswer((_) async =>
        const BillingResultWrapper(responseCode: BillingResponse.ok));
    final container = ProviderContainer(overrides: [
      coffeeStoreProvider.overrideWithValue(store),
      coffeePlayProvider.overrideWithValue(play),
    ]);
    addTearDown(container.dispose);
    container.listen(coffeePurchasesProvider, (_, __) {});
    transactions.add([order]);
    await tester.pump();
    expect(container.read(coffeePurchasesProvider), CoffeeStatus.thanked);
    verify(() => play.consumePurchase(order)).called(1);
    verifyNever(() => store.completePurchase(any()));
    verifyNever(() => store.buyConsumable(
        purchaseParam: any(named: 'purchaseParam'),
        autoConsume: any(named: 'autoConsume')));
  });

  testWidgets(
      'a canceled store dialog clears the pending state without a thank-you',
      (tester) async {
    when(() => store.buyConsumable(purchaseParam: any(named: 'purchaseParam')))
        .thenAnswer((_) async => true);
    await show(tester);
    await tester.tap(find.text('Buy us a coffee · 2,99 €').first);
    await tester.pumpAndSettle();
    transactions.add([update(PurchaseStatus.canceled, sku: '')]);
    await tester.pumpAndSettle();
    expect(find.text('Tip canceled.'), findsNWidgets(2));
    expect(find.text('Thank you for supporting Cara!'), findsNothing);
    expect(find.text('Buy us a coffee · 2,99 €'), findsNWidgets(2));
    verifyNever(() => store.completePurchase(any()));
  });

  testWidgets('completion retry finishes the same order without a new tip',
      (tester) async {
    final paid = update(PurchaseStatus.purchased);
    when(() => store.completePurchase(paid)).thenThrow(StateError('offline'));
    await show(tester);
    transactions.add([paid]);
    await tester.pumpAndSettle();
    when(() => store.completePurchase(paid)).thenAnswer((_) async {});
    await tester.tap(find.text('Retry confirmation').first);
    await tester.pumpAndSettle();
    verify(() => store.completePurchase(paid)).called(2);
    verifyNever(
        () => store.buyConsumable(purchaseParam: any(named: 'purchaseParam')));
    expect(find.text('Thank you for supporting Cara!'), findsNWidgets(2));
  });
}
