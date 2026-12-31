import '../firebase/refs.dart';

/// Seasons with a ready look (emoji + colors). `custom` = anything else.
const greetingSeasons = ['ramadan', 'eid_fitr', 'eid_adha', 'new_year', 'mawlid', 'hijri', 'custom'];

String seasonEmoji(String s) => switch (s) {
      'ramadan' => '🌙',
      'eid_fitr' => '🎉',
      'eid_adha' => '🐑',
      'new_year' => '🎆',
      'mawlid' => '🕌',
      'hijri' => '🌙',
      _ => '💐',
    };

/// A greeting shown once when people open the app during [startsAt]..[endsAt].
/// scope `platform` (platform owner → everybody) or `apartment` (manager → his apartment).
class Greeting {
  final String id;
  final String scope;
  final String? apartmentId;
  final String season;
  final String title;
  final String message;
  final String? imageId;
  final String? audioId;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final bool active;
  final String createdById;
  final String createdByName;
  final DateTime? createdAt;

  const Greeting({
    required this.id,
    this.scope = 'apartment',
    this.apartmentId,
    this.season = 'custom',
    this.title = '',
    this.message = '',
    this.imageId,
    this.audioId,
    this.startsAt,
    this.endsAt,
    this.active = true,
    this.createdById = '',
    this.createdByName = '',
    this.createdAt,
  });

  bool get isPlatform => scope == 'platform';

  bool liveAt(DateTime now) {
    if (!active) return false;
    if (startsAt != null && now.isBefore(startsAt!)) return false;
    if (endsAt != null && now.isAfter(endsAt!)) return false;
    return true;
  }

  /// Should [aptId]'s people see it?
  bool isFor(String? aptId) => isPlatform || (aptId != null && apartmentId == aptId);

  factory Greeting.fromMap(Map<String, dynamic> m, String id) => Greeting(
        id: id,
        scope: F.str(m['scope'], 'apartment'),
        apartmentId: m['apartmentId'] as String?,
        season: F.str(m['season'], 'custom'),
        title: F.str(m['title']),
        message: F.str(m['message']),
        imageId: m['imageId'] as String?,
        audioId: m['audioId'] as String?,
        startsAt: F.date(m['startsAt']),
        endsAt: F.date(m['endsAt']),
        active: m['active'] != false,
        createdById: F.str(m['createdById']),
        createdByName: F.str(m['createdByName']),
        createdAt: F.date(m['createdAt']),
      );
}
