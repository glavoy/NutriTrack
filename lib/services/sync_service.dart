import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:uuid/uuid.dart';
import '../models/models.dart';
import 'supabase_service.dart';
import 'local_database.dart';

class SyncService {
  static final SyncService _instance = SyncService._internal();
  factory SyncService() => _instance;
  SyncService._internal();

  final _supabase = SupabaseService();
  final _local = LocalDatabase.instance;
  final _uuid = const Uuid();

  bool _isSyncing = false;

  Future<bool> isOnline() async {
    final result = await Connectivity().checkConnectivity();
    return !result.contains(ConnectivityResult.none);
  }

  // ==================== FOODS ====================

  Future<List<Food>> getFoods() async {
    if (await isOnline()) {
      try {
        final foods = await _supabase.getFoods();
        if (foods.isNotEmpty) {
          try {
            await _local.cacheFoods(foods);
          } catch (_) {
            // A cache write failure should not hide a successful Supabase read.
          }
        }
        return foods;
      } catch (e) {
        // If Supabase fails, fall back to whatever is in the local cache
        final cached = await _local.getCachedFoods();
        if (cached.isEmpty) rethrow; // If both fail, show the error
        return cached;
      }
    } else {
      return await _local.getCachedFoods();
    }
  }

  Future<void> addFood(Food food) async {
    // Optimistic update could go here, but for now we'll stick to online-first for foods
    // since we want the ID from Supabase.
    // However, if we want offline support, we'd generate a local ID.
    // Let's assume online for management for now, but handle the sync properly.

    if (await isOnline()) {
      await _supabase.addFood(food);
      // We don't need to manually update cache here because invalidating the provider
      // will trigger getFoods() which refreshes the cache.
    } else {
      throw Exception('Must be online to manage foods');
    }
  }

  Future<void> updateFood(Food food) async {
    if (await isOnline()) {
      await _supabase.updateFood(food);
    } else {
      throw Exception('Must be online to manage foods');
    }
  }

  Future<void> deleteFood(String id) async {
    if (await isOnline()) {
      await _supabase.deleteFood(id);
    } else {
      throw Exception('Must be online to manage foods');
    }
  }

  Future<int> recalculateEntriesForFood(Food food) async {
    final foodId = food.id;
    if (foodId == null) {
      throw ArgumentError('Food must have an id before entries can be updated');
    }
    if (!await isOnline()) {
      throw Exception('Must be online to recalculate logged entries');
    }

    // Upload offline changes first, so they are recalculated rather than
    // overwritten by the server's older copies.
    await syncPendingEntries();

    final entries = await _supabase.getEntriesForFood(foodId);
    await _local.saveEntriesLocally(entries, isSynced: true);
    if (entries.isEmpty) return 0;

    final recalculatedEntries = entries.map((entry) {
      final nutrients = food.scaledNutrients(entry.quantity);
      return entry.copyWith(
        foodName: food.name,
        unit: food.unit,
        calories: nutrients['calories'],
        fat: nutrients['fat'],
        saturatedFat: nutrients['saturatedFat'],
        carbs: nutrients['carbs'],
        fiber: nutrients['fiber'],
        sugar: nutrients['sugar'],
        protein: nutrients['protein'],
        sodium: nutrients['sodium'],
        potassium: nutrients['potassium'],
        calcium: nutrients['calcium'],
        iron: nutrients['iron'],
        magnesium: nutrients['magnesium'],
        cholesterol: nutrients['cholesterol'],
      );
    }).toList();

    await _supabase.updateEntries(recalculatedEntries);
    await _local.saveEntriesLocally(recalculatedEntries, isSynced: true);

    return recalculatedEntries.length;
  }
  // ==================== ENTRIES ====================

  Future<List<Entry>> getEntriesForDate(DateTime date) async {
    if (await isOnline()) {
      try {
        // Push local changes first so the server view includes them.
        await syncPendingEntries();

        final entries = await _supabase.getEntriesForDate(date);
        // Refresh the cache without dropping changes that still failed to
        // sync; the local copy is then the merged view to show.
        await _local.replaceSyncedEntries(date, date, entries);
      } catch (e) {
        // Fall through to the local copy.
      }
    }
    return await _local.getLocalEntriesForDate(date);
  }

  Future<Entry> addEntry(Entry entry) async {
    // Generate local ID if needed
    final entryWithId =
        entry.id == null ? entry.copyWith(id: _uuid.v4()) : entry;

    if (await isOnline()) {
      try {
        final savedEntry = await _supabase.addEntry(entryWithId);
        await _local.saveEntryLocally(savedEntry, isSynced: true);
        return savedEntry;
      } catch (e) {
        await _local.saveEntryLocally(entryWithId, isSynced: false);
        throw Exception(
          'Entry saved locally, but could not sync to Supabase: $e',
        );
      }
    } else {
      // Save locally for later sync
      await _local.saveEntryLocally(entryWithId, isSynced: false);
      return entryWithId;
    }
  }

  Future<void> deleteEntry(String id) async {
    await _local.deleteLocalEntry(id);

    if (await isOnline()) {
      try {
        // Deleting an id that never reached the server is a harmless no-op.
        await _supabase.deleteEntry(id);
        return;
      } catch (e) {
        // Fall through and retry later.
      }
    }
    // Offline (or the request failed): remember to delete it on the server.
    await _local.queueEntryDelete(id);
  }

  Future<Entry> updateEntry(Entry entry) async {
    if (await isOnline()) {
      try {
        await _supabase.updateEntry(entry);
        await _local.saveEntryLocally(entry, isSynced: true);
        return entry;
      } catch (e) {
        // Save locally for later sync
        await _local.saveEntryLocally(entry, isSynced: false);
        return entry;
      }
    } else {
      // Save locally for later sync
      await _local.saveEntryLocally(entry, isSynced: false);
      return entry;
    }
  }

  /// Food ids most often logged for [meal] in the last [days] days, most
  /// frequent first.
  Future<List<String>> getFrequentFoodIds(Meal meal, {int days = 90}) async {
    final now = DateTime.now();
    final since = DateTime(now.year, now.month, now.day - days);

    List<String> foodIds;
    try {
      if (!await isOnline()) throw Exception('offline');
      foodIds = await _supabase.getFoodIdsForMeal(meal, since);
    } catch (_) {
      // Offline (or Supabase failed): use whatever entries are cached locally.
      final local = await _local.getLocalEntriesForDateRange(since, now);
      foodIds = local
          .where((e) => e.meal == meal)
          .map((e) => e.foodId)
          .whereType<String>()
          .toList();
    }

    return rankByFrequency(foodIds);
  }

  // ==================== SYNC ====================

  Future<void> syncPendingEntries() async {
    if (_isSyncing) return;
    if (!await isOnline()) return;

    _isSyncing = true;

    try {
      // Deletes first, so a deleted entry is never re-uploaded.
      for (final id in await _local.getPendingEntryDeletes()) {
        try {
          await _supabase.deleteEntry(id);
          await _local.clearPendingEntryDelete(id);
        } catch (e) {
          // Try again later.
        }
      }

      // Upsert, not insert: an unsynced entry may be a new entry or an
      // offline edit (quantity, meal) of one the server already has.
      final unsyncedEntries = await _local.getUnsyncedEntries();
      for (final entry in unsyncedEntries) {
        try {
          await _supabase.upsertEntry(entry);
          await _local.markEntrySynced(entry.id!);
        } catch (e) {
          // Skip this entry, try again later.
        }
      }
    } finally {
      _isSyncing = false;
    }
  }

  // ==================== USER TARGETS ====================

  Future<UserTargets> getUserTargets() async {
    if (await isOnline()) {
      try {
        final targets = await _supabase.getUserTargets();
        await _local.cacheUserTargets(targets);
        return targets;
      } catch (e) {
        final cached = await _local.getCachedUserTargets();
        return cached ?? UserTargets.defaultTargets();
      }
    } else {
      final cached = await _local.getCachedUserTargets();
      return cached ?? UserTargets.defaultTargets();
    }
  }

  Future<void> updateUserTargets(UserTargets targets) async {
    await _local.cacheUserTargets(targets);

    if (await isOnline()) {
      try {
        await _supabase.updateUserTargets(targets);
      } catch (e) {
        // Saved locally, will sync later
      }
    }
  }

  // ==================== USER NOTES ====================

  Future<UserNote> getUserNote() async {
    final cached = await _local.getCachedUserNote();

    if (await isOnline()) {
      try {
        if (cached != null && !cached.isSynced) {
          final syncedNote = await _supabase.updateUserNote(cached);
          await _local.cacheUserNote(syncedNote, isSynced: true);
          return syncedNote.copyWith(isSynced: true);
        }

        final remoteNote = await _supabase.getUserNote();
        if (cached == null ||
            remoteNote.updatedAt.isAfter(cached.updatedAt) ||
            cached.isSynced) {
          await _local.cacheUserNote(remoteNote, isSynced: true);
          return remoteNote.copyWith(isSynced: true);
        }
      } catch (e) {
        if (cached != null) return cached;
        rethrow;
      }
    }

    return cached ?? UserNote.empty();
  }

  Future<UserNote> updateUserNote(String noteText) async {
    final localNote = UserNote(
      note: noteText,
      updatedAt: DateTime.now().toUtc(),
      isSynced: false,
    );

    await _local.cacheUserNote(localNote, isSynced: false);

    if (await isOnline()) {
      try {
        final syncedNote = await _supabase.updateUserNote(localNote);
        await _local.cacheUserNote(syncedNote, isSynced: true);
        return syncedNote.copyWith(isSynced: true);
      } catch (e) {
        throw Exception(
            'Note saved locally, but could not sync to Supabase: $e');
      }
    }

    return localNote;
  }

  // ==================== HISTORY ====================

  Future<Map<DateTime, double>> getCalorieHistory(int days) async {
    final endDate = DateTime.now();
    final startDate = endDate.subtract(Duration(days: days));

    return getNutrientHistoryForRange(startDate, endDate, 'calories');
  }

  Future<Map<DateTime, double>> getCalorieHistoryForRange(
    DateTime startDate,
    DateTime endDate,
  ) async {
    return getNutrientHistoryForRange(startDate, endDate, 'calories');
  }

  Future<Map<DateTime, double>> getNutrientHistoryForRange(
    DateTime startDate,
    DateTime endDate,
    String nutrient,
  ) async {
    final normalizedStart =
        DateTime(startDate.year, startDate.month, startDate.day);
    final normalizedEnd = DateTime(endDate.year, endDate.month, endDate.day);

    if (await isOnline()) {
      try {
        await syncPendingEntries();

        final entries = await _supabase.getEntriesForDateRange(
          normalizedStart,
          normalizedEnd,
        );
        // Merge into the cache without losing unsynced local changes; the
        // local copy below is then the merged view.
        await _local.replaceSyncedEntries(
          normalizedStart,
          normalizedEnd,
          entries,
        );
      } catch (e) {
        // Fall through to the local copy.
      }
    }
    return _nutrientHistoryFromEntries(
      await _local.getLocalEntriesForDateRange(normalizedStart, normalizedEnd),
      nutrient,
    );
  }

  Map<DateTime, double> _nutrientHistoryFromEntries(
    List<Entry> entries,
    String nutrient,
  ) {
    final history = <DateTime, double>{};
    for (final entry in entries) {
      final dateOnly =
          DateTime(entry.date.year, entry.date.month, entry.date.day);
      history[dateOnly] =
          (history[dateOnly] ?? 0) + _entryNutrientValue(entry, nutrient);
    }
    return history;
  }

  double _entryNutrientValue(Entry entry, String nutrient) {
    switch (nutrient) {
      case 'calories':
        return entry.calories;
      case 'fat':
        return entry.fat;
      case 'saturatedFat':
        return entry.saturatedFat;
      case 'carbs':
        return entry.carbs;
      case 'fiber':
        return entry.fiber;
      case 'sugar':
        return entry.sugar;
      case 'protein':
        return entry.protein;
      case 'sodium':
        return entry.sodium;
      case 'potassium':
        return entry.potassium;
      case 'calcium':
        return entry.calcium;
      case 'iron':
        return entry.iron;
      case 'magnesium':
        return entry.magnesium;
      case 'cholesterol':
        return entry.cholesterol;
      default:
        return 0;
    }
  }
}

/// Unique ids ordered by how often they occur, most frequent first. Ties keep
/// the order in which each id first appeared.
List<String> rankByFrequency(Iterable<String> ids) {
  final counts = <String, int>{};
  for (final id in ids) {
    counts[id] = (counts[id] ?? 0) + 1;
  }
  final ranked = counts.keys.toList();
  final firstSeen = {for (var i = 0; i < ranked.length; i++) ranked[i]: i};
  ranked.sort((a, b) {
    final byCount = counts[b]!.compareTo(counts[a]!);
    return byCount != 0 ? byCount : firstSeen[a]!.compareTo(firstSeen[b]!);
  });
  return ranked;
}
