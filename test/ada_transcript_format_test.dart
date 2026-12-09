import 'package:agysha/services/ada_transcript_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('clean Android Russian results and keep existing punctuation', () {
    expect(
      formatAdaCallTranscript(' ты видишь мой экран ', 'ru'),
      'Ты видишь мой экран?',
    );
    expect(formatAdaCallTranscript('Привет, Ада!', 'ru-RU'), 'Привет, Ада!');
    expect(formatAdaCallTranscript('привет ада', 'ru'), 'Привет, Ада.');
    expect(
      formatAdaCallTranscript('скажи пожалуйста который час', 'ru'),
      'Скажи, пожалуйста, который час.',
    );
    expect(
      formatAdaCallTranscript('повтори пожалуйста', 'ru'),
      'Повтори, пожалуйста.',
    );
    expect(formatAdaCallTranscript('работает всё', 'ru'), 'Работает всё.');
  });

  test('do not alter non-Russian text and do not add punctuation to a URL', () {
    expect(formatAdaCallTranscript(' bonjour ', 'fr'), 'bonjour');
    expect(
      formatAdaCallTranscript('открой https://example.com', 'ru'),
      'Открой https://example.com',
    );
    expect(formatAdaCallTranscript('42', 'ru'), '42');
    expect(formatAdaCallTranscript('   ', 'ru'), '');
  });
}
