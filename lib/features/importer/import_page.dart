import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/io/file_io.dart';
import '../../core/io/table_import.dart';
import '../../core/l10n/l10n.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/services/bills_repo.dart';
import '../../core/services/ledger_repo.dart';
import '../../core/services/users_repo.dart';
import '../../core/utils/arabic.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/utils/usernames.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';

enum ImportKind { residents, bills, ledger }

/// Add many things at once from Excel / CSV / PDF / text.
class ImportPage extends StatelessWidget {
  final String aptId;
  final ImportKind? kind;
  const ImportPage({super.key, required this.aptId, this.kind});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('import_title'))),
    body: AptLoader(
      aptId: aptId,
      requireManage: true,
      builder: (context, d) => _Importer(data: d, initial: kind),
    ),
  );
}

class _Field {
  final String key;
  final String labelKey;
  final bool required;
  /// Header words that point to this field.
  final List<String> hints;
  const _Field(this.key, this.labelKey, this.hints, {this.required = false});
}

const _fields = <ImportKind, List<_Field>>{
  ImportKind.residents: [
    _Field('name', 'imp_name', ['name', 'الاسم', 'اسم'], required: true),
    _Field('phone', 'imp_phone', ['phone', 'mobile', 'موبايل', 'تليفون', 'هاتف', 'رقم']),
    _Field('room', 'imp_room', ['room', 'غرفة', 'اوضة', 'أوضة']),
  ],
  ImportKind.bills: [
    _Field('person', 'imp_person', ['user', 'username', 'name', 'الاسم', 'الساكن', 'اسم المستخدم', 'الشخص'], required: true),
    _Field('title', 'imp_item', ['item', 'title', 'البند', 'البيان', 'الوصف']),
    _Field('amount', 'imp_amount', ['amount', 'value', 'المبلغ', 'القيمة', 'المطلوب'], required: true),
    _Field('due', 'imp_due', ['due', 'date', 'التاريخ', 'الاستحقاق']),
  ],
  ImportKind.ledger: [
    _Field('type', 'imp_type', ['type', 'النوع', 'نوع']),
    _Field('title', 'imp_item', ['title', 'item', 'البند', 'البيان', 'الوصف'], required: true),
    _Field('amount', 'imp_amount', ['amount', 'value', 'المبلغ', 'القيمة'], required: true),
    _Field('date', 'imp_date', ['date', 'التاريخ']),
    _Field('category', 'imp_category', ['category', 'التصنيف', 'الفئة']),
  ],
};

class _Importer extends StatefulWidget {
  final AptData data;
  final ImportKind? initial;
  const _Importer({required this.data, this.initial});

  @override
  State<_Importer> createState() => _ImporterState();
}

class _ImporterState extends State<_Importer> {
  late ImportKind _kind = widget.initial ?? ImportKind.bills;
  String? _fileName;
  List<List<String>> _rows = const [];
  bool _header = true;
  final Map<String, int?> _map = {};
  bool _busy = false;
  String? _error;
  int _done = 0;

  List<String> get _headers => _rows.isEmpty
      ? const []
      : [for (var i = 0; i < _rows.map((r) => r.length).fold(0, (a, b) => a > b ? a : b); i++) _header && i < _rows.first.length ? _rows.first[i] : '${context.t('imp_col')} ${i + 1}'];

  List<List<String>> get _data => _header && _rows.isNotEmpty ? _rows.sublist(1) : _rows;

  void _autoMap() {
    _map.clear();
    final hs = _header && _rows.isNotEmpty ? _rows.first.map(Arabic.normalize).toList() : const <String>[];
    final used = <int>{};
    for (final f in _fields[_kind]!) {
      int? found;
      for (var i = 0; i < hs.length; i++) {
        if (used.contains(i)) continue;
        if (f.hints.any((h) => hs[i].contains(Arabic.normalize(h)))) {
          found = i;
          break;
        }
      }
      if (found == null && !_header) {
        // No header: take the columns in order.
        final i = _fields[_kind]!.indexOf(f);
        if (_rows.isNotEmpty && i < _rows.first.length) found = i;
      }
      if (found != null) used.add(found);
      _map[f.key] = found;
    }
  }

  Future<void> _pick() async {
    final f = await FileIO.pickData();
    if (f == null) return;
    try {
      final rows = TableImport.read(f.$1, f.$2);
      setState(() {
        _fileName = f.$1;
        _rows = rows;
        _error = rows.isEmpty ? context.t('imp_empty') : null;
        _done = 0;
        _autoMap();
      });
    } catch (_) {
      setState(() => _error = context.t('imp_bad_file'));
    }
  }

  String _cell(List<String> r, String key) {
    final i = _map[key];
    return i == null || i >= r.length ? '' : r[i].trim();
  }

  AppUser? _findPerson(String v) {
    final q = Arabic.normalize(v.replaceFirst('@', ''));
    if (q.isEmpty) return null;
    for (final r in widget.data.residents) {
      if (Arabic.normalize(r.uniqueName) == q || Arabic.normalize(r.displayName) == q || r.phoneNumber == v) return r;
    }
    for (final r in widget.data.residents) {
      if (Arabic.normalize(r.displayName).contains(q)) return r;
    }
    return null;
  }

  DateTime? _date(String v) {
    if (v.isEmpty) return null;
    final d = DateTime.tryParse(v);
    if (d != null) return d;
    final m = RegExp(r'^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{2,4})$').firstMatch(v);
    if (m != null) {
      var y = int.parse(m.group(3)!);
      if (y < 100) y += 2000;
      return DateTime(y, int.parse(m.group(2)!), int.parse(m.group(1)!));
    }
    final serial = double.tryParse(v); // Excel date number
    if (serial != null && serial > 20000 && serial < 80000) {
      return DateTime(1899, 12, 30).add(Duration(days: serial.floor()));
    }
    return null;
  }

  /// Rows that will be imported + why others are skipped.
  List<(List<String>, String?)> _check() => [
    for (final r in _data) (r, _problem(r)),
  ];

  String? _problem(List<String> r) {
    for (final f in _fields[_kind]!) {
      if (f.required && _cell(r, f.key).isEmpty) return context.tf('imp_missing', {'f': context.t(f.labelKey)});
    }
    if (_kind != ImportKind.residents) {
      final a = Money.parse(_cell(r, 'amount'));
      if (a == null || a <= 0) return context.t('v_amount');
    }
    if (_kind == ImportKind.bills && _findPerson(_cell(r, 'person')) == null) return context.t('imp_no_person');
    return null;
  }

  Future<void> _run() async {
    final ok = _check().where((x) => x.$2 == null).map((x) => x.$1).toList();
    if (ok.isEmpty) return;
    setState(() {
      _busy = true;
      _done = 0;
      _error = null;
    });
    final d = widget.data;
    final defaultItem = context.t('imp_item_default');
    final fromFile = context.tf('imp_from_file', {'f': _fileName ?? ''});
    try {
      for (final r in ok) {
        switch (_kind) {
          case ImportKind.residents:
            final name = _cell(r, 'name');
            var user = '';
            for (var i = 0; i < 6; i++) {
              user = '${Usernames.base(name)}${Usernames.suffix()}';
              if (!await const UsersRepo().isTaken(user)) break;
            }
            await const UsersRepo().create(
              username: user,
              fullName: name,
              phoneNumber: _cell(r, 'phone'),
              roomLabel: _cell(r, 'room'),
              apartmentId: d.apt.id,
            );
          case ImportKind.bills:
            final p = _findPerson(_cell(r, 'person'))!;
            final due = _date(_cell(r, 'due'));
            final title = _cell(r, 'title').isEmpty ? defaultItem : _cell(r, 'title');
            await const BillsRepo().addToMany(
              actor: d.me,
              apartmentId: d.apt.id,
              amounts: {p.id: Money.parse(_cell(r, 'amount'))!},
              credit: false,
              notify: false,
              draft: BillDraft(
                recordName: title,
                amount: 0,
                dueDate: due,
                month: Dates.ym(due ?? DateTime.now()),
              ),
            );
          case ImportKind.ledger:
            final t = Arabic.normalize(_cell(r, 'type'));
            final income = ['income', 'in', 'ايراد', 'دخل', 'وارد', '+'].any(t.contains);
            await const LedgerRepo().add(d.apt.id, d.me, {
              'type': income ? 'income' : 'expense',
              'title': _cell(r, 'title'),
              'amount': Money.parse(_cell(r, 'amount'))!,
              'category': _cell(r, 'category').isEmpty ? 'other' : _cell(r, 'category'),
              'date': Timestamp.fromDate(_date(_cell(r, 'date')) ?? DateTime.now()),
              'note': fromFile,
            });
        }
        if (mounted) setState(() => _done++);
      }
      if (mounted) showSnack(context, context.tf('imp_done', {'n': _done}));
    } catch (_) {
      if (mounted) setState(() => _error = context.t('err_generic'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final checked = _rows.isEmpty ? const <(List<String>, String?)>[] : _check();
    final good = checked.where((x) => x.$2 == null).length;
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Constrained(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ChoiceRow<ImportKind>(
                values: ImportKind.values,
                selected: _kind,
                label: (k) => context.t('imp_kind_${k.name}'),
                onChanged: (k) => setState(() {
                  _kind = k;
                  _autoMap();
                }),
              ),
              const Gap(6),
              Text(context.t('imp_kind_${_kind.name}_hint'), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              const Gap(12),
              FilledButton.icon(
                icon: const Icon(Icons.upload_file_rounded),
                label: Text(_fileName ?? context.t('imp_pick')),
                onPressed: _busy ? null : _pick,
              ),
              const Gap(4),
              Text(context.t('imp_formats'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
              FormErrorBanner(_error),
              if (_rows.isNotEmpty) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _header,
                  onChanged: (v) => setState(() {
                    _header = v;
                    _autoMap();
                  }),
                  title: Text(context.t('imp_has_header')),
                ),
                SectionTitle(context.t('imp_columns')),
                for (final f in _fields[_kind]!)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: DropdownButtonFormField<int?>(
                      key: ValueKey('${_kind.name}_${f.key}_${_map[f.key]}_${_header}_$_fileName'),
                      initialValue: _map[f.key],
                      decoration: InputDecoration(labelText: '${context.t(f.labelKey)}${f.required ? ' *' : ''}'),
                      items: [
                        DropdownMenuItem<int?>(value: null, child: Text(context.t('none'))),
                        for (var i = 0; i < _headers.length; i++)
                          DropdownMenuItem<int?>(value: i, child: Text(_headers[i], overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setState(() => _map[f.key] = v),
                    ),
                  ),
                SectionTitle(context.tf('imp_preview', {'ok': good, 'all': checked.length})),
                for (final (r, problem) in checked.take(60))
                  Card(
                    margin: const EdgeInsets.only(bottom: 4),
                    child: ListTile(
                      dense: true,
                      leading: Icon(
                        problem == null ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                        color: problem == null ? Colors.green : cs.error,
                      ),
                      title: Text(
                        _fields[_kind]!.map((f) => _cell(r, f.key)).where((v) => v.isNotEmpty).join(' · '),
                      ),
                      subtitle: problem == null ? null : Text(problem, style: TextStyle(color: cs.error)),
                    ),
                  ),
                if (checked.length > 60) Text(context.tf('imp_more', {'n': checked.length - 60})),
                const Gap(12),
                FilledButton.icon(
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.playlist_add_check_rounded),
                  label: Text(_busy ? '$_done / $good' : context.tf('imp_run', {'n': good})),
                  onPressed: _busy || good == 0 ? null : _run,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
