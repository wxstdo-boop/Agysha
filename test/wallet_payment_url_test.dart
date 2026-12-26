import 'package:agysha/services/wallet_api_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('SBP accepts only the QR host and the requested RUB amount', () {
    const qr = 'https://qr.nspk.ru/AD1234';
    const payment = '$qr?type=02&sum=1500&cur=RUB';
    expect(
      WalletApiService.checkedPaymentUrl(payment, 1500),
      Uri.parse(payment),
    );
    for (final invalid in [
      'http://qr.nspk.ru/AD1234',
      'https://qr.nspk.ru.example.com/AD1234',
      'https://qr.nspk.ru@evil.example/AD1234',
      'https://qr.nspk.ru:8080/AD1234',
      'https://qr.nspk.ru/',
      'https://sbp.nspk.ru/',
      '$qr?sum=1501',
      '$qr?sum=1500&sum=1',
      '$qr?cur=USD',
      '$qr#extra',
    ]) {
      expect(
        () => WalletApiService.checkedPaymentUrl(invalid, 1500),
        throwsFormatException,
        reason: invalid,
      );
    }
  });
}
