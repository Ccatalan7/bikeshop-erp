import '../../../shared/services/quick_expense_receipt_parser.dart';
import '../../../shared/utils/row_search.dart' show foldSearchText;
import 'account.dart';
import 'expense_category.dart';

/// La categoría que le toca a un gasto por su cuenta: la elige la cuenta, así que
/// una no contradice a la otra.
ExpenseCategory? expenseCategoryForAccount(
    Account? account, List<ExpenseCategory> categories) {
  if (account?.id == null) return null;

  final preferredName = _preferredName(account!);
  if (preferredName != null) {
    final normalizedPreferred = _fold(preferredName);
    for (final category in categories) {
      if (_fold(category.name) == normalizedPreferred) {
        return category;
      }
    }
  }

  for (final category in categories) {
    if (category.defaultAccountId == account.id) return category;
  }

  final normalizedAccountName = _fold(account.name);
  for (final category in categories) {
    final normalizedCategoryName = _fold(category.name);
    if (normalizedCategoryName == normalizedAccountName) return category;
  }
  return null;
}

String? _preferredName(Account account) {
  final code = account.code.trim();
  final normalized = _fold(
    '${account.name} ${account.description ?? ''}',
  );

  if (code == '6202' ||
      code.startsWith('6202-') ||
      normalized.contains('agua') ||
      normalized.contains('esval') ||
      normalized.contains('luz') ||
      normalized.contains('electric') ||
      normalized.contains('energia')) {
    return 'Servicios Básicos';
  }

  if (code == '6203' ||
      normalized.contains('telefon') ||
      normalized.contains('internet')) {
    return 'Telefonía e Internet';
  }

  if (code == '6204' || normalized.contains('mantencion')) {
    return 'Mantención y Reparaciones';
  }

  if (code == '6205' ||
      normalized.contains('suministro') ||
      normalized.contains('insumo') ||
      normalized.contains('oficina')) {
    return 'Suministros de Oficina';
  }

  if (code == '6207' ||
      code == '6207-01' ||
      normalized.contains('dominio') ||
      normalized.contains('hosting') ||
      normalized.contains('servicio digital') ||
      normalized.contains('software') ||
      normalized.contains('infraestructura web')) {
    return QuickExpenseReceiptParser.domainExpenseCategoryName;
  }

  if (code == '6402' ||
      normalized.contains('transporte') ||
      normalized.contains('flete') ||
      normalized.contains('encomienda') ||
      normalized.contains('envio') ||
      normalized.contains('courier')) {
    return 'Gastos por Transporte';
  }

  return null;
}

String _fold(String text) => foldSearchText(text).trim();
