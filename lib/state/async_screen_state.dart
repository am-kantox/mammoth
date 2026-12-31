import 'package:flutter/widgets.dart';

/// Shared loading/error/refresh skeleton for the "server tools" screens
/// (filters, lists, hashtags, moderation, favourites, follow requests,
/// scheduled posts, announcements, trending, conversations).
///
/// Every one of those screens independently reimplemented:
///  - a `_loading` / `_error` pair,
///  - an `_accountsSignature` guard so an `AppState` notification that did not
///    change the account list does not trigger a refetch,
///  - a `Future.wait` over the signed-in accounts that collects
///    `'${account.host}: $e'` into a joined error string,
///  - a `LinearProgressIndicator` + `Text(_error!)` + retry button.
///
/// The copies drifted: some joined errors with `'\n'`, some with `' · '`, and
/// some had no retry affordance at all. Mixing this in gives every tool screen
/// the same behaviour and the same error presentation.
mixin AsyncScreenState<T extends StatefulWidget> on State<T> {
  bool loading = false;
  String? error;
  String _accountsSignature = '';

  /// The accounts this screen fetches from, in the order they should be
  /// reported. Used to build the change-detection signature.
  List<String> get trackedAccountIds;

  /// Performs the actual fetch. Implementations should assign to [loading],
  /// [error] and their own data, using [setState].
  Future<void> loadData();

  /// Runs [loadData] unless the tracked account set is unchanged and [force]
  /// is false. Call this from `initState` and from an `AppState` listener.
  Future<void> refreshIfNeeded({bool force = false}) async {
    final sig = trackedAccountIds.join('|');
    if (!force && sig == _accountsSignature) return;
    _accountsSignature = sig;
    await reload();
  }

  /// Unconditionally re-runs [loadData], bracketing it with the loading flag.
  Future<void> reload() async {
    if (!mounted) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      await loadData();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  /// Joins per-account failures into the single string shown in the banner.
  static String? joinErrors(List<String> errors) =>
      errors.isEmpty ? null : errors.join('\n');
}
