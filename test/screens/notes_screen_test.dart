import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_tracker/models/models.dart';
import 'package:nutrition_tracker/providers/providers.dart';
import 'package:nutrition_tracker/screens/notes_screen.dart';
import 'package:nutrition_tracker/services/sync_service.dart';

/// Stands in for SyncService, which needs a live Supabase client.
class _UnusedSyncService implements SyncService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _RecordingNoteNotifier extends UserNoteNotifier {
  _RecordingNoteNotifier(Ref ref) : super(_UnusedSyncService(), ref);

  final saved = <String>[];

  @override
  Future<bool> saveNote(String note) async {
    saved.add(note);
    return true;
  }
}

void main() {
  late _RecordingNoteNotifier notifier;

  Future<void> pumpNotes(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userNoteProvider.overrideWith(
            (ref) async => UserNote(note: 'old', updatedAt: DateTime(2026)),
          ),
          userNoteNotifierProvider.overrideWith((ref) {
            return notifier = _RecordingNoteNotifier(ref);
          }),
        ],
        child: const MaterialApp(home: NotesScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('auto-saves once after typing pauses', (tester) async {
    await pumpNotes(tester);
    expect(find.text('old'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'old n');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(TextField), 'old note');
    await tester.pump(const Duration(milliseconds: 500));
    expect(notifier.saved, isEmpty);
    expect(find.text('Editing…'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pump();
    expect(notifier.saved, ['old note']);
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('saves pending text when leaving the screen', (tester) async {
    await pumpNotes(tester);

    await tester.enterText(find.byType(TextField), 'typed then left');
    // Leave before the auto-save delay has passed.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    expect(notifier.saved, ['typed then left']);
  });

  testWidgets('does not save when nothing changed', (tester) async {
    await pumpNotes(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));

    expect(notifier.saved, isEmpty);
  });
}
