import 'dart:async';

import 'package:scripe_coach/core/db/app_database.dart';

/// Manages the active [AppDatabase] connection across mid-session
/// crypto-shred purges and same-process re-authentication.
///
/// Why this exists: [PurgeService.purge] closes the open [AppDatabase], wipes
/// `db_key` from `TokenVault`, and deletes `coach.db` + sidecars. Holding a
/// single static `AppDatabase` singleton inside `get_it` previously left the
/// process with a permanently closed handle when the coach signed back in
/// without killing the app. [DatabaseManager] closes cleanly during purge and
/// re-opens a freshly keyed encrypted [AppDatabase] via [ensureOpen] when a
/// session is established or resumed.
class DatabaseManager {
  DatabaseManager({required this._openDatabase});

  final Future<AppDatabase> Function() _openDatabase;
  final StreamController<AppDatabase?> _changesController =
      StreamController<AppDatabase?>.broadcast();

  AppDatabase? _current;
  Future<AppDatabase>? _inFlightOpen;
  bool _isOpen = false;
  bool _disposed = false;

  /// The currently open database instance, or `null` if closed/purged.
  AppDatabase? get currentOrNull => _isOpen ? _current : null;

  /// Whether an open database handle is currently held.
  bool get isOpen => _isOpen && _current != null;

  /// Broadcast stream emitting the new [AppDatabase] on open and `null` on
  /// close, allowing long-lived consumers such as [OutboxRepository] to
  /// rebind cleanly across purge + re-authentication cycles.
  Stream<AppDatabase?> get databaseChanges => _changesController.stream;

  /// Returns the open [AppDatabase], opening a fresh encrypted instance via
  /// the configured opener if none is open (e.g. after [PurgeService.purge]).
  ///
  /// Concurrent calls coalesce onto a single in-flight open future so two
  /// callers never open competing handles to the same SQLite file.
  Future<AppDatabase> ensureOpen() async {
    if (_disposed) {
      throw StateError('DatabaseManager has been disposed.');
    }
    if (_isOpen && _current != null) {
      return _current!;
    }
    final existingFlight = _inFlightOpen;
    if (existingFlight != null) {
      return existingFlight;
    }

    final flight = _openOnce();
    _inFlightOpen = flight;
    try {
      return await flight;
    } finally {
      if (identical(_inFlightOpen, flight)) {
        _inFlightOpen = null;
      }
    }
  }

  Future<AppDatabase> _openOnce() async {
    final db = await _openDatabase();
    if (_disposed) {
      await db.close();
      throw StateError('DatabaseManager was disposed while opening.');
    }
    _current = db;
    _isOpen = true;
    if (!_changesController.isClosed) {
      _changesController.add(db);
    }
    return db;
  }

  /// Closes the active [AppDatabase] handle (if open) and marks the manager
  /// closed so a subsequent [ensureOpen] opens a newly keyed database.
  Future<void> close() async {
    final pending = _inFlightOpen;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {
        // An in-flight open that failed leaves no handle behind to close.
      }
    }

    final db = _current;
    _current = null;
    _isOpen = false;
    if (!_changesController.isClosed) {
      _changesController.add(null);
    }
    if (db != null) {
      await db.close();
    }
  }

  /// Releases all resources when the DI container is torn down.
  Future<void> dispose() async {
    _disposed = true;
    await close();
    await _changesController.close();
  }
}
