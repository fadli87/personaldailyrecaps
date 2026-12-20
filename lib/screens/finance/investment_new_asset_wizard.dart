import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../models/account.dart';
import '../../providers/finance_providers.dart';
import '../../services/investment_service.dart';
import '../home_screen.dart' show currency;
import 'investment_detail_screen.dart' show invalidateInvestmentProviders;

class InvestmentTypePreset {
  final String label;
  final bool isUnitBased;
  final String? defaultUnit;

  const InvestmentTypePreset({
    required this.label,
    required this.isUnitBased,
    this.defaultUnit,
  });
}

const List<InvestmentTypePreset> kInvestmentTypePresets = [
  InvestmentTypePreset(label: 'Emas', isUnitBased: true, defaultUnit: 'gram'),
  InvestmentTypePreset(
      label: 'Reksadana', isUnitBased: true, defaultUnit: 'unit'),
  InvestmentTypePreset(
      label: 'Saham', isUnitBased: true, defaultUnit: 'lembar'),
  InvestmentTypePreset(label: 'Crypto', isUnitBased: true, defaultUnit: 'koin'),
  InvestmentTypePreset(label: 'Obligasi/SBN', isUnitBased: false),
  InvestmentTypePreset(label: 'Deposito', isUnitBased: false),
  InvestmentTypePreset(label: 'P2P', isUnitBased: false),
  InvestmentTypePreset(label: 'Properti', isUnitBased: false),
  InvestmentTypePreset(label: 'Usaha', isUnitBased: false),
  InvestmentTypePreset(label: 'Lainnya', isUnitBased: false),
];

class InvestmentNewAssetWizard extends ConsumerStatefulWidget {
  const InvestmentNewAssetWizard({super.key});

  @override
  ConsumerState<InvestmentNewAssetWizard> createState() =>
      _InvestmentNewAssetWizardState();
}

class _InvestmentNewAssetWizardState
    extends ConsumerState<InvestmentNewAssetWizard> {
  int _step = 0; // 0: Jenis, 1: Nama+Platform+Baru/Lama, 2: Form nilai
  InvestmentTypePreset _selectedType = kInvestmentTypePresets.first;
  bool _isNewPurchase = true;

  final _nameCtrl = TextEditingController();
  final _platformCtrl = TextEditingController();

  // Langkah 3 (pembelian baru)
  String? _selectedWalletId;
  final _buyAmountCtrl = TextEditingController();
  final _buyQtyCtrl = TextEditingController();

  // Langkah 3 (aset lama)
  final _oldModalCtrl = TextEditingController();
  final _oldQtyCtrl = TextEditingController();
  final _oldPriceCtrl = TextEditingController();

  bool _isSaving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _platformCtrl.dispose();
    _buyAmountCtrl.dispose();
    _buyQtyCtrl.dispose();
    _oldModalCtrl.dispose();
    _oldQtyCtrl.dispose();
    _oldPriceCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama aset wajib diisi.')),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final ledger = ref.read(ledgerServiceProvider);
      final service = InvestmentService(ledgerService: ledger);
      final assetId = const Uuid().v4();
      final platform = _platformCtrl.text.trim().isEmpty
          ? null
          : _platformCtrl.text.trim();

      if (_isNewPurchase) {
        final payAmount = int.tryParse(_buyAmountCtrl.text.trim()) ?? 0;
        if (payAmount <= 0 || _selectedWalletId == null) {
          throw ArgumentError('Pilih dompet sumber dan nominal beli > 0.');
        }
        final addQty = _selectedType.isUnitBased
            ? double.tryParse(_buyQtyCtrl.text.trim().replaceAll(',', '.'))
            : null;
        if (_selectedType.isUnitBased && (addQty == null || addQty <= 0)) {
          throw ArgumentError('Masukkan jumlah unit yang didapat.');
        }

        final now = DateTime.now();
        await ledger.saveAccount(Account(
          id: assetId,
          name: name,
          kind: 'investasi',
          subtype: _selectedType.label,
          platform: platform,
          unit: _selectedType.defaultUnit,
          quantity: _selectedType.isUnitBased ? 0.0 : null,
          openingBalance: 0,
          openingDate: now,
          createdAt: now,
          updatedAt: now,
        ));

        await service.buyInvestment(
          fromWalletId: _selectedWalletId!,
          assetId: assetId,
          amount: payAmount,
          tanggal: DateTime.now(),
          addQuantity: addQty,
          note: 'Pembelian awal $name',
        );
      } else {
        final modalAwal = int.tryParse(_oldModalCtrl.text.trim()) ?? 0;
        final qty = _selectedType.isUnitBased
            ? (double.tryParse(_oldQtyCtrl.text.trim().replaceAll(',', '.')) ??
                0.0)
            : null;
        final currentPrice = int.tryParse(_oldPriceCtrl.text.trim()) ?? 0;
        if (modalAwal <= 0) {
          throw ArgumentError('Modal awal harus lebih dari 0.');
        }
        if (_selectedType.isUnitBased && (qty == null || qty <= 0)) {
          throw ArgumentError('Masukkan jumlah unit aset.');
        }
        final marketValue = _selectedType.isUnitBased
            ? (currentPrice > 0 ? (currentPrice * qty!).round() : modalAwal)
            : (currentPrice > 0 ? currentPrice : modalAwal);

        final now = DateTime.now();
        await ledger.saveAccount(Account(
          id: assetId,
          name: name,
          kind: 'investasi',
          subtype: _selectedType.label,
          platform: platform,
          unit: _selectedType.defaultUnit,
          quantity: qty,
          openingBalance: modalAwal,
          openingDate: now,
          createdAt: now,
          updatedAt: now,
        ));

        await service.upsertValuation(
          accountId: assetId,
          date: DateTime.now(),
          value: marketValue,
          quantity: qty,
          unitPrice:
              _selectedType.isUnitBased && currentPrice > 0 ? currentPrice : null,
          note: 'Saldo awal aset lama',
        );
      }

      invalidateInvestmentProviders(ref);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(accountsProvider);
    final balancesAsync = ref.watch(accountBalancesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text('Aset Baru (${_step + 1}/3)'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: _step == 0
                    ? _buildStep1()
                    : (_step == 1
                        ? _buildStep2()
                        : _buildStep3(accountsAsync, balancesAsync)),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (_step > 0) ...[
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        onPressed: _isSaving
                            ? null
                            : () => setState(() => _step -= 1),
                        child: const Text('Kembali'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _isSaving
                          ? null
                          : () {
                              if (_step == 0) {
                                setState(() => _step = 1);
                              } else if (_step == 1) {
                                if (_nameCtrl.text.trim().isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Isi nama aset terlebih dahulu.'),
                                    ),
                                  );
                                  return;
                                }
                                setState(() => _step = 2);
                              } else {
                                _submit();
                              }
                            },
                      child: Text(_step < 2 ? 'Lanjut' : 'Simpan Aset'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep1() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Pilih jenis aset investasi:',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: kInvestmentTypePresets.map((preset) {
            final selected = preset.label == _selectedType.label;
            return ChoiceChip(
              label: Text(
                preset.defaultUnit != null
                    ? '${preset.label} (${preset.defaultUnit})'
                    : preset.label,
              ),
              selected: selected,
              onSelected: (_) => setState(() => _selectedType = preset),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildStep2() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Detail ${_selectedType.label}',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _nameCtrl,
          decoration: const InputDecoration(
            labelText: 'Nama Aset (mis. Emas Treasury)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _platformCtrl,
          decoration: const InputDecoration(
            labelText: 'Platform (mis. Treasury, Pegadaian, Bibit)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Status kepemilikan:',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        RadioListTile<bool>(
          value: true,
          groupValue: _isNewPurchase,
          title: const Text('Pembelian baru sekarang'),
          subtitle: const Text('Saldo dompet sumber akan berkurang.'),
          onChanged: (v) {
            if (v != null) setState(() => _isNewPurchase = v);
          },
        ),
        RadioListTile<bool>(
          value: false,
          groupValue: _isNewPurchase,
          title: const Text('Aset yang sudah dimiliki sebelum memakai aplikasi'),
          subtitle: const Text('Tidak mengurangi saldo dompet.'),
          onChanged: (v) {
            if (v != null) setState(() => _isNewPurchase = v);
          },
        ),
      ],
    );
  }

  Widget _buildStep3(
    AsyncValue<List<Account>> accountsAsync,
    AsyncValue<List<dynamic>> balancesAsync,
  ) {
    if (_isNewPurchase) {
      final accounts = accountsAsync.value ?? <Account>[];
      final wallets = accounts
          .where((a) => a.isActive && !a.isAssetOrInvestment)
          .toList();
      if (_selectedWalletId == null && wallets.isNotEmpty) {
        _selectedWalletId = wallets.first.id;
      }
      final balances = balancesAsync.value ?? const [];
      final balMap = <String, int>{
        for (final b in balances) (b.accountId as String): (b.balance as int),
      };
      final selectedWallet = wallets.cast<Account?>().firstWhere(
            (w) => w?.id == _selectedWalletId,
            orElse: () => null,
          );
      final beforeBal = selectedWallet != null
          ? (balMap[selectedWallet.id] ?? selectedWallet.openingBalance)
          : 0;
      final pay = int.tryParse(_buyAmountCtrl.text.trim()) ?? 0;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Pembelian Baru',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 14),
          if (wallets.isEmpty)
            const Text('Belum ada dompet sumber aktif.')
          else
            DropdownButtonFormField<String>(
              value: _selectedWalletId,
              decoration: const InputDecoration(
                labelText: 'Dompet Sumber',
                border: OutlineInputBorder(),
              ),
              items: wallets
                  .map((w) => DropdownMenuItem(
                        value: w.id,
                        child: Text(
                          '${w.name} (${currency.format(balMap[w.id] ?? w.openingBalance)})',
                        ),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _selectedWalletId = v),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _buyAmountCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Nominal Bayar (Rp)',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (_selectedType.isUnitBased) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _buyQtyCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText:
                    'Jumlah Unit (${_selectedType.defaultUnit ?? 'unit'})',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
          if (selectedWallet != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Pratinjau: Saldo ${selectedWallet.name} ${currency.format(beforeBal)} menjadi ${currency.format(beforeBal - pay)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Aset Sudah Dimiliki',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.amber.shade50,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.amber.shade300),
          ),
          child: const Text(
            'Saldo dompet tidak akan berkurang.',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _oldModalCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Modal Awal (Rp)',
            border: OutlineInputBorder(),
          ),
        ),
        if (_selectedType.isUnitBased) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _oldQtyCtrl,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText:
                  'Jumlah (${_selectedType.defaultUnit ?? 'unit'})',
              border: const OutlineInputBorder(),
            ),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _oldPriceCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: _selectedType.isUnitBased
                ? 'Harga Sekarang per ${_selectedType.defaultUnit ?? 'unit'} (Rp)'
                : 'Nilai Sekarang (Rp)',
            border: const OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}
