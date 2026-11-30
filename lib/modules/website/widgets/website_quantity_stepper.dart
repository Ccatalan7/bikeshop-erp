import 'package:flutter/material.dart';

/// How many of one thing the editor counts: − ×N +, from 1 to [max]. The
/// quantity of a product in a price read from the catalog
/// («Precio del catálogo»: two brakes, each charged on its own).
class WebsiteQuantityStepper extends StatelessWidget {
  const WebsiteQuantityStepper({
    super.key,
    required this.quantity,
    required this.onChanged,
    this.max = 99,
  });

  final int quantity;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget step(IconData icon, String label, int? next) => Semantics(
          button: true,
          enabled: next != null,
          label: label,
          excludeSemantics: true,
          child: SizedBox(
            width: 32,
            height: 32,
            child: IconButton(
              icon: Icon(icon, size: 16),
              color: Colors.white70,
              disabledColor: Colors.white24,
              padding: EdgeInsets.zero,
              onPressed: next == null ? null : () => onChanged(next),
            ),
          ),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        step(Icons.remove, 'Uno menos', quantity > 1 ? quantity - 1 : null),
        SizedBox(
          width: 30,
          child: Text(
            '×$quantity',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: quantity > 1 ? Colors.white : Colors.white54,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        step(Icons.add, 'Uno más', quantity < max ? quantity + 1 : null),
      ],
    );
  }
}
