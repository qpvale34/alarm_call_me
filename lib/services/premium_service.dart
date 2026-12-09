import 'dart:async';

import 'package:clock_analog/core/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum PremiumBillingStatus { idle, pending, canceled, failed, restoreRequested }

class PremiumService extends ChangeNotifier {
  PremiumService({
    InAppPurchase? billing,
    String purchaseProductId = productId,
    String ownerCode = _configuredOwnerCode,
    Future<void> Function(bool)? publishEntitlement,
  })  : _billing = billing,
        _productId = purchaseProductId,
        _ownerCode = ownerCode,
        _publishEntitlement = publishEntitlement ?? _publishToWidgets;

  static final PremiumService instance = PremiumService();

  static const productId = String.fromEnvironment('PREMIUM_PLAY_PRODUCT_ID');
  static const _configuredOwnerCode =
      String.fromEnvironment('PREMIUM_OWNER_CODE', defaultValue: '123456');
  static const ownerCodeEnabled =
      bool.fromEnvironment('PREMIUM_OWNER_CODE_ENABLED', defaultValue: true);
  static const _key = 'premium_unlocked';

  final InAppPurchase? _billing;
  final String _productId;
  final String _ownerCode;
  final Future<void> Function(bool) _publishEntitlement;
  StreamSubscription<List<PurchaseDetails>>? _purchases;
  Future<void>? _initialization;
  Future<void> _purchaseUpdates = Future<void>.value();
  Future<void> _widgetUpdates = Future<void>.value();
  bool _disposed = false;

  bool _ready = false;
  bool _unlocked = false;
  bool _busy = false;
  ProductDetails? _product;
  PremiumBillingStatus _billingStatus = PremiumBillingStatus.idle;

  bool get ready => _ready;
  bool get unlocked => _unlocked;
  bool get busy => _busy;
  bool get ownerCodeAvailable =>
      ownerCodeEnabled && _ownerCode.trim().isNotEmpty;
  String? get price => _product?.price;
  PremiumBillingStatus get billingStatus => _billingStatus;
  bool get playConfigured =>
      _productId.trim().isNotEmpty &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;

  InAppPurchase get _store => _billing ?? InAppPurchase.instance;

  Future<void> initialize() {
    return _initialization ??= _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _unlocked = prefs.getBool(_key) ?? false;
      if (playConfigured && !_disposed) {
        _purchases = _store.purchaseStream.listen(
          (updates) {
            _purchaseUpdates =
                _purchaseUpdates.then((_) => _applyPurchases(updates));
          },
          onError: (Object error, StackTrace stackTrace) {
            _recordBillingFailure(error, stackTrace);
          },
        );
      }
    } catch (error, stackTrace) {
      _recordBillingFailure(error, stackTrace);
    } finally {
      _ready = true;
      _notify();
      if (!_disposed) await _refreshWidgets();
    }
  }

  Future<bool> unlockWithOwnerCode(String code) async {
    if (!ownerCodeAvailable || code.trim() != _ownerCode) {
      return false;
    }
    await initialize();
    await _grantEntitlement();
    return true;
  }

  Future<void> loadProduct() async {
    await initialize();
    if (!playConfigured ||
        _unlocked ||
        _busy ||
        _disposed ||
        _billingStatus == PremiumBillingStatus.pending) {
      return;
    }
    await _runStoreAction(() async {
      _product = null;
      if (!await _store.isAvailable()) {
        _billingStatus = PremiumBillingStatus.failed;
        return;
      }
      final response = await _store.queryProductDetails({_productId});
      if (response.error == null) {
        for (final product in response.productDetails) {
          if (product.id == _productId) _product = product;
        }
      }
      if (_product == null) _billingStatus = PremiumBillingStatus.failed;
    });
  }

  Future<void> buy() async {
    final product = _product;
    if (product == null ||
        _unlocked ||
        _busy ||
        _disposed ||
        _billingStatus == PremiumBillingStatus.pending) {
      return;
    }
    await _runStoreAction(() async {
      _billingStatus = PremiumBillingStatus.pending;
      final launched = await _store.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
      );
      if (!launched && _billingStatus == PremiumBillingStatus.pending) {
        _billingStatus = PremiumBillingStatus.failed;
      }
    });
  }

  Future<void> restore() async {
    await initialize();
    if (!playConfigured || _busy || _disposed) return;
    await _runStoreAction(() async {
      if (!await _store.isAvailable()) {
        _billingStatus = PremiumBillingStatus.failed;
        return;
      }
      _billingStatus = PremiumBillingStatus.restoreRequested;
      await _store.restorePurchases();
      await _purchaseUpdates;
    });
  }

  Future<void> _runStoreAction(Future<void> Function() action) async {
    _busy = true;
    _billingStatus = PremiumBillingStatus.idle;
    _notify();
    try {
      await action();
    } catch (error, stackTrace) {
      _recordBillingFailure(error, stackTrace);
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> _applyPurchases(List<PurchaseDetails> updates) async {
    for (final purchase in updates) {
      if (_disposed || purchase.productID != _productId) continue;
      try {
        switch (purchase.status) {
          case PurchaseStatus.pending:
            _billingStatus = PremiumBillingStatus.pending;
            continue;
          case PurchaseStatus.canceled:
            _billingStatus = PremiumBillingStatus.canceled;
          case PurchaseStatus.error:
            _billingStatus = PremiumBillingStatus.failed;
          case PurchaseStatus.purchased:
          case PurchaseStatus.restored:
            // Play's Flutter restore adapter marks all returned transactions
            // restored, including underlying pending purchases.
            final state = purchase is GooglePlayPurchaseDetails
                ? purchase.billingClientPurchase.purchaseState
                : null;
            if (state == PurchaseStateWrapper.pending) {
              _billingStatus = PremiumBillingStatus.pending;
              continue;
            }
            if (state != PurchaseStateWrapper.purchased ||
                purchase.verificationData.serverVerificationData.isEmpty) {
              _billingStatus = PremiumBillingStatus.failed;
              continue;
            }
            await _grantEntitlement();
            _billingStatus = PremiumBillingStatus.idle;
            if (purchase.pendingCompletePurchase) {
              await _store.completePurchase(purchase);
            }
        }
      } catch (error, stackTrace) {
        _recordBillingFailure(error, stackTrace);
      }
    }
    _notify();
  }

  Future<void> _grantEntitlement() async {
    if (!_unlocked) {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setBool(_key, true)) {
        throw StateError('Could not persist Premium entitlement');
      }
      _unlocked = true;
      _notify();
    }
    await _refreshWidgets();
  }

  Future<void> _refreshWidgets() {
    _widgetUpdates = _widgetUpdates.then((_) async {
      try {
        await _publishEntitlement(_unlocked)
            .timeout(const Duration(seconds: 5));
      } catch (error, stackTrace) {
        AppLogger.error('Premium widget sync failed', error, stackTrace);
      }
    });
    return _widgetUpdates;
  }

  static Future<void> _publishToWidgets(bool unlocked) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final saved = await HomeWidget.saveWidgetData<bool>(_key, unlocked);
    if (saved != true) throw StateError('Could not sync Premium entitlement');
    await Future.wait([
      HomeWidget.updateWidget(
        qualifiedAndroidName: 'com.notecaller.app.HomeNoteWidgetProvider',
      ),
      HomeWidget.updateWidget(
        qualifiedAndroidName: 'com.notecaller.app.NaturalNoteWidgetProvider',
      ),
    ]);
  }

  void _recordBillingFailure(Object error, StackTrace stackTrace) {
    _billingStatus = PremiumBillingStatus.failed;
    AppLogger.error('Premium billing failed', error, stackTrace);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_purchases?.cancel());
    super.dispose();
  }
}
