import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/services/places_repo.dart';
import '../../core/services/sub_share_service.dart';
import '../../core/services/users_repo.dart';
import '../../core/session/perms.dart';
import '../../core/session/session_cubit.dart';
import '../../core/widgets/ui.dart';
import '../subscription/sub_banner.dart';

/// Everything a page about one apartment needs.
class AptData {
  final Apartment apt;
  final List<AppUser> residents;
  final AppUser me;
  /// Manager powers — false while the subscription is read-only.
  final bool canManage;
  /// The apartment's subscription ended (after grace): look, do not change.
  final bool readOnly;
  const AptData(this.apt, this.residents, this.me, this.canManage, {this.readOnly = false});

  /// Manager powers or one given power (see AppPerm). Off while read-only.
  bool can(String perm) => !readOnly && (canManage || (me.apartmentId == apt.id && me.has(perm)));

  AppUser? residentById(String id) {
    for (final r in residents) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// People who share the apartment's bills: active and living there
  /// (a "manager only" is left out).
  List<AppUser> get billable => residents.where((r) => r.active && r.livesHere).toList();

  AppUser? get manager =>
      apt.managerId == null ? null : residentById(apt.managerId!);

  double get totalOwed =>
      residents.fold(0.0, (s, r) => s + (r.netDue > 0 ? r.netDue : 0));
}

/// Loads the apartment + its residents live and checks access.
class AptLoader extends StatefulWidget {
  final String aptId;
  final Widget Function(BuildContext, AptData) builder;
  final bool requireManage;
  /// Like [requireManage], but someone given this power may enter too.
  final String? requirePerm;
  const AptLoader({
    super.key,
    required this.aptId,
    required this.builder,
    this.requireManage = false,
    this.requirePerm,
  });

  @override
  State<AptLoader> createState() => _AptLoaderState();
}

class _AptLoaderState extends State<AptLoader> {
  late Stream<Apartment?> _apt;
  late Stream<List<AppUser>> _residents;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void didUpdateWidget(covariant AptLoader old) {
    super.didUpdateWidget(old);
    if (old.aptId != widget.aptId) _init();
  }

  void _init() {
    _apt = const PlacesRepo().watchApartment(widget.aptId);
    _residents = const UsersRepo().watchApartment(widget.aptId);
  }

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    if (me == null) return const LoadingView();
    return StreamBuilder<Apartment?>(
      stream: _apt,
      builder: (context, snap) {
        if (snap.hasError) return ErrorView(snap.error);
        if (snap.connectionState == ConnectionState.waiting) {
          return const LoadingView();
        }
        final apt = snap.data;
        if (apt == null) {
          return EmptyState(
            icon: Icons.home_work_outlined,
            title: context.t('apt_not_found'),
          );
        }
        return _withResidents(context, apt, me);
      },
    );
  }

  Widget _withResidents(BuildContext context, Apartment apt, AppUser me) {
    if (!Perms.canSeeApartment(me, apt)) {
      return EmptyState(icon: Icons.lock_rounded, title: context.t('no_access'));
    }
    final manage = Perms.canManageApartment(me, apt);
    final allowed = manage || (widget.requirePerm != null && Perms.can(me, apt, widget.requirePerm!));
    if ((widget.requireManage || widget.requirePerm != null) && !allowed) {
      return EmptyState(icon: Icons.lock_rounded, title: context.t('no_access'));
    }
    // Subscriptions: only apartments the platform owner marked are affected.
    final readOnly = !me.isPlatformOwner && apt.sub.readOnly();
    final banner = apt.sub.needsAttention() && (manage || readOnly);
    return ValueListenableBuilder<BillItem?>(
      valueListenable: SubShareService.lock,
      builder: (context, late, _) {
        // Personal lock: this resident hasn't paid the subscription share 7 days after the 28th.
        final personal = late != null && !manage && me.apartmentId == apt.id;
        final ro = readOnly || personal;
        return StreamView<List<AppUser>>(
          stream: _residents,
          builder: (context, list) {
            final page = widget.builder(context, AptData(apt, list, me, manage && !ro, readOnly: ro));
            if (!banner && !personal) return page;
            return Column(
              children: [
                if (banner) SubBanner(sub: apt.sub, type: 'apartment', id: apt.id, canAct: manage),
                if (personal) ShareLockBanner(item: late, me: me),
                Expanded(child: page),
              ],
            );
          },
        );
      },
    );
  }
}
