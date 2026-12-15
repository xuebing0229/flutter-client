import 'package:flutter_app/core/account/account_local_state.dart';
import 'package:flutter_app/core/account/account_models.dart';
import 'package:flutter_app/core/account/account_session_controller.dart';

class TestSession extends AccountSessionController {
  TestSession(Map<String, LocalAccountRecord> initial, String selected) {
    accounts.addAll(initial);
    selectedId = selected;
    status = AccountStatus.unlocked;
  }

  Map<String, LocalAccountRecord> get records => Map.unmodifiable(accounts);
  int saves = 0;
  bool failSave = false;
  Future<void>? pendingSave;
  Future<AccountSyncState>? login;

  @override
  Future<void> persistAccounts() async {
    final pending = pendingSave;
    pendingSave = null;
    if (pending != null) await pending;
    if (failSave) throw StateError('save failed');
    saves++;
  }

  @override
  Future<AccountSyncState> touchForLogin(LocalAccountRecord record) =>
      login ?? Future.value(record.syncState);
}
