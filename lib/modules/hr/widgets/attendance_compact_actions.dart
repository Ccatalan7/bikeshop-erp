import 'package:flutter/material.dart';

import '../../../shared/widgets/app_button.dart';

class AttendanceCompactActions extends StatelessWidget {
  const AttendanceCompactActions({
    super.key,
    required this.canAccessPayroll,
    required this.onOpenPayroll,
    required this.onGeneratePayroll,
  });

  final bool canAccessPayroll;
  final VoidCallback onOpenPayroll;
  final VoidCallback onGeneratePayroll;

  @override
  Widget build(BuildContext context) {
    if (!canAccessPayroll) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final stackPayrollActions = constraints.maxWidth < 640;
        final payrollActions = stackPayrollActions
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _openPayrollButton(),
                  const SizedBox(height: 8),
                  _generatePayrollButton(),
                ],
              )
            : Row(
                children: [
                  Expanded(child: _openPayrollButton()),
                  const SizedBox(width: 8),
                  Expanded(child: _generatePayrollButton()),
                ],
              );
        return payrollActions;
      },
    );
  }

  Widget _openPayrollButton() {
    return OutlinedButton.icon(
      icon: const Icon(Icons.history_edu),
      label: const Text('Nóminas'),
      onPressed: onOpenPayroll,
    );
  }

  Widget _generatePayrollButton() {
    return AppButton(
      text: 'Preparar nómina',
      onPressed: onGeneratePayroll,
      icon: Icons.payments,
      type: ButtonType.secondary,
    );
  }
}
