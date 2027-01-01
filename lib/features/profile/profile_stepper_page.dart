import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/firebase/refs.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/services/activity_repo.dart';
import '../../core/services/places_repo.dart';
import '../../core/services/user_photos.dart';
import '../../core/services/users_repo.dart';
import '../../core/session/perms.dart';
import '../../core/session/session_cubit.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/usernames.dart';
import '../../core/widgets/celebration.dart';
import '../../core/widgets/image_editor.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/net_status.dart';
import '../../core/widgets/ui.dart';
import '../common/user_admin.dart';

/// Full profile in steps. Used for:
/// - my own profile (userId == null)
/// - manager / owner adding a resident (isNew) or editing one.
class ProfileStepperPage extends StatefulWidget {
  final String? userId;
  final String? aptId;
  final bool isNew;
  final UserRole newRole;
  final List<String> newBuildingIds;
  const ProfileStepperPage({
    super.key,
    this.userId,
    this.aptId,
    this.isNew = false,
    this.newRole = UserRole.resident,
    this.newBuildingIds = const [],
  });

  @override
  State<ProfileStepperPage> createState() => _ProfileStepperPageState();
}

class _ProfileStepperPageState extends State<ProfileStepperPage> {
  static const _users = UsersRepo();
  AppUser? _target;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final me = context.read<SessionCubit>().state.user;
    if (widget.isNew) {
      setState(() => _loading = false);
      return;
    }
    final id = widget.userId ?? me?.id;
    final u = id == null ? null : await _users.byId(id);
    if (mounted) {
      setState(() {
        _target = u;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<SessionCubit>().state.user;
    final title = widget.isNew
        ? context.t(widget.newRole == UserRole.resident ? 'add_resident' : 'add_account')
        : (widget.userId == null || widget.userId == me?.id
            ? context.t('my_profile')
            : context.t('edit_resident'));
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: const [ShotButton()]),
      body: _loading || me == null
          ? const LoadingView()
          : (!widget.isNew && _target == null)
              ? EmptyState(icon: Icons.person_off_rounded, title: context.t('not_found'))
              : _Form(
                  me: me,
                  target: _target,
                  aptId: widget.aptId ?? _target?.apartmentId,
                  isNew: widget.isNew,
                  newRole: widget.newRole,
                  newBuildingIds: widget.newBuildingIds,
                ),
    );
  }
}

class _Form extends StatefulWidget {
  final AppUser me;
  final AppUser? target;
  final String? aptId;
  final bool isNew;
  final UserRole newRole;
  final List<String> newBuildingIds;
  const _Form({
    required this.me,
    required this.target,
    required this.aptId,
    required this.isNew,
    required this.newRole,
    required this.newBuildingIds,
  });

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  static const _users = UsersRepo();
  int _step = 0;
  final _keys = List.generate(5, (_) => GlobalKey<FormState>());
  late final AppUser? t = widget.target;

  late final _username = TextEditingController(text: t?.uniqueName ?? '');
  late final _fullName = TextEditingController(text: t?.fullName ?? '');
  late final _phone = TextEditingController(text: t?.phoneNumber ?? '');
  late final _whatsapp = TextEditingController(text: t?.whatsapp ?? '');
  late final _email = TextEditingController(text: t?.email ?? '');
  late final _room = TextEditingController(text: t?.roomLabel ?? '');
  late final _job = TextEditingController(text: t?.job ?? '');
  late final _emName = TextEditingController(text: t?.emergencyName ?? '');
  late final _emPhone = TextEditingController(text: t?.emergencyPhone ?? '');
  late final _bio = TextEditingController(text: t?.bio ?? '');
  late DateTime? _moveIn = t?.moveInDate;
  late int? _color = t?.avatarColor;
  Uint8List? _newPhoto;
  bool _removePhoto = false;
  late UserRole _role = t?.role ?? widget.newRole;
  late bool _active = t?.active ?? true;
  late String? _aptId = t?.apartmentId ?? widget.aptId;
  late bool _livesHere = t?.livesHere ?? true;
  late final _roleTitle = TextEditingController(text: t?.roleTitle ?? '');
  late final Set<String> _perms = {...?t?.extraPerms};
  late final Set<String> _buildingIds = {...?t?.buildingIds, ...widget.newBuildingIds};
  late final Stream<List<Building>> _buildings = const PlacesRepo().watchBuildings();
  bool _busy = false;
  String? _error;

  // New accounts: username = name + 3 random characters, unique.
  String _suffix = Usernames.suffix();
  bool _manualUser = false;

  @override
  void initState() {
    super.initState();
    if (widget.isNew) _fullName.addListener(_autoUsername);
  }

  void _autoUsername() {
    if (!widget.isNew || _manualUser) return;
    final u = Usernames.make(_fullName.text, _suffix);
    if (_username.text != u) setState(() => _username.text = u);
  }

  void _newSuffix() {
    _suffix = Usernames.suffix();
    _manualUser = false;
    _autoUsername();
  }

  late final Stream<List<Apartment>> _apartments = const PlacesRepo().watchApartments();

  bool get _isSelf => !widget.isNew && t?.id == widget.me.id;
  bool get _adminStep =>
      !_isSelf && Perms.assignableRoles(widget.me).isNotEmpty;

  @override
  void dispose() {
    for (final c in [
      _username, _fullName, _phone, _whatsapp, _email, _room, _job, _emName, _emPhone, _bio,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  int get _lastStep => _adminStep ? 4 : 3;

  Future<void> _save() async {
    for (var i = 0; i <= _lastStep; i++) {
      final st = _keys[i].currentState;
      if (st != null && !st.validate()) {
        setState(() => _step = i);
        return;
      }
    }
    if (_username.text.trim().isEmpty) {
      setState(() {
        _step = 0;
        _error = context.t('v_username');
      });
      return;
    }
    if (widget.isNew && !await Net.confirmIfOffline(context)) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final fields = <String, dynamic>{
      'fullName': _fullName.text.trim(),
      'phoneNumber': _phone.text.trim(),
      'whatsapp': _whatsapp.text.trim(),
      'email': _email.text.trim(),
      'roomLabel': _room.text.trim(),
      'job': _job.text.trim(),
      'emergencyName': _emName.text.trim(),
      'emergencyPhone': _emPhone.text.trim(),
      'bio': _bio.text.trim(),
      'moveInDate': _moveIn == null ? null : Timestamp.fromDate(_moveIn!),
      'avatarColor': _color,
    };
    try {
      if (widget.isNew) {
        // Auto usernames: on a clash just pick new random letters (up to 6 tries).
        var tries = 0;
        while (!_manualUser && tries < 6 && await _users.isTaken(_username.text)) {
          tries++;
          _newSuffix();
        }
        final id = await _users.create(
          username: _username.text,
          phoneNumber: _phone.text,
          fullName: _fullName.text,
          role: _role,
          apartmentId: _role == UserRole.buildingOwner || _role == UserRole.platformOwner
              ? null
              : _aptId,
          buildingIds: _role == UserRole.buildingOwner ? _buildingIds.toList() : widget.newBuildingIds,
          roomLabel: _room.text,
        );
        await _users.update(id, {
          ...fields,
          'livesHere': _role == UserRole.manager ? _livesHere : true,
          if (_adminStep) 'roleTitle': _roleTitle.text.trim(),
          if (_adminStep) 'extraPerms': _role == UserRole.resident ? _perms.toList() : <String>[],
        });
        if (_role == UserRole.buildingOwner) await _assignBuildings(id);
        if (_newPhoto != null) await UserPhotos.set(id, _newPhoto!);
        await const ActivityRepo().log(_aptId, widget.me, 'resident_added', _username.text.trim());
      } else {
        if (_username.text.trim() != t!.uniqueName) fields['uniqueName'] = _username.text;
        if (_adminStep) {
          fields['role'] = _role.key;
          fields['active'] = _active;
          fields['livesHere'] = _role == UserRole.manager ? _livesHere : true;
          fields['roleTitle'] = _roleTitle.text.trim();
          fields['extraPerms'] = _role == UserRole.resident ? _perms.toList() : <String>[];
          if (_role == UserRole.buildingOwner && widget.me.isPlatformOwner) {
            fields['buildingIds'] = _buildingIds.toList();
            await _assignBuildings(t!.id);
          }
          if (widget.me.isBuildingOwner) fields['apartmentId'] = _aptId;
        }
        await _users.update(t!.id, fields);
        if (_newPhoto != null) {
          await UserPhotos.set(t!.id, _newPhoto!);
        } else if (_removePhoto && t!.photoRev != null) {
          await UserPhotos.remove(t!.id);
        }
        await const ActivityRepo().log(t!.apartmentId, widget.me, 'profile_edited', t!.displayName);
      }
      if (!mounted) return;
      if (widget.isNew) {
        final who = _fullName.text.trim().isNotEmpty ? _fullName.text.trim() : _username.text.trim();
        celebrate(context, context.tf('celebrate_new_person', {'name': who}), icon: Icons.person_add_alt_1_rounded);
      }
      final m = ScaffoldMessenger.of(context);
      final text = context.t('saved');
      final pendingText = context.t('net_pending');
      Navigator.of(context).pop();
      m.showSnackBar(SnackBar(content: Text(text)));
      // Weak network: say so instead of looking "done" while it is only local.
      if (!await Net.synced()) {
        m.showSnackBar(SnackBar(content: Text(pendingText), duration: const Duration(seconds: 8)));
      }
    } on UsernameTaken {
      setState(() {
        _step = 0;
        _error = context.t('err_username_taken');
      });
    } catch (_) {
      setState(() => _error = context.t('err_generic'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The chosen buildings now belong to this owner.
  Future<void> _assignBuildings(String ownerId) async {
    for (final b in _buildingIds) {
      await Refs.buildingsCol().doc(b).set({'ownerId': ownerId}, SetOptions(merge: true));
    }
  }

  bool get _canDelete =>
      t != null &&
      (canDeleteUser(widget.me, t!) ||
          (widget.me.role == UserRole.buildingOwner &&
              t!.id != widget.me.id &&
              t!.role.rank < UserRole.buildingOwner.rank));

  Future<void> _deleteHard() async {
    final changed = await showDeleteUserFlow(context, me: widget.me, target: t!);
    if (changed && mounted) Navigator.of(context).pop();
  }

  Step _mk(int i, String title, IconData icon, List<Widget> fields) => Step(
    title: Row(
      mainAxisSize: MainAxisSize.min,
      children: [Icon(icon, size: 18), const Gap(6), Text(title)],
    ),
    isActive: _step >= i,
    state: _step > i ? StepState.complete : StepState.indexed,
    content: Form(
      key: _keys[i],
      child: Column(
        children: [
          for (final f in fields) Padding(padding: const EdgeInsets.only(bottom: 12), child: f),
        ],
      ),
    ),
  );

  Widget _field(TextEditingController c, String label, IconData icon,
      {TextInputType? type,
      bool ltr = false,
      String? Function(String?)? validator,
      int maxLines = 1,
      ValueChanged<String>? onChanged,
      Widget? suffix,
      String? helper}) {
    return TextFormField(
      controller: c,
      onChanged: onChanged,
      keyboardType: type,
      maxLines: maxLines,
      textDirection: ltr ? TextDirection.ltr : null,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        suffixIcon: suffix,
        helperText: helper,
        helperMaxLines: 2,
      ),
    );
  }

  Future<void> _pickProfilePhoto() async {
    final bytes = await pickAndEditPhoto(context);
    if (bytes == null || !mounted) return;
    setState(() {
      _newPhoto = bytes;
      _removePhoto = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final steps = <Step>[
      _mk(0, context.t('step_basic'), Icons.badge_rounded, [
        Row(
          children: [
            Avatar(
              text: _fullName.text.trim().isNotEmpty
                  ? _fullName.text.trim().characters.first
                  : (_username.text.isNotEmpty ? _username.text.characters.first : '?'),
              color: _color,
              size: 56,
              bytes: _newPhoto,
              userId: _removePhoto ? null : t?.id,
              photoRev: _removePhoto ? null : t?.photoRev,
            ),
            const Gap(12),
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in ItemPalette.colors.take(10))
                    InkWell(
                      onTap: () => setState(() => _color = c.toARGB32()),
                      child: CircleAvatar(
                        radius: 13,
                        backgroundColor: c,
                        child: _color == c.toARGB32()
                            ? const Icon(Icons.check, size: 14, color: Colors.white)
                            : null,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.add_a_photo_rounded),
              label: Text(context.t(_newPhoto != null || (!_removePhoto && t?.photoRev != null) ? 'photo_change' : 'photo_add')),
              onPressed: _pickProfilePhoto,
            ),
            if (_newPhoto != null || (!_removePhoto && t?.photoRev != null))
              TextButton.icon(
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(context.t('photo_remove')),
                onPressed: () => setState(() {
                  _newPhoto = null;
                  _removePhoto = true;
                }),
              ),
          ],
        ),
        if (widget.isNew) _field(_fullName, context.t('full_name'), Icons.person_rounded),
        _field(_username, context.t('username'), Icons.alternate_email_rounded,
            ltr: true,
            onChanged: widget.isNew ? (_) => _manualUser = true : null,
            suffix: widget.isNew
                ? IconButton(
                    tooltip: context.t('username_new_letters'),
                    icon: const Icon(Icons.casino_rounded),
                    onPressed: _newSuffix,
                  )
                : null,
            helper: widget.isNew ? context.t('username_auto_hint') : null,
            validator: (v) => (v == null || v.trim().length < 2) ? context.t('v_username') : null),
        if (!widget.isNew) _field(_fullName, context.t('full_name'), Icons.person_rounded),
      ]),
      _mk(1, context.t('step_contact'), Icons.call_rounded, [
        _field(_phone, context.t('phone'), Icons.phone_rounded, type: TextInputType.phone, ltr: true),
        _field(_whatsapp, context.t('whatsapp'), Icons.chat_rounded, type: TextInputType.phone, ltr: true),
        _field(_email, context.t('email'), Icons.email_rounded,
            type: TextInputType.emailAddress,
            ltr: true,
            validator: (v) => (v != null && v.trim().isNotEmpty && !v.contains('@'))
                ? context.t('v_email')
                : null),
      ]),
      _mk(2, context.t('step_home'), Icons.bed_rounded, [
        _field(_room, context.t('room_label'), Icons.meeting_room_rounded),
        OutlinedButton.icon(
          icon: const Icon(Icons.event_rounded),
          label: Text(_moveIn == null ? context.t('move_in_date') : '${context.t('move_in_date')}: ${Dates.day(_moveIn)}'),
          onPressed: () async {
            final now = DateTime.now();
            final d = await showDatePicker(
              context: context,
              firstDate: DateTime(now.year - 15),
              lastDate: DateTime(now.year + 2),
              initialDate: _moveIn ?? now,
            );
            if (d != null) setState(() => _moveIn = d);
          },
        ),
        _field(_job, context.t('job'), Icons.work_rounded),
      ]),
      _mk(3, context.t('step_emergency'), Icons.health_and_safety_rounded, [
        _field(_emName, context.t('emergency_name'), Icons.contact_emergency_rounded),
        _field(_emPhone, context.t('emergency_phone'), Icons.phone_in_talk_rounded,
            type: TextInputType.phone, ltr: true),
        _field(_bio, context.t('bio'), Icons.notes_rounded, maxLines: 3),
      ]),
      if (_adminStep)
        _mk(4, context.t('step_access'), Icons.admin_panel_settings_rounded, [
          ChoiceRow<UserRole>(
            values: Perms.assignableRoles(widget.me),
            selected: Perms.assignableRoles(widget.me).contains(_role)
                ? _role
                : Perms.assignableRoles(widget.me).first,
            label: (r) => Labels.role(context, r),
            icon: Labels.roleIcon,
            onChanged: (r) => setState(() => _role = r),
          ),
          // Building owner: pick the BUILDINGS they own (not an apartment).
          if (_role == UserRole.buildingOwner && widget.me.isPlatformOwner)
            StreamBuilder<List<Building>>(
              stream: _buildings,
              builder: (context, snap) {
                final bs = snap.data ?? const <Building>[];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.t('owner_buildings'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    const Gap(6),
                    if (bs.isEmpty) Text(context.t('no_buildings_yet')),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final b in bs)
                          FilterChip(
                            label: Text(b.name),
                            avatar: Icon(b.isCompound ? Icons.holiday_village_rounded : Icons.apartment_rounded, size: 18),
                            selected: _buildingIds.contains(b.id),
                            onSelected: (v) => setState(() => v ? _buildingIds.add(b.id) : _buildingIds.remove(b.id)),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          // Flexible roles: a custom title + extra powers on top of the role.
          TextField(
            controller: _roleTitle,
            decoration: InputDecoration(
              labelText: context.t('role_title'),
              hintText: context.t('role_title_hint'),
              prefixIcon: const Icon(Icons.workspace_premium_rounded),
            ),
          ),
          if (_role == UserRole.resident && Perms.grantablePerms(widget.me).isNotEmpty) ...[
            const Gap(8),
            Text(context.t('extra_perms'), style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(context.t('extra_perms_hint'), style: const TextStyle(fontSize: 12)),
            const Gap(6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in Perms.grantablePerms(widget.me))
                  FilterChip(
                    label: Text(context.t('perm_$p')),
                    selected: _perms.contains(p),
                    onSelected: (v) => setState(() => v ? _perms.add(p) : _perms.remove(p)),
                  ),
              ],
            ),
          ],
          // Manager: also living in the apartment (shares the bills) or not.
          if (_role == UserRole.manager)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Gap(6),
                ChoiceRow<bool>(
                  values: const [true, false],
                  selected: _livesHere,
                  label: (v) => context.t(v ? 'mgr_and_resident' : 'mgr_only'),
                  icon: (v) => v ? Icons.home_rounded : Icons.manage_accounts_rounded,
                  onChanged: (v) => setState(() => _livesHere = v),
                ),
                const Gap(4),
                Text(
                  context.t(_livesHere ? 'mgr_and_resident_hint' : 'mgr_only_hint'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          if (_role != UserRole.buildingOwner && _role != UserRole.platformOwner &&
              widget.me.isBuildingOwner && (!widget.isNew || widget.aptId == null))
            StreamBuilder<List<Apartment>>(
              stream: _apartments,
              builder: (context, snap) {
                final apts = (snap.data ?? const <Apartment>[])
                    .where((a) => widget.me.isPlatformOwner ||
                        (a.buildingId != null && widget.me.buildingIds.contains(a.buildingId)))
                    .toList();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.t('apartment'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    const Gap(6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          label: Text(context.t('none')),
                          selected: _aptId == null,
                          onSelected: (_) => setState(() => _aptId = null),
                        ),
                        for (final a in apts)
                          ChoiceChip(
                            label: Text(a.name),
                            selected: _aptId == a.id,
                            onSelected: (_) => setState(() => _aptId = a.id),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          if (!widget.isNew)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _active,
              onChanged: (v) => setState(() => _active = v),
              title: Text(context.t('account_active')),
              subtitle: Text(context.t('account_active_hint')),
            ),
          if (!widget.isNew && _canDelete)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: cs.error),
              icon: const Icon(Icons.person_remove_rounded),
              label: Text(context.t('stop_or_delete')),
              onPressed: _deleteHard,
            ),
        ]),
    ];

    return Constrained(
      maxWidth: 720,
      child: Column(
        children: [
          if (!widget.isNew && t != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: LinearProgressIndicator(
                      value: t!.profileCompletion,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  const Gap(8),
                  Text('${(t!.profileCompletion * 100).round()}%'),
                ],
              ),
            ),
          Expanded(
            child: Stepper(
              currentStep: _step,
              onStepTapped: (i) => setState(() => _step = i),
              onStepContinue: () {
                if (_keys[_step].currentState?.validate() == false) return;
                if (_step < _lastStep) {
                  setState(() => _step++);
                } else {
                  _save();
                }
              },
              onStepCancel: _step == 0 ? null : () => setState(() => _step--),
              controlsBuilder: (context, details) => Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    FilledButton(
                      onPressed: _busy ? null : details.onStepContinue,
                      child: Text(context.t(_step == _lastStep ? 'save' : 'next')),
                    ),
                    const Gap(8),
                    if (_step > 0)
                      TextButton(onPressed: details.onStepCancel, child: Text(context.t('back'))),
                    const Spacer(),
                    if (_step < _lastStep)
                      TextButton(onPressed: _busy ? null : _save, child: Text(context.t('save_now'))),
                  ],
                ),
              ),
              steps: steps,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FormErrorBanner(_error),
          ),
        ],
      ),
    );
  }
}
