import 'package:flutter/material.dart';
import 'api_client.dart';
import 'nav.dart';

class AuthState extends ChangeNotifier {
  AuthState(this.api);

  final ApiClient api;
  Map<String, dynamic>? user;
  bool ready = false;

  // Who can do what (enforced again inside the data layer).
  static const _access = <String, List<String>>{
    'patients': ['Admin', 'Receptionist', 'Doctor', 'Nurse'],
    'patientsWrite': ['Admin', 'Receptionist'],
    'patientsDelete': ['Admin'],
    'doctors': ['Admin', 'Receptionist', 'Doctor', 'Nurse'],
    'doctorsWrite': ['Admin'],
    'checkups': ['Admin', 'Doctor'],
    'inventory': ['Admin', 'Doctor', 'Pharmacist'],
    'inventoryWrite': ['Admin', 'Pharmacist'],
    'medicineReport': ['Admin', 'Doctor', 'Pharmacist'],
    'users': ['Admin'],
  };

  bool get loggedIn => user != null;
  String get role => (user?['role'] as String?) ?? '';
  String get fullName => (user?['fullName'] as String?) ?? '';
  String get firstName => fullName.trim().isEmpty ? '' : fullName.trim().split(' ').first;
  bool can(String feature) => (_access[feature] ?? const <String>[]).contains(role);

  Future<void> restore() async {
    try {
      user = await api.restoreSession();
    } catch (_) {
      user = null;
    }
    ready = true;
    notifyListeners();
  }

  Future<bool> needsSetup() async => (await api.getMap('/api/auth/setup-status'))['needed'] == true;

  Future<void> setup({
    required String fullName,
    required String email,
    required String username,
    required String password,
    required bool sampleData,
  }) async {
    await api.post('/api/auth/setup', {
      'fullName': fullName,
      'email': email,
      'username': username,
      'password': password,
      'sampleData': sampleData,
    });
    await login(username, password);
  }

  Future<void> login(String username, String password) async {
    final r = await api.post('/api/auth/login', {'username': username.trim(), 'password': password}) as Map;
    user = Map<String, dynamic>.from(r['user'] as Map);
    notifyListeners();
  }

  Future<void> logout() async {
    navKey.currentState?.popUntil((r) => r.isFirst);
    await api.signOut();
    user = null;
    notifyListeners();
  }
}
