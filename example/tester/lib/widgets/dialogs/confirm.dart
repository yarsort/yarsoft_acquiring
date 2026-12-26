import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String message,
  String action,
) async {
  return await showGeneralDialog<bool>(
        context: context,
        barrierDismissible: false,
        barrierColor: const Color(0x750d2138),
        transitionDuration: const Duration(milliseconds: 140),
        pageBuilder: (context, _, _) => Center(
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              width: 430,
              margin: const EdgeInsets.all(18),
              padding: const EdgeInsets.all(24),
              decoration: panelStyle,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      message,
                      style: const TextStyle(fontSize: 16, height: 1.55),
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          autofocus: true,
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Скасувати'),
                        ),
                        ElevatedButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: Text(action),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ) ??
      false;
}
