import 'db.dart';
import 'gemini.dart';
import 'models.dart';
import 'parse.dart';

/// Mengirim entry yang menunggu ke AI, satu per satu.
class EntryQueue {
  EntryQueue({required this.store, required this.getKey, required this.read, required this.readPhoto, this.onResult});

  final Store store;
  final Future<String?> Function() getKey;
  final Reader read;
  final Future<String> Function(String name) readPhoto;
  final void Function(int entryId, EntryStatus outcome)? onResult;

  Future<void>? _running;
  bool _again = false;

  /// Panggilan saat antrean berjalan meminta satu putaran lagi.
  Future<void> process() {
    if (_running != null) _again = true;
    return _running ??= _loop().whenComplete(() => _running = null);
  }

  Future<void> _loop() async {
    do {
      _again = false;
      for (final entry in await store.listPending()) {
        if (!await _handle(entry)) return;
      }
    } while (_again);
  }

  /// False kalau entry berikutnya pasti gagal juga.
  Future<bool> _handle(Entry entry) async {
    // Bisa sudah dihapus atau diisi manual selagi menunggu giliran.
    if ((await store.getEntry(entry.id))?.status != EntryStatus.pending) return true;
    final key = await getKey();
    if (key == null) {
      await store.setPendingError(ReadError.key);
      return false;
    }
    String? photo;
    if (entry.photo case final name?) {
      try {
        photo = await readPhoto(name);
      } on Exception {
        await _review(entry.id, const Decision(txs: [], reasons: [ReviewReason.unreadable]));
        return true;
      }
    }
    final ctx = await store.parseContext(entry.createdAt);
    final result = await read(key: key, text: entry.rawText, photoBase64: photo, ctx: ctx);
    switch (result.error) {
      case ReadError.offline || ReadError.quota || ReadError.key:
        await store.setPendingError(result.error!);
        return false;
      case ReadError.server:
        await store.setError(entry.id, ReadError.server);
        return true;
      case ReadError.badOutput:
        // Kalau dibiarkan pending, jatah AI habis untuk entry yang sama.
        await _review(entry.id, const Decision(txs: [], reasons: [ReviewReason.unreadable]));
        return true;
      case null:
        final decision = decide(entry.rawText, entry.photo != null, result.parsed!, ctx);
        if (decision.reasons.isNotEmpty) {
          await _review(entry.id, decision);
        } else if (await store.saveEntry(entry.id, decision.txs, onlyIfPending: true)) {
          onResult?.call(entry.id, EntryStatus.done);
        }
        return true;
    }
  }

  Future<void> _review(int id, Decision decision) async {
    if (await store.setReview(id, decision)) onResult?.call(id, EntryStatus.review);
  }
}
