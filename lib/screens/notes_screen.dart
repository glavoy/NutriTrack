import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/providers.dart';

class NotesScreen extends ConsumerStatefulWidget {
  const NotesScreen({super.key});

  @override
  ConsumerState<NotesScreen> createState() => _NotesScreenState();
}

enum _SaveStatus { idle, unsaved, saving, saved, savedLocally }

class _NotesScreenState extends ConsumerState<NotesScreen>
    with WidgetsBindingObserver {
  /// How long typing must pause before the note is saved automatically.
  static const _autoSaveDelay = Duration(milliseconds: 1500);

  final _controller = TextEditingController();
  bool _hasLoadedInitialNote = false;

  /// Text last handed to a save (or loaded), to skip saves with no change.
  String _lastSavedText = '';
  Timer? _debounce;

  /// Saves run one after another so an older save can never finish last.
  Future<void> _saveChain = Future.value();
  _SaveStatus _status = _SaveStatus.idle;

  // Captured up front so a final save can still run while the screen closes.
  late final UserNoteNotifier _noteNotifier;

  @override
  void initState() {
    super.initState();
    _noteNotifier = ref.read(userNoteNotifierProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    // Save anything typed since the last save when leaving the screen.
    _saveNow(fromDispose: true);
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The app may be killed in the background: save before that happens.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _debounce?.cancel();
      _saveNow();
    }
  }

  void _loadInitialNote(String text) {
    if (_hasLoadedInitialNote) return;
    _controller.text = text;
    _lastSavedText = text;
    _hasLoadedInitialNote = true;
  }

  void _onChanged(String _) {
    if (!_hasLoadedInitialNote) return;
    _debounce?.cancel();
    _debounce = Timer(_autoSaveDelay, _saveNow);
    if (_status != _SaveStatus.unsaved) {
      setState(() => _status = _SaveStatus.unsaved);
    }
  }

  /// Queues a save of the current text if it changed. Returns when it is done.
  Future<void> _saveNow({bool fromDispose = false}) {
    if (!_hasLoadedInitialNote) return _saveChain;
    final text = _controller.text;
    if (text == _lastSavedText) {
      if (!fromDispose && _status == _SaveStatus.unsaved) {
        setState(() => _status = _SaveStatus.saved);
      }
      return _saveChain;
    }
    _lastSavedText = text;

    if (!fromDispose) setState(() => _status = _SaveStatus.saving);

    _saveChain = _saveChain.then((_) async {
      final synced = await _noteNotifier.saveNote(text);
      if (!mounted) return;
      // Only report if nothing newer was typed meanwhile.
      if (_controller.text == text) {
        setState(() {
          _status = synced ? _SaveStatus.saved : _SaveStatus.savedLocally;
        });
      }
    });
    return _saveChain;
  }

  Future<void> _saveFromButton() async {
    _debounce?.cancel();
    await _saveNow();
    if (!mounted) return;

    final message = _status == _SaveStatus.savedLocally
        ? 'Note saved on this phone; it will sync when online'
        : 'Note saved';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String? get _statusText {
    switch (_status) {
      case _SaveStatus.idle:
        return null;
      case _SaveStatus.unsaved:
        return 'Editing…';
      case _SaveStatus.saving:
        return 'Saving…';
      case _SaveStatus.saved:
        return 'Saved';
      case _SaveStatus.savedLocally:
        return 'Saved on phone · will sync when online';
    }
  }

  @override
  Widget build(BuildContext context) {
    final noteAsync = ref.watch(userNoteProvider);
    final isSaving = _status == _SaveStatus.saving;

    ref.listen(userNoteProvider, (previous, next) {
      next.whenData((note) => _loadInitialNote(note.note));
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notes'),
        actions: [
          IconButton(
            icon: isSaving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save),
            onPressed: isSaving ? null : _saveFromButton,
            tooltip: 'Save',
          ),
        ],
      ),
      body: noteAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Could not load notes: $error'),
          ),
        ),
        data: (note) {
          _loadInitialNote(note.note);
          final statusText = _statusText;

          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    minLines: null,
                    maxLines: null,
                    expands: true,
                    keyboardType: TextInputType.multiline,
                    textAlignVertical: TextAlignVertical.top,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      hintText: 'Write a note...',
                    ),
                    onChanged: _onChanged,
                  ),
                ),
                SizedBox(
                  height: 24,
                  child: statusText == null
                      ? null
                      : Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            statusText,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[600],
                            ),
                          ),
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
