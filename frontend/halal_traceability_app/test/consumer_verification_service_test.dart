import 'package:flutter_test/flutter_test.dart';
import 'package:halal_traceability_app/services/consumer_verification_service.dart';

void main() {
  group('ConsumerVerificationService', () {
    test('marks a current compliant batch with an active certificate verified',
        () {
      final result = ConsumerVerificationService.evaluate(
        const {
          'halal_status': 'compliant',
          'certificate_active': true,
          'status': 'in_transit',
        },
        hasCurrentDetail: true,
      );

      expect(result.level, ConsumerVerificationLevel.verified);
      expect(result.title, 'Verified by HalalTrack');
    });

    test('does not claim verification when the certificate is inactive', () {
      final result = ConsumerVerificationService.evaluate(
        const {
          'halal_status': 'compliant',
          'certificate_active': false,
        },
        hasCurrentDetail: true,
      );

      expect(result.level, ConsumerVerificationLevel.attention);
      expect(result.title, 'Certificate needs review');
    });

    test('surfaces a compliance breach as requiring attention', () {
      final result = ConsumerVerificationService.evaluate(
        const {
          'halal_status': 'breached',
          'certificate_active': true,
        },
        hasCurrentDetail: true,
      );

      expect(result.level, ConsumerVerificationLevel.investigation);
      expect(result.message, contains('compliance concern'));
    });

    test('treats a stale list snapshot as unavailable', () {
      final result = ConsumerVerificationService.evaluate(
        const {
          'halal_status': 'compliant',
          'certificate_active': true,
        },
        hasCurrentDetail: false,
      );

      expect(result.level, ConsumerVerificationLevel.unavailable);
      expect(result.title, 'Verification unavailable');
    });
  });
}
