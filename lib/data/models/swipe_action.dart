enum SwipeAction { watched, notInterested, snoozed, saved }

extension SwipeActionX on SwipeAction {
  String get label => switch (this) {
        SwipeAction.watched => 'Watched',
        SwipeAction.notInterested => 'Not interested',
        SwipeAction.snoozed => 'Skipped for now',
        SwipeAction.saved => 'Saved',
      };

  static SwipeAction fromName(String? name) => SwipeAction.values.firstWhere(
        (a) => a.name == name,
        orElse: () => SwipeAction.snoozed,
      );
}
