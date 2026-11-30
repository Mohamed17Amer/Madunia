import '../firebase/refs.dart';

/// `developers/{id}`: one member of the development team (managed by the
/// platform owner, shown to everyone).
class Developer {
  final String id;
  final String name;
  final String role;
  final String bio;
  final String whatsapp; // full number with country code
  final String email;
  final String phone;
  final List<String> links; // full URLs or "github:user", "linkedin:user", ...
  final String? photoB64; // small JPEG, base64
  final int order;
  final bool visible;
  /// Work split: which team the member is in (Frontend, Backend, Design...)
  /// and what they are responsible for.
  final String team;
  final List<String> tasks;

  const Developer({
    required this.id,
    required this.name,
    this.role = '',
    this.bio = '',
    this.whatsapp = '',
    this.email = '',
    this.phone = '',
    this.links = const [],
    this.photoB64,
    this.order = 0,
    this.visible = true,
    this.team = '',
    this.tasks = const [],
  });

  factory Developer.fromMap(Map<String, dynamic> m, String id) => Developer(
    id: id,
    name: F.str(m['name']),
    role: F.str(m['role']),
    bio: F.str(m['bio']),
    whatsapp: F.str(m['whatsapp']),
    email: F.str(m['email']),
    phone: F.str(m['phone']),
    links: F.strList(m['links']),
    photoB64: F.strOrNull(m['photo']),
    order: F.integer(m['order']),
    visible: F.boolean(m['visible'], true),
    team: F.str(m['team']),
    tasks: F.strList(m['tasks']),
  );

  Map<String, dynamic> toMap() => {
    'name': name.trim(),
    'role': role.trim(),
    'bio': bio.trim(),
    'whatsapp': whatsapp.trim(),
    'email': email.trim(),
    'phone': phone.trim(),
    'links': links.map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
    'photo': photoB64,
    'order': order,
    'visible': visible,
    'team': team.trim(),
    'tasks': tasks.map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
  };
}
