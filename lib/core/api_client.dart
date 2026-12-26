import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';
import 'store.dart';

class ApiException implements Exception {
  ApiException(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

String errText(Object e) => e is ApiException ? e.message : 'Something went wrong. Please try again.';

typedef _Handler = Future<dynamic> Function(RegExpMatch m, Map<String, String?> q, dynamic body, String? file);
typedef _Row = Map<String, dynamic>;

class _Route {
  _Route(this.method, String pattern, this.handler, {this.public = false}) : re = RegExp('^$pattern\$');
  final String method;
  final RegExp re;
  final _Handler handler;
  final bool public;
}

const _patientsRead = ['Admin', 'Receptionist', 'Doctor', 'Nurse'];
const _patientsWrite = ['Admin', 'Receptionist'];
const _clinical = ['Admin', 'Doctor'];
const _clinicalView = ['Admin', 'Doctor', 'Nurse'];
const _inventoryRead = ['Admin', 'Doctor', 'Pharmacist'];
const _inventoryWrite = ['Admin', 'Pharmacist'];
const _adminOnly = ['Admin'];

/// The screens talk to this class exactly as before, but it now reads and writes a SQLite database.
/// Validation and permission rules live here; stock-changing operations run inside transactions.
class ApiClient {
  ApiClient(this.app);
  final AppDb app;
  Database get _db => app.db;

  int? _accountId;
  String _role = '';
  int _failures = 0;
  DateTime? _lockUntil;
  late final List<_Route> _routes = _buildRoutes();

  // ───────────────────────── public API ─────────────────────────
  Future<dynamic> get(String path, {Map<String, String?>? query}) => _run('GET', path, query ?? const {}, null);
  Future<Map<String, dynamic>> getMap(String path, {Map<String, String?>? query}) async =>
      Map<String, dynamic>.from(await get(path, query: query) as Map);
  Future<List<Map<String, dynamic>>> getList(String path, {Map<String, String?>? query}) async =>
      (await get(path, query: query) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  Future<dynamic> post(String path, Object? body) => _run('POST', path, const {}, body);
  Future<dynamic> put(String path, Object? body) => _run('PUT', path, const {}, body);
  Future<dynamic> patch(String path, Object? body) => _run('PATCH', path, const {}, body);
  Future<dynamic> delete(String path) => _run('DELETE', path, const {}, null);
  Future<dynamic> multipart(String method, String path, Map<String, String> fields, {String? filePath}) =>
      _run(method, path, const {}, fields, file: filePath);

  Future<Map<String, dynamic>?> restoreSession() async {
    final s = await _one(_db, "SELECT value FROM meta WHERE key='session'");
    final id = int.tryParse('${s?['value']}');
    if (id == null) return null;
    final acc = await _account('a.accountId = ? AND a.isActive = 1', [id]);
    if (acc == null) return null;
    _accountId = id;
    return _dto(acc);
  }

  Future<void> signOut() async {
    _accountId = null;
    _role = '';
    await _db.delete('meta', where: "key='session'");
  }

  // ───────────────────────── plumbing ─────────────────────────
  Future<dynamic> _run(String method, String path, Map<String, String?> q, Object? body, {String? file}) async {
    for (final r in _routes) {
      if (r.method != method) continue;
      final m = r.re.firstMatch(path);
      if (m == null) continue;
      if (!r.public) {
        final id = _accountId;
        final acc = id == null ? null : await _account('a.accountId = ? AND a.isActive = 1', [id]);
        if (acc == null) throw ApiException('Please sign in again.', 401);
        _role = '${acc['roleName']}';
      }
      final result = await r.handler(m, q, body, file);
      return result == null ? null : jsonDecode(jsonEncode(result));
    }
    throw ApiException('Not found.', 404);
  }

  void _need(List<String> roles) {
    if (!roles.contains(_role)) throw ApiException('You do not have permission to do that.', 403);
  }

  Future<_Row?> _one(DatabaseExecutor e, String sql, [List<Object?>? args]) async {
    final r = await e.rawQuery(sql, args);
    return r.isEmpty ? null : Map<String, dynamic>.from(r.first);
  }

  Future<List<_Row>> _all(DatabaseExecutor e, String sql, [List<Object?>? args]) async =>
      (await e.rawQuery(sql, args)).map((r) => Map<String, dynamic>.from(r)).toList();

  Future<_Row?> _account(String where, List<Object?> args) => _one(_db, '''
    SELECT a.accountId, a.userId, a.username, a.passwordHash, a.roleId, a.isActive,
           u.fullName, u.email, u.department, u.status AS userStatus, r.name AS roleName
    FROM accounts a JOIN users u ON u.userId = a.userId JOIN roles r ON r.id = a.roleId
    WHERE $where''', args);

  _Row _dto(_Row a) => {
        'accountId': a['accountId'], 'userId': a['userId'], 'username': a['username'], 'fullName': a['fullName'],
        'email': a['email'], 'department': a['department'], 'role': a['roleName'],
      };

  // ───────────────────────── helpers ─────────────────────────
  static String? _s(dynamic v) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? null : s;
  }

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static DateTime? _date(dynamic v) {
    final s = _s(v);
    if (s == null) return null;
    final d = DateTime.tryParse(s);
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }

  static int _ageOn(DateTime dob, DateTime today) {
    var a = today.year - dob.year;
    if (DateTime(today.year - a, dob.month, dob.day).isAfter(today)) a--;
    return a;
  }

  static int _id(dynamic v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);
  static bool _b(dynamic v) => v == 1 || v == true;

  static final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final _phoneRe = RegExp(r'^[0-9+\-\s()]{7,20}$');
  static const _genders = ['Male', 'Female', 'Other'];
  static const _bloods = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];

  static String? _pick(List<String> options, String? v) {
    if (v == null) return null;
    for (final o in options) {
      if (o.toLowerCase() == v.toLowerCase()) return o;
    }
    return null;
  }

  static bool _unique(Object e) => e.toString().contains('UNIQUE constraint failed');

  Future<String?> _savePhoto(String? filePath, String kind) async {
    if (filePath == null) return null;
    final src = File(filePath);
    if (!await src.exists()) throw ApiException('The selected photo could not be read.');
    if (await src.length() > 5 * 1024 * 1024) throw ApiException('Photo must be 5 MB or smaller.');
    final ext = filePath.toLowerCase().split('.').last;
    if (!['jpg', 'jpeg', 'png', 'webp'].contains(ext)) throw ApiException('Photo must be a JPG, PNG or WEBP image.');
    final dir = Directory('${app.dir}/photos');
    await dir.create(recursive: true);
    final dest = '${dir.path}/${kind}_${DateTime.now().microsecondsSinceEpoch}.$ext';
    await src.copy(dest);
    return dest;
  }

  void _deletePhoto(String? path) {
    if (path == null || path.isEmpty) return;
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  // ───────────────────────── passwords ─────────────────────────
  static const _iterations = 10000;

  static List<int> _pbkdf2(String password, List<int> salt, int iterations) {
    final hmac = Hmac(sha256, utf8.encode(password));
    var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final t = List<int>.from(u);
    for (var i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < t.length; j++) {
        t[j] ^= u[j];
      }
    }
    return t;
  }

  static String _hash(String password) {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    return 'p1:$_iterations:${base64Encode(salt)}:${base64Encode(_pbkdf2(password, salt, _iterations))}';
  }

  static bool _verify(String password, String? stored) {
    if (stored == null) return false;
    final p = stored.split(':');
    if (p.length != 4 || p[0] != 'p1') return false;
    final iter = int.tryParse(p[1]);
    if (iter == null) return false;
    final actual = _pbkdf2(password, base64Decode(p[2]), iter);
    final expected = base64Decode(p[3]);
    if (actual.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < actual.length; i++) {
      diff |= actual[i] ^ expected[i];
    }
    return diff == 0;
  }

  // ───────────────────────── routes ─────────────────────────
  List<_Route> _buildRoutes() => [
        _Route('GET', r'/api/auth/setup-status', (m, q, b, f) async => {'needed': await _count('accounts') == 0}, public: true),
        _Route('POST', r'/api/auth/setup', _setup, public: true),
        _Route('POST', r'/api/auth/login', _login, public: true),
        _Route('GET', r'/api/auth/me', (m, q, b, f) async => _dto((await _account('a.accountId = ?', [_accountId]))!)),
        _Route('GET', r'/api/dashboard', _dashboard),
        _Route('GET', r'/api/patients', _patientList),
        _Route('GET', r'/api/patients/report', _patientReport),
        _Route('GET', r'/api/patients/(\d+)', _patientGet),
        _Route('POST', r'/api/patients', _patientCreate),
        _Route('PUT', r'/api/patients/(\d+)', _patientUpdate),
        _Route('PATCH', r'/api/patients/(\d+)/status', _patientStatus),
        _Route('DELETE', r'/api/patients/(\d+)', _patientDelete),
        _Route('GET', r'/api/doctors', _doctorList),
        _Route('POST', r'/api/doctors', _doctorCreate),
        _Route('PUT', r'/api/doctors/(\d+)', _doctorUpdate),
        _Route('DELETE', r'/api/doctors/(\d+)', _doctorDelete),
        _Route('GET', r'/api/checkups/pending', (m, q, b, f) => _queue(q, false)),
        _Route('GET', r'/api/checkups/completed', (m, q, b, f) => _queue(q, true)),
        _Route('GET', r'/api/checkups/(\d+)', _checkupDetail),
        _Route('POST', r'/api/checkups/(\d+)/complete', (m, q, b, f) => _saveCheckup(_id(m.group(1)), b, false)),
        _Route('PUT', r'/api/checkups/(\d+)', (m, q, b, f) => _saveCheckup(_id(m.group(1)), b, true)),
        _Route('GET', r'/api/medicine-report', _medicineReport),
        _Route('GET', r'/api/items', _itemList),
        _Route('POST', r'/api/items', _itemCreate),
        _Route('PUT', r'/api/items/(\d+)', _itemUpdate),
        _Route('GET', r'/api/categories', (m, q, b, f) async {
          _need(_inventoryRead);
          return _all(_db, 'SELECT id, name FROM categories ORDER BY name');
        }),
        _Route('GET', r'/api/sections', (m, q, b, f) async {
          _need(_inventoryRead);
          return _all(_db, 'SELECT id, name FROM sections ORDER BY name');
        }),
        _Route('GET', r'/api/users', _userList),
        _Route('GET', r'/api/roles', (m, q, b, f) async {
          _need(_adminOnly);
          return _all(_db, 'SELECT id, name FROM roles ORDER BY name');
        }),
        _Route('POST', r'/api/users', _userCreate),
        _Route('PATCH', r'/api/users/(\d+)/active', _userActive),
      ];

  Future<int> _count(String table) async =>
      Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM $table')) ?? 0;

  // ───────────────────────── auth ─────────────────────────
  Future<dynamic> _setup(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    if (await _count('accounts') > 0) throw ApiException('Setup has already been completed.', 403);
    final err = await _validateUser(b);
    if (err != null) throw ApiException(err, 400);
    await _db.transaction((txn) async {
      final userId = await txn.insert('users', {
        'fullName': _s(b['fullName']), 'email': _s(b['email']), 'department': 'Administration', 'status': 'Active',
      });
      await txn.insert('accounts', {
        'userId': userId, 'username': _s(b['username']), 'passwordHash': _hash('${b['password']}'), 'roleId': 1, 'isActive': 1,
      });
      if (b['sampleData'] == true) await _seedSample(txn);
    });
    return {'message': 'Setup complete.'};
  }

  Future<dynamic> _login(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    final lock = _lockUntil;
    if (lock != null && DateTime.now().isBefore(lock)) {
      throw ApiException('Too many attempts. Please wait a moment and try again.', 429);
    }
    final username = _s(b['username']) ?? '';
    final password = '${b['password'] ?? ''}';
    if (username.isEmpty || password.isEmpty) throw ApiException('Username and password are required.', 400);

    final acc = await _account('a.username = ?', [username]); // column is COLLATE NOCASE
    if (acc == null || !_verify(password, acc['passwordHash'] as String?)) {
      if (++_failures >= 5) {
        _failures = 0;
        _lockUntil = DateTime.now().add(const Duration(seconds: 30));
      }
      throw ApiException('Invalid username or password.', 401);
    }
    if (!_b(acc['isActive']) || '${acc['userStatus']}'.toLowerCase() != 'active') {
      throw ApiException('Your account is inactive.', 403);
    }
    _failures = 0;
    _accountId = _id(acc['accountId']);
    await _db.insert('meta', {'key': 'session', 'value': '$_accountId'}, conflictAlgorithm: ConflictAlgorithm.replace);
    return {'user': _dto(acc)};
  }

  // ───────────────────────── dashboard ─────────────────────────
  Future<dynamic> _dashboard(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    final counts = await _one(_db, '''
      SELECT
        (SELECT COUNT(*) FROM patients) AS totalPatients,
        (SELECT COUNT(*) FROM patients WHERE LOWER(status)='admitted') AS admittedPatients,
        (SELECT COUNT(*) FROM patients WHERE LOWER(status)='discharged') AS dischargedPatients,
        (SELECT COUNT(*) FROM patients WHERE LOWER(gender)='male') AS malePatients,
        (SELECT COUNT(*) FROM patients WHERE LOWER(gender)='female') AS femalePatients,
        (SELECT COUNT(*) FROM patients WHERE LOWER(status)='admitted' AND checked=0) AS pendingCheckups,
        (SELECT COUNT(*) FROM doctors) AS totalDoctors,
        (SELECT COUNT(*) FROM doctors WHERE LOWER(gender)='male') AS maleDoctors,
        (SELECT COUNT(*) FROM doctors WHERE LOWER(gender)='female') AS femaleDoctors''');
    final blood = await _all(_db,
        "SELECT bloodGroup, COUNT(*) AS total FROM patients WHERE bloodGroup IS NOT NULL AND bloodGroup <> '' GROUP BY bloodGroup ORDER BY bloodGroup");
    final recent = _patientsRead.contains(_role)
        ? (await _all(_db, 'SELECT $_listCols FROM patients ORDER BY patientId DESC LIMIT 5')).map(_patientOut).toList()
        : <dynamic>[];
    return {'counts': counts, 'bloodGroups': blood, 'recentPatients': recent};
  }

  // ───────────────────────── patients ─────────────────────────
  static const _listCols =
      'patientId, patientName, cnic, phoneNumber, email, dob, gender, bloodGroup, status, admissionDate, dischargeDate, registrationDate, photoUrl, checked';
  static const _allCols = '$_listCols, symptoms, diagnosis, testsRecommended, doctorNotes';

  _Row _patientOut(_Row p, {bool clinical = false}) {
    final out = Map<String, dynamic>.from(p);
    final dob = _date(p['dob']);
    out['age'] = dob == null ? null : _ageOn(dob, DateTime.now());
    out['checked'] = _b(p['checked']);
    if (!clinical) {
      for (final k in ['symptoms', 'diagnosis', 'testsRecommended', 'doctorNotes']) {
        out.remove(k);
      }
    }
    return out;
  }

  Future<dynamic> _patientList(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_patientsRead);
    final s = (_s(q['search']) ?? '').toLowerCase();
    final st = (_s(q['status']) ?? '').toLowerCase();
    final where = <String>[];
    final args = <Object?>[];
    if (st.isNotEmpty) {
      where.add('LOWER(status) = ?');
      args.add(st);
    }
    if (s.isNotEmpty) {
      where.add("(LOWER(patientName) LIKE ? OR LOWER(cnic) LIKE ? OR LOWER(IFNULL(phoneNumber,'')) LIKE ?)");
      args.addAll(['%$s%', '%$s%', '%$s%']);
    }
    final rows = await _all(_db,
        'SELECT $_listCols FROM patients ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY patientId DESC LIMIT 500', args);
    return rows.map(_patientOut).toList();
  }

  Future<List<_Row>> _medsFor(DatabaseExecutor e, int patientId) => _all(e, '''
      SELECT pm.itemId, IFNULL(i.itemName, 'Removed item') AS itemName, SUM(pm.quantity) AS quantity, i.currentStock
      FROM patientMedicines pm LEFT JOIN items i ON i.itemId = pm.itemId
      WHERE pm.patientId = ? GROUP BY pm.itemId ORDER BY itemName''', [patientId]);

  Future<dynamic> _patientGet(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_patientsRead);
    final id = _id(m.group(1));
    final p = await _one(_db, 'SELECT $_allCols FROM patients WHERE patientId = ?', [id]);
    if (p == null) throw ApiException('Patient not found.', 404);
    final clinical = _clinicalView.contains(_role);
    return {'patient': _patientOut(p, clinical: clinical), 'medicines': clinical ? await _medsFor(_db, id) : <dynamic>[]};
  }

  /// Returns (error, cleaned column values).
  (String?, Map<String, Object?>) _readPatient(Map f) {
    final name = _s(f['patientName']) ?? '';
    final cnic = _s(f['cnic']) ?? '';
    final phone = _s(f['phoneNumber']);
    final email = _s(f['email']);
    final gender = _pick(_genders, _s(f['gender']));
    final blood = _pick(_bloods, _s(f['bloodGroup']));
    final dob = _date(f['dob']);
    final adm = _date(f['admissionDate']) ?? DateTime.now();
    final today = DateTime.now();
    String? err;
    if (name.length < 2 || name.length > 100) {
      err = 'Patient name must be 2-100 characters.';
    } else if (cnic.length < 5 || cnic.length > 20 || !RegExp(r'^[0-9\-]+$').hasMatch(cnic)) {
      err = 'Enter a valid CNIC (digits and dashes).';
    } else if (phone != null && !_phoneRe.hasMatch(phone)) {
      err = 'Enter a valid phone number.';
    } else if (email != null && (email.length > 100 || !_emailRe.hasMatch(email))) {
      err = 'Enter a valid email address.';
    } else if (gender == null) {
      err = 'Select a gender.';
    } else if (blood == null) {
      err = 'Select a blood group.';
    } else if (dob == null) {
      err = 'Date of birth is required.';
    } else if (dob.isAfter(today)) {
      err = 'Date of birth cannot be in the future.';
    } else if (adm.isAfter(today.add(const Duration(days: 1)))) {
      err = 'Admission date cannot be in the future.';
    }
    return (
      err,
      {
        'patientName': name, 'cnic': cnic, 'phoneNumber': phone, 'email': email, 'gender': gender,
        'bloodGroup': blood, 'dob': dob == null ? null : _ymd(dob), 'admissionDate': _ymd(adm),
      }
    );
  }

  Future<dynamic> _patientCreate(RegExpMatch m, Map<String, String?> q, dynamic b, String? file) async {
    _need(_patientsWrite);
    final (err, d) = _readPatient(b as Map);
    if (err != null) throw ApiException(err, 400);
    final photo = await _savePhoto(file, 'patients');
    try {
      final id = await _db.transaction((txn) async {
        if (await _one(txn, 'SELECT 1 AS x FROM patients WHERE cnic = ?', [d['cnic']]) != null) {
          throw ApiException('This CNIC is already registered.', 409);
        }
        return txn.insert('patients', {
          ...d, 'status': 'Admitted', 'photoUrl': photo, 'registrationDate': DateTime.now().toIso8601String(), 'checked': 0,
        });
      });
      return {'id': id, 'message': 'Patient registered.'};
    } catch (e) {
      _deletePhoto(photo);
      if (e is ApiException) rethrow;
      if (_unique(e)) throw ApiException('This CNIC is already registered.', 409);
      rethrow;
    }
  }

  Future<dynamic> _patientUpdate(RegExpMatch m, Map<String, String?> q, dynamic b, String? file) async {
    _need(_patientsWrite);
    final id = _id(m.group(1));
    final (err, d) = _readPatient(b as Map);
    if (err != null) throw ApiException(err, 400);
    final newPhoto = await _savePhoto(file, 'patients');
    String? oldPhoto;
    try {
      await _db.transaction((txn) async {
        final cur = await _one(txn, 'SELECT photoUrl FROM patients WHERE patientId = ?', [id]);
        if (cur == null) throw ApiException('Patient not found.', 404);
        if (await _one(txn, 'SELECT 1 AS x FROM patients WHERE cnic = ? AND patientId <> ?', [d['cnic'], id]) != null) {
          throw ApiException('This CNIC is already registered.', 409);
        }
        oldPhoto = cur['photoUrl'] as String?;
        final values = {...d};
        if (newPhoto != null) {
          values['photoUrl'] = newPhoto;
        } else if (b['removePhoto'] == 'true') {
          values['photoUrl'] = null;
        }
        await txn.update('patients', values, where: 'patientId = ?', whereArgs: [id]);
        if (values.containsKey('photoUrl')) oldPhoto = cur['photoUrl'] as String?;
      });
    } catch (e) {
      _deletePhoto(newPhoto);
      if (e is ApiException) rethrow;
      if (_unique(e)) throw ApiException('This CNIC is already registered.', 409);
      rethrow;
    }
    if (newPhoto != null || b['removePhoto'] == 'true') _deletePhoto(oldPhoto);
    return {'message': 'Patient updated.'};
  }

  Future<dynamic> _patientStatus(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_patientsWrite);
    final s = (_s(b['status']) ?? '').toLowerCase();
    if (s != 'admitted' && s != 'discharged') throw ApiException('Status must be Admitted or Discharged.', 400);
    final n = await _db.update(
      'patients',
      {'status': s == 'admitted' ? 'Admitted' : 'Discharged', 'dischargeDate': s == 'discharged' ? _ymd(DateTime.now()) : null},
      where: 'patientId = ?',
      whereArgs: [_id(m.group(1))],
    );
    if (n == 0) throw ApiException('Patient not found.', 404);
    return {'message': 'Patient marked $s.'};
  }

  Future<dynamic> _patientDelete(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_adminOnly);
    final id = _id(m.group(1));
    String? photo;
    await _db.transaction((txn) async {
      final p = await _one(txn, 'SELECT photoUrl FROM patients WHERE patientId = ?', [id]);
      if (p == null) throw ApiException('Patient not found.', 404);
      photo = p['photoUrl'] as String?;
      // give the medicines back to stock, then remove the patient
      await txn.rawUpdate('''
        UPDATE items SET currentStock = currentStock +
          (SELECT SUM(quantity) FROM patientMedicines WHERE patientId = ? AND itemId = items.itemId)
        WHERE itemId IN (SELECT itemId FROM patientMedicines WHERE patientId = ?)''', [id, id]);
      await txn.delete('patientMedicines', where: 'patientId = ?', whereArgs: [id]);
      await txn.delete('patients', where: 'patientId = ?', whereArgs: [id]);
    });
    _deletePhoto(photo);
    return {'message': 'Patient deleted.'};
  }

  Future<dynamic> _patientReport(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_patientsRead);
    final from = _date(q['from']);
    final to = _date(q['to']);
    final where = <String>[];
    final args = <Object?>[];
    if (from != null) {
      where.add('registrationDate >= ?');
      args.add(_ymd(from));
    }
    if (to != null) {
      where.add('registrationDate < ?');
      args.add(_ymd(to.add(const Duration(days: 1))));
    }
    final rows = await _all(_db,
        'SELECT $_listCols FROM patients ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY registrationDate DESC LIMIT 1000', args);
    final out = rows.map(_patientOut).toList();
    return {
      'total': out.length,
      'admitted': out.where((p) => '${p['status']}'.toLowerCase() == 'admitted').length,
      'discharged': out.where((p) => '${p['status']}'.toLowerCase() == 'discharged').length,
      'patients': out,
    };
  }

  // ───────────────────────── doctors ─────────────────────────
  (String?, Map<String, Object?>) _readDoctor(Map f) {
    final name = _s(f['doctorName']) ?? '';
    final gender = _pick(_genders, _s(f['gender']));
    final email = _s(f['email']) ?? '';
    final phone = _s(f['phoneNumber']);
    final exp = int.tryParse(_s(f['experience']) ?? '0');
    final fee = double.tryParse(_s(f['consultationFee']) ?? '0');
    String? err;
    if (exp == null || exp < 0 || exp > 70) {
      err = 'Experience must be 0-70 years.';
    } else if (fee == null || fee < 0 || fee > 10000000) {
      err = 'Enter a valid consultation fee.';
    } else if (name.length < 2 || name.length > 100) {
      err = 'Doctor name must be 2-100 characters.';
    } else if (gender == null) {
      err = 'Select a gender.';
    } else if (email.length > 100 || !_emailRe.hasMatch(email)) {
      err = 'Enter a valid email address.';
    } else if (phone != null && !_phoneRe.hasMatch(phone)) {
      err = 'Enter a valid phone number.';
    }
    return (
      err,
      {
        'doctorName': name, 'qualification': _s(f['qualification']), 'specialization': _s(f['specialization']),
        'gender': gender, 'experience': exp, 'phoneNumber': phone, 'email': email, 'consultationFee': fee,
        'availableDays': _s(f['availableDays']), 'availableTime': _s(f['availableTime']),
        'status': (_s(f['status']) ?? '').toLowerCase() == 'inactive' ? 'Inactive' : 'Active',
      }
    );
  }

  _Row _doctorOut(_Row d) {
    final fee = d['consultationFee'];
    return {...d, 'consultationFee': fee is num && fee == fee.roundToDouble() ? fee.toInt() : fee};
  }

  Future<dynamic> _doctorList(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_patientsRead);
    final s = (_s(q['search']) ?? '').toLowerCase();
    final rows = await _all(
        _db,
        "SELECT * FROM doctors ${s.isEmpty ? '' : "WHERE LOWER(doctorName) LIKE ? OR LOWER(IFNULL(specialization,'')) LIKE ?"} ORDER BY doctorName COLLATE NOCASE",
        s.isEmpty ? null : ['%$s%', '%$s%']);
    return rows.map(_doctorOut).toList();
  }

  Future<dynamic> _doctorCreate(RegExpMatch m, Map<String, String?> q, dynamic b, String? file) async {
    _need(_adminOnly);
    final (err, d) = _readDoctor(b as Map);
    if (err != null) throw ApiException(err, 400);
    final photo = await _savePhoto(file, 'doctors');
    try {
      final id = await _db.transaction((txn) async {
        if (await _one(txn, 'SELECT 1 AS x FROM doctors WHERE email = ?', [d['email']]) != null) {
          throw ApiException('This email is already registered.', 409);
        }
        return txn.insert('doctors', {...d, 'photoUrl': photo});
      });
      return {'id': id, 'message': 'Saved successfully.'};
    } catch (e) {
      _deletePhoto(photo);
      if (e is ApiException) rethrow;
      if (_unique(e)) throw ApiException('This email is already registered.', 409);
      rethrow;
    }
  }

  Future<dynamic> _doctorUpdate(RegExpMatch m, Map<String, String?> q, dynamic b, String? file) async {
    _need(_adminOnly);
    final id = _id(m.group(1));
    final (err, d) = _readDoctor(b as Map);
    if (err != null) throw ApiException(err, 400);
    final newPhoto = await _savePhoto(file, 'doctors');
    String? oldPhoto;
    try {
      await _db.transaction((txn) async {
        final cur = await _one(txn, 'SELECT photoUrl FROM doctors WHERE doctorId = ?', [id]);
        if (cur == null) throw ApiException('Doctor not found.', 404);
        if (await _one(txn, 'SELECT 1 AS x FROM doctors WHERE email = ? AND doctorId <> ?', [d['email'], id]) != null) {
          throw ApiException('This email is already registered.', 409);
        }
        oldPhoto = cur['photoUrl'] as String?;
        final values = {...d};
        if (newPhoto != null) {
          values['photoUrl'] = newPhoto;
        } else if (b['removePhoto'] == 'true') {
          values['photoUrl'] = null;
        }
        await txn.update('doctors', values, where: 'doctorId = ?', whereArgs: [id]);
      });
    } catch (e) {
      _deletePhoto(newPhoto);
      if (e is ApiException) rethrow;
      if (_unique(e)) throw ApiException('This email is already registered.', 409);
      rethrow;
    }
    if (newPhoto != null || b['removePhoto'] == 'true') _deletePhoto(oldPhoto);
    return {'message': 'Saved successfully.'};
  }

  Future<dynamic> _doctorDelete(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_adminOnly);
    final id = _id(m.group(1));
    final d = await _one(_db, 'SELECT photoUrl FROM doctors WHERE doctorId = ?', [id]);
    if (d == null) throw ApiException('Doctor not found.', 404);
    await _db.delete('doctors', where: 'doctorId = ?', whereArgs: [id]);
    _deletePhoto(d['photoUrl'] as String?);
    return {'message': 'Doctor deleted.'};
  }

  // ───────────────────────── checkups ─────────────────────────
  Future<dynamic> _queue(Map<String, String?> q, bool completed) async {
    _need(_clinical);
    final s = (_s(q['search']) ?? '').toLowerCase();
    final rows = await _all(
        _db,
        "SELECT $_listCols FROM patients WHERE LOWER(status)='admitted' AND checked = ? ${s.isEmpty ? '' : 'AND LOWER(patientName) LIKE ?'} ORDER BY admissionDate DESC, patientId DESC",
        [completed ? 1 : 0, if (s.isNotEmpty) '%$s%']);
    return rows.map(_patientOut).toList();
  }

  Future<dynamic> _checkupDetail(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_clinical);
    final id = _id(m.group(1));
    final p = await _one(_db, 'SELECT $_allCols FROM patients WHERE patientId = ?', [id]);
    if (p == null) throw ApiException('Patient not found.', 404);
    return {'patient': _patientOut(p, clinical: true), 'medicines': await _medsFor(_db, id)};
  }

  /// Everything happens in one transaction: if any medicine is short, nothing is changed.
  Future<dynamic> _saveCheckup(int patientId, dynamic b, bool isUpdate) async {
    _need(_clinical);
    String? text(String k) {
      final v = _s(b[k]);
      if (v != null && v.length > 1000) throw ApiException('Text fields must be 1000 characters or fewer.', 400);
      return v;
    }

    final symptoms = text('symptoms');
    final diagnosis = text('diagnosis');
    final tests = text('testsRecommended');
    final notes = text('doctorNotes');

    final wanted = <int, int>{};
    for (final raw in (b['medicines'] as List? ?? const [])) {
      final id = _id((raw as Map)['itemId']);
      final qty = _id(raw['quantity']);
      if (id <= 0 || qty <= 0 || qty > 100000) throw ApiException('Invalid medicine or quantity.', 400);
      wanted[id] = (wanted[id] ?? 0) + qty;
    }

    await _db.transaction((txn) async {
      final p = await _one(txn, 'SELECT status, checked FROM patients WHERE patientId = ?', [patientId]);
      if (p == null || '${p['status']}'.toLowerCase() != 'admitted' || _b(p['checked']) != isUpdate) {
        throw ApiException('Invalid patient.', 400);
      }

      final old = <int, int>{};
      for (final r in await _all(txn, 'SELECT itemId, SUM(quantity) AS qty FROM patientMedicines WHERE patientId = ? GROUP BY itemId', [patientId])) {
        old[_id(r['itemId'])] = _id(r['qty']);
      }

      final ids = {...old.keys, ...wanted.keys}.toList()..sort();
      for (final itemId in ids) {
        final diff = (wanted[itemId] ?? 0) - (old[itemId] ?? 0);
        final it = await _one(txn, 'SELECT itemName, currentStock FROM items WHERE itemId = ?', [itemId]);
        if (it == null) {
          if (wanted.containsKey(itemId)) throw ApiException('Medicine not found.', 400);
          continue;
        }
        if (diff > 0 && _id(it['currentStock']) < diff) {
          throw ApiException('Not enough stock available for ${it['itemName']}.', 400);
        }
        if (diff != 0) await txn.rawUpdate('UPDATE items SET currentStock = currentStock - ? WHERE itemId = ?', [diff, itemId]);
      }

      await txn.delete('patientMedicines', where: 'patientId = ?', whereArgs: [patientId]);
      for (final e in wanted.entries) {
        await txn.insert('patientMedicines', {'patientId': patientId, 'itemId': e.key, 'quantity': e.value});
      }
      await txn.update(
        'patients',
        {'symptoms': symptoms, 'diagnosis': diagnosis, 'testsRecommended': tests, 'doctorNotes': notes, 'checked': 1},
        where: 'patientId = ?',
        whereArgs: [patientId],
      );
    });
    return {'success': true, 'message': isUpdate ? 'Checkup updated successfully.' : 'Checkup completed.'};
  }

  Future<dynamic> _medicineReport(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_inventoryRead);
    return _all(_db, '''
      SELECT p.patientId, p.patientName, i.itemId, i.itemName, pm.quantity
      FROM patientMedicines pm JOIN patients p ON p.patientId = pm.patientId JOIN items i ON i.itemId = pm.itemId
      ORDER BY p.patientName COLLATE NOCASE, i.itemName COLLATE NOCASE''');
  }

  // ───────────────────────── inventory ─────────────────────────
  static const _itemSql = '''
      SELECT i.itemId, i.itemName, i.categoryId, i.sectionId, i.currentStock, c.name AS categoryName, s.name AS sectionName
      FROM items i LEFT JOIN categories c ON c.id = i.categoryId LEFT JOIN sections s ON s.id = i.sectionId''';

  Future<dynamic> _itemList(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_inventoryRead);
    final s = (_s(q['search']) ?? '').toLowerCase();
    return _all(_db, "$_itemSql ${s.isEmpty ? '' : 'WHERE LOWER(i.itemName) LIKE ?'} ORDER BY i.itemName COLLATE NOCASE",
        s.isEmpty ? null : ['%$s%']);
  }

  (String?, Map<String, Object?>) _readItem(dynamic b) {
    final name = _s(b['itemName']);
    final stock = b['currentStock'] is num ? (b['currentStock'] as num).toInt() : int.tryParse('${b['currentStock']}');
    String? err;
    if (name == null) {
      err = 'Item name is required.';
    } else if (name.length > 100) {
      err = 'Item name must be 100 characters or fewer.';
    } else if (stock == null || stock < 0) {
      err = 'Stock cannot be negative.';
    } else if (stock > 10000000) {
      err = 'Stock value is too large.';
    }
    return (
      err,
      {
        'itemName': name,
        'categoryId': b['categoryId'] == null ? null : _id(b['categoryId']),
        'sectionId': b['sectionId'] == null ? null : _id(b['sectionId']),
        'currentStock': stock,
      }
    );
  }

  Future<dynamic> _itemCreate(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_inventoryWrite);
    final (err, d) = _readItem(b);
    if (err != null) throw ApiException(err, 400);
    final id = await _db.insert('items', d);
    return {'success': true, 'message': 'Item added.', 'itemId': id};
  }

  Future<dynamic> _itemUpdate(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_inventoryWrite);
    final (err, d) = _readItem(b);
    if (err != null) throw ApiException(err, 400);
    final id = _id(m.group(1));
    final n = await _db.update('items', d, where: 'itemId = ?', whereArgs: [id]);
    if (n == 0) throw ApiException('Item not found.', 404);
    return {'success': true, 'message': 'Item updated.', 'itemId': id};
  }

  // ───────────────────────── users ─────────────────────────
  Future<String?> _validateUser(dynamic b) async {
    final name = _s(b['fullName']) ?? '';
    final email = _s(b['email']) ?? '';
    final username = _s(b['username']) ?? '';
    final pw = '${b['password'] ?? ''}';
    final phone = _s(b['phoneNumber']);
    if (name.length < 2 || name.length > 100) return 'Full name must be 2-100 characters.';
    if (email.length > 100 || !_emailRe.hasMatch(email)) return 'Enter a valid email address.';
    if (!RegExp(r'^[A-Za-z0-9_.]{3,50}$').hasMatch(username)) return "Username must be 3-50 letters, digits, '.' or '_'.";
    if (pw.length < 8 || !RegExp(r'[A-Za-z]').hasMatch(pw) || !RegExp(r'\d').hasMatch(pw)) {
      return 'Password must be at least 8 characters with letters and digits.';
    }
    if (phone != null && !_phoneRe.hasMatch(phone)) return 'Enter a valid phone number.';
    if (await _one(_db, 'SELECT 1 AS x FROM accounts WHERE username = ?', [username]) != null) return 'Username already exists.';
    return null;
  }

  Future<dynamic> _userList(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_adminOnly);
    final rows = await _all(_db, '''
      SELECT u.userId, u.fullName, u.email, u.phoneNumber, u.department, u.status,
             a.accountId, a.username, a.isActive, a.roleId, IFNULL(r.name, 'No Role') AS roleName
      FROM users u LEFT JOIN accounts a ON a.userId = u.userId LEFT JOIN roles r ON r.id = a.roleId
      ORDER BY u.fullName COLLATE NOCASE''');
    return rows.map((r) => {...r, 'isActive': r['accountId'] == null ? null : _b(r['isActive'])}).toList();
  }

  Future<dynamic> _userCreate(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_adminOnly);
    final err = await _validateUser(b);
    if (err != null) throw ApiException(err, err == 'Username already exists.' ? 409 : 400);
    final roleId = _id(b['roleId']);
    if (await _one(_db, 'SELECT 1 AS x FROM roles WHERE id = ?', [roleId]) == null) throw ApiException('Select a valid role.', 400);
    final hash = _hash('${b['password']}');
    try {
      await _db.transaction((txn) async {
        final userId = await txn.insert('users', {
          'fullName': _s(b['fullName']), 'email': _s(b['email']), 'phoneNumber': _s(b['phoneNumber']),
          'department': _s(b['department']), 'status': 'Active',
        });
        await txn.insert('accounts', {'userId': userId, 'username': _s(b['username']), 'passwordHash': hash, 'roleId': roleId, 'isActive': 1});
      });
    } catch (e) {
      if (_unique(e)) throw ApiException('Username already exists.', 409);
      rethrow;
    }
    return {'message': 'Employee created successfully.'};
  }

  Future<dynamic> _userActive(RegExpMatch m, Map<String, String?> q, dynamic b, String? f) async {
    _need(_adminOnly);
    final id = _id(m.group(1));
    final active = b['isActive'] == true;
    if (id == _accountId && !active) throw ApiException('You cannot deactivate your own account.', 400);
    final n = await _db.update('accounts', {'isActive': active ? 1 : 0}, where: 'accountId = ?', whereArgs: [id]);
    if (n == 0) throw ApiException('Account not found.', 404);
    return {'message': active ? 'Account activated.' : 'Account deactivated.'};
  }

  // ───────────────────────── demo data ─────────────────────────
  Future<void> _seedSample(Transaction txn) async {
    final now = DateTime.now();
    String day(int back) => _ymd(now.subtract(Duration(days: back)));

    final cats = [for (final n in ['Tablets', 'Syrups', 'Injections', 'Supplies']) await txn.insert('categories', {'name': n})];
    final secs = [for (final n in ['Pharmacy', 'Ward A', 'Emergency']) await txn.insert('sections', {'name': n})];
    final items = <int>[];
    for (final i in [
      ['Paracetamol 500mg', 0, 0, 120], ['Amoxicillin 250mg', 0, 0, 60], ['Cough Syrup', 1, 0, 35],
      ['Ibuprofen 400mg', 0, 0, 8], ['Insulin Pen', 2, 1, 24], ['IV Drip Set', 3, 2, 40], ['Surgical Gloves', 3, 2, 0],
    ]) {
      items.add(await txn.insert('items', {
        'itemName': i[0], 'categoryId': cats[i[1] as int], 'sectionId': secs[i[2] as int], 'currentStock': i[3],
      }));
    }

    for (final d in [
      ['Ayesha Rahman', 'Cardiology', 'MBBS, FCPS', 12, 'Female', 1500, 'Mon, Tue, Thu', '09:00 - 15:00'],
      ['Hassan Ali', 'Pediatrics', 'MBBS, DCH', 8, 'Male', 1000, 'Mon, Wed, Fri', '10:00 - 16:00'],
      ['Sara Khan', 'General Medicine', 'MBBS', 5, 'Female', 700, 'Tue, Wed, Sat', '08:00 - 14:00'],
    ]) {
      await txn.insert('doctors', {
        'doctorName': d[0], 'specialization': d[1], 'qualification': d[2], 'experience': d[3], 'gender': d[4],
        'email': '${(d[0] as String).split(' ').first.toLowerCase()}@hospital.local',
        'consultationFee': (d[5] as int).toDouble(), 'availableDays': d[6], 'availableTime': d[7], 'status': 'Active',
      });
    }

    final pts = <int>[];
    var n = 0;
    for (final p in [
      ['Bilal Ahmed', 'Male', 'O+', 34, 1, 'Admitted', false], ['Fatima Noor', 'Female', 'A+', 27, 2, 'Admitted', false],
      ['Usman Tariq', 'Male', 'B+', 52, 3, 'Admitted', true], ['Maryam Siddiqui', 'Female', 'AB-', 8, 5, 'Admitted', true],
      ['Zain Malik', 'Male', 'O-', 41, 9, 'Discharged', true], ['Hira Javed', 'Female', 'B-', 63, 12, 'Discharged', true],
    ]) {
      n++;
      final back = p[4] as int;
      final done = p[6] == true;
      pts.add(await txn.insert('patients', {
        'patientName': p[0], 'cnic': '35202-${1000000 + n * 7919}-$n', 'phoneNumber': '0300123456$n',
        'gender': p[1], 'bloodGroup': p[2], 'dob': _ymd(DateTime(now.year - (p[3] as int), 6, 15)),
        'status': p[5], 'admissionDate': day(back), 'dischargeDate': p[5] == 'Discharged' ? day(back - 1) : null,
        'registrationDate': now.subtract(Duration(days: back)).toIso8601String(),
        'symptoms': done ? 'Fever, Cough' : null, 'diagnosis': done ? 'Seasonal flu' : null,
        'testsRecommended': done ? 'CBC' : null, 'doctorNotes': done ? 'Rest and fluids.' : null, 'checked': done ? 1 : 0,
      }));
    }
    for (final r in [[2, 0, 10], [2, 2, 1], [3, 2, 1], [4, 1, 6], [5, 0, 5]]) {
      await txn.insert('patientMedicines', {'patientId': pts[r[0]], 'itemId': items[r[1]], 'quantity': r[2]});
    }
  }
}
