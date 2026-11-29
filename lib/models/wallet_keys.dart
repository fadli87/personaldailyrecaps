/// Kunci dompet tetap (wallet_key) untuk integrasi akurat tanpa pencocokan nama substring.
class WalletKeys {
  static const String shopeefood = 'shopeefood';
  static const String grabKredit = 'grab_kredit';
  static const String grabTunai = 'grab_tunai';
  static const String grabOvo = 'grab_ovo';
  static const String cash = 'cash';
  static const String bcaUtama = 'bca_utama';
  static const String bcaCadangan = 'bca_cadangan';

  static const List<String> ojolKeys = [
    shopeefood,
    grabKredit,
    grabTunai,
    grabOvo,
    cash,
    bcaUtama,
  ];

  static const List<String> allBuiltinKeys = [
    shopeefood,
    grabKredit,
    grabTunai,
    grabOvo,
    cash,
    bcaUtama,
    bcaCadangan,
  ];

  /// Nama standar bawaan sistem untuk masing-masing wallet_key
  static String defaultName(String key) {
    switch (key) {
      case shopeefood:
        return 'ShopeeFood (ShopeePay)';
      case grabKredit:
        return 'Grab Kredit';
      case grabTunai:
        return 'Grab Tunai';
      case grabOvo:
        return 'Grab OVO (OVO)';
      case cash:
        return 'Tunai';
      case bcaUtama:
        return 'BCA Utama';
      case bcaCadangan:
        return 'BCA Cadangan';
      default:
        return key;
    }
  }

  /// Default kind (cash, bank, ewallet)
  static String defaultKind(String key) {
    switch (key) {
      case cash:
        return 'cash';
      case bcaUtama:
      case bcaCadangan:
        return 'bank';
      case shopeefood:
      case grabKredit:
      case grabTunai:
      case grabOvo:
      default:
        return 'ewallet';
    }
  }

  /// Memetakan wallet_type dari order/extra ke wallet_key tetap
  static String? mapOrderWalletTypeToKey(String walletType) {
    final lower = walletType.trim().toLowerCase();
    switch (lower) {
      case 'shopeefood':
      case 'shopee':
        return shopeefood;
      case 'grab_kredit':
        return grabKredit;
      case 'grab_tunai':
        return grabTunai;
      case 'grab_ovo':
      case 'ovo':
        return grabOvo;
      case 'cash':
      case 'tunai':
        return cash;
      case 'bca':
      case 'bca_utama':
        return bcaUtama;
      case 'bca_cadangan':
        return bcaCadangan;
      default:
        return null;
    }
  }
}
