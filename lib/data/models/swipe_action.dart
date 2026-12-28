import 'media_type.dart';

enum SwipeAction { watched, notInterested, snoozed, saved }

extension SwipeActionX on SwipeAction {
  String get label => switch (this) {
        SwipeAction.watched => 'Watched',
        SwipeAction.notInterested => 'Not interested',
        SwipeAction.snoozed => 'Skipped for now',
        SwipeAction.saved => 'Saved',
      };

  /// The label for a title of [type]: a book is read, not watched.
  String labelFor(MediaType type) {
    if (!type.isBook) return label;
    return switch (this) {
      SwipeAction.watched => 'Read',
      SwipeAction.saved => 'Want to read',
      SwipeAction.notInterested => 'Not interested',
      SwipeAction.snoozed => 'Skipped for now',
    };
  }

  static SwipeAction fromName(String? name) => SwipeAction.values.firstWhere(
        (a) => a.name == name,
        orElse: () => SwipeAction.snoozed,
      );
}
