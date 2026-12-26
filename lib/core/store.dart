import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// SQLite database (hospital.db) plus the folder used for photos.
class AppDb {
  AppDb._(this.db, this.dir);
  final Database db;
  final String dir;

  static const roleNames = ['Admin', 'Doctor', 'Receptionist', 'Pharmacist', 'Nurse'];

  static Future<AppDb> open() async {
    final docs = await getApplicationDocumentsDirectory();
    final path = join(await getDatabasesPath(), 'hospital.db');
    final db = await openDatabase(
      path,
      version: 1,
      onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
      onCreate: _create,
    );
    return AppDb._(db, docs.path);
  }

  static Future<void> _create(Database db, int version) async {
    final b = db.batch();
    b.execute('CREATE TABLE roles (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE)');
    b.execute('''CREATE TABLE users (
      userId INTEGER PRIMARY KEY AUTOINCREMENT, fullName TEXT NOT NULL, email TEXT, phoneNumber TEXT,
      department TEXT, status TEXT NOT NULL DEFAULT 'Active')''');
    b.execute('''CREATE TABLE accounts (
      accountId INTEGER PRIMARY KEY AUTOINCREMENT,
      userId INTEGER NOT NULL REFERENCES users(userId) ON DELETE CASCADE,
      username TEXT NOT NULL UNIQUE COLLATE NOCASE, passwordHash TEXT NOT NULL,
      roleId INTEGER NOT NULL REFERENCES roles(id), isActive INTEGER NOT NULL DEFAULT 1)''');
    b.execute('''CREATE TABLE patients (
      patientId INTEGER PRIMARY KEY AUTOINCREMENT, patientName TEXT NOT NULL, cnic TEXT NOT NULL UNIQUE,
      phoneNumber TEXT, email TEXT, dob TEXT, gender TEXT, bloodGroup TEXT,
      status TEXT NOT NULL DEFAULT 'Admitted', admissionDate TEXT, dischargeDate TEXT, registrationDate TEXT,
      photoUrl TEXT, symptoms TEXT, diagnosis TEXT, testsRecommended TEXT, doctorNotes TEXT,
      checked INTEGER NOT NULL DEFAULT 0)''');
    b.execute('CREATE INDEX idx_patients_queue ON patients(status, checked)');
    b.execute('''CREATE TABLE doctors (
      doctorId INTEGER PRIMARY KEY AUTOINCREMENT, doctorName TEXT NOT NULL, qualification TEXT, specialization TEXT,
      gender TEXT, experience INTEGER, phoneNumber TEXT, email TEXT NOT NULL UNIQUE COLLATE NOCASE,
      consultationFee REAL, availableDays TEXT, availableTime TEXT, status TEXT NOT NULL DEFAULT 'Active', photoUrl TEXT)''');
    b.execute('CREATE TABLE categories (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL)');
    b.execute('CREATE TABLE sections (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL)');
    b.execute('''CREATE TABLE items (
      itemId INTEGER PRIMARY KEY AUTOINCREMENT, itemName TEXT NOT NULL,
      categoryId INTEGER REFERENCES categories(id) ON DELETE SET NULL,
      sectionId INTEGER REFERENCES sections(id) ON DELETE SET NULL,
      currentStock INTEGER NOT NULL DEFAULT 0 CHECK (currentStock >= 0))''');
    b.execute('''CREATE TABLE patientMedicines (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      patientId INTEGER NOT NULL REFERENCES patients(patientId) ON DELETE CASCADE,
      itemId INTEGER NOT NULL, quantity INTEGER NOT NULL CHECK (quantity > 0))''');
    b.execute('CREATE INDEX idx_pm_patient ON patientMedicines(patientId)');
    b.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT)');
    for (final r in roleNames) {
      b.insert('roles', {'name': r});
    }
    await b.commit(noResult: true);
  }
}
