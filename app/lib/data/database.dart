import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/note_chunk.dart';
import '../models/paper.dart';
import '../models/question.dart';
import '../models/subject.dart';
import '../models/syllabus.dart';

/// Everything lives on the phone. Nested data (papers, syllabus) is JSON.
class AppDatabase {
  AppDatabase._(this._db);
  final Database _db;

  static Future<AppDatabase> open() async {
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, 'repeatx.db'),
      version: 3,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) async {
        await _createV1(db);
        await _createV2(db);
        await _createV3(db);
      },
      onUpgrade: (db, from, to) async {
        if (from < 2) await _createV2(db);
        if (from < 3) await _createV3(db);
      },
    );
    return AppDatabase._(db);
  }

  static Future<void> _createV1(Database db) async {
    await db.execute('''
      CREATE TABLE subjects(
        id TEXT PRIMARY KEY, name TEXT NOT NULL, codes TEXT,
        semester INTEGER, created_at INTEGER NOT NULL)''');
    await db.execute('''
      CREATE TABLE source_files(
        id TEXT PRIMARY KEY, subject_id TEXT NOT NULL, kind TEXT NOT NULL,
        path TEXT NOT NULL, original_name TEXT, unit_hint INTEGER,
        paper_id TEXT, status TEXT NOT NULL, meta TEXT,
        FOREIGN KEY(subject_id) REFERENCES subjects(id) ON DELETE CASCADE)''');
    await db.execute('''
      CREATE TABLE questions(
        id TEXT PRIMARY KEY, subject_id TEXT NOT NULL, json TEXT NOT NULL,
        reviewed INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY(subject_id) REFERENCES subjects(id) ON DELETE CASCADE)''');
  }

  static Future<void> _createV2(Database db) async {
    await db.execute('''
      CREATE TABLE papers(
        id TEXT PRIMARY KEY, subject_id TEXT NOT NULL, json TEXT NOT NULL,
        reviewed INTEGER NOT NULL DEFAULT 0, duplicate_of TEXT,
        FOREIGN KEY(subject_id) REFERENCES subjects(id) ON DELETE CASCADE)''');
    await db.execute('''
      CREATE TABLE syllabi(
        subject_id TEXT PRIMARY KEY, json TEXT NOT NULL,
        FOREIGN KEY(subject_id) REFERENCES subjects(id) ON DELETE CASCADE)''');
  }

  static Future<void> _createV3(Database db) async {
    await db.execute('''
      CREATE TABLE note_chunks(
        id TEXT PRIMARY KEY, subject_id TEXT NOT NULL, file_name TEXT NOT NULL,
        location TEXT NOT NULL, text TEXT NOT NULL, unit INTEGER, heading TEXT,
        ord INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY(subject_id) REFERENCES subjects(id) ON DELETE CASCADE)''');
    await db.execute('CREATE INDEX note_chunks_subject ON note_chunks(subject_id)');
  }

  // Notes

  Future<List<NoteChunk>> noteChunks(String subjectId) async {
    final rows = await _db.query('note_chunks', where: 'subject_id = ?', whereArgs: [subjectId], orderBy: 'file_name, ord');
    return rows.map(NoteChunk.fromRow).toList();
  }

  /// Replaces every chunk of one file, so re-importing a file never duplicates it.
  Future<void> replaceNoteChunks(String subjectId, String fileName, List<NoteChunk> chunks) async {
    await _db.transaction((txn) async {
      await txn.delete('note_chunks', where: 'subject_id = ? AND file_name = ?', whereArgs: [subjectId, fileName]);
      final batch = txn.batch();
      for (final c in chunks) {
        batch.insert('note_chunks', c.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  // Subjects

  Future<List<Subject>> subjects() async {
    final rows = await _db.query('subjects', orderBy: 'created_at ASC');
    return rows.map(Subject.fromRow).toList();
  }

  Future<void> upsertSubject(Subject s) =>
      _db.insert('subjects', s.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);

  /// Removes the subject and everything stored under it.
  Future<void> deleteSubject(String id) async {
    for (final t in const ['questions', 'papers', 'syllabi', 'note_chunks', 'source_files']) {
      await _db.delete(t, where: 'subject_id = ?', whereArgs: [id]);
    }
    await _db.delete('subjects', where: 'id = ?', whereArgs: [id]);
  }

  // Files the student added (what each one produced).

  Future<void> recordSource({
    required String subjectId,
    required String name,
    required String kind,
    String? refId,
    required String summary,
    int questionCount = 0,
  }) =>
      _db.insert(
        'source_files',
        {
          'id': '$subjectId|$name',
          'subject_id': subjectId,
          'kind': kind,
          'path': name,
          'original_name': name,
          'paper_id': refId,
          'status': 'done',
          'meta': jsonEncode({'summary': summary, 'questions': questionCount, 'added': DateTime.now().toIso8601String()}),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<List<SourceFile>> sourceFiles(String subjectId) async {
    final rows = await _db.query('source_files', where: 'subject_id = ?', whereArgs: [subjectId]);
    return [
      for (final r in rows)
        SourceFile(
          id: r['id'] as String,
          name: r['original_name'] as String? ?? r['path'] as String,
          kind: r['kind'] as String,
          refId: r['paper_id'] as String?,
          meta: r['meta'] == null ? const {} : (jsonDecode(r['meta'] as String) as Map<String, Object?>),
        ),
    ]..sort((a, b) => (b.meta['added'] as String? ?? '').compareTo(a.meta['added'] as String? ?? ''));
  }

  /// Removes a file and everything that came from it.
  Future<void> deleteSource(String subjectId, SourceFile f) async {
    final ref = f.refId;
    if (ref != null) {
      await _db.delete('papers', where: 'id = ?', whereArgs: [ref]);
      await deletePaperQuestions(ref);
    }
    if (f.kind == 'syllabus') await _db.delete('syllabi', where: 'subject_id = ?', whereArgs: [subjectId]);
    await _db.delete('note_chunks', where: 'subject_id = ? AND file_name = ?', whereArgs: [subjectId, f.name]);
    await _db.delete('source_files', where: 'id = ?', whereArgs: [f.id]);
  }

  Future<void> deletePaperQuestions(String paperId) =>
      _db.delete('questions', where: 'id LIKE ?', whereArgs: ['$paperId/%']);

  // Syllabus

  Future<Syllabus?> syllabus(String subjectId) async {
    final rows = await _db.query('syllabi', where: 'subject_id = ?', whereArgs: [subjectId]);
    if (rows.isEmpty) return null;
    return Syllabus.fromJson(jsonDecode(rows.first['json'] as String) as Map<String, Object?>);
  }

  Future<void> saveSyllabus(String subjectId, Syllabus s) => _db.insert(
        'syllabi',
        {'subject_id': subjectId, 'json': jsonEncode(s.toJson())},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  // Papers

  Future<List<Paper>> papers(String subjectId, {bool includeDuplicates = false}) async {
    final rows = await _db.query(
      'papers',
      where: includeDuplicates ? 'subject_id = ?' : 'subject_id = ? AND duplicate_of IS NULL',
      whereArgs: [subjectId],
    );
    return rows
        .map((r) => Paper.fromJson(jsonDecode(r['json'] as String) as Map<String, Object?>))
        .toList();
  }

  Future<void> savePaper(Paper paper, {bool reviewed = false, String? duplicateOf}) => _db.insert(
        'papers',
        {
          'id': paper.id,
          'subject_id': paper.subjectId,
          'json': jsonEncode(paper.toJson()),
          'reviewed': reviewed ? 1 : 0,
          'duplicate_of': duplicateOf,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  // Questions (reviewed, ready for analysis)

  Future<List<Question>> questions(String subjectId) async {
    final rows = await _db.query('questions', where: 'subject_id = ?', whereArgs: [subjectId]);
    return rows
        .map((r) => Question.fromJson(jsonDecode(r['json'] as String) as Map<String, Object?>))
        .toList();
  }

  Future<void> saveQuestions(String subjectId, List<Question> qs) async {
    final batch = _db.batch();
    for (final q in qs) {
      batch.insert(
        'questions',
        {'id': q.id, 'subject_id': subjectId, 'json': jsonEncode(q.toJson()), 'reviewed': 1},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }
}

class SourceFile {
  const SourceFile({required this.id, required this.name, required this.kind, this.refId, this.meta = const {}});
  final String id;
  final String name;
  final String kind;
  final String? refId;
  final Map<String, Object?> meta;
  String get summary => meta['summary'] as String? ?? '';
}
