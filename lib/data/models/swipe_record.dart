import 'media_item.dart';
import 'quick_rating.dart';
import 'swipe_action.dart';

class SwipeRecord {
  const SwipeRecord({
    required this.mediaId,
    required this.action,
    required this.timestamp,
    this.quickRating,
    this.snoozedUntil,
  });

  final String mediaId;
  final SwipeAction action;
  final QuickRating? quickRating;
  final DateTime timestamp;
  final DateTime? snoozedUntil;

  /// A snoozed title is hidden until [snoozedUntil]; after that it may return.
  bool isSnoozeActive(DateTime now) =>
      action == SwipeAction.snoozed &&
      snoozedUntil != null &&
      snoozedUntil!.isAfter(now);

  /// Keeps everything except the rating, which is replaced (null clears it).
  SwipeRecord withRating(QuickRating? rating) => SwipeRecord(
        mediaId: mediaId,
        action: action,
        timestamp: timestamp,
        quickRating: rating,
        snoozedUntil: snoozedUntil,
      );

  Map<String, dynamic> toJson() => {
        'mediaId': mediaId,
        'action': action.name,
        'quickRating': quickRating?.name,
        'timestamp': timestamp.toIso8601String(),
        'snoozedUntil': snoozedUntil?.toIso8601String(),
      };
}

/// A swipe record together with a snapshot of the title it refers to, so the
/// watchlist and history work even when the catalogue source changes.
class LibraryEntry {
  const LibraryEntry({
    required this.record,
    required this.item,
    this.itemFetchedAt,
  });

  final SwipeRecord record;
  final MediaItem item;

  /// When [item] was last read from the catalogue. Null on entries created
  /// before this was tracked; [snapshotTime] covers that case.
  final DateTime? itemFetchedAt;

  /// When the stored copy of the title dates from.
  DateTime get snapshotTime => itemFetchedAt ?? record.timestamp;

  Map<String, dynamic> toJson() => {
        ...record.toJson(),
        'media': item.toJson(),
      };
}
