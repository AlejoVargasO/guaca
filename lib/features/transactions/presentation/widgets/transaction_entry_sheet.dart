import 'package:flutter/material.dart';
import 'package:guaca/core/widgets/sheet_insets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/default_categories.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/money/money_input.dart';
import 'package:guaca/features/accounts/domain/institution.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/categories/presentation/category_icons.dart';
import 'package:guaca/features/categories/presentation/category_providers.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/domain/gmf.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';

/// Canales de pago comunes en Colombia (informativo, opcional).
const List<String> kMedios = ['Bre-B', 'PSE', 'Débito', 'Efectivo', 'Transferencia'];

/// El "lado" de un movimiento elegido en un selector: una **cuenta** propia o una
/// **tarjeta** de crédito. Elegir una tarjeta en un gasto lo vuelve un gasto con
/// tarjeta (sube la deuda); como destino de una transferencia, un pago de tarjeta.
/// Implementa `==` para que el `DropdownButton` reconozca el valor seleccionado.
@immutable
class _Side {
  final int id;
  final bool isCard;
  const _Side(this.id, {required this.isCard});

  @override
  bool operator ==(Object other) =>
      other is _Side && other.id == id && other.isCard == isCard;

  @override
  int get hashCode => Object.hash(id, isCard);
}

/// Hoja inferior para **crear o editar** un movimiento (ingreso, gasto o
/// transferencia/pago de tarjeta).
class TransactionEntrySheet extends ConsumerStatefulWidget {
  final TransactionView? existing;

  const TransactionEntrySheet({super.key, this.existing});

  bool get isEditing => existing != null;

  static Future<void> show(BuildContext context, {TransactionView? existing}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TransactionEntrySheet(existing: existing),
    );
  }

  @override
  ConsumerState<TransactionEntrySheet> createState() =>
      _TransactionEntrySheetState();
}

class _TransactionEntrySheetState extends ConsumerState<TransactionEntrySheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late final TextEditingController _recipientController;
  late final TextEditingController _feeController; // comisión (transferencia/retiro)
  late TransactionType _type;
  _Side? _source; // lado del gasto/ingreso, u origen de una transferencia
  _Side? _destination; // destino de una transferencia (cuenta o tarjeta)
  int? _categoryId;
  String? _medio; // canal de una transferencia (Bre-B, PSE…)
  bool _chargeGmf = true; // cobrar el 4×1000 en una transferencia gravable
  int _monthlyDebits = 0; // débitos del mes del origen (para la exención, solo si marcado)
  bool _hasLinkedChildren = false; // esta transferencia tiene costos ligados (4×1000/comisión)
  late DateTime _date;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final tx = widget.existing?.transaction;
    // Para un movimiento NUEVO, precargamos con lo último que usó el usuario
    // (tipo, cuenta y categoría) para que registrar sea casi de un toque.
    final defaults = ref.read(lastEntryDefaultsProvider);
    _amountController = TextEditingController(
      text: tx != null ? groupThousands(tx.amount) : '',
    );
    _noteController = TextEditingController(text: tx?.note ?? '');
    _recipientController = TextEditingController(text: tx?.recipientName ?? '');
    _feeController = TextEditingController();
    // El monto del 4×1000 mostrado depende del monto: redibuja al teclear.
    _amountController.addListener(_onAmountChanged);
    _type = tx?.type ?? defaults.type;
    _medio = tx?.medio;
    // El lado del movimiento existente (cuenta o tarjeta); o la cuenta recordada
    // para uno nuevo.
    _source = tx != null
        ? _sideFrom(tx.accountId, tx.creditId)
        : (defaults.accountId != null
            ? _Side(defaults.accountId!, isCard: false)
            : null);
    _destination = _sideFrom(tx?.toAccountId, tx?.toCreditId);
    _categoryId = tx?.categoryId ?? (tx == null ? defaults.categoryId : null);
    _date = tx?.date ?? DateTime.now();
    // Al editar una transferencia, detecta si tiene costos ligados (4×1000/
    // comisión): si los tiene, se abre en solo lectura (cambiarla dejaría los
    // costos obsoletos; se elimina y se vuelve a registrar).
    if (tx != null && tx.type == TransactionType.transfer) {
      ref.read(transactionRepositoryProvider).linkedCostsFor(tx.id).then((c) {
        if (mounted && c.isNotEmpty) setState(() => _hasLinkedChildren = true);
      });
    }
  }

  @override
  void dispose() {
    _amountController.removeListener(_onAmountChanged);
    _amountController.dispose();
    _noteController.dispose();
    _recipientController.dispose();
    _feeController.dispose();
    super.dispose();
  }

  void _onAmountChanged() {
    if (mounted) setState(() {});
  }

  int _parseAmount() => Money.tryParse(_amountController.text)?.pesos ?? 0;

  Account? _accountById(int id, List<Account> accounts) {
    for (final a in accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Refresca los débitos del mes de [_date] del origen (solo importa si la
  /// cuenta está marcada para la exención del 4×1000; para las demás el 4×1000
  /// es monto×tasa). El cupo de 350 UVT es POR MES CALENDARIO: se consulta el
  /// mes en que quedará fechado el movimiento, no el de hoy — un movimiento
  /// retro-fechado con el cupo del mes equivocado cobraría/eximiría mal
  /// (auditoría final M9).
  Future<void> _refreshMonthlyDebits(_Side? source, List<Account> accounts) async {
    final origin = (source == null || source.isCard)
        ? null
        : _accountById(source.id, accounts);
    if (origin == null || !origin.gmfExempt) {
      if (_monthlyDebits != 0 && mounted) setState(() => _monthlyDebits = 0);
      return;
    }
    final debits = await ref
        .read(transactionRepositoryProvider)
        .monthlyDebitsFromAccount(origin.id, _date,
            sameInstitutionCode: gmfInstitutionOf(origin.institutionCode));
    if (mounted) setState(() => _monthlyDebits = debits);
  }

  /// El 4×1000 sugerido (en pesos) para la transferencia en curso, con exenciones.
  /// 0 si no aplica (no es transferencia a cuenta, o exento). Puro salvo lecturas.
  int _suggestedGmf(
    _Side? source,
    _Side? dest,
    List<Account> accounts, {
    required int uvt,
    required double rate,
  }) {
    if (source == null || source.isCard || dest == null || dest.isCard) return 0;
    final origin = _accountById(source.id, accounts);
    if (origin == null) return 0;
    final destAcc = _accountById(dest.id, accounts);
    return computeGmf(
      amount: _parseAmount(),
      fromInstitutionCode: gmfInstitutionOf(origin.institutionCode),
      toInstitutionCode: gmfInstitutionOf(destAcc?.institutionCode),
      isCardPayment: false,
      originExempt: origin.gmfExempt,
      monthlyDebitsSoFar: _monthlyDebits,
      uvt: uvt,
      rate: rate,
    );
  }

  /// El lado a partir de un par (cuentaId, tarjetaId): el que no sea nulo (una
  /// cuenta o una tarjeta). Nulo si ambos lo son.
  _Side? _sideFrom(int? accountId, int? creditId) {
    if (accountId != null) return _Side(accountId, isCard: false);
    if (creditId != null) return _Side(creditId, isCard: true);
    return null;
  }

  /// Las opciones del selector de **origen/lado principal**: las cuentas y —solo
  /// si [withCards] (un gasto)— las tarjetas (cargar a la tarjeta).
  List<_Side> _sourceSides(List<Account> accounts, List<Credit> cards,
      {required bool withCards}) {
    return [
      for (final a in accounts) _Side(a.id, isCard: false),
      if (withCards)
        for (final c in cards) _Side(c.id, isCard: true),
    ];
  }

  /// Las opciones del selector de **destino** de una transferencia: las otras
  /// cuentas (distintas del origen) y las tarjetas (pagar la tarjeta).
  List<_Side> _destinationSides(
      List<Account> accounts, List<Credit> cards, _Side? source) {
    return [
      for (final a in accounts)
        if (!(source != null && !source.isCard && source.id == a.id))
          _Side(a.id, isCard: false),
      for (final c in cards) _Side(c.id, isCard: true),
    ];
  }

  /// El lado [current] saneado contra [options]: si el recordado ya no es válido
  /// (cuenta archivada/borrada, tarjeta saldada), cae a la primera opción (o null
  /// si no hay ninguna). Sin esto, un valor fuera de los ítems rompe el Dropdown
  /// (assert "exactly one item") y corrompía el guardado (hallazgo N2).
  _Side? _resolveSide(_Side? current, List<_Side> options) {
    if (current != null && options.contains(current)) return current;
    return options.isEmpty ? null : options.first;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    // No se permiten movimientos en el futuro: moverían el saldo héroe pero
    // quedarían invisibles e inalcanzables en Movimientos (hallazgo N4).
    final initial = _date.isAfter(now) ? now : _date;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2015),
      lastDate: now,
    );
    if (picked != null) {
      setState(() => _date = picked);
      // El cupo de exención del 4×1000 depende del MES de la fecha elegida:
      // refresca la sugerencia si el origen está marcado como exento.
      _refreshMonthlyDebits(
          _source, ref.read(accountsProvider).value ?? const <Account>[]);
    }
  }

  Future<void> _save(List<Account> accounts, List<Credit> cards) async {
    if (!_formKey.currentState!.validate()) return;
    final isTransfer = _type == TransactionType.transfer;
    final isExpense = _type == TransactionType.expense;

    // Lado origen/principal saneado. En una transferencia el origen es siempre
    // una cuenta (sin tarjetas); en un gasto puede ser una tarjeta.
    final source = _resolveSide(
        _source, _sourceSides(accounts, cards, withCards: isExpense));
    if (source == null) return; // no hay cuentas (ni tarjetas)

    _Side? dest;
    if (isTransfer) {
      dest = _resolveSide(
          _destination, _destinationSides(accounts, cards, source));
      if (dest == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  'Necesitas otra cuenta o una tarjeta de destino para transferir.')),
        );
        return;
      }
    }

    setState(() => _saving = true);
    final repo = ref.read(transactionRepositoryProvider);
    final amount = _parseAmount();
    final note =
        _noteController.text.trim().isEmpty ? null : _noteController.text.trim();
    // Destinatario: solo decora un GASTO a un tercero (no es transferencia).
    final recipientName =
        (isExpense && _recipientController.text.trim().isNotEmpty)
            ? _recipientController.text.trim()
            : null;

    // El lado principal y el destino como par (cuenta, tarjeta).
    final srcAccountId = source.isCard ? null : source.id;
    final srcCreditId = source.isCard ? source.id : null;
    final toAccountId = (dest != null && !dest.isCard) ? dest.id : null;
    final toCreditId = (dest != null && dest.isCard) ? dest.id : null;

    // Pagar la tarjeta con más de lo que se debe: el repo lo rechazaría (la
    // deuda no puede quedar < 0), pero con el error genérico el usuario no
    // sabría por qué. Se explica ANTES, con la deuda real (auditoría final M14).
    if (isTransfer && dest != null && dest.isCard) {
      Credit? card;
      for (final c in cards) {
        if (c.id == dest.id) {
          card = c;
          break;
        }
      }
      if (card != null && amount > card.currentBalance) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'La deuda de ${card.name} es ${Money(card.currentBalance).format()}. '
                'Puedes abonarle hasta ese monto.')));
        return;
      }
    }

    // Costos ligados de la transferencia (para el aviso de presupuesto de la
    // categoría "Comisiones y cargos" tras guardar — auditoría final M11).
    var transferCosts = 0;
    int? transferFeeCategoryId;

    // Camino crítico: persistir el movimiento. Si falla, dejamos el formulario
    // reutilizable (no atascado en "Guardando…") y avisamos (hallazgo N8).
    try {
      if (widget.isEditing) {
        await repo.updateTransaction(
          id: widget.existing!.transaction.id,
          type: _type,
          amount: amount,
          accountId: srcAccountId,
          creditId: srcCreditId,
          toAccountId: toAccountId,
          toCreditId: toCreditId,
          // Una transferencia/pago no lleva categoría.
          categoryId: isTransfer ? null : _categoryId,
          date: _date,
          note: note,
          recipientName: recipientName,
          medio: _medio,
        );
      } else if (isTransfer) {
        // Comisión y 4×1000 (micro-gastos ligados). El 4×1000 solo en transferencia
        // a CUENTA (un pago de tarjeta no lo paga) y si está activado.
        final fee = moneyOrZero(_feeController.text);
        final isCardPayment = dest != null && dest.isCard;
        final uvt = (ref.read(uvtProvider).value ?? 0).round();
        final gmfRate = ref.read(gmfRateProvider).value ?? 0.004;
        // Recalcula los débitos del mes del origen marcado AQUÍ (no solo al cambiar
        // el desplegable): si el usuario abrió y guardó con el origen por defecto,
        // _monthlyDebits seguiría en 0 y el 4×1000 quedaría subcobrado.
        final origin = _accountById(source.id, accounts);
        if (origin != null && origin.gmfExempt) {
          _monthlyDebits = await repo.monthlyDebitsFromAccount(
              origin.id, DateTime.now(),
              sameInstitutionCode: gmfInstitutionOf(origin.institutionCode));
        }
        final gmf = (!isCardPayment && _chargeGmf)
            ? _suggestedGmf(source, dest, accounts, uvt: uvt, rate: gmfRate)
            : 0;
        int? feeCategoryId;
        for (final c
            in (ref.read(expenseCategoriesProvider).value ?? const <Category>[])) {
          if (c.name == kFeeCategoryName) {
            feeCategoryId = c.id;
            break;
          }
        }
        await repo.createTransfer(
          amount: amount,
          fromAccountId: source.id, // el origen siempre es una cuenta
          toAccountId: toAccountId,
          toCreditId: toCreditId,
          date: _date,
          note: note,
          medio: _medio,
          fee: fee,
          gmf: gmf,
          feeCategoryId: feeCategoryId,
        );
        transferCosts = gmf + fee;
        transferFeeCategoryId = feeCategoryId;
      } else {
        await repo.createTransaction(
          type: _type,
          amount: amount,
          accountId: srcAccountId,
          creditId: srcCreditId,
          categoryId: _categoryId,
          date: _date,
          note: note,
          recipientName: recipientName,
        );
        // Recuerda estas elecciones para precargar el próximo movimiento. Solo
        // si el lado fue una CUENTA (los defaults guardan una cuenta, no tarjeta).
        if (!source.isCard) {
          ref.read(lastEntryDefaultsProvider.notifier).remember(
                type: _type,
                accountId: source.id,
                categoryId: _categoryId,
              );
        }
      }
    } on CreditOverpaymentException catch (e) {
      // Causa concreta y accionable en vez del genérico: reintentar tal cual
      // jamás funcionará (auditoría final H1/M14).
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(isTransfer
              ? 'La deuda de ${e.creditName} es ${Money(e.currentDebt).format()}. '
                  'Puedes abonarle hasta ese monto.'
              : 'La deuda de ${e.creditName} quedaría por debajo de \$0. Si ya '
                  'pagaste la tarjeta, ajusta o elimina primero ese pago.')));
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No se pudo guardar el movimiento. Inténtalo de nuevo.')),
      );
      return;
    }

    // El movimiento YA quedó guardado. El aviso de presupuesto es ACCESORIO: si
    // falla (p. ej. el plugin de notificaciones), no debe tumbar el flujo ni
    // hacer que el usuario reintente y DUPLIQUE el gasto (hallazgo N8).
    //
    // Recalcula la categoría NUEVA si el movimiento es un gasto, y —al editar—
    // también la categoría ORIGINAL si ANTES era gasto, aunque ahora sea
    // transferencia/ingreso o haya cambiado de categoría: así baja el gastado y
    // se limpian las claves de dedup para que un futuro cruce del umbral vuelva
    // a avisar (hallazgo N15, igual que al borrar).
    final oldTx = widget.existing?.transaction;
    final alerts = ref.read(budgetAlertServiceProvider);
    // Ingreso y preset para la alerta agregada de "gustos" (Ocio): el tope
    // sugerido = ingreso × recomendación del preset (Oleada 2, slice 5).
    final income = ref.read(monthlyIncomeProvider).amount;
    final preset = ref.read(bucketPresetProvider).value ??
        BucketPreset.fiftyThirtyTwenty;
    try {
      if (_type == TransactionType.expense) {
        await alerts.onExpenseRecorded(
            categoryId: _categoryId,
            date: _date,
            monthlyIncome: income,
            preset: preset);
      }
      // Los costos ligados (4×1000/comisión) también son gastos de "Comisiones
      // y cargos": sin esto cruzaban el tope del presupuesto en silencio
      // (auditoría final M11).
      if (transferCosts > 0 && transferFeeCategoryId != null) {
        await alerts.onExpenseRecorded(
            categoryId: transferFeeCategoryId,
            date: _date,
            monthlyIncome: income,
            preset: preset);
      }
      if (oldTx != null && oldTx.type == TransactionType.expense) {
        await alerts.onExpenseRecorded(
            categoryId: oldTx.categoryId,
            date: oldTx.date,
            monthlyIncome: income,
            preset: preset);
      }
    } catch (_) {
      // El movimiento ya está commiteado; el aviso es secundario.
    }

    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final tx = widget.existing!.transaction;
    final repo = ref.read(transactionRepositoryProvider);
    // Los costos ligados de una transferencia se van con ella: se capturan
    // ANTES de borrar para recalcular el aviso de su categoría (baja el
    // gastado y limpia el dedup — auditoría final M11, espejo de N15).
    final linkedCosts = tx.type == TransactionType.transfer
        ? await repo.linkedCostsFor(tx.id)
        : const <Transaction>[];
    try {
      await repo.deleteTransaction(tx.id);
    } on CreditOverpaymentException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'No se puede eliminar: la deuda de ${e.creditName} quedaría por '
              'debajo de \$0. Si ya pagaste la tarjeta, ajusta o elimina '
              'primero ese pago.')));
      return;
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No se pudo eliminar el movimiento. Inténtalo de nuevo.')));
      return; // no cerramos la hoja: el usuario puede reintentar
    }
    // Recalcula el aviso de presupuesto de esa categoría: al bajar el gasto,
    // limpia las claves de dedup para que volver a cruzar el umbral re-avise
    // (hallazgo N15). Accesorio: no debe tumbar el borrado ya hecho.
    try {
      if (tx.type == TransactionType.expense) {
        await ref.read(budgetAlertServiceProvider).onExpenseRecorded(
              categoryId: tx.categoryId,
              date: tx.date,
              monthlyIncome: ref.read(monthlyIncomeProvider).amount,
              preset: ref.read(bucketPresetProvider).value ??
                  BucketPreset.fiftyThirtyTwenty,
            );
      }
      // Los costos ligados borrados también bajan el gastado de su categoría.
      for (final cost in linkedCosts) {
        await ref.read(budgetAlertServiceProvider).onExpenseRecorded(
              categoryId: cost.categoryId,
              date: cost.date,
              monthlyIncome: ref.read(monthlyIncomeProvider).amount,
              preset: ref.read(bucketPresetProvider).value ??
                  BucketPreset.fiftyThirtyTwenty,
            );
      }
    } catch (_) {
      // El borrado ya está commiteado; el aviso es secundario.
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// El texto de una opción de lado (con "(archivada)" / "(saldada)" si aplica).
  String _sideLabel(_Side side, List<Account> accounts, List<Credit> cards) {
    if (side.isCard) {
      for (final c in cards) {
        if (c.id == side.id) return c.isPaid ? '${c.name} (saldada)' : c.name;
      }
      return 'Tarjeta';
    }
    for (final a in accounts) {
      if (a.id == side.id) return a.archived ? '${a.name} (archivada)' : a.name;
    }
    return 'Cuenta';
  }

  /// El ítem del Dropdown para un lado: ícono de tarjeta cuando lo es, para que
  /// "cargar a la tarjeta" se distinga de "pagar desde una cuenta".
  DropdownMenuItem<_Side> _sideItem(
      _Side side, List<Account> accounts, List<Credit> cards) {
    return DropdownMenuItem(
      value: side,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (side.isCard) ...[
            const Icon(Icons.credit_card, size: 18),
            const SizedBox(width: 8),
          ],
          Flexible(child: Text(_sideLabel(side, accounts, cards))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = sheetBottomInset(context);
    // Una **cuota de una compra a cuotas** (installmentPurchaseId) no se edita
    // desde aquí: el editor genérico no carga ese vínculo y, al guardar, revertiría
    // el avance del plan sin reaplicarlo (corrompe el pendiente). Se muestra en
    // solo lectura con la opción de eliminarla (eso sí revierte bien el plan); se
    // gestiona desde la compra a cuotas en Deudas (N36/N37 Etapa 3).
    if (widget.existing?.transaction.installmentPurchaseId != null) {
      return _CuotaReadOnly(
        view: widget.existing!,
        bottomInset: bottomInset,
        onDelete: _saving ? null : _delete,
      );
    }
    // Una transferencia con costos ligados (4×1000/comisión), o un costo ligado en
    // sí mismo, se abren en SOLO LECTURA: editarlos dejaría el costo incoherente
    // con su transferencia (revisión Slice 3). Se eliminan (revierte bien) y se
    // vuelven a registrar.
    final isLinkedCost = widget.existing?.transaction.linkedTransactionId != null;
    if (isLinkedCost || _hasLinkedChildren) {
      return _CuotaReadOnly(
        view: widget.existing!,
        bottomInset: bottomInset,
        onDelete: _saving ? null : _delete,
        title: isLinkedCost ? 'Costo ligado' : 'Transferencia con costos',
        message: isLinkedCost
            ? 'Este es un costo (4×1000 o comisión) de una transferencia. Para '
                'cambiarlo, edita o elimina su transferencia. Aquí solo puedes '
                'eliminarlo.'
            : 'Esta transferencia tiene costos registrados (4×1000 o comisión). '
                'Para cambiarla, elimínala y vuelve a registrarla.',
      );
    }
    final activeAccounts =
        ref.watch(accountsProvider).value ?? const <Account>[];
    final activeCards = ref.watch(activeCreditCardsProvider);
    // Al editar el movimiento de una cuenta archivada (o una tarjeta saldada),
    // ese lado no está entre los activos: lo añadimos para que el desplegable no
    // quede en blanco y el guardado no reaplique sobre un lado invisible (H4).
    final existingAccount = widget.existing?.account;
    final accounts = <Account>[
      ...activeAccounts,
      if (existingAccount != null &&
          !activeAccounts.any((a) => a.id == existingAccount.id))
        existingAccount,
    ];
    final cards = <Credit>[...activeCards];
    for (final c in [widget.existing?.credit, widget.existing?.toCredit]) {
      if (c != null && !cards.any((x) => x.id == c.id)) cards.add(c);
    }

    final isTransfer = _type == TransactionType.transfer;
    final isExpense = _type == TransactionType.expense;
    final categories = (isExpense
            ? ref.watch(expenseCategoriesProvider)
            : ref.watch(incomeCategoriesProvider))
        .value ??
        const <Category>[];

    // Opciones y selección saneada del lado principal y del destino.
    final sourceOptions = _sourceSides(accounts, cards, withCards: isExpense);
    final selectedSource = _resolveSide(_source, sourceOptions);
    final destOptions = isTransfer
        ? _destinationSides(accounts, cards, selectedSource)
        : const <_Side>[];
    final selectedDest =
        isTransfer ? _resolveSide(_destination, destOptions) : null;

    final noSides = sourceOptions.isEmpty;
    // Para transferir/pagar hace falta un origen (cuenta) y un destino (otra
    // cuenta o una tarjeta).
    final transferNeedsMore = isTransfer && destOptions.isEmpty;
    final canSave = !noSides && !transferNeedsMore;

    // 4×1000 sugerido para la transferencia: solo en transferencias a CUENTA (un
    // pago de tarjeta no lo paga) y al crear. El monto se calcula con la exención.
    // Las tasas (uvt/gmf.rate) solo se observan en transferencias: un gasto/ingreso
    // no las necesita y, sin override, leerían el DB real en un widget test.
    var showGmfToggle = false;
    var suggestedGmf = 0;
    if (isTransfer) {
      showGmfToggle = !widget.isEditing &&
          selectedDest != null &&
          !selectedDest.isCard;
      if (showGmfToggle) {
        final uvt = (ref.watch(uvtProvider).value ?? 0).round();
        final gmfRate = ref.watch(gmfRateProvider).value ?? 0.004;
        suggestedGmf = _suggestedGmf(selectedSource, selectedDest, accounts,
            uvt: uvt, rate: gmfRate);
      }
    }

    // Al pagar una tarjeta, mostrar cuánto se debe ANTES de teclear el monto
    // (el abono máximo es la deuda — auditoría final M14).
    String? amountHelper;
    if (isTransfer && selectedDest != null && selectedDest.isCard) {
      for (final c in cards) {
        if (c.id == selectedDest.id) {
          amountHelper =
              'Deuda de ${c.name}: ${Money(c.currentBalance).format()}';
          break;
        }
      }
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isTransfer
                    ? (widget.isEditing
                        ? 'Editar transferencia'
                        : 'Nueva transferencia')
                    : (widget.isEditing ? 'Editar movimiento' : 'Nuevo movimiento'),
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              SegmentedButton<TransactionType>(
                showSelectedIcon: false, // gana ancho para 3 segmentos en pantallas angostas
                segments: const [
                  ButtonSegment(
                    value: TransactionType.expense,
                    label: Text('Gasto'),
                    icon: Icon(Icons.south_west),
                  ),
                  ButtonSegment(
                    value: TransactionType.income,
                    label: Text('Ingreso'),
                    icon: Icon(Icons.north_east),
                  ),
                  ButtonSegment(
                    value: TransactionType.transfer,
                    label: Text('Transfer.'),
                    icon: Icon(Icons.swap_horiz),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() {
                  _type = s.first;
                  _categoryId = null; // las categorías cambian según el tipo
                }),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _amountController,
                decoration: InputDecoration(
                  labelText: 'Monto',
                  prefixText: r'$ ',
                  helperText: amountHelper,
                ),
                style: theme.textTheme.headlineSmall,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                validator: (v) => validateMoney(v),
              ),
              const SizedBox(height: 12),
              if (noSides)
                Card(
                  color: theme.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Primero crea una cuenta en la pestaña Cuentas.',
                      style: TextStyle(
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                )
              else if (isTransfer) ...[
                // Toggle de pago-a-tercero (S4): mover plata a otra persona NO es
                // una transferencia entre cuentas/tarjetas propias, es un GASTO
                // con categoría (si se registra como transferencia queda invisible
                // en reportes). Al apagarlo, cambiamos a "Gasto".
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('El destino es una cuenta o tarjeta mía'),
                  subtitle: const Text(
                      'Si le pagas a otra persona, es un gasto, no una transferencia.'),
                  value: true,
                  onChanged: (v) {
                    if (!v) setState(() => _type = TransactionType.expense);
                  },
                ),
                const SizedBox(height: 4),
                // Origen (siempre una cuenta) y destino (otra cuenta o una
                // tarjeta = pago). La ValueKey recrea el destino al cambiar el
                // origen para que su valor nunca quede fuera de los ítems (N2).
                DropdownButtonFormField<_Side>(
                  initialValue: selectedSource,
                  decoration: const InputDecoration(labelText: 'De (origen)'),
                  items: [
                    for (final s in sourceOptions) _sideItem(s, accounts, cards),
                  ],
                  onChanged: (v) {
                    setState(() => _source = v);
                    _refreshMonthlyDebits(v, accounts);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<_Side>(
                  key: ValueKey('to-${selectedSource?.id}-${selectedSource?.isCard}'),
                  initialValue: selectedDest,
                  decoration: const InputDecoration(labelText: 'Para (destino)'),
                  items: [
                    for (final s in destOptions) _sideItem(s, accounts, cards),
                  ],
                  onChanged: (v) => setState(() => _destination = v),
                ),
                if (transferNeedsMore) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Necesitas otra cuenta o una tarjeta para transferir.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.error),
                  ),
                ],
                if (!transferNeedsMore) ...[
                  const SizedBox(height: 12),
                  // Medio/canal (crear y editar; es solo una etiqueta).
                  DropdownButtonFormField<String?>(
                    initialValue: _medio,
                    decoration: const InputDecoration(labelText: 'Medio (opcional)'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('—')),
                      for (final m in kMedios)
                        DropdownMenuItem<String?>(value: m, child: Text(m)),
                      // Un medio fuera del catálogo (import futuro, versión
                      // vieja) se muestra tal cual en vez de un "—" engañoso.
                      if (_medio != null && !kMedios.contains(_medio))
                        DropdownMenuItem<String?>(
                            value: _medio, child: Text(_medio!)),
                    ],
                    onChanged: (v) => setState(() => _medio = v),
                  ),
                  // Comisión y 4×1000 solo al CREAR: al editar, los costos son
                  // movimientos aparte que se ajustan/borran por su cuenta.
                  if (!widget.isEditing) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _feeController,
                      decoration: const InputDecoration(
                        labelText: 'Comisión (opcional)',
                        prefixText: r'$ ',
                        helperText: 'P. ej. el costo de un retiro de otra red.',
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [ThousandsSeparatorInputFormatter()],
                    ),
                    if (showGmfToggle)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Cobrar 4×1000'),
                        subtitle: Text(suggestedGmf > 0
                            ? 'Se registra ${Money(suggestedGmf).format()} como gasto en "Comisiones y cargos".'
                            : 'Exento este movimiento (mismo banco o dentro del tope).'),
                        value: _chargeGmf,
                        onChanged: (v) => setState(() => _chargeGmf = v),
                      ),
                  ],
                ],
              ] else
                // Gasto/ingreso: el lado es una cuenta o —en un gasto— una
                // tarjeta (cargar a la tarjeta = gasto con tarjeta).
                DropdownButtonFormField<_Side>(
                  initialValue: selectedSource,
                  decoration: InputDecoration(
                      labelText: isExpense ? 'Pagar con' : 'Cuenta'),
                  items: [
                    for (final s in sourceOptions) _sideItem(s, accounts, cards),
                  ],
                  onChanged: (v) => setState(() => _source = v),
                ),
              // Una transferencia no lleva categoría (no es gasto ni ingreso).
              if (!isTransfer) ...[
                const SizedBox(height: 16),
                Text('Categoría', style: theme.textTheme.labelLarge),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final c in categories)
                      ChoiceChip(
                        avatar: Icon(
                          categoryIcon(c.icon),
                          size: 18,
                          color: Color(c.color),
                        ),
                        label: Text(c.name),
                        selected: _categoryId == c.id,
                        onSelected: (sel) =>
                            setState(() => _categoryId = sel ? c.id : null),
                      ),
                  ],
                ),
                // Pago a un tercero (S4): a quién se le pagó. Solo en gastos.
                if (isExpense) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _recipientController,
                    decoration: const InputDecoration(
                      labelText: '¿A quién le pagaste? (opcional)',
                      hintText: 'Nombre de la persona o negocio',
                    ),
                    textCapitalization: TextCapitalization.words,
                  ),
                ],
              ],
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(
                  MaterialLocalizations.of(context).formatMediumDate(_date),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _noteController,
                decoration: const InputDecoration(labelText: 'Nota (opcional)'),
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed:
                    _saving || !canSave ? null : () => _save(accounts, cards),
                child: Text(_saving
                    ? 'Guardando…'
                    : (isTransfer
                        ? 'Guardar transferencia'
                        : 'Guardar movimiento')),
              ),
              if (widget.isEditing) ...[
                const SizedBox(height: 4),
                TextButton.icon(
                  onPressed: _saving ? null : _delete,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Eliminar movimiento'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Vista de solo lectura de una **cuota de una compra a cuotas**: muestra el
/// movimiento e invita a gestionarlo desde la compra (en Deudas). Permite
/// eliminarlo (eso revierte bien el plan), pero NO editarlo desde el editor
/// genérico (lo corrompería). (N36/N37 Etapa 3.)
class _CuotaReadOnly extends StatelessWidget {
  final TransactionView view;
  final double bottomInset;
  final VoidCallback? onDelete;
  final String title;
  final String message;

  const _CuotaReadOnly({
    required this.view,
    required this.bottomInset,
    required this.onDelete,
    this.title = 'Cuota de una compra a cuotas',
    this.message = 'Esta es la cuota de una compra a cuotas. Para registrar más '
        'cuotas o editarla, ve a la tarjeta en Deudas. Aquí solo puedes '
        'eliminar este registro.',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tx = view.transaction;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_repeat),
            title: Text(Money(tx.amount).format(),
                style: theme.textTheme.headlineSmall),
            subtitle: Text(
              MaterialLocalizations.of(context).formatMediumDate(tx.date) +
                  (view.category != null ? ' · ${view.category!.name}' : ''),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            color: theme.colorScheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(message, style: theme.textTheme.bodyMedium),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Eliminar'),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }
}
