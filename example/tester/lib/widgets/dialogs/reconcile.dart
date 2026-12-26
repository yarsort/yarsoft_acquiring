import 'package:flutter/material.dart';
import 'package:yarsoft_acquiring/yarsoft_acquiring.dart';

import '../../theme/app_theme.dart';

typedef VerifiedPayment = ({PaymentResult result, String evidence});

Future<VerifiedPayment?> reconcileDialog(BuildContext context, String summary) {
  String evidence = '', rrn = '';
  PaymentStatus? outcome;
  return showGeneralDialog<VerifiedPayment>(
    context: context,
    barrierDismissible: false,
    barrierColor: const Color(0x750d2138),
    pageBuilder: (context, _, _) => StatefulBuilder(
      builder: (context, refresh) {
        final valid =
            outcome != null &&
            evidence.trim().isNotEmpty &&
            (outcome != PaymentStatus.approved ||
                RegExp(r'^[a-zA-Z0-9]{1,32}$').hasMatch(rrn.trim()));
        return Center(
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              width: 470,
              margin: const EdgeInsets.all(20),
              padding: const EdgeInsets.all(22),
              decoration: panelStyle,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Ручна звірка',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(summary),
                    const SizedBox(height: 12),
                    const Text(
                      'Переконайтеся, що операція завершена. Вкажіть лише результат, підтверджений банком. Не вводьте реквізити картки.',
                      style: TextStyle(color: danger, height: 1.4),
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in const {
                          PaymentStatus.approved: 'Схвалено',
                          PaymentStatus.declined: 'Відмова',
                          PaymentStatus.canceled: 'Скасовано',
                          PaymentStatus.reversed: 'Сторновано',
                        }.entries)
                          OutlinedButton(
                            onPressed: () => refresh(() => outcome = entry.key),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: outcome == entry.key
                                  ? blue
                                  : paper,
                              foregroundColor: outcome == entry.key
                                  ? Colors.white
                                  : ink,
                            ),
                            child: Text(entry.value),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      decoration: const InputDecoration(
                        labelText: 'Номер підтвердження банку',
                      ),
                      onChanged: (v) => refresh(() => evidence = v),
                    ),
                    if (outcome == PaymentStatus.approved) ...[
                      const SizedBox(height: 14),
                      TextField(
                        decoration: const InputDecoration(labelText: 'RRN'),
                        onChanged: (v) => refresh(() => rrn = v),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 10,
                      children: [
                        OutlinedButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Назад'),
                        ),
                        ElevatedButton(
                          onPressed: !valid
                              ? null
                              : () => Navigator.pop(context, (
                                  result: PaymentResult(
                                    outcome!,
                                    rrn: outcome == PaymentStatus.approved
                                        ? rrn.trim()
                                        : null,
                                  ),
                                  evidence: evidence.trim(),
                                )),
                          child: const Text('Зберегти звірку'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
