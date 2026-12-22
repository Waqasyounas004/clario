// Unit tests for InputSanitizer and Validators (Step 4).
// Special characters are built from code points so this file stays plain ASCII.
import 'package:calrio_app/core/constants/input_limits.dart';
import 'package:calrio_app/core/utils/input_sanitizer.dart';
import 'package:calrio_app/core/utils/validators.dart';
import 'package:flutter_test/flutter_test.dart';

String cp(int code) => String.fromCharCode(code);

final zwsp = cp(0x200B); // zero-width space
final zwj = cp(0x200D); // zero-width joiner
final bom = cp(0xFEFF);
final rlo = cp(0x202E); // right-to-left override (bidi)
final nul = cp(0x0000);
final bell = cp(0x0007);
final emoji = cp(0x1F600);
final urduName = String.fromCharCodes([0x0645, 0x062D, 0x0645, 0x062F, 0x0020, 0x0639, 0x0644, 0x06CC]); // "Muhammad Ali"
final hindiName = String.fromCharCodes([0x0930, 0x093E, 0x0939, 0x0941, 0x0932]); // "Rahul" (has combining marks)
final urduSentence = String.fromCharCodes(
    [0x06CC, 0x06C1, 0x0020, 0x0627, 0x06CC, 0x06A9, 0x0020, 0x062E, 0x0628, 0x0631, 0x0020, 0x06C1, 0x06D2]);

void main() {
  // ------------------------------------------------------------------ sanitizer
  group('InputSanitizer.clean', () {
    test('null and empty', () {
      expect(InputSanitizer.clean(null), '');
      expect(InputSanitizer.clean(''), '');
    });
    test('spaces only -> empty', () => expect(InputSanitizer.clean('   \t \n  '), ''));
    test('trims and collapses whitespace (tabs / new lines become one space)',
        () => expect(InputSanitizer.clean('  hello \n\n  world\t!  '), 'hello world !'));
    test('removes zero-width characters and BOM',
        () => expect(InputSanitizer.clean('he${zwsp}llo$zwj wor${bom}ld'), 'hello world'));
    test('removes bidi override characters', () => expect(InputSanitizer.clean('abc${rlo}def'), 'abcdef'));
    test('control characters become spaces',
        () => expect(InputSanitizer.clean('a${nul}b${bell}c'), 'a b c'));
    test('only invisible characters -> empty', () => expect(InputSanitizer.clean('$zwsp$zwj$bom'), ''));
    test('keeps emoji and non-English text', () {
      expect(InputSanitizer.clean('hi $emoji'), 'hi $emoji');
      expect(InputSanitizer.clean(' $urduName '), urduName);
    });
    test('email: lowercase + trim', () => expect(InputSanitizer.email('  John.Doe@Gmail.COM '), 'john.doe@gmail.com'));
    test('letterCount counts letters in any language', () {
      expect(InputSanitizer.letterCount('ab12!'), 2);
      expect(InputSanitizer.letterCount(urduName), 7);
      expect(InputSanitizer.letterCount('123 !!! $emoji'), 0);
    });
  });

  // ------------------------------------------------------------------ email
  group('Validators.email', () {
    test('valid', () {
      expect(Validators.email('user@example.com'), isNull);
      expect(Validators.email('first.last+news@sub.domain.co.uk'), isNull);
    });
    test('uppercase and spaces are accepted (cleaned before sending)',
        () => expect(Validators.email('  USER@EXAMPLE.COM '), isNull));
    test('empty / spaces only', () {
      expect(Validators.email(''), 'Email is required');
      expect(Validators.email('   '), 'Email is required');
      expect(Validators.email(null), 'Email is required');
    });
    test('invalid formats', () {
      for (final bad in ['plain', 'a@b', 'a@b.c', '@example.com', 'user@', 'us er@example.com',
                         'user@@example.com', 'user..dots@example.com', 'user@-example.com', 'user@example.c0m']) {
        expect(Validators.email(bad), 'Enter a valid email', reason: bad);
      }
    });
    test('max 254 characters', () {
      final long = '${'a' * 60}@${List.filled(4, 'b' * 60).join('.')}.com'; // > 254
      expect(long.length, greaterThan(InputLimits.emailMax));
      expect(Validators.email(long), contains('at most 254'));
    });
    test('local part over 64 characters', () => expect(Validators.email('${'a' * 65}@example.com'), isNotNull));
    test('emoji is not allowed', () => expect(Validators.email('me$emoji@example.com'), isNotNull));
  });

  // ------------------------------------------------------------------ name
  group('Validators.name', () {
    test('valid English names', () {
      for (final ok in ['Al', 'Waqas Ahmed', "O'Brien", 'Jean-Luc', 'Dr. Sara', 'Anne  Marie']) {
        expect(Validators.name(ok), isNull, reason: ok);
      }
    });
    test('Urdu and Hindi names are valid', () {
      expect(Validators.name(urduName), isNull);
      expect(Validators.name(hindiName), isNull);
    });
    test('empty / spaces only', () {
      expect(Validators.name(''), 'Name is required');
      expect(Validators.name('    '), 'Name is required');
    });
    test('too short / too long', () {
      expect(Validators.name('A'), contains('2-50'));
      expect(Validators.name('a' * 50), isNull);
      expect(Validators.name('a' * 51), contains('2-50'));
    });
    test('double spaces are collapsed before the length check',
        () => expect(Validators.name('A${' ' * 60}B'), isNull));
    test('digits, symbols and emoji are rejected', () {
      for (final bad in ['John3', 'John_Doe', 'John@Doe', 'Hi $emoji', '<script>']) {
        expect(Validators.name(bad), contains('only contain letters'), reason: bad);
      }
    });
    test('needs at least 2 letters', () {
      expect(Validators.name("A'"), contains('at least 2 letters'));
      expect(Validators.name('.-'), contains('at least 2 letters'));
    });
    test('zero-width characters do not count', () => expect(Validators.name('A$zwsp'), contains('2-50')));
  });

  // ------------------------------------------------------------------ passwords
  group('Validators.newPassword (register)', () {
    test('valid', () {
      expect(Validators.newPassword('abc12345'), isNull);
      expect(Validators.newPassword('Secure pass 2024!'), isNull);
    });
    test('empty', () => expect(Validators.newPassword(''), 'Password is required'));
    test('7 characters is too short', () => expect(Validators.newPassword('abc1234'), contains('at least 8')));
    test('72 characters is OK, 73 is too long', () {
      expect(Validators.newPassword('a1${'x' * 70}'), isNull);
      expect(Validators.newPassword('a1${'x' * 71}'), contains('at most 72'));
    });
    test('72 bytes limit: non-English characters use more bytes', () {
      // 40 Urdu letters = 80 UTF-8 bytes > 72
      final p = 'a1${String.fromCharCodes(List.filled(40, 0x0639))}';
      expect(Validators.newPassword(p), contains('at most 72'));
    });
    test('needs a letter and a number', () {
      expect(Validators.newPassword('abcdefgh'), contains('a letter and a number'));
      expect(Validators.newPassword('12345678'), contains('a letter and a number'));
      expect(Validators.newPassword('!!!!!!!!'), contains('a letter and a number'));
    });
    test('cannot be the same as the email (any case)', () {
      expect(Validators.newPassword('user1@example.com', email: 'User1@Example.com'), contains('same as your email'));
      expect(Validators.newPassword('user1@example.com', email: 'other@example.com'), isNull);
    });
    test('spaces are kept (never trimmed)', () => expect(Validators.newPassword(' abc 1234 '), isNull));
    test('checklist helpers', () {
      expect(Validators.hasMinLength('1234567'), isFalse);
      expect(Validators.hasMinLength('12345678'), isTrue);
      expect(Validators.hasLetter('1234'), isFalse);
      expect(Validators.hasLetter('12a4'), isTrue);
      expect(Validators.hasDigit('abcd'), isFalse);
      expect(Validators.hasDigit('ab3d'), isTrue);
    });
  });

  group('Validators.loginPassword (login)', () {
    test('only required - old 6-character passwords still work', () {
      expect(Validators.loginPassword('123456'), isNull);
      expect(Validators.loginPassword('a'), isNull);
      expect(Validators.loginPassword(''), 'Password is required');
      expect(Validators.loginPassword(null), 'Password is required');
    });
  });

  group('Validators.confirmPassword', () {
    test('must match exactly', () {
      expect(Validators.confirmPassword('abc12345', 'abc12345'), isNull);
      expect(Validators.confirmPassword('abc12345 ', 'abc12345'), 'Passwords do not match');
      expect(Validators.confirmPassword('', 'abc12345'), 'Please confirm your password');
    });
  });

  // ------------------------------------------------------------------ search / check / comment / chat
  group('Validators.search', () {
    test('2-100 characters', () {
      expect(Validators.search('ai'), isNull);
      expect(Validators.search('a'), isNotNull);
      expect(Validators.search('a' * 100), isNull);
      expect(Validators.search('a' * 101), contains('at most 100'));
    });
    test('spaces only / symbols only are invalid', () {
      expect(Validators.search('   '), isNotNull);
      expect(Validators.search('!!'), isNotNull);
      expect(Validators.search('$emoji$emoji'), isNotNull);
    });
    test('Urdu search is valid', () => expect(Validators.search(urduName), isNull));
  });

  group('Validators.checkText', () {
    test('valid headline', () => expect(Validators.checkText('Government announces new budget'), isNull));
    test('Urdu text is valid', () => expect(Validators.checkText(urduSentence), isNull));
    test('empty / spaces only', () {
      expect(Validators.checkText(''), isNotNull);
      expect(Validators.checkText('      '), isNotNull);
    });
    test('10 characters minimum after cleaning', () {
      expect(Validators.checkText('Short one'), contains('at least 10')); // 9 chars
      expect(Validators.checkText('Short ones'), isNull); // 10 chars
      expect(Validators.checkText('  Short   one  '), contains('at least 10')); // cleaned -> 9
    });
    test('5000 maximum', () {
      expect(Validators.checkText('word ' * 1000), isNull); // 4999 after trim
      expect(Validators.checkText('a' * 5001), contains('at most 5000'));
    });
    test('needs at least 3 letters', () {
      expect(Validators.checkText('1234567890 !!!'), contains('real words'));
      expect(Validators.checkText('$emoji$emoji$emoji$emoji$emoji 12345'), contains('real words'));
    });
  });

  group('Validators.comment / chatMessage', () {
    test('comment 1-1000', () {
      expect(Validators.comment('ok'), isNull);
      expect(Validators.comment('   '), isNotNull);
      expect(Validators.comment('$zwsp$zwsp'), isNotNull);
      expect(Validators.comment('a' * 1000), isNull);
      expect(Validators.comment('a' * 1001), isNotNull);
    });
    test('chat message 1-2000', () {
      expect(Validators.chatMessage('Hi'), isNull);
      expect(Validators.chatMessage(''), isNotNull);
      expect(Validators.chatMessage('a' * 2000), isNull);
      expect(Validators.chatMessage('a' * 2001), isNotNull);
    });
  });
}
