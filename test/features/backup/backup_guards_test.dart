// 備份前保護判斷：shouldConfirmEmptyBackup

import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/features/backup/domain/backup_guards.dart';

void main() {
  group('shouldConfirmEmptyBackup', () {
    test('沒有標記、Drive 上已有備份 → 需要確認', () {
      expect(
        shouldConfirmEmptyBackup(markerCount: 0, existingBackupCount: 1),
        isTrue,
      );
      expect(
        shouldConfirmEmptyBackup(markerCount: 0, existingBackupCount: 5),
        isTrue,
      );
    });

    test('沒有標記、Drive 上也沒有備份 → 不需確認（不會取代任何備份）', () {
      expect(
        shouldConfirmEmptyBackup(markerCount: 0, existingBackupCount: 0),
        isFalse,
      );
    });

    test('有標記 → 不需確認', () {
      expect(
        shouldConfirmEmptyBackup(markerCount: 1, existingBackupCount: 5),
        isFalse,
      );
      expect(
        shouldConfirmEmptyBackup(markerCount: 12, existingBackupCount: 0),
        isFalse,
      );
    });
  });
}
