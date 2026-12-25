enum QuickRating { loved, meh, disliked }

extension QuickRatingX on QuickRating {
  String get emoji => switch (this) {
        QuickRating.loved => '👍',
        QuickRating.meh => '😐',
        QuickRating.disliked => '👎',
      };

  String get label => switch (this) {
        QuickRating.loved => 'Loved',
        QuickRating.meh => 'Meh',
        QuickRating.disliked => 'Dislike',
      };

  static QuickRating? fromName(String? name) {
    for (final rating in QuickRating.values) {
      if (rating.name == name) return rating;
    }
    return null;
  }
}
