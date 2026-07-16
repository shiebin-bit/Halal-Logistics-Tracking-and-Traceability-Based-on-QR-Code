enum ConsumerVerificationLevel {
  verified,
  attention,
  investigation,
  unavailable,
}

class ConsumerVerificationResult {
  const ConsumerVerificationResult({
    required this.level,
    required this.title,
    required this.message,
  });

  final ConsumerVerificationLevel level;
  final String title;
  final String message;
}

class ConsumerVerificationService {
  ConsumerVerificationService._();

  static ConsumerVerificationResult evaluate(
    Map<String, dynamic> batch, {
    required bool hasCurrentDetail,
  }) {
    if (!hasCurrentDetail) {
      return const ConsumerVerificationResult(
        level: ConsumerVerificationLevel.unavailable,
        title: 'Verification unavailable',
        message: 'Current certificate details could not be confirmed.',
      );
    }

    final halalStatus = (batch['halal_status'] ?? '').toString().toLowerCase();
    final status = (batch['status'] ?? '').toString().toLowerCase();

    if (halalStatus == 'breached' ||
        halalStatus == 'investigation' ||
        status.contains('rejected') ||
        status.contains('revoked') ||
        status.contains('invalid')) {
      return const ConsumerVerificationResult(
        level: ConsumerVerificationLevel.investigation,
        title: 'Attention required',
        message: 'This batch has a recorded compliance concern.',
      );
    }

    if (batch['certificate_active'] != true) {
      return const ConsumerVerificationResult(
        level: ConsumerVerificationLevel.attention,
        title: 'Certificate needs review',
        message: 'The current halal certificate is not active.',
      );
    }

    if (halalStatus != 'compliant') {
      return const ConsumerVerificationResult(
        level: ConsumerVerificationLevel.attention,
        title: 'Status needs review',
        message: 'The halal compliance status is not confirmed.',
      );
    }

    return const ConsumerVerificationResult(
      level: ConsumerVerificationLevel.verified,
      title: 'Verified by HalalTrack',
      message: 'The signed QR, certificate, and batch status are current.',
    );
  }
}
