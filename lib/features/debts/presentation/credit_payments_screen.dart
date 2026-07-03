import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/widgets/friendly_error_view.dart';
import 'package:guaca/core/widgets/labeled_figure.dart';
import 'package:guaca/features/debts/data/credit_payments_repository.dart';
import 'package:guaca/features/debts/domain/payment_split.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:intl/intl.dart';

/// Historial de pagos de UN crédito (Oleada 2, slice 4): cada pago con su
/// cuenta de origen y el desglose estimado capital/interés, más los totales del
/// año. Responde "¿cuánto interés pagué este año?" y "¿desde dónde pagué la
/// Visa?". Informativo: aquí no se edita dinero (eso vive en Movimientos).
class CreditPaymentsScreen extends ConsumerWidget {
  final Credit credit;

  const CreditPaymentsScreen({super.key, required this.credit});

  static Future<void> open(BuildContext context, Credit credit) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => CreditPaymentsScreen(credit: credit)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paymentsAsync = ref.watch(creditPaymentsProvider(credit.id));
    return Scaffold(
      appBar: AppBar(title: Text('Pagos de ${credit.name}')),
      body: paymentsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const FriendlyErrorView(),
        data: (payments) {
          if (payments.isEmpty) return const _Empty();
          // Totales del ÚLTIMO año con pagos (la lista viene ordenada del más
          // reciente al más antiguo): así en enero la pregunta "¿cuánto interés
          // pagué el año pasado?" sigue teniendo respuesta, y el rótulo
          // "estimado" nunca desaparece (review Slice 4).
          final year = payments.first.transaction.date.year;
          final totals = yearPaymentTotals(
            [
              for (final p in payments)
                (
                  date: p.transaction.date,
                  amount: p.transaction.amount,
                  interest: p.split?.interestPortion,
                ),
            ],
            year: year,
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              if (!totals.isEmpty) ...[
                _YearSummaryCard(year: year, totals: totals),
                const SizedBox(height: 8),
              ],
              for (final p in payments)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _PaymentTile(view: p),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Totales del año en curso: cuánto se pagó y cómo se repartió. Si hay pagos
/// viejos sin desglose, lo dice (su plata está en "Pagado" pero no reparte).
class _YearSummaryCard extends StatelessWidget {
  final int year;
  final PaymentYearTotals totals;

  const _YearSummaryCard({required this.year, required this.totals});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('En $year', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(
              children: [
                LabeledFigure(
                  label: 'Pagado',
                  text: Money(totals.paidTotal).format(),
                  color: scheme.onSurface,
                ),
                LabeledFigure(
                  label: 'A capital',
                  text: Money(totals.principal).format(),
                  color: scheme.primary,
                ),
                LabeledFigure(
                  label: 'A intereses',
                  text: Money(totals.interest).format(),
                  color: scheme.tertiary,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              totals.withoutSplit > 0
                  ? 'Interés estimado sobre el saldo al momento de cada pago. '
                      '${totals.withoutSplit == 1 ? 'Un pago anterior no tiene' : '${totals.withoutSplit} pagos anteriores no tienen'} '
                      'desglose: su monto cuenta en "Pagado".'
                  : 'Interés estimado sobre el saldo al momento de cada pago.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un pago: monto, fecha, desde qué cuenta salió y su desglose (si existe).
class _PaymentTile extends StatelessWidget {
  final CreditPaymentView view;

  const _PaymentTile({required this.view});

  @override
  Widget build(BuildContext context) {
    final tx = view.transaction;
    final split = view.split;
    // "15 jun 2026" (sin el punto de la abreviatura, como en Reportes).
    final date =
        DateFormat('d MMM y', 'es').format(tx.date).replaceAll('.', '');
    final source =
        view.fromAccount != null ? ' · desde ${view.fromAccount!.name}' : '';
    final detail = split != null
        ? 'Capital ${Money(tx.amount - split.interestPortion).format()} · '
            'Interés ${Money(split.interestPortion).format()}'
        : 'Sin desglose (pago anterior a esta versión)';
    return Card(
      child: ListTile(
        leading: const Icon(Icons.payments_outlined),
        title: Text(Money(tx.amount).format()),
        subtitle: Text('$date$source\n$detail'),
        isThreeLine: true,
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          'Aún no hay pagos con movimiento a este crédito.\n'
          'Aquí aparecen los pagos hechos desde una cuenta (un abono o una '
          'transferencia hacia él); un abono registrado sin cuenta de origen '
          'baja la deuda pero no deja movimiento.',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
