import '../firebase/refs.dart';

/// One of our works (`portfolio_projects`), shared with the team portfolio
/// website (amm-team.web.app): what is added here shows there too.
class TeamProject {
  final String id;
  final String title;
  final String titleEn;
  final String desc;
  final String descEn;
  final List<String> tech;
  /// main link (store page, website ...)
  final String link;
  /// extra links: same format as team links (github:user, or a URL)
  final List<String> links;
  /// photos as base64 JPEG (first = cover, also written to `image` for the website)
  final List<String> images;
  final String whatsapp;
  final String phone;
  final String email;
  final int order;
  final bool visible;

  const TeamProject({
    required this.id,
    required this.title,
    this.titleEn = '',
    this.desc = '',
    this.descEn = '',
    this.tech = const [],
    this.link = '',
    this.links = const [],
    this.images = const [],
    this.whatsapp = '',
    this.phone = '',
    this.email = '',
    this.order = 0,
    this.visible = true,
  });

  String get cover => images.isEmpty ? '' : images.first;

  factory TeamProject.fromMap(Map<String, dynamic> m, String id) {
    final imgs = [for (final x in (m['images'] as List? ?? const [])) x.toString()];
    final single = F.str(m['image']);
    return TeamProject(
      id: id,
      title: F.str(m['title']),
      titleEn: F.str(m['titleEn']),
      desc: F.str(m['desc']),
      descEn: F.str(m['descEn']),
      tech: [for (final x in (m['tech'] as List? ?? const [])) x.toString()],
      link: F.str(m['link']),
      links: [for (final x in (m['links'] as List? ?? const [])) x.toString()],
      images: imgs.isEmpty && single.isNotEmpty ? [single] : imgs,
      whatsapp: F.str(m['whatsapp']),
      phone: F.str(m['phone']),
      email: F.str(m['email']),
      order: (m['order'] as num?)?.toInt() ?? 0,
      visible: m['visible'] != false,
    );
  }

  Map<String, dynamic> toMap() => {
    'title': title.trim(),
    'titleEn': titleEn.trim(),
    'desc': desc.trim(),
    'descEn': descEn.trim(),
    'tech': tech,
    'link': link.trim(),
    'links': links,
    'images': images,
    // the website shows one cover image
    'image': cover.isEmpty ? null : cover,
    'whatsapp': whatsapp.trim(),
    'phone': phone.trim(),
    'email': email.trim(),
    'order': order,
    'visible': visible,
  };
}
