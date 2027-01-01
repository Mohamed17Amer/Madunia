import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/apartment.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';

/// House rules + how to pay + contact manager.
class RulesPage extends StatelessWidget {
  final String aptId;
  const RulesPage({super.key, required this.aptId});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('rules')), actions: const [ShotButton()]),
    body: AptLoader(
      aptId: aptId,
      builder: (context, d) {
        final rules = d.apt.rules.isEmpty ? Apartment.defaultRules : d.apt.rules;
        final cs = Theme.of(context).colorScheme;
        final mgr = d.manager;
        final p = d.apt.payment;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Constrained(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < rules.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: cs.primaryContainer,
                            child: Text('${i + 1}'),
                          ),
                          title: Text(rules[i]),
                        ),
                      ),
                    ),
                  SectionTitle(context.t('how_to_pay')),
                  Card(
                    child: Column(
                      children: [
                        if (p.instapayHandle.isNotEmpty)
                          ListTile(
                            leading: const Icon(Icons.flash_on_rounded),
                            title: Text(context.t('instapay_handle')),
                            subtitle: Text(p.instapayHandle, textDirection: TextDirection.ltr),
                            trailing: const Icon(Icons.copy_rounded),
                            onTap: () => Launch.copy(p.instapayHandle),
                          ),
                        if (p.walletNumber.isNotEmpty)
                          ListTile(
                            leading: const Icon(Icons.account_balance_wallet_rounded),
                            title: Text(p.walletName.isEmpty ? context.t('wallet_number') : p.walletName),
                            subtitle: Text(p.walletNumber, textDirection: TextDirection.ltr),
                            trailing: const Icon(Icons.copy_rounded),
                            onTap: () => Launch.copy(p.walletNumber),
                          ),
                        ListTile(
                          leading: const Icon(Icons.payments_rounded),
                          title: Text(context.t('pay_cash')),
                          subtitle: Text(p.cashNote.isEmpty ? context.t('cash_default') : p.cashNote),
                        ),
                      ],
                    ),
                  ),
                  if (mgr != null) ...[
                    SectionTitle(context.t('manager')),
                    Card(
                      child: ListTile(
                        leading: Avatar(text: mgr.initials, color: mgr.avatarColor, userId: mgr.id, photoRev: mgr.photoRev),
                        title: Text(mgr.displayName),
                        subtitle: mgr.phoneNumber.isEmpty ? null : Text(mgr.phoneNumber, textDirection: TextDirection.ltr),
                        trailing: (mgr.whatsapp.isNotEmpty || mgr.phoneNumber.isNotEmpty)
                            ? IconButton(
                                icon: const Icon(Icons.chat_rounded),
                                onPressed: () => Launch.whatsapp(
                                  mgr.whatsapp.isNotEmpty ? mgr.whatsapp : mgr.phoneNumber,
                                  context.tf('hello_manager', {'name': d.me.displayName}),
                                ),
                              )
                            : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
